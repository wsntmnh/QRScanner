//
//  CloudBackup.swift
//  QRScanner
//
//  手动 iCloud 备份 / 恢复（NSUbiquitousKeyValueStore）。
//  需要签名带 com.apple.developer.ubiquity-kvstore-identifier；
//  没有该能力时 isAvailable 为 false，界面会如实提示并建议用备份文件。
//

import Foundation

final class CloudBackupManager {
    static let shared = CloudBackupManager()

    private let kv = NSUbiquitousKeyValueStore.default
    private let snapshotKey = "qrscanner.snapshot.v3"
    private let timeKey = "qrscanner.snapshot.v3.time"
    private let legacyKeys = ["qrscanner.snapshot.v2", "qrscanner.snapshot.v1"]
    private let localTimeKey = "qrscanner.icloud.lastBackup"

    private init() {}

    /// 当前安装是否有 iCloud 权限（未带 entitlements 的自签包为 false）
    var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    /// 上次备份时间（本机记录，用于界面显示）
    var lastBackupText: String? {
        guard let time = UserDefaults.standard.object(forKey: localTimeKey) as? Date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: time)
    }

    // MARK: - 备份

    @discardableResult
    func backupNow() -> (ok: Bool, message: String) {
        guard isAvailable else {
            return (false, "iCloud 不可用：当前安装没有 iCloud 权限，请用「导出备份文件」")
        }
        guard let data = BackupFileManager.shared.makeBackupData() else {
            return (false, "备份失败：数据编码异常，请重试")
        }
        guard data.count < 900_000 else {
            return (false, "记录较多（\(HistoryManager.shared.records.count) 条），超过 iCloud 键值存储 1MB 上限，请用「导出备份文件」")
        }

        kv.set(data, forKey: snapshotKey)
        kv.set(Date(), forKey: timeKey)
        kv.synchronize()

        // 写完回读校验，避免"提示成功其实没存上"
        guard kv.data(forKey: snapshotKey) != nil else {
            return (false, "写入 iCloud 失败，请检查网络后重试")
        }

        UserDefaults.standard.set(Date(), forKey: localTimeKey)
        return (true, "已备份到 iCloud：\(HistoryManager.shared.records.count) 条记录、\(RecordStore.shared.brandMap().count) 个品牌前缀，含全部设置")
    }

    // MARK: - 恢复

    /// 记录去重合并；品牌只补本机缺的；设置覆盖
    func restoreFromCloud() -> (added: Int, duplicates: Int, total: Int, brands: Int, settings: Int)? {
        guard isAvailable else { return nil }
        kv.synchronize()
        guard let data = readSnapshotData(),
              let snapshot = BackupFileManager.shared.decodeSnapshot(data) else { return nil }

        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let extras = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)
        return (outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings)
    }

    // MARK: - 内部

    private func readSnapshotData() -> Data? {
        if let data = kv.data(forKey: snapshotKey) { return data }
        for key in legacyKeys {
            if let data = kv.data(forKey: key) { return data }
        }
        return nil
    }
}
