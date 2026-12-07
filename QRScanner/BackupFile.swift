//
//  BackupFile.swift
//  QRScanner
//
//  备份文件：把扫描记录 + 品牌前缀 + 全部设置打成一份 JSON。
//  纯本地文件导入导出，不依赖任何账号或系统同步能力，任何签名方式都能用。
//

import Foundation

final class BackupFileManager {
    static let shared = BackupFileManager()

    struct Snapshot: Codable {
        var records: [ScanRecord]
        var brands: [String: String]
        var savedAt: Date?
        var settings: [String: String]? = nil
    }

    private init() {}

    // MARK: - 导出

    func makeBackupData() -> Data? {
        let snapshot = Snapshot(records: HistoryManager.shared.records,
                                brands: RecordStore.shared.brandMap(),
                                savedAt: Date(),
                                settings: SettingsManager.shared.exportForBackup())
        return try? JSONEncoder().encode(snapshot)
    }

    /// 生成可直接分享 / 存进「文件」App 的备份文件。
    /// 有备份密码时加密成 .qrbackup（没有密码打不开）；没设密码时退回明文 .json。
    /// 界面层会在导出前拦住让用户先设密码，所以正常流程一定是加密的。
    func makeBackupFile() -> URL? {
        guard let jsonData = makeBackupData() else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let stamp = formatter.string(from: Date())
        let fileName: String
        let data: Data
        if let password = BackupPasswordStore.password,
           let encrypted = BackupCrypto.encrypt(jsonData, password: password) {
            fileName = "QRScanner-备份-\(stamp).qrbackup"
            data = encrypted
        } else {
            fileName = "QRScanner-备份-\(stamp).json"
            data = jsonData
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - 导入

    /// 用密码解密加密备份再导入。密码不对或文件损坏返回 nil。
    func importEncryptedBackupData(_ data: Data, password: String) -> (added: Int, brands: Int, settings: Int, total: Int)? {
        guard let jsonData = BackupCrypto.decrypt(data, password: password) else { return nil }
        return importBackupData(jsonData)
    }

    /// 从备份文件恢复：记录去重合并、品牌只补缺、设置覆盖。
    /// 只处理明文 JSON（旧备份）；加密备份先走 importEncryptedBackupData 解密。
    func importBackupData(_ data: Data) -> (added: Int, brands: Int, settings: Int, total: Int)? {
        guard let snapshot = decode(data) else { return nil }
        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let brands = mergeBrands(snapshot.brands)
        let settings = restoreSettings(snapshot.settings)
        return (outcome.added, brands, settings, snapshot.records.count)
    }

    // MARK: - 内部

    private func decode(_ data: Data) -> Snapshot? {
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            return snapshot
        }
        // 兼容早期只存记录数组的备份
        if let records = try? JSONDecoder().decode([ScanRecord].self, from: data) {
            return Snapshot(records: records, brands: [:], savedAt: nil)
        }
        return nil
    }

    /// 品牌前缀只补本机缺的，不覆盖本机已有的
    private func mergeBrands(_ cloud: [String: String]) -> Int {
        guard !cloud.isEmpty else { return 0 }
        var local = RecordStore.shared.brandMap()
        var added = 0
        for (prefix, name) in cloud where local[prefix] == nil {
            local[prefix] = name
            added += 1
        }
        if added > 0 {
            RecordStore.shared.saveBrandMap(local)
        }
        return added
    }

    private func restoreSettings(_ settings: [String: String]?) -> Int {
        guard let settings, !settings.isEmpty else { return 0 }
        SettingsManager.shared.applyFromBackup(settings)
        return settings.count
    }
}
