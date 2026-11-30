//
//  ICloudBackupManager.swift
//  QRScanner
//
//  iCloud 自动备份：把扫描记录 + 品牌前缀表打成一份 JSON 快照
//  1) iCloud 键值存储（NSUbiquitousKeyValueStore）：开了 iCloud 能力时可在多台设备间同步
//  2) App 沙盒 Documents/QRScanner-backup.json：随 iPhone 的 iCloud 备份一起走，不依赖应用能力
//

import Foundation
import Combine

final class ICloudBackupManager: ObservableObject {
    static let shared = ICloudBackupManager()

    /// 快照结构：旧版只有记录数组，这里额外带上品牌前缀，重装后一起回来
    struct Snapshot: Codable {
        var records: [ScanRecord]
        var brands: [String: String]
        var savedAt: Date?
        /// 设置项（键 → 「类型前缀 + 值」），重装 / 换机后一起恢复
        var settings: [String: String]? = nil
    }

    private let kv = NSUbiquitousKeyValueStore.default
    private let snapshotKey = "qrscanner.snapshot.v2"
    private let legacySnapshotKey = "qrscanner.snapshot.v1"
    private let dateKey = "qrscanner.snapshot.date"
    private let localFileName = "QRScanner-backup.json"

    /// 最近一次备份时间（云端与本地取较新者）
    @Published private(set) var lastBackupDate: Date?
    /// 云端快照里的记录条数
    @Published private(set) var cloudRecordCount: Int = 0
    /// 云端快照里的品牌前缀个数
    @Published private(set) var cloudBrandCount: Int = 0
    /// 云端快照里备份的设置项个数
    @Published private(set) var cloudSettingCount: Int = 0
    /// iCloud 是否真的可用（未登录 / 没开能力时为 false）
    @Published private(set) var cloudAvailable: Bool = false
    /// 最近一次操作结果，用于界面提示
    @Published private(set) var statusText: String = ""

    private var pendingWork: DispatchWorkItem?
    /// 解码过的快照缓存：避免每次恢复 / 统计都重新解一遍整份 JSON
    private var cachedSnapshot: Snapshot?
    private var snapshotDecoded = false

