//
//  BackupFile.swift
//  QRScanner
//
//  备份文件：把扫描记录 + 品牌前缀 + 全部设置打成一份 JSON。
//  只用文件导入导出，不依赖 iCloud 权限，任何签名方式（含侧载自签）都能用。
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

    /// 生成可直接分享 / 存进「文件」App 的备份文件
    func makeBackupFile() -> URL? {
        guard let data = makeBackupData() else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "QRScanner-备份-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - 导入

    /// 从备份文件恢复：记录去重合并、品牌只补缺、设置覆盖
    func importBackupData(_ data: Data) -> (added: Int, brands: Int, settings: Int, total: Int)? {
        guard let snapshot = decode(data) else { return nil }
        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let brands = mergeBrands(snapshot.brands)
        let settings = restoreSettings(snapshot.settings)
        return (outcome.added, brands, settings, snapshot.records.count)
    }

    // MARK: - 供 iCloud 恢复复用

    func decodeSnapshot(_ data: Data) -> Snapshot? { decode(data) }

    @discardableResult
    func applyExtras(brands: [String: String], settings: [String: String]?) -> (brands: Int, settings: Int) {
        (mergeBrands(brands), restoreSettings(settings))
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
