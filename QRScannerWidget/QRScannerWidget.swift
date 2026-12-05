//
//  QRScannerWidget.swift
//  QRScannerWidget
//
//  小组件：桌面小组件 + 控制中心控件（iOS 18+）
//  点一下就打开扫码识别，不经过快捷指令。
//
//  打开方式：URL Scheme（qrscanner://scan），不用自定义 AppIntent。
//  原因：自定义 Intent 若同时编进主 App 与扩展两个模块，系统在 App 内找不到
//  扩展那个模块的 Intent 类型，点按会没有反应（2.9.3 的问题）。
//  桌面小组件用 Link 打开链接；控制中心的内容只能是 ControlWidgetButton，
//  用系统自带的 OpenURLIntent 打开同一个链接。
//

import AppIntents
import SwiftUI
import WidgetKit

/// 小组件点按打开扫码界面的地址，主 App 用 onOpenURL 接住
private let scanURL = URL(string: "qrscanner://scan")!

/// 打开扫码的系统 Intent：OpenURLIntent 只有无参 init，url 是 @Parameter，
/// 先创建再赋值。点按后系统打开 qrscanner://scan，主 App 接住回到扫码界面。
private func openScanIntent() -> OpenURLIntent {
    var intent = OpenURLIntent()
    intent.url = scanURL
    return intent
}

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
        Link(destination: scanURL) {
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
    }
}

// MARK: - 控制中心控件（iOS 18+）

struct ScannerControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ScannerControlWidget") {
            // 控制中心的内容只能是 ControlWidgetButton / Toggle，Link 不符合
            // ControlWidgetTemplate 协议（2.9.4 构建失败的教训）。
            // 用系统自带的 OpenURLIntent 打开 qrscanner://scan：
            // 它是 AppIntents 系统自带的类型，不存在自定义 Intent 跨模块
            // 找不到的问题，点按后系统打开链接，主 App 接住回到扫码界面。
            ControlWidgetButton(action: openScanIntent()) {
                Label("扫码识别", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("扫码识别")
        .description("点一下打开扫码识别。")
    }
}
