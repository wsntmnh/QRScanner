//
//  HistoryView.swift
//  QRScanner
//
//  Created by 史冬亮 on 2026/8/14.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct HistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var historyManager = HistoryManager.shared
    @State private var showClearConfirm = false
    @State private var copiedId: UUID?
    @State private var searchText = ""
    @State private var isSearching = false

    private var filteredRecords: [ScanRecord] {
        historyManager.searchRecords(query: searchText)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()

                VStack(spacing: 0) {
                    SearchBar(text: $searchText, isSearching: $isSearching)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                    if filteredRecords.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: searchText.isEmpty ? "barcode.viewfinder" : "magnifyingglass")
                                .font(.system(size: 60))
                                .foregroundColor(.gray.opacity(0.5))
                            Text(searchText.isEmpty ? "暂无扫描记录" : "未找到匹配记录")
                                .font(.system(size: 16))
                                .foregroundColor(.gray)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        List {
                            ForEach(filteredRecords) { record in
                                RecordRow(record: record, copiedId: $copiedId)
                            }
                            .onDelete { indexSet in
                                let toDelete = indexSet.map { filteredRecords[$0] }
                                for record in toDelete {
                                    historyManager.deleteRecord(record)
                                }
                            }

                            if searchText.isEmpty {
                                Section {
                                    Button(role: .destructive) {
                                        showClearConfirm = true
                                    } label: {
                                        HStack {
                                            Spacer()
                                            Text("清空所有记录")
                                            Spacer()
                                        }
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                    }
                }
            }
            .navigationTitle("扫描历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .alert("确认清空", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    historyManager.clearAllRecords()
                }
            } message: {
                Text("此操作不可撤销，确定要清空所有扫描记录吗？")
            }
        }
    }
}

struct SearchBar: UIViewRepresentable {
    @Binding var text: String
    @Binding var isSearching: Bool

    func makeUIView(context: Context) -> UISearchBar {
        let searchBar = UISearchBar()
        searchBar.delegate = context.coordinator
        searchBar.placeholder = "搜索内容、日期或码制..."
        searchBar.searchBarStyle = .minimal
        searchBar.autocapitalizationType = .none
        searchBar.autocorrectionType = .no
        searchBar.returnKeyType = .search
        searchBar.enablesReturnKeyAutomatically = false
        return searchBar
    }

    func updateUIView(_ uiView: UISearchBar, context: Context) {
        // 修复：仅在文本真正变化时赋值，避免 SwiftUI 重绘打断输入、导致光标跳动或中文组词中断
        if uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UISearchBarDelegate {
        let parent: SearchBar

        init(_ parent: SearchBar) {
            self.parent = parent
        }

        func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
            parent.text = searchText
        }

        func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
            parent.isSearching = true
        }

        func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
            parent.isSearching = false
        }

        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            searchBar.resignFirstResponder()
        }
    }
}

struct RecordRow: View {
    let record: ScanRecord
    @Binding var copiedId: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.content)
                    .font(.system(size: 15))
                    .lineLimit(3)
                    .foregroundColor(.primary)

                Spacer()

                if copiedId == record.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.system(size: 18))
                        .transition(.scale.combined(with: .opacity))
                }
            }

            HStack(spacing: 8) {
                Label(record.symbology, systemImage: record.typeIcon)
                    .font(.system(size: 11))
                    .foregroundColor(record.isBarcode ? .orange : .blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        (record.isBarcode ? Color.orange : Color.blue)
                            .opacity(0.12)
                    )
                    .clipShape(Capsule())

                Label(record.source.rawValue, systemImage: record.source == .camera ? "camera.fill" : "photo.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.gray.opacity(0.12))
                    .clipShape(Capsule())

                if let direction = record.direction {
                    Label(direction.rawValue, systemImage: direction.icon)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(direction == .inbound ? .green : .orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((direction == .inbound ? Color.green : Color.orange).opacity(0.12))
                        .clipShape(Capsule())
                }

                Text(record.formattedTime)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                Spacer()
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                HistoryManager.shared.deleteRecord(record)
            } label: {
                Label("删除", systemImage: "trash")
            }

            Button {
                HistoryManager.shared.copyToClipboard(record.content)
                withAnimation(.spring(response: 0.3)) {
                    copiedId = record.id
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    withAnimation {
                        copiedId = nil
                    }
                }
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            .tint(.blue)
        }
    }
}


