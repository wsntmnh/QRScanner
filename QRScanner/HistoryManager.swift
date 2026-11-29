//
//  HistoryManager.swift
//  QRScanner
//
//  Created by 史冬亮 on 2026/8/14.
//

import Foundation
import UIKit
import Combine

class HistoryManager: ObservableObject {
    static let shared = HistoryManager()

    /// 旧版存在 UserDefaults 里的键，仅用于首次迁移
    private let legacyKey = "qr_scan_history"

    @Published var records: [ScanRecord] = []

    private let store = RecordStore.shared

    private init() {
        loadRecords()
    }

    // MARK: - 读取与迁移

    private func loadRecords() {
        var loaded = store.allRecords()

        // 首次升级：把 UserDefaults 里的老数据搬进 SQLite，只搬一次
        if loaded.isEmpty,
           let legacy = UserDefaults.standard.data(forKey: legacyKey),
           let decoded = try? JSONDecoder().decode([ScanRecord].self, from: legacy),
           !decoded.isEmpty {
            store.replaceAll(decoded)
            loaded = store.allRecords()
            UserDefaults.standard.removeObject(forKey: legacyKey)
        }

        records = loaded
    }

    /// 记录有变动后统一走这里：触发 iCloud 自动备份
    private func didMutate() {
        ICloudBackupManager.shared.scheduleAutoBackup()
    }

    // MARK: - 写入

    @discardableResult
    func addRecord(content: String, source: ScanRecord.ScanSource, symbology: String = "未知", direction: ScanRecord.VINDirection? = nil) -> UUID {
        let record = ScanRecord(content: content, source: source, symbology: symbology, direction: direction)
        records.insert(record, at: 0)
        store.insert(record)
        didMutate()
        return record.id
    }

    /// 拍照拍完后再选择方向：回填到已保存的记录
    func updateDirection(recordID: UUID, direction: ScanRecord.VINDirection) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        let old = records[index]
        records[index] = ScanRecord(id: old.id, content: old.content, timestamp: old.timestamp,
                                    source: old.source, symbology: old.symbology, direction: direction)
        store.updateDirection(id: recordID, direction: direction)
        didMutate()
    }

    func removeRecord(id: UUID) {
        records.removeAll { $0.id == id }
        store.delete(id: id)
        didMutate()
    }

    func deleteRecord(_ record: ScanRecord) {
        removeRecord(id: record.id)
    }

    func clearAllRecords() {
        records.removeAll()
        store.deleteAll()
        didMutate()
    }

    // MARK: - 去重判定

    /// 刚扫过的相同内容（连拍抖动 / 相机同一码反复上报）
    func hasRecentRecord(content: String, within seconds: TimeInterval = 5) -> Bool {
        let now = Date()
        return records.contains { $0.content == content && now.timeIntervalSince($0.timestamp) < seconds }
    }

    /// 相同内容 + 相同方向是否刚记过（默认 5 分钟内算重复；超过 5 分钟允许再录入）
    func hasRecord(content: String, direction: ScanRecord.VINDirection,
                   excluding recordID: UUID?, within seconds: TimeInterval = 300) -> Bool {
        let now = Date()
        return records.contains {
            $0.content == content && $0.direction == direction && $0.id != recordID
                && now.timeIntervalSince($0.timestamp) < seconds
        }
    }

    /// 相同内容是否刚记过（相册导入去重用，5 分钟内算重复）
    func hasAnyRecord(content: String, within seconds: TimeInterval = 300) -> Bool {
        let now = Date()
        return records.contains { $0.content == content && now.timeIntervalSince($0.timestamp) < seconds }
    }

    // MARK: - 其它

    func copyToClipboard(_ content: String) {
        UIPasteboard.general.string = content
    }

    func searchRecords(query: String) -> [ScanRecord] {
        guard !query.isEmpty else { return records }
        let lowerQuery = query.lowercased()
        return records.filter {
            $0.content.lowercased().contains(lowerQuery) ||
            $0.formattedTime.lowercased().contains(lowerQuery) ||
            $0.symbology.lowercased().contains(lowerQuery) ||
            $0.typeName.lowercased().contains(lowerQuery)
        }
    }

    /// 批量导入（来自 iCloud 备份恢复）。
    /// 去重口径：内容 + 方向都相同才视为重复；保留原有时间。
    @discardableResult
    func importRecords(_ incoming: [ScanRecord]) -> (added: Int, duplicates: Int) {
        var added = 0
        var duplicates = 0
        var merged = records
        for item in incoming {
            let isDuplicate = merged.contains { $0.content == item.content && $0.direction == item.direction }
            if isDuplicate {
                duplicates += 1
                continue
            }
            merged.append(item)
            added += 1
            store.insert(item)
        }
        guard added > 0 else { return (0, duplicates) }
        merged.sort { $0.timestamp > $1.timestamp }
        records = merged
        didMutate()
        return (added, duplicates)
    }
}
