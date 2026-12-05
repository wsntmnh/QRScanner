//
//  QRScannerShortcuts.swift
//  QRScanner
//
//  App Shortcuts（Siri 语音 / 快捷指令 App 里出现的那条「扫码识别」）。
//  只编进主 App：快捷指令属于 App，不属于 Widget 扩展。
//

import AppIntents
import QRScannerIntents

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
