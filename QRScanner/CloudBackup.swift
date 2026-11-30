//
//  CloudBackup.swift
//  QRScanner
//
//  iCloud 键值存储备份（NSUbiquitousKeyValueStore）。
//  需要签名里带 com.apple.developer.ubiquity-kvstore-identifier；
//  侧载自签会把该能力剥掉，此时 available 为 false，请改用「导出备份文件」。
//

import Foundation

final class CloudBackupManager {
    static let shared = CloudBackupManager()

    private let kv = NSUbiquitousKeyValueStore.default
    private let snapshotKey = "qrscanner.snapshot.v3"
    private let legacyKeys = ["qrscanner.snapshot.v2", "qrscanner.snapshot.v1"]
    private var pending: DispatchWorkItem?

    private init() {}

    /// iCloud 是否可用（未签名 iCloud 能力时为 false）
    var available: Bool { FileManager.default.ubiquityIdentityToken != nil }

    // MARK: - 备份

    /// 手动备份：写完回读校验，避免"假成功"
    @discardableResult
    func backupNow() -> (ok: Bool, message: String) {
        guard let data = BackupFileManager.shared.makeBackupData() else {
            return (false, "备份失败：数据编码异常")
        }
        guard data.count < 900_000 else {
            return (false, "记录较多（\(HistoryManager.shared.records.count) 条），超过 iCloud 键值存储 1MB 上限，请改用「导出备份文件」")
        }
        kv.set(data, forKey: snapshotKey)
        kv.set(Date(), forKey: snapshotKey + ".date")
        kv.synchronize()
        let ok = kv.data(forKey: snapshotKey) != nil
        if ok {
            return (true, "已备份到 iCloud：\(HistoryManager.shared.records.count) 条记录、\(RecordStore.shared.brandMap().count) 个品牌前缀")
        }
        return (false, "iCloud 不可用：当前安装没有 iCloud 权限，请改用「导出备份文件」")
    }

    /// 记录变化后延迟合并写入，避免连续扫码反复同步
    func scheduleAutoBackup() {
        guard available else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            _ = self?.backupNow()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    // MARK: - 恢复

    /// 手动恢复：记录去重合并，品牌只补缺，设置覆盖
    func restoreFromCloud() -> (added: Int, duplicates: Int, total: Int, brands: Int, settings: Int)? {
        kv.synchronize()
        guard let data = readSnapshotData(),
              let snapshot = BackupFileManager.shared.decodeSnapshot(data) else { return nil }
        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let extras = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)
        return (outcome.added, outcome.duplicates, snapshot.records.count, extras.brands, extras.settings)
    }

    /// 重装后本机品牌 / 设置为空时自动补回（记录仍由用户手动恢复）
    func restoreExtrasIfNeeded() {
        guard RecordStore.shared.brandMap().isEmpty,
              let data = readSnapshotData(),
              let snapshot = BackupFileManager.shared.decodeSnapshot(data) else { return }
        _ = BackupFileManager.shared.applyExtras(brands: snapshot.brands, settings: snapshot.settings)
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