// MARK: - 数据整理与导出

/// 导出时间范围
enum ExportTimeRange: String, CaseIterable, Identifiable {
    case today = "今天"
    case week = "近 7 天"
    case month = "近 30 天"
    case day = "指定某一天"
    case all = "全部"

    var id: String { rawValue }

    /// 时间区间（start 含、end 不含；nil 表示该端不限制）
    func interval(selectedDay: Date) -> (start: Date?, end: Date?) {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        switch self {
        case .today: return (todayStart, nil)
        case .week: return (calendar.date(byAdding: .day, value: -6, to: todayStart), nil)
        case .month: return (calendar.date(byAdding: .day, value: -29, to: todayStart), nil)
        case .day:
            let dayStart = calendar.startOfDay(for: selectedDay)
            return (dayStart, calendar.date(byAdding: .day, value: 1, to: dayStart))
        case .all: return (nil, nil)
        }
    }
}

/// 导出格式：TXT 排第一，也是默认格式
enum ExportFormat: String, CaseIterable, Identifiable {
    case txt = "TXT（纯文本）"
    case csv = "CSV（Excel 可打开）"
    case json = "JSON（结构化）"

    var id: String { rawValue }
}

/// 导出内容项目：车架号（或扫码内容）始终导出，这里控制额外附加哪些项目
enum ExportField: String, CaseIterable, Identifiable {
    case brand = "品牌"
    case direction = "入库/出库/移库/电检/维护"
    case time = "扫描时间"

    var id: String { rawValue }
}

/// 出入库筛选
enum DirectionFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case inbound = "仅入库"
    case outbound = "仅出库"
    case transfer = "仅移库"
    case inspection = "仅电检"
    case maintenance = "仅维护"

    var id: String { rawValue }

    var direction: ScanRecord.VINDirection? {
        switch self {
        case .all: return nil
        case .inbound: return .inbound
        case .outbound: return .outbound
        case .transfer: return .transfer
        case .inspection: return .inspection
        case .maintenance: return .maintenance
        }
    }
}

struct DataExportView: View {
    @ObservedObject private var historyManager = HistoryManager.shared
    private let backup = BackupFileManager.shared

    @State private var range: ExportTimeRange = .all
    /// 「指定某一天」用的日期
    @State private var selectedDay = Date()
    @State private var format: ExportFormat = .txt
    @State private var directionFilter: DirectionFilter = .all
    /// 导出内容项目（车架号/内容之外的附加项）
    @State private var fields: Set<ExportField> = [.brand, .direction, .time]
    /// 手动添加的品牌前缀
    @State private var userBrands: [String: String] = [:]
    @State private var newPrefix = ""
    @State private var newBrand = ""
    @State private var copiedCount = 0
    @State private var searchText = ""
    @State private var showCopied = false
    @State private var importMessage = ""
    @State private var importTitle = "导入结果"
    @State private var showImportAlert = false
    /// 备份相关弹层统一走一个 sheet，避免同层多个 .sheet 互相顶掉（之前"导入没反应"就是这个）
    private enum BackupSheet: Identifiable {
        case export(URL)
        case diag(String)
        case picker
        var id: String {
            switch self {
            case .export(let url): return "export-\(url.lastPathComponent)"
            case .diag: return "diag"
            case .picker: return "picker"
            }
        }
    }
    @State private var backupSheet: BackupSheet?
    @State private var cloudStatus: String?
    @State private var backupInProgress = false
    @State private var restoreInProgress = false
    @ObservedObject private var cloud = CloudBackupManager.shared

    private let brandMapKey = "vin_brand_map"

    // MARK: 数据整理

