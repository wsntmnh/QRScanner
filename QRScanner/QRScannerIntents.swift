//
//  QRScannerIntents.swift
//  QRScanner
//
//  系统级入口：Siri / 快捷指令 / 控制中心（iOS 18 的「快捷指令」控件）
//  只做一件事——把 App 打开到扫码取景，不涉及任何后台能力。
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

struct QRScannerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenScannerIntent(),
            phrases: [
                "用\(.applicationName)扫码",
                "打开\(.applicationName)扫车架号"
            ],
            shortTitle: "扫码识别",
            systemImageName: "qrcode.viewfinder"
        )
    }
}
