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

    private lazy var store = RecordStore.shared
    /// 后台读库是否已完成（历史页可据此显示骨架，不需要阻塞首屏）
    private(set) var didFinishFirstLoad = false

    private init() {
        // 首屏不等数据库：读库 + 旧数据迁移全部放后台，读完一次性刷新
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let loaded = self.loadRecordsFromStore()
            DispatchQueue.main.async {
                self.mergeLoadedRecords(loaded)
                self.didFinishFirstLoad = true
            }
        }
    }

    // MARK: - 读取与迁移

    /// 后台线程执行：读取全部记录，必要时完成一次性迁移
    private func loadRecordsFromStore() -> [ScanRecord] {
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

        return loaded
    }

    /// 合并后台读到的记录：加载期间用户可能已经扫码写入，按 id 去重后按时间排序
    private func mergeLoadedRecords(_ loaded: [ScanRecord]) {
        guard !loaded.isEmpty else { return }
        let existing = Set(records.map { $0.id })
        var merged = records
        merged.append(contentsOf: loaded.filter { !existing.contains($0.id) })
        merged.sort { $0.timestamp > $1.timestamp }
        records = merged
    }

    /// 记录变动后触发一次延迟备份（未开通 iCloud 时只写本机快照）
    private func didMutate() {
        DispatchQueue.main.async {
            CloudBackupManager.shared.autoBackup()
        }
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
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return records }
        let lowerQuery = trimmed.lowercased()
        // 关键词里没有数字/日期符号时不必比对时间，省掉逐条格式化
        let needsTimeMatch = lowerQuery.contains { $0.isNumber || $0 == "-" || $0 == ":" || $0 == " " }
        return records.filter {
            $0.content.lowercased().contains(lowerQuery) ||
            $0.symbology.lowercased().contains(lowerQuery) ||
            $0.typeName.lowercased().contains(lowerQuery) ||
            (needsTimeMatch && $0.formattedTime.contains(lowerQuery))
        }
    }

    /// 批量导入（来自备份文件恢复）。
    /// 去重口径：内容 + 方向都相同才视为重复；保留原有时间。
    @discardableResult
    func importRecords(_ incoming: [ScanRecord]) -> (added: Int, duplicates: Int) {
        var added = 0
        var duplicates = 0
        var merged = records
        // 用集合判重：原来是逐条线性扫描，导入几千条会明显卡住
        var seen = Set<String>()
        for item in merged { seen.insert("\(item.content)|\(item.direction?.rawValue ?? "")") }
        for item in incoming {
            let key = "\(item.content)|\(item.direction?.rawValue ?? "")"
            if !seen.insert(key).inserted {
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
        return (added, duplicates)
    }
}