    /// 按「时间范围 + 方向」筛选后的记录（保持最新在前）
    private var exportRecords: [ScanRecord] {
        let bounds = range.interval(selectedDay: selectedDay)
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return historyManager.records.filter { record in
            if let start = bounds.start, record.timestamp < start { return false }
            if let end = bounds.end, record.timestamp >= end { return false }
            if let wanted = directionFilter.direction {
                guard record.direction == wanted else { return false }
            }
            if !keyword.isEmpty {
                // 搜索：车架号 / 扫码内容 / 品牌名 任一命中即可
                let brand = vinPrefix(of: record.content).flatMap { brandName(for: $0) } ?? ""
                let hit = record.content.lowercased().contains(keyword)
                    || brand.lowercased().contains(keyword)
                    || record.symbology.lowercased().contains(keyword)
                if !hit { return false }
            }
            return true
        }
    }

    private func vinString(of content: String) -> String? {
        ScanRecord.vinString(from: content)
    }

    private func vinPrefix(of content: String) -> String? {
        vinString(of: content).map { String($0.prefix(5)) }
    }

    /// 内置品牌表：5 位优先（具体车型系列），认不出再退回 3 位 WMI
    private static let builtinBrands: [String: String] = [
        "LSJEM": "尚界",
        "LSJEK": "荣威",
        "LSV": "上汽大众",
        "LFV": "一汽-大众",
        "LSG": "上汽通用",
        "LSJ": "上汽乘用车",
        "LGB": "东风日产",
        "LGW": "长城汽车",
        "LVG": "广汽丰田",
        "LHG": "广汽本田",
        "LFM": "一汽丰田",
        "LZW": "上汽通用五菱",
        "LVS": "长安福特",
        "LDC": "神龙汽车"
    ]

    /// 手动添加的优先，其后是内置表；5 位认不出时退回 3 位 WMI
    private func brandName(for prefix: String) -> String? {
        if let name = userBrands[prefix] { return name }
        if let name = Self.builtinBrands[prefix] { return name }
        let wmi = String(prefix.prefix(3))
        return userBrands[wmi] ?? Self.builtinBrands[wmi]
    }

    /// 当前筛选结果里各品牌的条数（按条数降序，未知品牌归到「未归类」）
    private var brandCounts: [(brand: String, count: Int)] {
        var counts: [String: Int] = [:]
        for record in exportRecords {
            let brand: String
            if let prefix = vinPrefix(of: record.content), let name = brandName(for: prefix) {
                brand = name
            } else {
                brand = "未归类"
            }
            counts[brand, default: 0] += 1
        }
        return counts
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { (brand: $0.key, count: $0.value) }
    }

    private var inboundCount: Int { exportRecords.filter { $0.direction == .inbound }.count }
    private var outboundCount: Int { exportRecords.filter { $0.direction == .outbound }.count }
    private var transferCount: Int { exportRecords.filter { $0.direction == .transfer }.count }
    private var inspectionCount: Int { exportRecords.filter { $0.direction == .inspection }.count }
    private var maintenanceCount: Int { exportRecords.filter { $0.direction == .maintenance }.count }

    private var userBrandKeys: [String] { userBrands.keys.sorted() }

    private var canAddBrand: Bool {
        let prefix = newPrefix.trimmingCharacters(in: .whitespaces).uppercased()
        let brand = newBrand.trimmingCharacters(in: .whitespaces)
        guard brand.count > 0, prefix.count == 3 || prefix.count == 5 else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHJKLMNPRSTUVWXYZ0123456789")
        return prefix.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    // MARK: 文本生成

    /// 当前勾选的附加项目（按固定顺序）
    private var selectedFields: [ExportField] {
        ExportField.allCases.filter { fields.contains($0) }
    }

    private var exportHeader: [String] {
        var titles = ["内容"]
        for field in selectedFields { titles.append(field.rawValue) }
        return titles
    }

    private func exportRow(_ record: ScanRecord) -> [String] {
        var values = [record.content]
        for field in selectedFields {
            switch field {
            case .brand:
                if let prefix = vinPrefix(of: record.content), let brand = brandName(for: prefix) {
                    values.append(brand)
                } else {
                    values.append("")
                }
            case .direction: values.append(record.direction?.rawValue ?? "未标记")
            case .time: values.append(record.formattedTime)
            }
        }
        return values
    }

    private var exportText: String {
        let records = exportRecords
        guard !records.isEmpty else { return "" }
        switch format {
        case .csv: return csvText(records)
        case .json: return jsonText(records)
        case .txt: return txtText(records)
        }
    }

    private func csvText(_ records: [ScanRecord]) -> String {
        var lines = [exportHeader.map(csvField).joined(separator: ",")]
        for record in records {
            lines.append(exportRow(record).map(csvField).joined(separator: ","))
        }
        lines.append("合计,\(records.count) 条")
        return lines.joined(separator: "\n")
    }

    private func txtText(_ records: [ScanRecord]) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "zh_CN")

