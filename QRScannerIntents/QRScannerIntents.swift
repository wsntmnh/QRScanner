//
//  QRScannerIntents.swift
//  QRScannerIntents
//
//  共享的 AppIntent：主 App 与 Widget 扩展共用同一个 framework 里的类型，
//  系统在两边都能找到它，控制中心点按才能打开 App。
//  （之前 Intent 同时编进两个模块，系统在 App 内找不到扩展那个模块的
//  类型，点按没反应；2.9.4 改走 URL Scheme 后，控制中心用的 OpenURLIntent
//  在真机上同样打不开，见 WIDGET-2.9.3.md。）
//

import AppIntents

public struct OpenScannerIntent: AppIntent {
    public static var title: LocalizedStringResource = "打开扫码识别"
    public static var description = IntentDescription("立刻打开扫码识别，进入相机取景。")
    /// 运行即把 App 拉到前台，控制中心点一下就是直接开扫
    public static var openAppWhenRun: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        .result()
    }
}
