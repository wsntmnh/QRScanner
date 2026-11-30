//
//  QRScannerApp.swift
//  QRScanner
//
//  Created by 史冬亮 on 2026/8/14.
//

import SwiftUI

@main
struct QRScannerApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// 根视图：先显示启动页，淡出后交给主界面
struct RootView: View {
    /// 启动页停留时长
    private let splashHold: Double = 1.15
    /// 淡出时长
    private let splashFade: Double = 0.45

    @State private var showSplash = true
    /// 启动期（停留 + 淡出）内不识别
    @State private var isLaunching = true

    var body: some View {
        ZStack {
            ContentView(isLaunching: isLaunching)

            if showSplash {
                LaunchSplashView()
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .preferredColorScheme(showSplash ? .dark : nil)
        .task {
            try? await Task.sleep(nanoseconds: UInt64(splashHold * 1_000_000_000))
            withAnimation(.easeInOut(duration: splashFade)) {
                showSplash = false
            }
            // 等淡出结束再放开识别，启动页划过时不会误扫
            try? await Task.sleep(nanoseconds: UInt64(splashFade * 1_000_000_000))
            isLaunching = false
        }
    }
}

// MARK: - 启动页
struct LaunchSplashView: View {
    @State private var logoIn = false
    @State private var sweep = false
    @State private var breath = false

    private let baseColor = Color(red: 0.043, green: 0.051, blue: 0.078)

    var body: some View {
        ZStack {
            baseColor.ignoresSafeArea()

            // 背景柔光：左上蓝、右下紫
            Circle()
                .fill(Color(red: 0.22, green: 0.40, blue: 0.98).opacity(0.55))
                .frame(width: 460, height: 460)
                .blur(radius: 130)
                .offset(x: -150, y: -300)
            Circle()
                .fill(Color(red: 0.54, green: 0.26, blue: 0.94).opacity(0.45))
                .frame(width: 460, height: 460)
                .blur(radius: 140)
                .offset(x: 160, y: 320)

            // 主体：图标 + 标题
            VStack(spacing: 26) {
                logo
                VStack(spacing: 9) {
                    Text("扫码识别")
                        .font(.system(size: 27, weight: .bold))
                        .tracking(3)
                        .foregroundStyle(.white)
                    Text("VIN · 二维码识别")
                        .font(.system(size: 12.5, weight: .regular))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .offset(y: -62)
            .scaleEffect(logoIn ? 1 : 0.94)
            .opacity(logoIn ? 1 : 0)

            // 底部版本
            VStack {
                Spacer()
                HStack(spacing: 10) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 22, height: 1)
                    Text(versionText)
                        .font(.system(size: 11, weight: .medium))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.28))
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 22, height: 1)
                }
                .padding(.bottom, 34)
            }
        }
        .task {
            withAnimation(.easeOut(duration: 0.55)) { logoIn = true }
            withAnimation(.easeInOut(duration: 0.9).delay(0.2)) { sweep = true }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breath = true }
        }
    }

    private var logo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.36, green: 0.62, blue: 1.0),
                            Color(red: 0.56, green: 0.33, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            ViewfinderCorners()
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .frame(width: 46, height: 46)

            Capsule()
                .fill(Color.white)
                .frame(width: 30, height: 2)
                .opacity(breath ? 1.0 : 0.55)
                .shadow(color: Color.white.opacity(0.6), radius: 4)

            // 扫过的一道青色光
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color(red: 0.42, green: 0.96, blue: 1.0).opacity(0.85),
                            Color.clear
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 64, height: 240)
                .rotationEffect(.degrees(-30))
                .offset(x: sweep ? 190 : -190)
                .blendMode(.plusLighter)
        }
        .frame(width: 118, height: 118)
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.60), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color(red: 0.32, green: 0.42, blue: 1.0).opacity(0.45), radius: 26, x: 0, y: 16)
    }

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return v.isEmpty ? "QRScanner" : "v\(v)"
    }
}

/// 取景框四角
struct ViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        let arm = w * 0.30
        let radius = w * 0.16

        // 左上
        path.move(to: CGPoint(x: 0, y: arm))
        path.addLine(to: CGPoint(x: 0, y: radius))
        path.addArc(center: CGPoint(x: radius, y: radius),
                    radius: radius,
                    startAngle: .degrees(180),
                    endAngle: .degrees(270),
                    clockwise: false)
        path.addLine(to: CGPoint(x: arm, y: 0))

        // 右上
        path.move(to: CGPoint(x: w - arm, y: 0))
        path.addLine(to: CGPoint(x: w - radius, y: 0))
        path.addArc(center: CGPoint(x: w - radius, y: radius),
                    radius: radius,
                    startAngle: .degrees(270),
                    endAngle: .degrees(0),
                    clockwise: false)
        path.addLine(to: CGPoint(x: w, y: arm))

        // 右下
        path.move(to: CGPoint(x: w, y: h - arm))
        path.addLine(to: CGPoint(x: w, y: h - radius))
        path.addArc(center: CGPoint(x: w - radius, y: h - radius),
                    radius: radius,
                    startAngle: .degrees(0),
                    endAngle: .degrees(90),
                    clockwise: false)
        path.addLine(to: CGPoint(x: w - arm, y: h))

        // 左下
        path.move(to: CGPoint(x: arm, y: h))
        path.addLine(to: CGPoint(x: radius, y: h))
        path.addArc(center: CGPoint(x: radius, y: h - radius),
                    radius: radius,
                    startAngle: .degrees(90),
                    endAngle: .degrees(180),
                    clockwise: false)
        path.addLine(to: CGPoint(x: 0, y: h - arm))

        return path
    }
}
