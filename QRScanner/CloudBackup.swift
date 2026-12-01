//
//  CloudBackup.swift
//  QRScanner
//
//  备份：iCloud 键值存储 + 本机快照双保险（与工资软件同一套做法）。
//  签名带 com.apple.developer.ubiquity-kvstore-identifier 时才真正同步到 iCloud；
//  没有该能力时仍然把完整快照写到 App 沙盒的 Documents，备份与恢复照样能用。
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
    }

    private let kv = NSUbiquitousKeyValueStore.default
    private let defaults = UserDefaults.standard
    private var pending: DispatchWorkItem?

    @Published var autoEnabled: Bool {
        didSet { defaults.set(autoEnabled, forKey: Keys.auto) }
    }
    @Published var lastBackup: Date?
    @Published var lastMessage: String = ""

    private init() {
        autoEnabled = (defaults.object(forKey: Keys.auto) as? Bool) ?? true
        if let stamp = defaults.object(forKey: Keys.localTime) as? Double {
            lastBackup = Date(timeIntervalSince1970: stamp)
        }
    }

    /// 签名里是否带 iCloud 键值存储能力。
    /// 注意：不能用 ubiquityIdentityToken 判断——它要求 iCloud Drive 容器，
    /// 只开了 KVS 的包会一直是 nil，会把"能用"误判成"没权限"。
    private var hasKVSEntitlement: Bool {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return false }
        let text = String(decoding: data, as: UTF8.self)
        return text.contains("ubiquity-kvstore-identifier")
    }

    /// 签名里带 iCloud 键值存储能力时才能跨设备同步
    var isAvailable: Bool { hasKVSEntitlement }

    var lastBackupText: String? {
        guard let lastBackup else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: lastBackup)
    }

    /// 本机快照文件（和工资软件一样，永远存一份）
    static var snapshotURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("QRScanner-本机快照.json")
    }

    // MARK: - 备份

    /// 记录变化后延迟写入，避免连续扫码时反复写盘
    func autoBackup() {
        guard autoEnabled else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                _ = self.write(reason: "自动")
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// 手动 / 自动共用：先写本机快照，再尝试 iCloud
    @discardableResult
    func write(reason: String) -> Bool {
        guard let data = BackupFileManager.shared.makeBackupData() else {
            lastMessage = "备份编码失败，请重试"
            return false
        }

        // 本机快照永远写一份
        try? data.write(to: Self.snapshotURL, options: .atomic)
        lastBackup = Date()
        defaults.set(Date().timeIntervalSince1970, forKey: Keys.localTime)

        let count = HistoryManager.shared.records.count
        guard isAvailable else {
            lastMessage = "当前签名未含 iCloud 权限，已保存本机快照（\(count) 条）"
            return true
        }

        guard data.count < 900_000 else {
            lastMessage = "记录较多（\(count) 条），超过 iCloud 键值 1MB 上限，已存本机快照，建议用「导出备份文件」"
            return true
        }

        kv.set(data, forKey: Keys.snapshot)
        kv.set(Date().timeIntervalSince1970, forKey: Keys.time)
        _ = kv.synchronize()

        // 读回校验：synchronize() 返回 true 并不代表真的写进去了
        // （没权限、超出配额、桌面端 iCloud 未登录都可能返回 true 而实际为空），
        // 之前"手动备份没反应"就是这里把失败当成功了。
        let stored = kv.data(forKey: Keys.snapshot)
        let verified = stored.map { $0.count == data.count } ?? false
        if verified {
            lastMessage = "\(reason)备份完成 · \(count) 条记录"
            return true
        }
        lastMessage = "\(reason)备份已存本机快照，但 iCloud 没有接受写入（\(count) 条）。可改用「存到 iCloud Drive」跨设备备份。"
        return false
    }

    /// 为什么 iCloud 直传不可用（给界面显示具体原因，避免只说"没权限"）
    var unavailableReason: String {
        if isAvailable { return "" }
        return "当前签名不含 iCloud 键值存储权限（自签证书一般都没有），iCloud 直传不可用"
    }

    /// 手动备份到「文件」/ iCloud Drive：走系统保存面板，不需要任何 iCloud 权限
    func makeExportFile() -> URL? {
        BackupFileManager.shared.makeBackupFile()
    }

    // MARK: - 恢复

    /// iCloud 优先，退回本机快照。记录去重合并，品牌只补缺，设置覆盖。
    func restore() -> (source: String, added: Int, duplicates: Int, total: Int, brands: Int, settings: Int)? {
        guard let data = payloadData() else { return nil }
        guard let snapshot = BackupFileManager.shared.decodeSnapshot(data) else { return nil }

        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let extras = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)

        if isAvailable, kv.data(forKey: Keys.snapshot) != nil {
            return ("iCloud", outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings)
        }
        return ("本机快照", outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings)
    }

    // MARK: - 内部

    private func payloadData() -> Data? {
        kv.synchronize()
        if isAvailable, let data = kv.data(forKey: Keys.snapshot) {
            return data
        }
        for key in Keys.legacy where kv.data(forKey: key) != nil {
            if let data = kv.data(forKey: key) { return data }
        }
        return try? Data(contentsOf: Self.snapshotURL)
    }
}
