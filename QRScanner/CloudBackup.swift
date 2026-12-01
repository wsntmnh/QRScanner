//
//  CloudBackup.swift
//  QRScanner
//
//  备份三通道，按能力自动选：
//  ① iCloud 云盘容器（iCloud Documents）—— 跨设备真同步，不受 1MB 限制，最优先
//  ② iCloud 键值存储（NSUbiquitousKeyValueStore）—— 上限 1MB，兜底
//  ③ 本机快照（Documents）—— 任何签名都可用
//
//  判断能力不再靠"描述文件里有没有这行字"，而是解析 embedded.mobileprovision 的
//  Entitlements，并在运行时真写一次读回来核对，避免"写着成功其实没写进去"。
//

import Foundation
import Combine

final class CloudBackupManager: ObservableObject {
    static let shared = CloudBackupManager()

    private enum Keys {
        static let snapshot = "qrscanner.snapshot.v3"
        static let time = "qrscanner.snapshot.v3.time"
        static let legacy = ["qrscanner.snapshot.v2", "qrscanner.snapshot.v1"]
        static let auto = "qrscanner.backup.auto.v1"
        static let localTime = "qrscanner.backup.lastTime.v1"
        static let probe = "qrscanner.probe.v1"
    }

    private let kv = NSUbiquitousKeyValueStore.default
    private let defaults = UserDefaults.standard
    private var pending: DispatchWorkItem?
    private let ioQueue = DispatchQueue(label: "com.shidongliang.qrscanner.backup", qos: .utility)

    @Published var autoEnabled: Bool {
        didSet { defaults.set(autoEnabled, forKey: Keys.auto) }
    }
    @Published var lastBackup: Date?
    @Published var lastMessage: String = ""
    /// 最近一次备份实际落到了哪个通道
    @Published private(set) var lastChannel: String = ""

    private init() {
        autoEnabled = (defaults.object(forKey: Keys.auto) as? Bool) ?? true
        if let stamp = defaults.object(forKey: Keys.localTime) as? Double {
            lastBackup = Date(timeIntervalSince1970: stamp)
        }
    }

    // MARK: - 签名能力（解析描述文件里的 Entitlements）

