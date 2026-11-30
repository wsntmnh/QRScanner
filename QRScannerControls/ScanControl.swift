//
//  ScanControl.swift
//  QRScannerControls
//
//  控制中心原生控件（iOS 18+）：「扫码」一键打开 App 取景。
//

import AppIntents
import SwiftUI
import WidgetKit

struct OpenScannerFromControlIntent: AppIntent {
    static var title: LocalizedStringResource = "打开扫码识别"
    static var description = IntentDescription("打开扫码识别并进入相机取景。")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct ScanControl: ControlWidget {
    static let controlKind = "com.shidongliang.qrscanner.control.scan"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.controlKind) {
            ControlWidgetButton(action: OpenScannerFromControlIntent()) {
                Label("扫码", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("扫码识别")
        .description("点一下直接打开相机取景扫码。")
    }
}