        var lines: [String] = [
            "# QRScanner 扫描记录导出",
            "# 范围：\(range.rawValue) 方向：\(directionFilter.rawValue) 条数：\(records.count)",
            "# 导出时间：\(formatter.string(from: Date()))",
            "# " + exportHeader.joined(separator: "\t")
        ]
        for record in records {
            lines.append(exportRow(record).joined(separator: "\t"))
        }
        lines.append("# 合计：\(records.count) 条")
        return lines.joined(separator: "\n")
    }

    private func jsonText(_ records: [ScanRecord]) -> String {
        let header = exportHeader
        let items = records.map { record -> [String: String] in
            var dict: [String: String] = [:]
            let values = exportRow(record)
            for (index, key) in header.enumerated() where index < values.count {
                dict[key] = values[index]
            }
            return dict
        }
        let payload: [String: Any] = ["total": records.count, "items": items]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// CSV 字段转义：含逗号、引号、换行时用双引号包裹
    private func csvField(_ value: String) -> String {
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    // MARK: 品牌前缀管理

    private var cloudFooter: String {
        var text = cloud.capabilityText
        if cloud.hasAnyICloudEntitlement {
            text += "。开启自动备份后，记录变动 1.5 秒后自动上传，换机登录同一 Apple ID 即可恢复。"
            if let channel = cloud.lastChannel.isEmpty ? nil : cloud.lastChannel {
                text += "\n最近一次落在：\(channel)"
            }
        } else {
            text += "。「立即备份」只会写本机快照，跨设备请用下面「备份文件」里的导出 / 导入。"
        }
        if let date = cloud.lastBackupText {
            text += "\n上次备份：\(date)"
        }
        return text
    }

    private func loadBrands() {
        let stored = RecordStore.shared.brandMap()
        if !stored.isEmpty {
            userBrands = stored
            return
        }
        // 首次升级：把 UserDefaults 里的品牌表搬进 SQLite
        let legacy = UserDefaults.standard.dictionary(forKey: brandMapKey) as? [String: String] ?? [:]
        if !legacy.isEmpty {
            RecordStore.shared.saveBrandMap(legacy)
            userBrands = legacy
            UserDefaults.standard.removeObject(forKey: brandMapKey)
        }
    }

    /// 导入备份文件：读取 → 合并 → 提示结果
    private func handleImport(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            importMessage = "文件读取失败，请确认选中的是本 App 导出的 JSON 备份"
            showImportAlert = true
            return
        }
        if let outcome = backup.importBackupData(data) {
            loadBrands()
            importMessage = "导入完成：新增 \(outcome.added) 条记录、\(outcome.brands) 个品牌前缀、\(outcome.settings) 项设置；备份文件共 \(outcome.total) 条"
        } else {
            importMessage = "这个文件不是本 App 的备份格式"
        }
        showImportAlert = true
    }

    private func persistBrands() {
        RecordStore.shared.saveBrandMap(userBrands)
    }

    private func addBrand() {
        let prefix = newPrefix.trimmingCharacters(in: .whitespaces).uppercased()
        let brand = newBrand.trimmingCharacters(in: .whitespaces)
        guard canAddBrand else { return }
        userBrands[prefix] = brand
        persistBrands()
        newPrefix = ""
        newBrand = ""
    }

    // MARK: 复制 / 分享

    private func copyToClipboard() {
        let text = exportText
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        copiedCount = exportRecords.count
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.success)
        withAnimation { showCopied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation { showCopied = false }
        }
    }


    var body: some View {
        List {
            Section(header: Text("搜索"),
                    footer: Text(searchText.isEmpty
                                 ? "可按车架号、扫码内容、品牌名或码制搜索，结果同时作用到预览、条数和导出。"
                                 : "已按「\(searchText)」筛选，命中 \(exportRecords.count) 条。")) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索车架号 / 内容 / 品牌", text: $searchText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled(true)
                        .submitLabel(.search)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section(header: Text("时间范围"),
                    footer: Text(range == .day ? "只导出所选那一天（00:00 至次日 00:00）的记录。" : "按时间范围筛选要导出的记录。")) {
                Picker("选择时间", selection: $range) {
                    ForEach(ExportTimeRange.allCases) { Text($0.rawValue).tag($0) }
                }

                if range == .day {
                    DatePicker("选择日期", selection: $selectedDay, displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                }
            }

            Section(header: Text("入库 / 出库 / 移库 / 电检 / 维护"),
                    footer: Text("入库、出库、移库、电检、维护分开记录，可分别导出，也可以一次导出全部。")) {
                Picker("选择方向", selection: $directionFilter) {
                    ForEach(DirectionFilter.allCases) { Text($0.rawValue).tag($0) }
                }
            }

            Section(header: Text("品牌前缀（可手动添加）"),
                    footer: Text("填车架号前 5 位（或前 3 位 WMI）+ 品牌名。手动添加的排在内置表前面，左滑可删除。")) {
                ForEach(userBrandKeys, id: \.self) { prefix in
                    HStack(spacing: 8) {
                        Text(prefix)
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                        Text(userBrands[prefix] ?? "")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                        Spacer()
                        Image(systemName: "minus.circle.fill")
                            .foregroundColor(.red)
                            .onTapGesture {
                                userBrands.removeValue(forKey: prefix)
                                persistBrands()
                            }
                    }
                }

                HStack(spacing: 8) {
                    TextField("前缀（3 或 5 位）", text: $newPrefix)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(size: 14))
                        .frame(width: 120)
                    TextField("品牌名", text: $newBrand)
                        .font(.system(size: 14))
                    Button("添加") { addBrand() }
                        .font(.system(size: 14, weight: .semibold))
                        .disabled(!canAddBrand)
                }
            }

            Section(header: Text("导出内容项目"),
                    footer: Text("扫码内容始终导出，上面勾选的是附加项目。")) {
                ForEach(ExportField.allCases) { field in
                    Toggle(field.rawValue, isOn: Binding(
                        get: { fields.contains(field) },
                        set: { isOn in
                            if isOn { fields.insert(field) } else { fields.remove(field) }
                        }
                    ))
                }
            }

            Section(header: Text("文件格式")) {
                Picker("选择格式", selection: $format) {
                    ForEach(ExportFormat.allCases) { Text($0.rawValue).tag($0) }
                }
            }

            Section(header: Text("数据概览")) {
                HStack {
                    Text("可导出")
                    Spacer()
                    Text("\(exportRecords.count) 条").foregroundColor(.secondary)
                }
                HStack { Text("入库"); Spacer(); Text("\(inboundCount) 条").foregroundColor(.secondary) }
                HStack { Text("出库"); Spacer(); Text("\(outboundCount) 条").foregroundColor(.secondary) }
                HStack { Text("移库"); Spacer(); Text("\(transferCount) 条").foregroundColor(.secondary) }
                HStack { Text("电检"); Spacer(); Text("\(inspectionCount) 条").foregroundColor(.secondary) }
                HStack { Text("维护"); Spacer(); Text("\(maintenanceCount) 条").foregroundColor(.secondary) }
                if !brandCounts.isEmpty {
                    ForEach(brandCounts, id: \.brand) { item in
                        HStack {
                            Text(item.brand)
                                .foregroundColor(item.brand == "未归类" ? .secondary : .primary)
                            Spacer()
                            Text("\(item.count) 条").foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section(header: Text("内容预览"),
                    footer: Text("预览只显示开头部分，复制时是完整数据。")) {
                if exportText.isEmpty {
                    Text("当前筛选条件下暂无可导出的记录")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                } else {
                    Text(String(exportText.prefix(700)))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Button {
                    copyToClipboard()
                } label: {
                    Label("复制到剪贴板", systemImage: "doc.on.doc")
                }
                .disabled(exportText.isEmpty)
            }

            Section(header: Text("备份（iCloud + 本机快照）"),
                    footer: Text(cloudFooter)) {
                Toggle("自动备份", isOn: $cloud.autoEnabled)

                Button {
                    guard !backupInProgress else { return }
                    backupInProgress = true
                    cloud.backup(reason: "手动") { ok, message in
                        backupInProgress = false
                        cloudStatus = cloud.lastBackupText
                        importTitle = ok ? "备份完成" : "备份结果"
                        importMessage = message
                        showImportAlert = true
                    }
                } label: {
                    HStack {
                        Label("立即备份", systemImage: "icloud.and.arrow.up")
                        Spacer()
                        if backupInProgress {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.75)
                                Text("备份中…")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                        } else if let text = cloudStatus {
                            Text("上次 \(text)")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(backupInProgress)

                Button {
                    guard !restoreInProgress else { return }
                    restoreInProgress = true
                    cloud.restore { outcome in
                        restoreInProgress = false
                        if let outcome {
                            loadBrands()
                            cloudStatus = cloud.lastBackupText
                            importMessage = "\(outcome.source)恢复完成：共 \(outcome.total) 条，新增 \(outcome.added) 条、已存在 \(outcome.duplicates) 条；补回 \(outcome.brands) 个品牌前缀、\(outcome.settings) 项设置"
                        } else {
                            importMessage = "还没有可恢复的备份，请先点「立即备份」或用「导入备份文件」"
                        }
                        importTitle = "恢复结果"
                        showImportAlert = true
                    }
                } label: {
                    HStack {
                        Label("恢复备份", systemImage: "icloud.and.arrow.down")
                        Spacer()
                        if restoreInProgress {
                            ProgressView().scaleEffect(0.75)
                        }
                    }
                }
                .disabled(restoreInProgress)

                Button {
                    cloud.diagnostics { text in
                        backupSheet = .diag(text)
                    }
                } label: {
                    Label("iCloud 检测", systemImage: "stethoscope")
                }

                if restoreInProgress {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.7)
                        Text(cloud.lastMessage.isEmpty ? "正在读取 iCloud 备份…" : cloud.lastMessage)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section(header: Text("备份文件"),
                    footer: Text("选的保存位置就是真 iCloud：在弹出的窗口里点「iCloud 云盘」→ 存储，换机登录同一 Apple ID 后用「导入备份文件」从 iCloud 云盘选回即可。不依赖签名权限。")) {
                Button {
                    if let url = backup.makeBackupFile() {
                        backupSheet = .export(url)
                    } else {
                        importTitle = "备份失败"
                        importMessage = "备份文件生成失败，请稍后重试"
                        showImportAlert = true
                    }
                } label: {
                    Label("存到 iCloud 云盘 / 文件", systemImage: "icloud.and.arrow.up")
                }

                Button {
                    backupSheet = .picker
                } label: {
                    Label("导入备份文件", systemImage: "square.and.arrow.down")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("数据")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadBrands()
            cloudStatus = cloud.lastBackupText
        }
        .alert(importTitle, isPresented: $showImportAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage)
        }
        .sheet(item: $backupSheet) { sheet in
            switch sheet {
            case .export(let url):
                ExportPicker(url: url)
            case .diag(let text):
                DiagView(text: text)
            case .picker:
                DocumentPicker(contentTypes: [.json]) { url in
                    handleImport(url)
                }
            }
        }
        .overlay {
            if showCopied {
                Text("已复制 \(copiedCount) 条记录到剪贴板")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.black.opacity(0.8)))
                    .transition(.opacity)
            }
        }
    }

}

// MARK: - 文档选择器（导入备份文件用；asCopy 直接拿到沙盒副本，免权限问题）
struct DocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}

// MARK: - iCloud 检测详情（可滚动、可复制）
struct DiagView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)
            }
            .navigationTitle("iCloud 检测")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("复制") { UIPasteboard.general.string = text }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 导出选择器（存到「文件」/ iCloud 云盘，不需要 iCloud 容器权限）
struct ExportPicker: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

// MARK: - 系统分享面板（导出备份文件用）
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
