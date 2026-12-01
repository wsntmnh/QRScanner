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
import UIKit

final class CloudBackupManager: ObservableObject {
    static let shared = CloudBackupManager()

    private enum Keys {
        static let auto = "qrscanner.backup.auto.v1"
        static let localTime = "qrscanner.backup.lastTime.v1"
        /// 旧版键名（换包名之前的命名空间），恢复时一并兼容读取
        static let legacy = [
            "qrscanner.snapshot.v3",
            "qrscanner.snapshot.v2",
            "qrscanner.snapshot.v1"
        ]
    }

    /// 键名带上 Bundle ID：换签名 / 换包名后不会读到旧命名空间的残留数据，
    /// 也能直接判断"云端这条数据是不是本 App ID 写的"
    private var appTag: String { Bundle.main.bundleIdentifier ?? "unknown" }
    private var snapshotKey: String { "qrscanner.\(appTag).snapshot.v4" }
    private var timeKey: String { "qrscanner.\(appTag).time.v4" }
    private var probeKey: String { "qrscanner.\(appTag).probe.v4" }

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

    /// 写进云端用来看"这条数据是哪台设备、什么时候写的"
    private var deviceTag: String {
        let name = UIDevice.current.name
        let model = UIDevice.current.model
        let stamp = Int(Date().timeIntervalSince1970)
        return "\(name)|\(model)|\(stamp)"
    }

    private init() {
        autoEnabled = (defaults.object(forKey: Keys.auto) as? Bool) ?? true
        if let stamp = defaults.object(forKey: Keys.localTime) as? Double {
            lastBackup = Date(timeIntervalSince1970: stamp)
        }
        // 云端键值有变化时（换机 / 重装后第一次拉到数据）刷新状态
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kv,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let reason = (note.userInfo?[NSUbiquitousKeyValueStore.changeReasonKey] as? Int)
                ?? NSUbiquitousKeyValueStore.serverChange
            if reason == NSUbiquitousKeyValueStore.initialSyncChange {
                self.lastMessage = "iCloud 键值首次同步完成，云端已有备份"
            } else if reason == NSUbiquitousKeyValueStore.quotaViolationChange {
                self.lastMessage = "iCloud 键值超出 1MB 配额，请改用「存到 iCloud 云盘」"
            } else {
                self.lastMessage = "iCloud 键值已更新"
            }
        }
        kv.synchronize()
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