    /// embedded.mobileprovision 是 CMS 包，里面裹着一段 XML plist，取出 Entitlements 字典
    private var profileEntitlements: [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.count) else {
            return nil
        }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let root = plist as? [String: Any] else { return nil }
        return root["Entitlements"] as? [String: Any]
    }

    /// 键值存储标识符（如 Z5B9F6PC5C.*）
    var kvsIdentifier: String? {
        profileEntitlements?["com.apple.developer.ubiquity-kvstore-identifier"] as? String
    }

    /// iCloud 容器标识符列表
    var containerIdentifiers: [String] {
        (profileEntitlements?["com.apple.developer.icloud-container-identifiers"] as? [String]) ?? []
    }

    /// 旧式 iCloud Documents（Ubiquity）容器
    var ubiquityContainers: [String] {
        (profileEntitlements?["com.apple.developer.ubiquity-container-identifiers"] as? [String]) ?? []
    }

    var hasKVSEntitlement: Bool { kvsIdentifier != nil }
    var hasAnyICloudEntitlement: Bool {
        hasKVSEntitlement || !containerIdentifiers.isEmpty || !ubiquityContainers.isEmpty
    }

    /// 兼容旧调用：签名里有 iCloud 能力即视为可用，真正的可用性由 write 时实测决定
    var isAvailable: Bool { hasAnyICloudEntitlement }

    /// 给界面显示的能力摘要
    var capabilityText: String {
        guard hasAnyICloudEntitlement else {
            return "当前签名不含 iCloud 权限（描述文件里没有 ubiquity-kvstore-identifier / icloud-container-identifiers），iCloud 直传不可用"
        }
        var parts: [String] = []
        if hasKVSEntitlement { parts.append("键值 \(kvsIdentifier ?? "")") }
        if let first = containerIdentifiers.first { parts.append("容器 \(first)") }
        if !ubiquityContainers.isEmpty { parts.append("Documents 容器 \(ubiquityContainers[0])") }
        return "签名含 iCloud 能力：" + parts.joined(separator: "、")
    }

    var lastBackupText: String? {
        guard let lastBackup else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: lastBackup)
    }

    // MARK: - 路径

    /// 本机快照文件（永远写一份）
    static var snapshotURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("QRScanner-本机快照.json")
    }

    /// iCloud 云盘里的备份文件名
    private static let cloudFileName = "QRScanner-备份.json"

    /// 取 iCloud 云盘容器下的 Documents 目录。
    /// url(forUbiquityContainerIdentifier:) 在 iCloud 未登录 / 权限没生效时会长时间阻塞
    /// （界面上就是"一直显示备份中"），所以放到独立队列里最多等 6 秒，超时就当不可用。
    private func ubiquityDocumentsURL(timeout: TimeInterval = 6) -> URL? {
        let candidates = containerIdentifiers + ubiquityContainers
        let semaphore = DispatchSemaphore(value: 0)
        var resolved: URL?

        DispatchQueue.global(qos: .utility).async {
            for id in candidates {
                if let base = FileManager.default.url(forUbiquityContainerIdentifier: id) {
                    resolved = base.appendingPathComponent("Documents", isDirectory: true)
                    break
                }
            }
            if resolved == nil, candidates.isEmpty,
               let base = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
                resolved = base.appendingPathComponent("Documents", isDirectory: true)
            }
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut { return nil }
        guard let url = resolved else { return nil }
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    // MARK: - 备份

    /// 记录变化后延迟写入，避免连续扫码时反复写盘
    func autoBackup() {
        guard autoEnabled else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.backup(reason: "自动") { _, _ in }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// 手动 / 自动共用：本机快照 → iCloud 云盘 → iCloud 键值，逐级降级
    func backup(reason: String, completion: @escaping (Bool, String) -> Void) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            guard let data = BackupFileManager.shared.makeBackupData() else {
                self.finish(reason: reason, ok: false, message: "备份数据编码失败，请重试", channel: "", completion: completion)
                return
            }

            // ① 本机快照，一定写
            try? data.write(to: Self.snapshotURL, options: .atomic)

            let count = HistoryManager.shared.records.count

            // ② iCloud 云盘容器：真跨设备，且没有 1MB 限制
            if self.hasAnyICloudEntitlement, let dir = self.ubiquityDocumentsURL() {
                let target = dir.appendingPathComponent(Self.cloudFileName)
                do {
                    try data.write(to: target, options: .atomic)
                    let attrs = try? FileManager.default.attributesOfItem(atPath: target.path)
                    let size = (attrs?[.size] as? NSNumber)?.intValue
                    if size == data.count {
                        self.finish(reason: reason, ok: true,
                                    message: "\(reason)备份完成 · \(count) 条，已存到 iCloud 云盘（\(Self.cloudFileName)）",
                                    channel: "iCloud 云盘", completion: completion)
                        return
                    }
                } catch {
                    // 落到下一级
                }
            }

            // ③ iCloud 键值存储：上限 1MB
            if self.hasKVSEntitlement {
                guard data.count < 900_000 else {
                    self.finish(reason: reason, ok: false,
                                message: "\(reason)备份存了本机快照；记录较多（\(count) 条，\(data.count / 1024) KB）超过 iCloud 键值 1MB 上限，请用「导出备份文件」",
                                channel: "本机快照", completion: completion)
                    return
                }
                self.kv.set(data, forKey: Keys.snapshot)
                self.kv.set(Date().timeIntervalSince1970, forKey: Keys.time)
                _ = self.kv.synchronize()
                let stored = self.kv.data(forKey: Keys.snapshot)
                if stored?.count == data.count {
                    self.finish(reason: reason, ok: true,
                                message: "\(reason)备份完成 · \(count) 条，已写入 iCloud 键值",
                                channel: "iCloud 键值", completion: completion)
                    return
                }
                self.finish(reason: reason, ok: false,
                            message: "\(reason)备份存了本机快照，但 iCloud 键值没有接受写入（可能容器标识与签名不匹配，或 iCloud 未登录）",
                            channel: "本机快照", completion: completion)
                return
            }

            self.finish(reason: reason, ok: false,
                        message: "\(reason)备份存了本机快照。\(self.capabilityText)；跨设备请用「导出备份文件」",
                        channel: "本机快照", completion: completion)
        }
    }

    private func finish(
        reason: String,
        ok: Bool,
        message: String,
        channel: String,
        completion: @escaping (Bool, String) -> Void
    ) {
        let stamp = Date()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lastMessage = message
            self.lastChannel = channel
            if channel != "本机快照" || ok {
                self.lastBackup = stamp
                self.defaults.set(stamp.timeIntervalSince1970, forKey: Keys.localTime)
            }
            completion(ok, message)
        }
    }

    // MARK: - 恢复

    /// iCloud 云盘 → 键值 → 本机快照，取到就用。记录去重合并，品牌只补缺，设置覆盖。
    func restore(completion: @escaping ((source: String, added: Int, duplicates: Int, total: Int, brands: Int, settings: Int)?) -> Void) {
        ioQueue.async { [weak self] in
            guard let self, let (data, source) = self.payloadData() else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            guard let snapshot = BackupFileManager.shared.decodeSnapshot(data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let outcome = HistoryManager.shared.importRecords(snapshot.records)
            let extras = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)
            DispatchQueue.main.async {
                completion((source, outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings))
            }
        }
    }

    private func payloadData() -> (Data, String)? {
        // ① iCloud 云盘
        if hasAnyICloudEntitlement, let dir = ubiquityDocumentsURL() {
            let file = dir.appendingPathComponent(Self.cloudFileName)
            if let data = try? Data(contentsOf: file), !data.isEmpty {
                return (data, "iCloud 云盘")
            }
        }
        // ② iCloud 键值
        if hasKVSEntitlement {
            _ = kv.synchronize()
            if let data = kv.data(forKey: Keys.snapshot) { return (data, "iCloud 键值") }
            for key in Keys.legacy {
                if let data = kv.data(forKey: key) { return (data, "iCloud 键值(旧版)") }
            }
        }
        // ③ 本机快照
        if let data = try? Data(contentsOf: Self.snapshotURL) { return (data, "本机快照") }
        return nil
    }
}
