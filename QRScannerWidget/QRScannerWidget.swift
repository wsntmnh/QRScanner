//
//  QRScannerWidget.swift
//  QRScannerWidget
//
//  小组件：桌面小组件 + 控制中心控件（iOS 18+）
//  点一下就打开扫码识别，不经过快捷指令。
//  打开扫码的 Intent 与主 App 共用 QRScanner/QRScannerIntents.swift。
//

import AppIntents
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
            ControlWidgetButton(action: OpenScannerIntent()) {
                Label("扫码识别", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("扫码识别")
        .description("点一下打开扫码识别。")
    }
}