    /// 描述文件根节点（Name / TeamIdentifier / Entitlements 都在这里）
    private var profileRoot: [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.count) else {
            return nil
        }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) else {
            return nil
        }
        return plist as? [String: Any]
    }

    /// 同一个键有时是数组、有时是单个字符串，统一成数组
    private func stringList(_ value: Any?) -> [String] {
        if let list = value as? [String] { return list }
        if let single = value as? String, !single.isEmpty { return [single] }
        return []
    }

    /// 键值存储标识符（如 Z5B9F6PC5C.*）
    var kvsIdentifier: String? {
        profileEntitlements?["com.apple.developer.ubiquity-kvstore-identifier"] as? String
    }

    /// iCloud 容器标识符列表
    var containerIdentifiers: [String] {
        stringList(profileEntitlements?["com.apple.developer.icloud-container-identifiers"])
    }

    /// 旧式 iCloud Documents（Ubiquity）容器
    var ubiquityContainers: [String] {
        stringList(profileEntitlements?["com.apple.developer.ubiquity-container-identifiers"])
    }

    var hasKVSEntitlement: Bool { kvsIdentifier != nil }

    /// 自签工具重签时经常原样保留描述文件里的通配符（Z5B9F6PC5C.*），
    /// 系统要求这里必须是展开后的真实 App ID，否则键值只落在本机、不上传 iCloud。
    var kvsExpanded: Bool {
        guard let id = kvsIdentifier else { return false }
        return !id.contains("*")
    }

    /// 真正能同步的键值通道
    var kvsUsable: Bool { kvsExpanded }

    /// 描述文件摘要：谁签的、给哪个 App ID、什么时候到期
    var profileSummary: String {
        guard let root = profileRoot else { return "读不到 embedded.mobileprovision（可能被签名工具去掉了）" }
        let name = root["Name"] as? String ?? "-"
        let team = stringList(root["TeamIdentifier"]).first ?? "-"
        let appID = profileEntitlements?["application-identifier"] as? String ?? "-"
        var expiry = "-"
        if let date = root["ExpirationDate"] as? Date {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            expiry = f.string(from: date)
        }
        return "描述文件 \(name) · 团队 \(team) · App ID \(appID) · 到期 \(expiry)"
    }

    /// 一句话结论，用于检测弹窗
    var syncVerdict: String {
        if !hasAnyICloudEntitlement { return "不可用 · 签名里没有 iCloud 权限" }
        if containerIdentifiers.isEmpty {
            return "自动同步不可用 · 描述文件没有 iCloud 容器（重签时被剥离）"
        }
        if !kvsExpanded { return "自动同步不可用 · 键值标识符通配符未展开" }
        return "可用"
    }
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
        if hasKVSEntitlement {
            parts.append("键值 \(kvsIdentifier ?? "")\(kvsExpanded ? "" : "（通配符未展开，不会同步）")")
        }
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

            // ②.5 标识符是通配符时，键值只会落本机，直接说明
            if self.hasKVSEntitlement, !self.kvsExpanded {
                self.finish(reason: reason, ok: false,
                            message: "\(reason)备份只存了本机快照 · \(count) 条。签名的键值标识符仍是无展开的通配符（\(self.kvsIdentifier ?? "")），系统不会上传到 iCloud；换机请用「存到 iCloud 云盘 / 文件」",
                            channel: "本机快照", completion: completion)
                return
            }

            // ③ iCloud 键值存储：上限 1MB
            if self.kvsUsable {
                guard data.count < 900_000 else {
                    self.finish(reason: reason, ok: false,
                                message: "\(reason)备份存了本机快照；记录较多（\(count) 条，\(data.count / 1024) KB）超过 iCloud 键值 1MB 上限，请用「导出备份文件」",
                                channel: "本机快照", completion: completion)
                    return
                }
                self.kv.set(data, forKey: self.snapshotKey)
                self.kv.set(Date().timeIntervalSince1970, forKey: self.timeKey)
                self.kv.set(self.deviceTag, forKey: self.probeKey)
                _ = self.kv.synchronize()
                let stored = self.kv.data(forKey: self.snapshotKey)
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
    /// 恢复：iCloud 云盘 → 键值 → 本机快照。
    /// 刚装好 App 时 iCloud 里的文件往往是"没下载"的占位状态，键值也要几秒才从服务器拉下来，
    /// 一次性读会直接拿到 nil，所以要主动触发下载并轮询等待，最多约 16 秒。
    func restore(completion: @escaping ((source: String, added: Int, duplicates: Int, total: Int, brands: Int, settings: Int)?) -> Void) {
        ioQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            _ = self.kv.synchronize()

            var found: (Data, String)?
            for attempt in 0..<Self.restoreAttempts {
                if let hit = self.payloadData(attempt: attempt) {
                    found = hit
                    break
                }
                let text: String
                if attempt == 0 {
                    text = "正在从 iCloud 拉取备份…"
                } else {
                    text = "正在从 iCloud 拉取备份…（\(attempt + 1)/\(Self.restoreAttempts)）"
                }
                DispatchQueue.main.async { self.lastMessage = text }
                Thread.sleep(forTimeInterval: Self.restoreInterval)
                if attempt % 2 == 1 { _ = self.kv.synchronize() }
            }

            guard let (data, source) = found else {
                DispatchQueue.main.async {
                    self.lastMessage = self.hasAnyICloudEntitlement
                        ? "iCloud 云盘和键值都没有读到备份，本机也没有快照。点「iCloud 检测」看看哪一步不通"
                        : "当前签名没有 iCloud 权限，只能读本机快照。跨设备请用「导出备份文件」→「导入备份文件」"
                    completion(nil)
                }
                return
            }
            guard let snapshot = BackupFileManager.shared.decodeSnapshot(data) else {
                DispatchQueue.main.async {
                    self.lastMessage = "读到的备份文件格式不对，无法解析"
                    completion(nil)
                }
                return
            }
            let outcome = HistoryManager.shared.importRecords(snapshot.records)
            let extras = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)
            DispatchQueue.main.async {
                completion((source, outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings))
            }
        }
    }

    private static let restoreAttempts = 20
    private static let restoreInterval: TimeInterval = 0.8

    private func payloadData(attempt: Int) -> (Data, String)? {
        // ① iCloud 云盘
        if hasAnyICloudEntitlement, let dir = ubiquityDocumentsURL() {
            if let data = readCloudFile(in: dir, attempt: attempt) {
                return (data, "iCloud 云盘")
            }
        }
        // ② iCloud 键值（通配符未展开时不读，读了也只是本机数据）
        if kvsUsable {
            if let data = kv.data(forKey: snapshotKey), !data.isEmpty {
                return (data, "iCloud 键值")
            }
            for key in Keys.legacy {
                if let data = kv.data(forKey: key), !data.isEmpty {
                    return (data, "iCloud 键值(旧版)")
                }
            }
        }
        // ③ 本机快照：放在后面几轮再读，免得抢先返回旧数据
        if attempt >= 2, let data = try? Data(contentsOf: Self.snapshotURL), !data.isEmpty {
            return (data, "本机快照")
        }
        return nil
    }

    /// 读云盘备份文件；如果是"没下载"的占位文件，主动触发下载，下一轮再读
    private func readCloudFile(in dir: URL, attempt: Int) -> Data? {
        let fm = FileManager.default
        let target = dir.appendingPathComponent(Self.cloudFileName)

        if !fm.fileExists(atPath: target.path) {
            // 文件在 iCloud 上但还没落地，前几轮试着催一下下载
            if attempt < 4 { try? fm.startDownloadingUbiquitousItem(at: target) }
            return nil
        }
        if let values = try? target.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus != .current {
            try? fm.startDownloadingUbiquitousItem(at: target)
            return nil
        }
        guard let data = try? Data(contentsOf: target), !data.isEmpty else { return nil }
        return data
    }

    // MARK: - 诊断

    /// 给「iCloud 检测」用：把每个环节的实况列出来
    func diagnostics(completion: @escaping (String) -> Void) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            var lines: [String] = []
            lines.append("结论：\(self.syncVerdict)")
            lines.append("Bundle：\(Bundle.main.bundleIdentifier ?? "-")")
            lines.append(self.profileSummary)
            let entKeys = (self.profileEntitlements?.keys.sorted() ?? []).filter { $0.contains("icloud") || $0.contains("ubiquity") }
            lines.append("iCloud 相关权限：\(entKeys.isEmpty ? "描述文件里一条都没有" : entKeys.joined(separator: "、"))")
            lines.append("iCloud 登录：\(FileManager.default.ubiquityIdentityToken == nil ? "否（请到系统设置登录）" : "是")")
            let rawID = self.kvsIdentifier ?? "无"
            let idNote = self.kvsIdentifier == nil ? "" : (self.kvsExpanded ? "（已展开）" : "（通配符未展开 → 不上传）")
            lines.append("键值标识符：\(rawID)\(idNote)")
            lines.append("容器：\(self.containerIdentifiers.first ?? "无")")
            lines.append("Documents 容器：\(self.ubiquityContainers.first ?? "无")")

            if self.hasAnyICloudEntitlement, let dir = self.ubiquityDocumentsURL(timeout: 3) {
                let file = dir.appendingPathComponent(Self.cloudFileName)
                let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
                let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
                lines.append("云盘目录：可用")
                lines.append("云盘备份文件：\(size > 0 ? "\(size / 1024) KB" : (FileManager.default.fileExists(atPath: file.path) ? "占位未下载" : "没有"))")
            } else {
                lines.append("云盘目录：不可用")
            }

            _ = self.kv.synchronize()
            if let data = self.kv.data(forKey: self.snapshotKey) {
                lines.append("键值数据：\(data.count / 1024) KB")
            } else {
                lines.append("键值数据：没有")
            }

            // 键值实测：写一个探针再读回
            let probe = "\(Date().timeIntervalSince1970)"
            self.kv.set(self.deviceTag, forKey: self.probeKey)
            let synced = self.kv.synchronize()
            let readBack = self.kv.string(forKey: self.probeKey)
            lines.append("设备标记：\(readBack ?? "读不到")")
            lines.append("键值实测：写入\(readBack == probe ? "并读回成功" : "读回失败") · synchronize \(synced ? "true" : "false")")

            let snapshotSize = (try? Data(contentsOf: Self.snapshotURL))?.count ?? 0
            lines.append("本机快照：\(snapshotSize > 0 ? "\(snapshotSize / 1024) KB" : "没有")")
            lines.append("当前记录数：\(HistoryManager.shared.records.count)")

            let text = lines.joined(separator: "\n")
            DispatchQueue.main.async { completion(text) }
        }
    }

}
