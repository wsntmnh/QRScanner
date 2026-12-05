//
//  QRScannerWidget.swift
//  QRScannerWidget
//
//  小组件：桌面小组件 + 控制中心控件（iOS 18+）
//  点一下就打开扫码识别，不经过快捷指令。
//
//  打开方式：共享 framework 里的 OpenScannerIntent（QRScannerIntents）。
//  主 App 与扩展链接同一个 framework，Intent 只有一个模块，系统在两边
//  都能找到它，点按才能打开 App（2.9.3 双模块与 2.9.4 OpenURLIntent 都失败，
//  见 WIDGET-2.9.3.md）。桌面小组件与控制中心都用这个 Intent。
//  URL Scheme（qrscanner://scan）仍注册在包里、ContentView 仍接 onOpenURL，
//  作为备用打开方式。
//

import QRScannerIntents
import SwiftUI
import WidgetKit

// MARK: - 扩展入口

@main
struct QRScannerWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScannerHomeWidget()
        ScannerControlWidget()
    }
}

// MARK: - 桌面小组件

struct ScannerEntry: TimelineEntry {
    var date: Date
}

struct ScannerProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScannerEntry {
        ScannerEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ScannerEntry) -> Void) {
        completion(ScannerEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScannerEntry>) -> Void) {
        // 纯启动器，不需要定时刷新
        completion(Timeline(entries: [ScannerEntry(date: Date())], policy: .never))
    }
}

struct ScannerHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScannerHomeWidget", provider: ScannerProvider()) { _ in
            ScannerHomeView()
        }
        .configurationDisplayName("扫码识别")
        .description("点一下打开扫码，快速识别车架号。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ScannerHomeView: View {
    var body: some View {
        Button(intent: OpenScannerIntent()) {
            VStack(spacing: 8) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 34, weight: .semibold))
                Text("扫码识别")
                    .font(.system(size: 15, weight: .semibold))
                Text("点一下开始扫码")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 控制中心控件（iOS 18+）

struct ScannerControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ScannerControlWidget") {
            // Intent 来自共享 framework（QRScannerIntents），主 App 与扩展
            // 用的是同一个模块的类型，系统能解析，点按打开 App。
            ControlWidgetButton(action: OpenScannerIntent()) {
                Label("扫码识别", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("扫码识别")
        .description("点一下打开扫码识别。")
    }
}