    private init() {
        cloudAvailable = FileManager.default.ubiquityIdentityToken != nil
        // 启动阶段不再 synchronize / 同步解码快照：记录多时整份 JSON 有几百 KB，
        // 放在 main 上会让首屏白等。这里只读一个日期，解码与补数据都丢到后台
        lastBackupDate = (kv.object(forKey: dateKey) as? Date) ?? localBackupDate()
        loadSnapshotInBackground()

        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kv,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.cloudAvailable = true
            self.lastBackupDate = (self.kv.object(forKey: self.dateKey) as? Date) ?? self.lastBackupDate
            // 云端有变化：作废缓存，后台重新解码后再补齐
            self.cachedSnapshot = nil
            self.snapshotDecoded = false
            self.loadSnapshotInBackground()
        }
        // 注意：初始化阶段不做恢复。备份管理器首次创建可能发生在「设置」的 didSet 里，
        // 此时同步去写设置会反过来再次访问本单例，形成死锁（表现为一启动就闪退）
    }

    /// 后台解码云端快照 → 更新统计 → 补齐本机缺失的品牌与设置
    private func loadSnapshotInBackground() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            // 首次安装本地没有缓存，必须先向 iCloud 拉一次，否则读到的永远是空
            self.kv.synchronize()
            let snapshot = self.decodeSnapshotFromDisk()
            DispatchQueue.main.async {
                self.cachedSnapshot = snapshot
                self.snapshotDecoded = true
                self.cloudRecordCount = snapshot?.records.count ?? 0
                self.cloudBrandCount = snapshot?.brands.count ?? 0
                self.cloudSettingCount = snapshot?.settings?.count ?? 0
                // 补齐动作必须在快照解好之后，且此时单例都已初始化完成
                self.startupRestore()
            }
        }
    }

    // MARK: - 自动备份

    /// 记录 / 品牌表有变动时调用：延迟 3 秒合并写入，避免连续操作反复落地
    func scheduleAutoBackup() {
        guard SettingsManager.shared.iCloudAutoBackup else { return }
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.backupNow(showStatus: false)
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    // MARK: - 立即备份

    /// 把当前数据打包成快照（记录 + 品牌前缀 + 设置）
    private func makeSnapshot() -> (snapshot: Snapshot, data: Data?) {
        let snapshot = Snapshot(records: HistoryManager.shared.records,
                                brands: RecordStore.shared.brandMap(),
                                savedAt: Date(),
                                settings: SettingsManager.shared.exportForBackup())
        return (snapshot, try? JSONEncoder().encode(snapshot))
    }

    /// 手动备份结果：给界面用，说清到底存到哪儿了
    struct ManualBackupResult {
        var recordCount: Int
        var brandCount: Int
        var settingCount: Int
        /// 是否真的写进 iCloud 键值存储（写完回读校验）
        var cloudSaved: Bool
        var localSaved: Bool
        var message: String
    }

    /// 手动备份：强制写 iCloud + 本机快照，并回读校验，避免"假成功"
    func manualBackup(completion: ((ManualBackupResult) -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let (snapshot, data) = self.makeSnapshot()
            guard let data else {
                DispatchQueue.main.async {
                    self.statusText = "备份失败：数据编码异常"
                    completion?(ManualBackupResult(recordCount: snapshot.records.count,
                                                   brandCount: snapshot.brands.count,
                                                   settingCount: snapshot.settings?.count ?? 0,
                                                   cloudSaved: false, localSaved: false,
                                                   message: "备份失败：数据编码异常"))
                }
                return
            }

            var cloudSaved = false
            if data.count < 900_000 {
                self.kv.set(data, forKey: self.snapshotKey)
                self.kv.set(Date(), forKey: self.dateKey)
                self.kv.synchronize()
                // 回读校验：没有 iCloud 权限时这里会是 nil，不能报"已备份"
                cloudSaved = self.kv.data(forKey: self.snapshotKey) != nil
            }

            var localSaved = false
            if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let url = dir.appendingPathComponent(self.localFileName)
                localSaved = (try? data.write(to: url, options: .atomic)) != nil
            }

            let message: String
            if cloudSaved {
                message = "已备份到 iCloud：\(snapshot.records.count) 条记录、\(snapshot.brands.count) 个品牌前缀、\(snapshot.settings?.count ?? 0) 项设置"
            } else if localSaved {
                message = "iCloud 不可用（当前安装没有 iCloud 权限），已备份到本机快照：\(snapshot.records.count) 条记录。换机 / 重装前请用「导出备份文件」另存一份"
            } else {
                message = "备份失败：iCloud 与本机都没有写入成功"
            }

            DispatchQueue.main.async {
                self.cachedSnapshot = snapshot
                self.snapshotDecoded = true
                self.lastBackupDate = Date()
                self.cloudRecordCount = snapshot.records.count
                self.cloudBrandCount = snapshot.brands.count
                self.cloudSettingCount = snapshot.settings?.count ?? 0
                self.statusText = message
                completion?(ManualBackupResult(recordCount: snapshot.records.count,
                                               brandCount: snapshot.brands.count,
                                               settingCount: snapshot.settings?.count ?? 0,
                                               cloudSaved: cloudSaved,
                                               localSaved: localSaved,
                                               message: message))
            }
        }
    }

    @discardableResult
    func backupNow(showStatus: Bool = true) -> Bool {
        let records = HistoryManager.shared.records
        let brands = RecordStore.shared.brandMap()
        let settings = SettingsManager.shared.exportForBackup()
        let snapshot = Snapshot(records: records, brands: brands, savedAt: Date(), settings: settings)
        guard let data = try? JSONEncoder().encode(snapshot) else {
            if showStatus { statusText = "备份失败：记录编码异常" }
            return false
        }

        // 1) iCloud 键值存储（超过 1MB 时 iOS 会拒绝，500 条上限下远小于该值）
        var cloudOK = false
        if data.count < 900_000 {
            kv.set(data, forKey: snapshotKey)
            kv.set(Date(), forKey: dateKey)
            kv.synchronize()
            // 没有 iCloud 权限时写入会被静默丢弃，必须回读确认
            cloudOK = kv.data(forKey: snapshotKey) != nil
        }

        // 2) 本地 Documents 快照（随 iPhone 备份一起进 iCloud）
        var localOK = false
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let url = dir.appendingPathComponent(localFileName)
            localOK = (try? data.write(to: url, options: .atomic)) != nil
        }

        cachedSnapshot = snapshot
        snapshotDecoded = true
        lastBackupDate = Date()
        cloudRecordCount = records.count
        cloudBrandCount = brands.count
        cloudSettingCount = settings.count
        cloudAvailable = kv.object(forKey: snapshotKey) != nil || FileManager.default.ubiquityIdentityToken != nil
        if showStatus {
            if cloudOK {
                statusText = "已备份到 iCloud：\(records.count) 条记录、\(brands.count) 个品牌前缀、\(settings.count) 项设置"
            } else if localOK {
                statusText = "iCloud 不可用，已只写本机快照（\(records.count) 条记录）"
            } else {
                statusText = "备份失败：iCloud 与本机均未写入"
            }
        }
        return cloudOK || localOK
    }

    // MARK: - 从 iCloud 恢复

    /// 恢复并合并（内容 + 方向相同视为重复，自动跳过；品牌前缀只补缺不覆盖），
    /// 返回新增记录数、云端总条数、补回的品牌个数
    func restoreFromCloud() -> (added: Int, duplicates: Int, cloudTotal: Int, brands: Int, settings: Int)? {
        // 手动恢复：强制同步 + 丢掉旧缓存，否则重装后可能拿着启动时读到的空快照直接返回 0
        kv.synchronize()
        cachedSnapshot = nil
        snapshotDecoded = false
        guard let snapshot = cloudSnapshot() else {
            statusText = "iCloud 里还没有备份"
            return nil
        }
        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let restoredBrands = mergeBrands(snapshot.brands)
        let restoredSettings = restoreSettings(snapshot.settings)
        statusText = "恢复完成：云端 \(snapshot.records.count) 条，新增 \(outcome.added) 条、已存在 \(outcome.duplicates) 条"
        return (outcome.added, outcome.duplicates, snapshot.records.count, restoredBrands, restoredSettings)
    }

    /// 重装 / 换机后本机品牌表为空，自动从云端快照补齐，不用手动点恢复
    func restoreBrandsIfNeeded() {
        guard RecordStore.shared.brandMap().isEmpty,
              let snapshot = cloudSnapshot(),
              !snapshot.brands.isEmpty else { return }
        _ = mergeBrands(snapshot.brands)
    }

    // MARK: - 备份文件：不依赖 iCloud 权限的恢复通道

    /// 把当前记录 + 品牌 + 设置打成一份备份 JSON（导出用）
    func makeBackupData() -> Data? {
        let snapshot = Snapshot(records: HistoryManager.shared.records,
                                brands: RecordStore.shared.brandMap(),
                                savedAt: Date(),
                                settings: SettingsManager.shared.exportForBackup())
        return try? JSONEncoder().encode(snapshot)
    }

    /// 生成一个可直接分享 / 存到「文件」App 的备份文件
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

    /// 从备份文件恢复（iCloud 不可用时的主要通道）
    func importBackupData(_ data: Data) -> (added: Int, brands: Int, settings: Int, total: Int)? {
        guard let snapshot = decode(data) else { return nil }
        let outcome = HistoryManager.shared.importRecords(snapshot.records)
        let brands = mergeBrands(snapshot.brands)
        let settings = restoreSettings(snapshot.settings)
        statusText = "文件恢复完成：新增 \(outcome.added) 条记录、\(brands) 个品牌前缀、\(settings) 项设置"
        return (outcome.added, brands, settings, snapshot.records.count)
    }

    /// 启动后（界面已就绪）调用：补齐本机缺失的品牌前缀与设置项
    func startupRestore() {
        restoreBrandsIfNeeded()
        restoreSettingsIfNeeded()
    }

    /// 全新安装时本机没有任何设置，自动把云端的设置恢复回来
    func restoreSettingsIfNeeded() {
        guard !SettingsManager.shared.hasLocalSettings,
              let snapshot = cloudSnapshot(),
              let settings = snapshot.settings,
              !settings.isEmpty else { return }
        _ = restoreSettings(settings)
    }

    // MARK: - 内部

    /// 恢复设置项，返回实际写回的条数
    private func restoreSettings(_ settings: [String: String]?) -> Int {
        guard let settings, !settings.isEmpty else { return 0 }
        SettingsManager.shared.applyFromBackup(settings)
        return settings.count
    }

    /// 品牌前缀只补本机缺的，不覆盖本机已有的（本机手动改过的以本机为准）
    @discardableResult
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

    /// 取云端快照：优先用后台解好的缓存，未就绪时才同步解一次
    private func cloudSnapshot() -> Snapshot? {
        if snapshotDecoded { return cachedSnapshot }
        let snapshot = decodeSnapshotFromDisk()
        cachedSnapshot = snapshot
        snapshotDecoded = true
        return snapshot
    }

    /// 真正读盘 + 解码（可能耗时，调用方负责放到后台）
    private func decodeSnapshotFromDisk() -> Snapshot? {
        if let data = kv.data(forKey: snapshotKey), let snapshot = decode(data) {
            return snapshot
        }
        // 兼容上一版快照键
        if let data = kv.data(forKey: legacySnapshotKey), let snapshot = decode(data) {
            return snapshot
        }
        // 本地快照兜底（同一台设备重装后也能拿回来）
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let url = dir.appendingPathComponent(localFileName)
            if let data = try? Data(contentsOf: url), let snapshot = decode(data) {
                return snapshot
            }
        }
        return nil
    }

    /// 新格式（记录 + 品牌表）优先，旧格式（只有记录数组）兜底
    private func decode(_ data: Data) -> Snapshot? {
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            return snapshot
        }
        if let records = try? JSONDecoder().decode([ScanRecord].self, from: data) {
            return Snapshot(records: records, brands: [:], savedAt: nil)
        }
        return nil
    }

    private func localBackupDate() -> Date? {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = dir.appendingPathComponent(localFileName)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.modificationDate] as? Date
    }

    var summaryText: String {
        let n = HistoryManager.shared.records.count
        let brands = RecordStore.shared.brandMap().count
        guard let date = lastBackupDate else {
            return n == 0 ? "暂无记录" : "尚未备份，共 \(n) 条记录"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return "上次备份 \(formatter.string(from: date))，本地 \(n) 条 · \(brands) 个前缀 · \(SettingsManager.shared.exportForBackup().count) 项设置"
    }
}
