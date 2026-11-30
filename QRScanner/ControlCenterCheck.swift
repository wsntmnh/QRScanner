//
//  ControlCenterCheck.swift
//  QRScanner
//
//  控制中心控件自检：检查扩展是否随包安装、是否被签名、描述文件是否覆盖扩展。
//

import SwiftUI
import UIKit

struct ControlCenterCheckItem: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let ok: Bool
}

struct ControlCenterReport {
    var items: [ControlCenterCheckItem]
    /// 一句话结论
    var summary: String
    var healthy: Bool
}

enum ControlCenterDiagnostics {

    static let appexName = "QRScannerControls.appex"

    static var appexURL: URL? {
        Bundle.main.builtInPlugInsURL?.appendingPathComponent(appexName)
    }

    static func makeReport() -> ControlCenterReport {
        var items: [ControlCenterCheckItem] = []

        let v = ProcessInfo.processInfo.operatingSystemVersion
        let sysOK = v.majorVersion >= 18
        items.append(ControlCenterCheckItem(
            title: "系统版本",
            detail: "iOS \(v.majorVersion).\(v.minorVersion)\(sysOK ? "" : " · 控件需要 iOS 18 及以上")",
            ok: sysOK
        ))

        guard let appex = appexURL,
              FileManager.default.fileExists(atPath: appex.path) else {
            items.append(ControlCenterCheckItem(
                title: "控件扩展",
                detail: "安装包里没有 \(appexName)，请使用 2.2.4 及以后的包",
                ok: false
            ))
            return ControlCenterReport(items: items, summary: "缺少控件扩展", healthy: false)
        }
        items.append(ControlCenterCheckItem(title: "控件扩展", detail: "已嵌入 PlugIns/\(appexName)", ok: true))

        let sig = appex.appendingPathComponent("_CodeSignature/CodeResources")
        let sigOK = FileManager.default.fileExists(atPath: sig.path)
        items.append(ControlCenterCheckItem(
            title: "扩展签名",
            detail: sigOK ? "已签名" : "未签名：签名工具漏签了 PlugIns 里的扩展",
            ok: sigOK
        ))

        let profURL = appex.appendingPathComponent("embedded.mobileprovision")
        let profOK = FileManager.default.fileExists(atPath: profURL.path)
        items.append(ControlCenterCheckItem(
            title: "扩展描述文件",
            detail: profOK ? "已嵌入" : "缺描述文件：扩展启动不了，图标空白、点击没反应",
            ok: profOK
        ))

        if profOK {
            let appID = profileAppID(profURL)
            var matches = false
            if let appID {
                matches = appIDMatchesAPPID(appID, bundleID: "com.shidongliang.qrscanner.controls")
            }
            items.append(ControlCenterCheckItem(
                title: "扩展 App ID",
                detail: appID.map { "\($0)\(matches ? "" : " · 与扩展不符，需要用通配符描述文件")" } ?? "读不到 App ID",
                ok: matches
            ))
        }

        if let appProf = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") {
            let appID = profileAppID(URL(fileURLWithPath: appProf))
            if let appID {
                let ok = appIDMatchesAPPID(appID, bundleID: "com.shidongliang.qrscanner")
                items.append(ControlCenterCheckItem(
                    title: "主 App 描述文件",
                    detail: "\(appID)\(ok ? "" : " · 与主 App ID 不符")",
                    ok: ok
                ))
            }
        }

        let healthy = items.allSatisfy { $0.ok }
        let summary: String
        if healthy {
            summary = "全部正常"
        } else if let first = items.first(where: { !$0.ok }) {
            summary = "\(first.title)有问题"
        } else {
            summary = "待检查"
        }
        return ControlCenterReport(items: items, summary: summary, healthy: healthy)
    }

    /// 从 embedded.mobileprovision（CMS 包裹的 plist）里取 application-identifier
    private static func profileAppID(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)) else { return nil }
        let body = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(
                from: body, options: [], format: nil) as? [String: Any],
              let ents = plist["Entitlements"] as? [String: Any],
              let appID = ents["application-identifier"] as? String else { return nil }
        return appID
    }

    /// application-identifier 形如 TEAMID.com.a.b，通配符是 TEAMID.*
    private static func appIDMatchesAPPID(_ appID: String, bundleID: String) -> Bool {
        guard let dot = appID.firstIndex(of: ".") else { return false }
        let pattern = String(appID[appID.index(after: dot)...])
        if pattern == "*" { return true }
        if pattern.hasSuffix(".*") {
            let prefix = String(pattern.dropLast(2))
            return bundleID == prefix || bundleID.hasPrefix(prefix + ".")
        }
        return pattern == bundleID
    }
}

struct ControlCenterCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private var report: ControlCenterReport { ControlCenterDiagnostics.makeReport() }

    var body: some View {
        NavigationView {
            ZStack {
                GlassBackdrop()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        GlassSection(title: "自检结果", footer: footerText) {
                            ForEach(Array(report.items.enumerated()), id: \.offset) { index, item in
                                if index > 0 { GlassDivider() }
                                GlassRow(
                                    icon: item.ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                                    tint: item.ok ? Color(red: 0.16, green: 0.72, blue: 0.50)
                                                  : Color(red: 0.95, green: 0.55, blue: 0.20),
                                    title: item.title,
                                    subtitle: item.detail
                                ) {
                                    EmptyView()
                                }
                            }
                        }

                        GlassSection(title: "怎么加", footer: nil) {
                            ForEach(Array(usage.enumerated()), id: \.offset) { index, line in
                                if index > 0 { GlassDivider() }
                                HStack(alignment: .top, spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(GlassTone.accent(dark))
                                        .frame(width: 20, height: 20)
                                        .background(
                                            Circle().fill(GlassTone.accent(dark).opacity(0.14))
                                        )
                                    Text(line)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(GlassTone.title(dark))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle("控制中心控件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
        }
    }

    private var usage: [String] {
        [
            "下拉控制中心，长按空白处，点左上角「+」",
            "搜索「扫码识别」，在第三方控件里点它添加",
            "添加后点一下，直接打开 App 进相机取景"
        ]
    }

    private var footerText: String {
        if report.healthy {
            return "参数都正常。若仍点不动，删掉控件重新添加，或重启一次设备后再试。"
        }
        return "签名工具需要把 PlugIns 里的扩展一起签，并且描述文件要是通配符（com.shidongliang.*），否则扩展起不来，表现为图标空白、点了没反应。"
    }
}
