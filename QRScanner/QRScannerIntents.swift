//
//  QRScannerIntents.swift
//  QRScanner
//
//  系统级入口：Siri / 快捷指令 / 控制中心（iOS 18 的「快捷指令」控件）
//  只做一件事——把 App 打开到扫码取景，不涉及任何后台能力。
//  注意：本文件只编进主 App；小组件 / 控制中心改走 URL Scheme（qrscanner://scan）
//  打开 App，不再用 Intent（Intent 同时编进两个模块时，系统在 App 内找不到
//  扩展那个模块的 Intent 类型，点按会没有反应，见 WIDGET-2.9.3.md）。
//  AppShortcutsProvider 放在 QRScannerShortcuts.swift，同样只编进主 App。
//

import AppIntents

struct OpenScannerIntent: AppIntent {
    static var title: LocalizedStringResource = "打开扫码识别"
    static var description = IntentDescription("立刻打开扫码识别，进入相机取景。")
    /// 运行即把 App 拉到前台，控制中心点一下就是直接开扫
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}
