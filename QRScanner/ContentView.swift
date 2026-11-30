//
//  ContentView.swift
//  QRScanner
//
//  Created by 史冬亮 on 2026/8/14.
//

import SwiftUI
import Photos
import Vision

struct ContentView: View {
    /// 启动画面是否还在显示：期间不做任何识别
    @StateObject private var settings = SettingsManager.shared
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showImagePicker = false
    @State private var showSuccess = false
    @State private var successMessage = ""
    @State private var resetScanFlag = false
    @State private var isTorchOn = false
    @State private var scannerController: QRScannerViewController?
    @State private var showSettings = false
    @State private var lastScanSource: ScanRecord.ScanSource = .camera

    // 变焦：绝对倍率（1x 广角为 1）、转盘是否展开、捏合与拖动起点
    @State private var zoom: CGFloat = 1
    @State private var showZoomDial = false
    @State private var pinchBase: CGFloat?
    @State private var dragStartZoom: CGFloat?

    // 照片预览
    @State private var previewImage: UIImage?
    @State private var showFullPhoto = false
    @State private var fullPhotoImage: UIImage?
    @State private var showPreview = false
    @State private var isSavingPhoto = false

    // 镜头切换：后置档位列表、当前档位
    @State private var lensTitles: [String] = []
    @State private var selectedLensIndex = 0

    // 对焦方式：自动 / 手动（0 = 最近，1 = 无穷远）
    @State private var manualFocus = false
    @State private var focusPosition: Double = 0.5

    // 微距：占用超广角 + 焦距锁最近
    @State private var isMacro = false

    // 启动兜底：相机长时间没起来时给出可操作的提示，而不是停在空白画面
    @State private var showBootFallback = false

    // 取景框：只有框内识别（视图坐标，全屏坐标系）
    @State private var scanRegion: CGRect = .zero

    // 出入库：记录先落库，等照片拍完再让用户选择方向（未拍照时直接弹）
    @State private var pendingDirectionRecordID: UUID?
    @State private var pendingDirectionText: String?
    @State private var pendingPhoto: UIImage?
    @State private var pendingRawPhoto: Data?
    @State private var showDirectionPicker = false
    /// 识别成功后立刻展示的照片（成功遮罩 / 方向选择里都显示）
    @State private var scanThumb: UIImage?
    /// 只为在结果里显示照片而拍的这一张：不进预览、不保存
    @State private var captureForThumbOnly = false

    var body: some View {
        ZStack {
            ScannerWrapperView(onScan: { result, symbology in
                handleScanResult(result: result, symbology: symbology)
            }, onPhotoCaptured: { image in
                handlePhotoCaptured(image: image)
            }, onPhotoCaptureFailed: { message in
                handlePhotoCaptureFailed(message)
            }, resetFlag: $resetScanFlag, controller: $scannerController,
               lensTitles: $lensTitles, selectedLensIndex: $selectedLensIndex,
               isMacroOn: $isMacro, manualFocusOn: $manualFocus, focusPosition: $focusPosition,
               scanRegion: $scanRegion,
               onZoomChanged: { value in zoom = value })
            .ignoresSafeArea()

            // 取景框 + 框内上下移动的扫描线：只有框内区域参与识别
            // 不参与触摸命中，否则会吞掉点按对焦手势
            GeometryReader { geo in
                let rect = scanRegionRect(in: geo.size)
                ZStack(alignment: .topLeading) {
                    // 框外做磨砂玻璃：只有取景框内保持通透
                    ScanGlassScrim(region: rect, transparency: settings.scanGlassTransparency)
                    ScanFrameOverlay(region: rect)
                    ScanLineOverlay(region: rect, screenWidth: geo.size.width)
                }
                .onAppear { scanRegion = rect }
                .onChange(of: rect) { _, newValue in scanRegion = newValue }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 顶部按钮栏
            VStack {
                HStack {
                    Spacer()
                    Button(action: {
                        showSettings = true
                    }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding(.top, 12)
                    .padding(.trailing, 16)
                }
                Spacer()
            }

            // 底部工具栏
            VStack {
                Spacer()

                // 变焦转盘（展开时盖在按钮上方）
                if showZoomDial && !lensTitles.isEmpty {
                    ZoomDialView(
                        stops: dialStops,
                        mmLabels: mmLabels,
                        maxZoom: maxStop,
                        zoom: $zoom,
                        onLive: { liveZoom($0) },
                        onEnd: { _ in
                            snapZoom()
                            hideDialSoon()
                        },
                        onPick: { stop in
                            zoom = stop
                            scannerController?.setZoom(stop, switchLens: true)
                            hideDialSoon()
                        }
                    )
                    .frame(height: 210)
                    .transition(.opacity)
                }

                // 手动对焦滑杆（仅手动模式下出现，独占一行，不挤按钮）
                if manualFocus {
                    HStack(spacing: 6) {
                        Text("近")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.65))
                        Slider(value: $focusPosition, in: 0...1)
                            .frame(width: 170)
                            .tint(.yellow)
                            .onChange(of: focusPosition) { _, newValue in
                                scannerController?.setManualFocusPosition(Float(newValue))
                            }
                        Text("远")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.65))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Capsule().fill(Color.black.opacity(0.4)))
                    .padding(.bottom, 10)
                }

                // 自动对焦 / 变焦 / 微距：三个按钮排成一行
                HStack(spacing: 10) {
                    focusButton

                    if !lensTitles.isEmpty {
                        zoomPill
                        macroButton
                    }
                }
                .padding(.bottom, 14)

                // 「历史」已移到设置页，底部只保留相册 / 拍照 / 手电筒三个高频操作
                HStack(spacing: 44) {
                    Button(action: {
                        showImagePicker = true
                    }) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 22))
                            Text("相册")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(.white)
                        .frame(width: 60, height: 60)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                    }

                    Button(action: {
                        capturePhotoManually()
                    }) {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 22))
                            Text("拍照")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(.white)
                        .frame(width: 60, height: 60)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                    }

                    Button(action: {
                        toggleTorch()
                    }) {
                        VStack(spacing: 6) {
                            Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.system(size: 22))
                            Text(isTorchOn ? "关闭" : "手电筒")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(isTorchOn ? .yellow : .white)
                        .frame(width: 60, height: 60)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                    }

                }
                .padding(.bottom, 50)
            }

            // 复制成功遮罩
            if showSuccess {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 70))
                        .foregroundColor(.green)

                    Text("已复制到剪贴板")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.white)

                    if let thumb = scanThumb {
                        Button {
                            fullPhotoImage = thumb
                            withAnimation(.easeOut(duration: 0.18)) { showFullPhoto = true }
                        } label: {
                            Image(uiImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 150, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    } else if settings.autoSavePhoto && lastScanSource == .camera {
                        Text("正在拍照...")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.8))
                    }

                    Text(successMessage)
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.8))
                .ignoresSafeArea()
                .transition(.opacity)
            }

            // 车架号出入库选择
            if showDirectionPicker, let content = pendingDirectionText {
                let vin = ScanRecord.vinInText(content)
                VStack(spacing: 18) {
                    if let thumb = scanThumb {
                        Button {
                            fullPhotoImage = thumb
                            withAnimation(.easeOut(duration: 0.18)) { showFullPhoto = true }
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 250, height: 132)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25), lineWidth: 1))
                                HStack(spacing: 3) {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 9, weight: .semibold))
                                    Text("点击查看")
                                        .font(.system(size: 10, weight: .medium))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                                .padding(6)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    VStack(spacing: 6) {
                        Text(vin != nil ? "识别到车架号" : "识别到扫码内容")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.7))
                        Text(vin ?? content)
                            .font(.system(size: vin != nil ? 17 : 15, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                            .lineLimit(3)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }

                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                confirmVINDirection(.inbound)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.down.to.line")
                                        .font(.system(size: 13))
                                    Text("入库")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 96, height: 42)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.9)))
                            }

                            Button {
                                confirmVINDirection(.outbound)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.up.to.line")
                                        .font(.system(size: 13))
                                    Text("出库")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 96, height: 42)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.9)))
                            }

                            Button {
                                confirmVINDirection(.transfer)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.system(size: 13))
                                    Text("移库")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 96, height: 42)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(0.9)))
                            }
                        }

                        HStack(spacing: 8) {
                            Button {
                                confirmVINDirection(.inspection)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 13))
                                    Text("电检")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 96, height: 42)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.purple.opacity(0.9)))
                            }

                            Button {
                                confirmVINDirection(.maintenance)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "wrench.and.screwdriver.fill")
                                        .font(.system(size: 13))
                                    Text("维护")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 96, height: 42)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.teal.opacity(0.9)))
                            }
                        }
                    }

                    Button {
                        confirmVINDirection(nil)
                    } label: {
                        Text("跳过，不记录方向")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.65))
                    }
                }
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.black.opacity(0.85)))
                .overlay(alignment: .topTrailing) {
                    Button {
                        cancelDirectionPick()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white.opacity(0.75))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.45))
                .ignoresSafeArea()
                .transition(.opacity)
            }

            // 启动兜底：相机没起来时给出明确原因与「重新初始化」按钮
            if showBootFallback {
                VStack(spacing: 16) {
                    Image(systemName: "camera.badge.ellipsis")
                        .font(.system(size: 46))
                        .foregroundColor(.white)

                    Text("相机没有启动")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)

                    Text("请确认「设置 → QRScanner → 相机」已允许访问；\n也可以点下面按钮重新初始化相机。")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)

                    Button {
                        showBootFallback = false
                        scannerController?.restartCamera()
                        scheduleBootCheck()
                    } label: {
                        Text("重新初始化相机")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 24)
                            .frame(height: 42)
                            .background(Capsule().fill(Color.blue))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.82))
                .ignoresSafeArea()
            }

            // 照片预览弹窗
            if showPreview, let image = previewImage {
                PhotoPreviewView(
                    image: image,
                    content: successMessage,
                    isSaving: isSavingPhoto,
                    onSave: { savePreviewPhoto(image: image) },
                    onCancel: { dismissPreview() }
                )
                .transition(.opacity)
            }

            // 照片全屏查看：置于最顶层，任何遮罩之上
            if showFullPhoto, let image = fullPhotoImage {
                FullPhotoView(image: image) {
                    withAnimation(.easeOut(duration: 0.15)) { showFullPhoto = false }
                }
                .transition(.opacity)
                .zIndex(1000)
            }
        }
        .sheet(isPresented: $showImagePicker) {
            ImagePicker(sourceType: .photoLibrary) { image in
                if let image = image {
                    processImage(image)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .alert("提示", isPresented: $showError) {
            Button("确定") {}
        } message: {
            Text(errorMessage)
        }
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { scale in
                    if pinchBase == nil { pinchBase = zoom }
                    guard let base = pinchBase else { return }
                    liveZoom(base * scale)
                }
                .onEnded { _ in
                    pinchBase = nil
                    snapZoom()
                }
        )
        .onAppear {
            // 手电筒状态完全由相机层通知驱动，保证与设备实际状态一致
            NotificationCenter.default.addObserver(forName: QRScannerViewController.torchStateDidChangeNotification, object: nil, queue: .main) { notification in
                if let isOn = notification.userInfo?["isOn"] as? Bool {
                    isTorchOn = isOn
                }
            }
            // 若开启位置水印，进入应用即开始定位，保证扫码拍照时地址已就绪
            if settings.showLocationInWatermark {
                LocationManager.shared.startUpdating()
            }
            scheduleBootCheck()
        }
        .onChange(of: settings.showLocationInWatermark) { _, isOn in
            if isOn {
                LocationManager.shared.startUpdating()
            } else {
                LocationManager.shared.stopUpdating()
            }
        }
        .onChange(of: settings.photoQuality) { _, _ in
            scannerController?.updateSessionPreset()
        }
        .onChange(of: settings.recognizeAnyCode) { _, any in
            scannerController?.recognizeAnyCode = any
        }
        // 弹出设置 / 相册 / 全屏看图时暂停识别：避免在设置页里还在后台自动识别、自动拍照
        .onChange(of: showSettings) { _, isOn in
            if isOn {
                scannerController?.pauseScanning()
            } else {
                scannerController?.resetScan()
            }
        }
        .onChange(of: showImagePicker) { _, isOn in
            if isOn {
                scannerController?.pauseScanning()
            } else {
                scannerController?.resetScan()
            }
        }
        .onChange(of: showFullPhoto) { _, isOn in
            if isOn {
                scannerController?.pauseScanning()
            } else {
                scannerController?.resetScan()
            }
        }
    }

    // MARK: - 取景框
    /// 取景框：宽度约为屏宽 78%，高宽比 0.875（和系统相机取景框观感一致），
    /// 垂直位置在顶部按钮之下、底部按钮之上自动居中偏上，间距随屏幕自适应。
    private func scanRegionRect(in size: CGSize) -> CGRect {
        let w = size.width
        let h = size.height
        guard w > 1, h > 1 else { return .zero }

        let topLimit = max(h * 0.10, 84)
        let bottomLimit = h - 236
        let avail = max(bottomLimit - topLimit, 160)

        var boxW = min(w * 0.78, 560)
        var boxH = boxW / 0.875
        if boxH > avail {
            boxH = avail
            boxW = boxH * 0.875
        }
        let y = topLimit + max((avail - boxH) * 0.18, 0)
        return CGRect(x: (w - boxW) / 2, y: y, width: boxW, height: boxH)
    }

    // MARK: - 启动自检
    /// 相机初始化是异步的，等 4 秒还没拿到控制器/镜头列表就认为启动失败，弹出兜底提示。
    private func scheduleBootCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if scannerController == nil || lensTitles.isEmpty {
                withAnimation { showBootFallback = true }
            }
        }
    }

    // MARK: - 变焦
    /// 物理镜头档位（从 "0.5x" / "1x" / "5x" 解析）
    private var lensStops: [CGFloat] {
        lensTitles.compactMap {
            Double($0.replacingOccurrences(of: "x", with: "").trimmingCharacters(in: .whitespaces))
                .map { CGFloat($0) }
        }.sorted()
    }

    /// 转盘最右档：长焦机型取「长焦 × 5」（5x → 25x，和系统相机一致）
    private var maxStop: CGFloat {
        let p = lensStops
        guard let tele = p.last else { return 1 }
        if p.count >= 2, tele >= 3 { return min(tele * 5, 30) }
        return p.count >= 2 ? 10 : 5
    }

    /// 转盘档位：物理镜头 + 2x（长焦机型）+ 最大数码倍率
    private var dialStops: [CGFloat] {
        var list = lensStops
        if list.count >= 2, (list.last ?? 1) >= 5, !list.contains(where: { abs($0 - 2) < 0.01 }) {
            list.append(2)
        }
        list.append(maxStop)
        // 去掉重复，升序
        var uniq: [CGFloat] = []
        for z in list.sorted() where !uniq.contains(where: { abs($0 - z) < 0.01 }) { uniq.append(z) }
        return uniq
    }

    /// 焦段标注只给物理镜头：0.5 → 13MM、1 → 24MM、5 → 120MM
    private var mmLabels: [CGFloat: String] {
        var map: [CGFloat: String] = [:]
        for z in lensStops {
            if abs(z - 0.5) < 0.01 { map[z] = "13MM" }
            else if abs(z - 1) < 0.01 { map[z] = "24MM" }
            else { map[z] = "\(Int((24 * z).rounded()))MM" }
        }
        return map
    }

    private var zoomText: String {
        if abs(zoom - zoom.rounded()) < 0.06, zoom < 10 {
            return "\(Int(zoom.rounded()))x"
        }
        return String(format: "%.1fx", zoom)
    }

    private func liveZoom(_ value: CGFloat) {
        let clamped = min(max(value, 0.5), maxStop)
        zoom = clamped
        scannerController?.setZoom(clamped, switchLens: false)
    }

    /// 松手时吸附到最近的镜头档位（跨镜头切设备），离得远就停在当前倍率
    private func snapZoom() {
        guard !dialStops.isEmpty else { return }
        let nearest = dialStops.min { abs($0 - zoom) < abs($1 - zoom) } ?? 1
        if abs(nearest - zoom) / max(zoom, 0.001) < 0.18 {
            zoom = nearest
            scannerController?.setZoom(nearest, switchLens: true)
        } else {
            scannerController?.setZoom(zoom, switchLens: true)
        }
    }

    private func hideDialSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if showZoomDial {
                withAnimation(.easeInOut(duration: 0.2)) { showZoomDial = false }
            }
        }
    }

    /// 变焦胶囊：点一下展开转盘，横向拉动直接变焦
    private var zoomPill: some View {
        Text(zoomText)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.yellow)
            .frame(width: 56, height: 38)
            .background(Capsule().fill(Color.black.opacity(showZoomDial ? 0.62 : 0.40)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !showZoomDial {
                            withAnimation(.easeOut(duration: 0.15)) { showZoomDial = true }
                        }
                        if dragStartZoom == nil { dragStartZoom = zoom }
                        guard let base = dragStartZoom else { return }
                        liveZoom(base * pow(1.0045, -value.translation.width))
                    }
                    .onEnded { value in
                        let isTap = abs(value.translation.width) < 6 && abs(value.translation.height) < 6
                        dragStartZoom = nil
                        if isTap {
                            withAnimation(.easeInOut(duration: 0.2)) { showZoomDial.toggle() }
                        } else {
                            snapZoom()
                            hideDialSoon()
                        }
                    }
            )
    }

    /// 对焦方式按钮：自动 / 手动（与变焦、微距同高同一行）
    private var focusButton: some View {
        Button {
            if manualFocus {
                manualFocus = false
                scannerController?.setManualFocus(enabled: false)
            } else {
                guard let controller = scannerController, controller.supportsManualFocus else {
                    showError(message: "当前设备不支持手动对焦")
                    return
                }
                manualFocus = true
                controller.setManualFocus(enabled: true)
                controller.setManualFocusPosition(Float(focusPosition))
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: manualFocus ? "hand.point.up.left.fill" : "viewfinder")
                    .font(.system(size: 12))
                Text(manualFocus ? "手动" : "自动")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(manualFocus ? .yellow : .white)
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(Capsule().fill(Color.black.opacity(manualFocus ? 0.6 : 0.3)))
        }
    }

    /// 微距按钮：切超广角 + 焦距锁最近
    private var macroButton: some View {
        Button {
            if isMacro {
                isMacro = false
                scannerController?.setMacroMode(enabled: false)
            } else {
                guard let controller = scannerController, controller.hasMacroLens else {
                    showError(message: "该设备没有超广角镜头，不支持微距")
                    return
                }
                isMacro = true
                controller.setMacroMode(enabled: true)
            }
        } label: {
            Text("微距")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(isMacro ? .yellow : .white)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(Capsule().fill(Color.black.opacity(isMacro ? 0.6 : 0.3)))
        }
    }

    // MARK: - 扫描结果处理
    private func handleScanResult(result: String, symbology: String, source: ScanRecord.ScanSource = .camera) {
        scanThumb = nil
        // 内容里能找出 17 位车架号就只存车架号，导出一份干净的车架号清单
        let normalized = ScanRecord.vinInText(result) ?? result

        // 同样的数据只记一次：相机几秒内反复上报同一条 → 直接跳过
        if source == .camera, HistoryManager.shared.hasRecentRecord(content: normalized, within: 5) {
            // 不重复入库，但把内容照旧复制到剪贴板，方便直接粘贴使用
            UIPasteboard.general.string = normalized
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            showError(message: "刚记录过，未重复添加（已复制到剪贴板）")
            scannerController?.resetScan()
            return
        }
        // 相册导入：5 分钟内记过完全相同的内容就不再新增（超过 5 分钟允许再录入）
        if source == .photoLibrary, HistoryManager.shared.hasAnyRecord(content: normalized) {
            UIPasteboard.general.string = normalized
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            showError(message: "该内容 5 分钟内已记过，未重复记录（已复制到剪贴板）")
            resetScanFlag = true
            return
        }

        finishScan(result: normalized, symbology: symbology, source: source, direction: nil)
    }

    /// 选定入库/出库后回填到已保存的记录上，再看照片预览
    private func confirmVINDirection(_ direction: ScanRecord.VINDirection?) {
        var duplicateSkipped = false
        if let id = pendingDirectionRecordID {
            if let direction = direction {
                // 同一车架号 + 同一方向已经记过：把刚记的这条撤掉，不产生重复行
                if HistoryManager.shared.hasRecord(content: pendingDirectionText.flatMap { ScanRecord.vinInText($0) } ?? "",
                                                   direction: direction, excluding: id) {
                    HistoryManager.shared.removeRecord(id: id)
                    duplicateSkipped = true
                } else {
                    HistoryManager.shared.updateDirection(recordID: id, direction: direction)
                }
            }
        }
        if duplicateSkipped {
            pendingPhoto = nil
            scannerController?.resetScan()
            if let text = pendingDirectionText {
                UIPasteboard.general.string = ScanRecord.vinInText(text) ?? text
            }
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            showError(message: "该车架号 5 分钟内已记过\(direction?.rawValue ?? "")，未重复添加（已复制到剪贴板）")
        }
        let chosenTitle = direction?.rawValue
        let contentForWatermark = pendingDirectionText

        withAnimation { showDirectionPicker = false }
        pendingDirectionRecordID = nil
        pendingDirectionText = nil
        captureForThumbOnly = false

        // 自动拍照模式下照片已拍好：用原图按选定的入库/出库重绘水印再进预览
        if let raw = pendingRawPhoto, pendingPhoto != nil, let rawImage = UIImage(data: raw) {
            pendingRawPhoto = nil
            if let redone = scannerController?.watermarked(rawImage, content: contentForWatermark, direction: chosenTitle) {
                pendingPhoto = nil
                showPreviewPhoto(redone)
                return
            }
        }
        if let image = pendingPhoto {
            pendingPhoto = nil
            pendingRawPhoto = nil
            showPreviewPhoto(image)
        }
    }

    private func finishScan(result: String, symbology: String, source: ScanRecord.ScanSource, direction: ScanRecord.VINDirection?) {
        lastScanSource = source
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)

        let recordID = HistoryManager.shared.addRecord(content: result, source: source, symbology: symbology, direction: direction)
        UIPasteboard.general.string = result

        successMessage = result

        // 相册识别不触发拍照
        if source == .photoLibrary {
            withAnimation {
                showSuccess = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation {
                    showSuccess = false
                }
                resetScanFlag = true
            }
            return
        }

        if settings.autoSavePhoto {
            withAnimation {
                showSuccess = true
            }
            // 照片拍完后再弹入库/出库选择（见 handlePhotoCaptured）
            pendingDirectionRecordID = recordID
            pendingDirectionText = result
            scannerController?.capturePhoto(playSound: settings.playShutterSound, watermarkContent: result)
        } else {
            withAnimation {
                showSuccess = true
            }
            // 没开「拍照预览」：仍然拍一张，仅用于在识别结果里和车架号一起显示
            pendingDirectionRecordID = recordID
            pendingDirectionText = result
            captureForThumbOnly = true
            withAnimation { showDirectionPicker = true }
            scannerController?.capturePhoto(playSound: false, watermarkContent: result)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation {
                    showSuccess = false
                }
                resetScanFlag = true
            }
        }
    }

    // MARK: - 退出确认：丢弃本次记录，不写库
    private func cancelDirectionPick() {
        if let id = pendingDirectionRecordID {
            HistoryManager.shared.removeRecord(id: id)
        }
        pendingDirectionRecordID = nil
        pendingDirectionText = nil
        pendingPhoto = nil
        pendingRawPhoto = nil
        captureForThumbOnly = false
        scanThumb = nil
        successMessage = ""
        withAnimation {
            showDirectionPicker = false
            showSuccess = false
        }
        scannerController?.resetScan()
        resetScanFlag = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - 照片拍摄完成，显示预览
    private func handlePhotoCaptured(image: UIImage) {
        scanThumb = image
        pendingRawPhoto = scannerController?.lastProcessedJPEG
        // 只为展示拍的一张：不弹预览
        if captureForThumbOnly {
            captureForThumbOnly = false
            return
        }
        // 还没选入库/出库：先弹出选择，选完再显示预览
        if pendingDirectionRecordID != nil {
            pendingPhoto = image
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation {
                showSuccess = false
                showDirectionPicker = true
            }
            return
        }
        showPreviewPhoto(image)
    }

    /// 进入照片预览
    private func showPreviewPhoto(_ image: UIImage) {
        previewImage = image
        // 预览期间暂停取景，省电降温；关闭预览时通过 resetScan 恢复
        scannerController?.pauseCapture()
        withAnimation {
            showSuccess = false
            showPreview = true
        }
    }

    // MARK: - 拍照失败：恢复界面并允许重新扫描，避免死锁
    private func handlePhotoCaptureFailed(_ message: String) {
        // 只为展示拍的一张失败：静默忽略，不打断识别流程
        if captureForThumbOnly {
            captureForThumbOnly = false
            return
        }
        withAnimation {
            showSuccess = false
        }
        // 拍照失败不能让入库/出库选择丢在路上
        if pendingDirectionRecordID != nil {
            pendingPhoto = nil
            pendingRawPhoto = nil
            withAnimation { showDirectionPicker = true }
        }
        showError(message: message)
        resetScanFlag = true
    }

    // MARK: - 保存预览照片
    private func savePreviewPhoto(image: UIImage) {
        isSavingPhoto = true

        PHPhotoLibrary.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    isSavingPhoto = false
                    errorMessage = "没有相册写入权限"
                    showError = true
                    return
                }

                // 按“照片清晰度”档位对应的 JPEG 质量写文件后再入库，
                // 这样档位不仅影响分辨率，也真正控制了最终文件的体积（原先直接写 UIImage，质量参数被忽略）
                let jpegData = image.jpegData(compressionQuality: SettingsManager.shared.photoQuality.jpegQuality)
                var tempURL: URL?
                if let data = jpegData {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("QRScanner-\(UUID().uuidString).jpg")
                    if (try? data.write(to: url)) != nil {
                        tempURL = url
                    }
                }

                PHPhotoLibrary.shared().performChanges({
                    if let url = tempURL {
                        _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                    } else {
                        _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                }) { success, error in
                    if let url = tempURL {
                        try? FileManager.default.removeItem(at: url)
                    }
                    DispatchQueue.main.async {
                        isSavingPhoto = false
                        if success {
                            dismissPreview()
                        } else if let error = error {
                            errorMessage = "保存失败: \(error.localizedDescription)"
                            showError = true
                        }
                    }
                }
            }
        }
    }

    // MARK: - 关闭预览，恢复扫描
    private func dismissPreview() {
        withAnimation {
            showPreview = false
            previewImage = nil
        showFullPhoto = false
        fullPhotoImage = nil
        }
        resetScanFlag = true
    }

    // MARK: - 手动拍照（无需扫码，直接拍摄水印照片）
    private func capturePhotoManually() {
        guard let controller = scannerController else { return }

        // 触感反馈
        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()

        // 拍照期间暂停扫码识别（相机保持运行），预览关闭后由 resetScan 恢复
        controller.pauseScanning()
        controller.capturePhoto(playSound: settings.playShutterSound, watermarkContent: nil)
    }

    // MARK: - 手电筒
    private func toggleTorch() {
        guard let controller = scannerController else { return }
        // 状态翻转完全由 setTorch 的结果和通知驱动，避免与实际状态不一致
        let success = controller.setTorch(on: !isTorchOn)
        if !success {
            showError(message: "当前设备不支持手电筒")
        }
    }

    private func processImage(_ image: UIImage) {
        guard let cgImage = image.cgImage else {
            showError(message: "无法读取图片")
            return
        }

        let request = VNDetectBarcodesRequest()
        request.symbologies = [
            .qr, .ean8, .ean13, .upce, .code39, .code93, .code128,
            .pdf417, .aztec, .i2of5, .itf14, .dataMatrix
        ]
        // 与相机端的码制列表对齐：iOS 15+ 补充 GS1 DataBar 三种
        if #available(iOS 15.0, *) {
            request.symbologies.append(contentsOf: [.gs1DataBar, .gs1DataBarLimited, .gs1DataBarExpanded])
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([request])
                DispatchQueue.main.async {
                    let observations = (request.results ?? [])
                        .filter { $0.payloadStringValue != nil }
                    // 一张图可能有多处码（货架、包装照常见）：优先取识别框面积最大的那个，
                    // 面积相同再看置信度。相比原先直接取 results.first，能避开角落的小码和误检
                    let best = observations.max { lhs, rhs in
                        let lhsArea = lhs.boundingBox.width * lhs.boundingBox.height
                        let rhsArea = rhs.boundingBox.width * rhs.boundingBox.height
                        if lhsArea == rhsArea { return lhs.confidence < rhs.confidence }
                        return lhsArea < rhsArea
                    }

                    if let result = best, let payload = result.payloadStringValue {
                        let symbology = self.visionSymbologyName(result.symbology)
                        self.handleScanResult(result: payload, symbology: symbology, source: .photoLibrary)
                    } else {
                        self.recognizeVIN(image: image, source: .photoLibrary)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.showError(message: "识别失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func visionSymbologyName(_ symbology: VNBarcodeSymbology) -> String {
        // 与相机端 symbologyName 保持一致：iOS 15+ 的 GS1 DataBar 系列
        if #available(iOS 15.0, *) {
            switch symbology {
            case .gs1DataBar: return "GS1 DataBar"
            case .gs1DataBarLimited: return "GS1 DataBar Limited"
            case .gs1DataBarExpanded: return "GS1 DataBar Expanded"
            default: break
            }
        }
        switch symbology {
        case .qr: return "QR Code"
        case .aztec: return "Aztec"
        case .pdf417: return "PDF417"
        case .dataMatrix: return "Data Matrix"
        case .ean8: return "EAN-8"
        case .ean13: return "EAN-13"
        case .upce: return "UPC-E"
        case .code39: return "Code 39"
        case .code93: return "Code 93"
        case .code128: return "Code 128"
        case .i2of5: return "Interleaved 2 of 5"
        case .itf14: return "ITF14"
        default: return "未知"
        }
    }

    // MARK: - 车架号（钢印 / 铭牌）识别
    private func recognizeVIN(image: UIImage, source: ScanRecord.ScanSource) {
        VINOCR.recognizeVin(in: image) { vin in
            guard let vin else {
                self.showError(message: source == .camera
                               ? "没识别到车架号，靠近一点、避开反光再试"
                               : "图片里没找到车架号，换一张正对钢印的照片")
                self.scannerController?.resetScan()
                return
            }
            self.handleVINRecognized(vin: vin, image: image, source: source)
        }
    }

    private func handleVINRecognized(vin: String, image: UIImage?, source: ScanRecord.ScanSource) {
        let normalized = ScanRecord.vinInText(vin) ?? vin
        scanThumb = image

        if HistoryManager.shared.hasRecentRecord(content: normalized, within: 5) {
            UIPasteboard.general.string = normalized
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            showError(message: "刚记录过，未重复添加（已复制到剪贴板）")
            scannerController?.resetScan()
            return
        }

        let recordID = HistoryManager.shared.addRecord(
            content: normalized,
            source: source,
            symbology: "车架号·钢印OCR",
            direction: nil
        )
        UIPasteboard.general.string = normalized
        successMessage = normalized
        lastScanSource = source
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        if source == .camera {
            // 已经拍到照片，直接进出入库选择，不再另拍一张
            pendingDirectionRecordID = recordID
            pendingDirectionText = normalized
            withAnimation { showDirectionPicker = true }
        } else {
            withAnimation { showSuccess = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation { self.showSuccess = false }
                self.resetScanFlag = true
            }
        }
    }

    private func showError(message: String) {
        errorMessage = message
        showError = true
    }
}

// MARK: - 照片预览弹窗
struct PhotoPreviewView: View {
    let image: UIImage
    let content: String
    let isSaving: Bool
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶部标题栏
                HStack {
                    Text("照片预览")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

                // 照片
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .cornerRadius(12)
                    .padding(.horizontal, 16)

                // 二维码内容
                Text(content)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)

                Spacer()

                // 底部按钮
                HStack(spacing: 20) {
                    Button(action: onCancel) {
                        Text("重新扫描")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Color.gray.opacity(0.3))
                            .cornerRadius(12)
                    }

                    Button(action: onSave) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.8)
                            }
                            Text(isSaving ? "保存中..." : "保存到相册")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.blue)
                        .cornerRadius(12)
                    }
                    .disabled(isSaving)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
        }
    }
}

// MARK: - 设置页外观（跟随系统 / 浅色 / 深色）
enum SettingsAppearance: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - 液态玻璃外观组件（设置页专用）
/// 明暗两套配色：浅色下用深墨字 + 白色高光边，深色下用白字 + 白色透光边
enum GlassTone {
    static func base(_ dark: Bool) -> Color {
        dark ? Color(red: 0.035, green: 0.035, blue: 0.045)
             : Color(red: 0.965, green: 0.965, blue: 0.975)
    }

    static func title(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.95)
             : Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.94)
    }

    static func subtitle(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.55)
             : Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.56)
    }

    static func sectionTitle(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.50)
             : Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.46)
    }

    static func footnote(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.42)
             : Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.46)
    }

    static func hairline(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    static func chevron(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.35) : Color.black.opacity(0.26)
    }

    static func accent(_ dark: Bool) -> Color {
        dark ? Color(red: 0.42, green: 0.66, blue: 1.0)
             : Color(red: 0.10, green: 0.42, blue: 0.95)
    }
}

/// 玻璃底：底色 + 三团柔光，营造液态玻璃的透光感
struct GlassBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        // 用径向渐变换掉大半径 blur：观感一致，但不再每帧做高斯模糊
        ZStack {
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.055, green: 0.055, blue: 0.065),
                       Color(red: 0.015, green: 0.015, blue: 0.022)]
                    : [Color(red: 0.972, green: 0.972, blue: 0.980),
                       Color(red: 0.925, green: 0.928, blue: 0.945)],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    Color(red: 0.36, green: 0.55, blue: 1.0).opacity(dark ? 0.16 : 0.10),
                    Color(red: 0.36, green: 0.55, blue: 1.0).opacity(0)
                ],
                center: .center,
                startRadius: 0,
                endRadius: 210
            )
            .frame(width: 420, height: 420)
            .offset(x: -130, y: -320)

            RadialGradient(
                colors: [
                    Color(red: 0.62, green: 0.38, blue: 0.98).opacity(dark ? 0.12 : 0.07),
                    Color(red: 0.62, green: 0.38, blue: 0.98).opacity(0)
                ],
                center: .center,
                startRadius: 0,
                endRadius: 190
            )
            .frame(width: 380, height: 380)
            .offset(x: 170, y: 250)
        }
        .ignoresSafeArea()
    }
}

/// 玻璃卡：iOS 26 起用原生 glassEffect，其余系统用磨砂材质 + 高光边
struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme

    var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private var dark: Bool { scheme == .dark }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
    }

    private var faceColors: [Color] {
        dark ? [Color.white.opacity(0.10), Color.white.opacity(0.015)]
             : [Color.white.opacity(0.78), Color.white.opacity(0.40)]
    }

    private var edgeColors: [Color] {
        dark ? [Color.white.opacity(0.30), Color.white.opacity(0.04)]
             : [Color.white.opacity(0.95), Color.black.opacity(0.05)]
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 16)
            .background { surface }
            .overlay(alignment: .bottom) { bottomShade }
            .overlay { rim }
    }

    /// 底部一层极淡的暗部，替代实时投影（投影在滚动时开销很大）
    private var bottomShade: some View {
        LinearGradient(
            colors: [Color.clear, Color.black.opacity(dark ? 0.22 : 0.035)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 10)
        .clipShape(
            UnevenRoundedRectangle(
                bottomLeadingRadius: 28,
                bottomTrailingRadius: 28,
                style: .continuous
            )
        )
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var surface: some View {
        if #available(iOS 26.0, *) {
            shape
                .fill(Color.white.opacity(dark ? 0.02 : 0.10))
                .glassEffect(.regular, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay(
                    shape.fill(
                        LinearGradient(colors: faceColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                )
        }
    }

    private var rim: some View {
        shape
            .strokeBorder(
                LinearGradient(colors: edgeColors, startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.9
            )
            .allowsHitTesting(false)
    }
}

/// 行首图标底座
struct GlassIconBadge: View {
    var systemName: String
    var tint: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.97))
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.95), tint.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.white.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: tint.opacity(0.18), radius: 2, x: 0, y: 1)
    }
}

/// 玻璃行（图标 + 标题 + 说明 + 尾部内容）
struct GlassRow<Trailing: View>: View {
    @Environment(\.colorScheme) private var scheme

    var icon: String
    var tint: Color
    var title: String
    var subtitle: String?
    var trailing: Trailing

    init(icon: String,
         tint: Color,
         title: String,
         subtitle: String? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    private var dark: Bool { scheme == .dark }

    var body: some View {
        HStack(spacing: 13) {
            GlassIconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16.5, weight: .regular))
                    .foregroundStyle(GlassTone.title(dark))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(GlassTone.subtitle(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

extension GlassRow where Trailing == EmptyView {
    init(icon: String, tint: Color, title: String, subtitle: String? = nil) {
        self.init(icon: icon, tint: tint, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// 玻璃开关行
struct GlassToggleRow: View {
    @Environment(\.colorScheme) private var scheme

    var icon: String
    var tint: Color
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    private var dark: Bool { scheme == .dark }

    var body: some View {
        HStack(spacing: 13) {
            GlassIconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16.5, weight: .regular))
                    .foregroundStyle(GlassTone.title(dark))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(GlassTone.subtitle(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Color(red: 0.36, green: 0.62, blue: 1.0))
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct GlassChevron: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(GlassTone.chevron(scheme == .dark))
    }
}

struct GlassDivider: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle()
            .fill(GlassTone.hairline(scheme == .dark))
            .frame(height: 0.6)
            .padding(.leading, 59)
    }
}

/// 分区：小标题 + 玻璃卡 + 脚注
struct GlassSection<Content: View>: View {
    @Environment(\.colorScheme) private var scheme

    var title: String
    var footer: String?
    var content: Content

    init(title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GlassTone.sectionTitle(dark))
                .padding(.leading, 20)

            GlassCard { content }

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 12))
                    .foregroundStyle(GlassTone.footnote(dark))
                    .lineSpacing(2.5)
                    .padding(.horizontal, 20)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 选中标记
struct GlassCheckmark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(GlassTone.accent(scheme == .dark))
    }
}

// MARK: - 设置页面
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared
    @State private var showHistory = false
    @ObservedObject private var historyManager = HistoryManager.shared
    @Environment(\.colorScheme) private var scheme
    /// 背景外观：跟随系统 / 浅色 / 深色
    @AppStorage("settings_appearance") private var appearanceRaw: String = SettingsAppearance.system.rawValue

    private var appearance: SettingsAppearance {
        SettingsAppearance(rawValue: appearanceRaw) ?? .system
    }

    private var dark: Bool { scheme == .dark }

    var body: some View {
        NavigationStack {
            ZStack {
                GlassBackdrop()
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 24) {
                        headerCard
                        appearanceSection
                        ruleSection
                        scannerLookSection
                        cameraSection
                        watermarkSection
                        recordSection
                        aboutSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(GlassTone.title(dark))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.ultraThinMaterial))
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        Color.white.opacity(dark ? 0.20 : 0.75),
                                        lineWidth: 0.8
                                    )
                                    .allowsHitTesting(false)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(isPresented: $showHistory) {
                HistoryView()
            }
        }
        .preferredColorScheme(appearance.colorScheme)
        // 设置改动也纳入自动备份（此前只有扫码记录变化才触发）
        .onChange(of: settingsBackupSignature) { _, _ in
            CloudBackupManager.shared.autoBackup()
        }
    }

    private var settingsBackupSignature: [String: String] {
        settings.exportForBackup()
    }

    // MARK: 顶部标题卡
    private var headerCard: some View {
        GlassCard {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.32, green: 0.56, blue: 1.0),
                                    Color(red: 0.55, green: 0.34, blue: 0.96)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "viewfinder")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 56, height: 56)
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
                )
                .shadow(color: Color(red: 0.36, green: 0.50, blue: 1.0).opacity(0.25), radius: 6, x: 0, y: 3)

                VStack(alignment: .leading, spacing: 4) {
                    Text("扫码识别")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(GlassTone.title(dark))
                    Text(appVersionText)
                        .font(.system(size: 12))
                        .foregroundStyle(GlassTone.subtitle(dark))
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: 外观
    private var appearanceSection: some View {
        GlassSection(
            title: "外观",
            footer: "跟随系统时，设置页随 iPhone 的浅色 / 深色模式自动切换；手动选择后固定使用该外观。"
        ) {
            HStack(spacing: 12) {
                GlassIconBadge(
                    systemName: "circle.lefthalf.filled",
                    tint: Color(red: 0.38, green: 0.50, blue: 0.86)
                )
                Text("背景模式")
                    .font(.system(size: 16.5, weight: .regular))
                    .foregroundStyle(GlassTone.title(dark))
                Spacer(minLength: 8)
                Picker("", selection: $appearanceRaw) {
                    ForEach(SettingsAppearance.allCases) { item in
                        Text(item.rawValue).tag(item.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 196)
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: 识别规则
    private var ruleSection: some View {
        GlassSection(
            title: "识别规则",
            footer: "关闭后只识别以 L 开头的 17 位车架号，其他码静默忽略，不弹结果、不自动拍照。"
        ) {
            GlassToggleRow(
                icon: "qrcode.viewfinder",
                tint: Color(red: 0.20, green: 0.74, blue: 0.44),
                title: "识别任意二维码",
                subtitle: settings.recognizeAnyCode ? "二维码、条形码都识别" : "仅识别 L 开头 17 位车架号",
                isOn: $settings.recognizeAnyCode
            )
        }
    }

    // MARK: 扫描界面外观
    private var scannerLookSection: some View {
        GlassSection(
            title: "扫描界面",
            footer: "只影响取景框外那层玻璃的浓淡；取景框内的画面始终清晰，识别范围不受影响。"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("框外玻璃透明度")
                        .font(.system(size: 16.5, weight: .regular))
                        .foregroundStyle(GlassTone.title(dark))
                    Spacer()
                    Text("\(Int((settings.scanGlassTransparency * 100).rounded()))%")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlassTone.subtitle(dark))
                        .monospacedDigit()
                }
                Slider(value: $settings.scanGlassTransparency, in: 0...1, step: 0.05)
                    .tint(GlassTone.accent(dark))
                HStack {
                    Text("浓（默认）")
                    Spacer()
                    Text("完全透明")
                }
                .font(.system(size: 11))
                .foregroundStyle(GlassTone.footnote(dark))
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: 拍照设置
    private var cameraSection: some View {
        GlassSection(title: "拍照设置", footer: "照片清晰度越高，单张体积越大；清晰度不影响扫码速度。") {
            GlassToggleRow(
                icon: "camera.fill",
                tint: Color(red: 0.24, green: 0.56, blue: 1.0),
                title: "扫描后拍照预览",
                subtitle: "识别成功即拍照，手动保存",
                isOn: $settings.autoSavePhoto
            )
            GlassDivider()
            GlassToggleRow(
                icon: "speaker.wave.2.fill",
                tint: Color(red: 0.95, green: 0.58, blue: 0.18),
                title: "快门声音",
                subtitle: "拍照时播放快门音效",
                isOn: $settings.playShutterSound
            )
            GlassDivider()
            NavigationLink {
                PhotoQualitySelectionView()
            } label: {
                GlassRow(
                    icon: "photo.on.rectangle.angled",
                    tint: Color(red: 0.20, green: 0.74, blue: 0.48),
                    title: "照片清晰度",
                    subtitle: photoQualityShort
                ) {
                    GlassChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 水印设置
    private var watermarkSection: some View {
        GlassSection(title: "水印设置", footer: "水印在保存照片时绘制，不影响原始识别结果。") {
            NavigationLink {
                WatermarkFontSizeSelectionView()
            } label: {
                GlassRow(
                    icon: "textformat.size",
                    tint: Color(red: 0.62, green: 0.42, blue: 0.98),
                    title: "水印文字大小",
                    subtitle: "\(settings.watermarkFontSize.rawValue)字号 · 缩放 ×\(String(format: "%.2f", settings.watermarkFontScale))"
                ) {
                    GlassChevron()
                }
            }
            .buttonStyle(.plain)

            GlassDivider()

            NavigationLink {
                WatermarkColorSelectionView()
            } label: {
                GlassRow(
                    icon: "paintpalette.fill",
                    tint: Color(red: 0.94, green: 0.38, blue: 0.60),
                    title: "水印文字颜色",
                    subtitle: watermarkColorShort
                ) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color(uiColor: settings.resolvedWatermarkColor))
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(Color.primary.opacity(0.22), lineWidth: 1))
                        GlassChevron()
                    }
                }
            }
            .buttonStyle(.plain)

            GlassDivider()

            GlassToggleRow(
                icon: "location.fill",
                tint: Color(red: 0.94, green: 0.34, blue: 0.34),
                title: "水印显示位置信息",
                subtitle: "在照片水印中附加当前位置，需定位权限",
                isOn: $settings.showLocationInWatermark
            )
        }
    }

    // MARK: 扫描记录
    private var recordSection: some View {
        GlassSection(title: "扫描记录", footer: nil) {
            Button {
                showHistory = true
            } label: {
                GlassRow(
                    icon: "clock.arrow.circlepath",
                    tint: Color(red: 0.26, green: 0.58, blue: 1.0),
                    title: "历史记录",
                    subtitle: historySummary
                ) {
                    GlassChevron()
                }
            }
            .buttonStyle(.plain)

            GlassDivider()

            NavigationLink {
                DataExportView()
            } label: {
                GlassRow(
                    icon: "internaldrive",
                    tint: Color(red: 0.16, green: 0.72, blue: 0.70),
                    title: "数据",
                    subtitle: "导入导出与备份，共 \(historyManager.records.count) 条记录"
                ) {
                    GlassChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 关于
    private var aboutSection: some View {
        GlassSection(title: "关于", footer: nil) {
            GlassRow(
                icon: "number",
                tint: Color(red: 0.42, green: 0.50, blue: 0.62),
                title: "版本"
            ) {
                Text(appVersionText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GlassTone.subtitle(dark))
            }

            GlassDivider()

            GlassRow(
                icon: "person.fill",
                tint: Color(red: 0.42, green: 0.50, blue: 0.62),
                title: "作者"
            ) {
                Text("史冬亮")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GlassTone.subtitle(dark))
            }

            GlassDivider()

            Button {
                if let url = URL(string: "mailto:36882323@qq.com") {
                    UIApplication.shared.open(url)
                }
            } label: {
                GlassRow(
                    icon: "envelope.fill",
                    tint: Color(red: 0.30, green: 0.56, blue: 1.0),
                    title: "邮箱"
                ) {
                    HStack(spacing: 8) {
                        Text("36882323@qq.com")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GlassTone.subtitle(dark))
                        GlassChevron()
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 文案
    private var appVersionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return b.isEmpty ? "版本 \(v)" : "版本 \(v)（\(b)）"
    }

    private var photoQualityShort: String {
        let full = settings.photoQuality.description
        return full.components(separatedBy: "，").first ?? full
    }

    private var watermarkColorShort: String {
        if settings.watermarkCustomColorHex != nil { return "自定义颜色" }
        return settings.watermarkColor.rawValue
    }

    private var historySummary: String {
        let n = historyManager.records.count
        return n == 0 ? "暂无记录，可搜索、复制、删除" : "共 \(n) 条，可搜索、复制、删除"
    }
}

// MARK: - 照片清晰度选择页面
struct PhotoQualitySelectionView: View {
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        ZStack {
            GlassBackdrop()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    GlassSection(
                        title: "清晰度档位",
                        footer: "档位越高，单张照片越大、细节越多；不影响扫码识别速度。"
                    ) {
                        ForEach(SettingsManager.PhotoQuality.allCases) { quality in
                            if quality.id != SettingsManager.PhotoQuality.allCases.first?.id { GlassDivider() }
                            Button {
                                settings.photoQuality = quality
                            } label: {
                                GlassRow(
                                    icon: iconName(for: quality),
                                    tint: tintColor(for: quality),
                                    title: "\(quality.rawValue)清晰度",
                                    subtitle: quality.description
                                ) {
                                    if settings.photoQuality == quality {
                                        GlassCheckmark()
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("照片清晰度")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func iconName(for quality: SettingsManager.PhotoQuality) -> String {
        switch quality {
        case .low: return "photo"
        case .medium: return "photo.fill"
        case .high: return "camera.aperture"
        case .photo: return "sparkles"
        }
    }

    private func tintColor(for quality: SettingsManager.PhotoQuality) -> Color {
        switch quality {
        case .low: return Color(red: 0.45, green: 0.52, blue: 0.62)
        case .medium: return Color(red: 0.24, green: 0.58, blue: 1.0)
        case .high: return Color(red: 0.28, green: 0.72, blue: 0.62)
        case .photo: return Color(red: 0.62, green: 0.42, blue: 0.96)
        }
    }
}

// MARK: - 水印文字大小选择页面
struct WatermarkFontSizeSelectionView: View {
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        ZStack {
            GlassBackdrop()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    presetSection
                    scaleSection
                    previewSection
                    resetCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("水印文字大小")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var presetSection: some View {
        GlassSection(title: "预设档位", footer: "选项字号即为实际水印字号，可直接对比。") {
            ForEach(SettingsManager.WatermarkFontSize.allCases) { size in
                if size.id != SettingsManager.WatermarkFontSize.allCases.first?.id { GlassDivider() }
                Button {
                    settings.watermarkFontSize = size
                } label: {
                    HStack(spacing: 12) {
                        GlassIconBadge(systemName: "textformat", tint: Color(red: 0.62, green: 0.42, blue: 0.98))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(size.rawValue)字号")
                                .font(.system(size: previewFontSize(for: size), weight: .semibold))
                                .foregroundStyle(GlassTone.title(dark))
                            Text(size.description)
                                .font(.system(size: 12))
                                .foregroundStyle(GlassTone.subtitle(dark))
                        }
                        Spacer(minLength: 6)
                        if settings.watermarkFontSize == size {
                            GlassCheckmark()
                        }
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var scaleSection: some View {
        GlassSection(title: "精细调节", footer: "在所选档位基础上整体缩放，水印背景框会跟着文字一起放大或缩小。") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("字号倍率")
                        .font(.system(size: 16.5, weight: .regular))
                        .foregroundStyle(GlassTone.title(dark))
                    Spacer()
                    Text(String(format: "×%.2f", settings.watermarkFontScale))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlassTone.subtitle(dark))
                        .monospacedDigit()
                }
                Slider(value: $settings.watermarkFontScale, in: 0.6...2.0, step: 0.05)
                HStack {
                    Text("更小")
                    Spacer()
                    Text("默认 ×1.00")
                    Spacer()
                    Text("更大")
                }
                .font(.system(size: 11))
                .foregroundStyle(GlassTone.footnote(dark))
            }
            .padding(.vertical, 12)
        }
    }

    private var previewSection: some View {
        GlassSection(title: "效果预览", footer: nil) {
            WatermarkPreview()
                .padding(.vertical, 12)
        }
    }

    private var resetCard: some View {
        GlassCard {
            Button {
                settings.watermarkFontSize = .medium
                settings.watermarkFontScale = 1.0
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                    Text("恢复默认（中号 · ×1.00）")
                        .font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(GlassTone.accent(dark))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func previewFontSize(for size: SettingsManager.WatermarkFontSize) -> CGFloat {
        switch size {
        case .small: return 14
        case .medium: return 17
        case .large: return 20
        }
    }
}

// MARK: - 水印文字颜色选择页面
struct WatermarkColorSelectionView: View {
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        ZStack {
            GlassBackdrop()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    presetSection
                    customSection
                    previewSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("水印文字颜色")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var presetSection: some View {
        GlassSection(title: "预设颜色", footer: nil) {
            ForEach(SettingsManager.WatermarkColor.allCases) { color in
                if color.id != SettingsManager.WatermarkColor.allCases.first?.id { GlassDivider() }
                Button {
                    settings.watermarkColor = color
                    settings.watermarkCustomColorHex = nil
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(Color(uiColor: color.uiColor))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(GlassTone.chevron(dark), lineWidth: 1))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(color.rawValue)
                                .font(.system(size: 16.5, weight: .regular))
                                .foregroundStyle(GlassTone.title(dark))
                            Text(color.description)
                                .font(.system(size: 12))
                                .foregroundStyle(GlassTone.subtitle(dark))
                        }
                        Spacer(minLength: 6)
                        if settings.watermarkCustomColorHex == nil && settings.watermarkColor == color {
                            GlassCheckmark()
                        }
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var customSection: some View {
        GlassSection(title: "自定义颜色", footer: "选好任意颜色后水印立即生效；点按上方任一预设即可恢复。") {
            VStack(spacing: 0) {
                ColorPicker(selection: customColorBinding, supportsOpacity: false) {
                    Text("选择水印颜色")
                        .font(.system(size: 16.5, weight: .regular))
                        .foregroundStyle(GlassTone.title(dark))
                }
                .padding(.vertical, 12)

                if settings.watermarkCustomColorHex != nil {
                    GlassDivider()
                    Button {
                        settings.watermarkCustomColorHex = nil
                    } label: {
                        Text("恢复为预设颜色")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(GlassTone.accent(dark))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var previewSection: some View {
        GlassSection(title: "效果预览", footer: nil) {
            WatermarkPreview()
                .padding(.vertical, 12)
        }
    }

    /// ColorPicker 需要 Color 绑定，这里与存储的 16 进制互相转换
    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(uiColor: SettingsManager.shared.resolvedWatermarkColor) },
            set: { newValue in
                settings.watermarkCustomColorHex = UIColor(newValue).hexRGBString
            }
        )
    }
}

// MARK: - 水印效果预览（模拟照片上的水印条）
struct WatermarkPreview: View {
    @ObservedObject private var settings = SettingsManager.shared

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(white: 0.42), Color(white: 0.16)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 4) {
                Text("2026-11-22 10:30:00")
                    .font(.system(size: 16 * CGFloat(settings.watermarkFontScale), weight: .semibold))
                Text("https://example.com/product/12345")
                    .font(.system(size: 13 * CGFloat(settings.watermarkFontScale), weight: .medium))
                    .opacity(0.9)
            }
            .foregroundColor(Color(uiColor: settings.resolvedWatermarkColor))
            .shadow(color: .black.opacity(0.8), radius: 1)
            .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black.opacity(0.55))
            )
            .padding(12)
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.vertical, 4)
    }
}

// MARK: - 扫描器包装视图
struct ScannerWrapperView: UIViewControllerRepresentable {
    var onScan: (String, String) -> Void
    var onPhotoCaptured: ((UIImage) -> Void)?
    var onPhotoCaptureFailed: ((String) -> Void)?
    @Binding var resetFlag: Bool
    @Binding var controller: QRScannerViewController?
    /// 镜头列表（0.5x / 1x / 3x…）、当前选中档位
    @Binding var lensTitles: [String]
    @Binding var selectedLensIndex: Int
    /// 微距开关 / 对焦方式 / 手动焦距（微距会改动这三项，由控制器同步回来）
    @Binding var isMacroOn: Bool
    @Binding var manualFocusOn: Bool
    @Binding var focusPosition: Double
    /// 取景框（视图坐标），相机层据此只在框内识别
    @Binding var scanRegion: CGRect
    var onZoomChanged: ((CGFloat) -> Void)?

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onScan = onScan
        vc.onPhotoCaptured = onPhotoCaptured
        vc.onPhotoCaptureFailed = onPhotoCaptureFailed
        vc.onLensesChanged = { titles, index in
            lensTitles = titles
            selectedLensIndex = index
        }
        vc.onZoomChanged = { value in
            onZoomChanged?(value)
        }
        vc.onMacroStateChanged = { macro, manual, pos in
            isMacroOn = macro
            manualFocusOn = manual
            focusPosition = Double(pos)
        }
        DispatchQueue.main.async {
            controller = vc
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {
        uiViewController.recognizeAnyCode = SettingsManager.shared.recognizeAnyCode
        if !scanRegion.isEmpty { uiViewController.setScanRegion(scanRegion) }
        uiViewController.onScan = onScan
        uiViewController.onPhotoCaptured = onPhotoCaptured
        uiViewController.onPhotoCaptureFailed = onPhotoCaptureFailed
        uiViewController.onZoomChanged = { value in
            onZoomChanged?(value)
        }
        if resetFlag {
            uiViewController.resetScan()
            DispatchQueue.main.async {
                resetFlag = false
            }
        }
    }
}

// MARK: - 动态扫描线（上下往返移动）
struct ScanLineOverlay: View {
    /// 扫描线只在取景框内往返
    var region: CGRect
    var screenWidth: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            // 0..1 往返，2 秒一轮；由时间驱动，避免 withAnimation 在部分系统上不启动
            let phase = (sin(t * Double.pi) + 1) / 2
            let top = region.minY + 10
            let bottom = region.maxY - 10
            // 扫描线长度与取景框同宽：两端不超出框边
            ScanLine(barWidth: region.width)
                .position(
                    x: region.midX,
                    y: top + (bottom - top) * phase
                )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 取景框四角
// MARK: - 框外磨砂玻璃
struct ScanGlassScrim: View {
    var region: CGRect
    /// 0 = 最浓（默认），1 = 完全透明
    var transparency: Double = 0.4

    /// 把透明度换算成强度系数：默认 0.4 对应原来的观感
    private var strength: Double {
        min(max((1 - transparency) / 0.6, 0), 1.7)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 毛玻璃材质：只保留框外的部分
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(min(strength, 1))
                .mask(ScanHole(region: region).fill(style: FillStyle(eoFill: true)))

            // 再压一层暗色，让框内明显更亮，和系统相机的取景框观感一致
            LinearGradient(
                colors: [
                    Color.black.opacity(min(0.42 * strength, 0.9)),
                    Color.black.opacity(min(0.22 * strength, 0.9)),
                    Color.black.opacity(min(0.46 * strength, 0.9))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .mask(ScanHole(region: region).fill(style: FillStyle(eoFill: true)))

            // 框边一圈柔光，玻璃与取景框的过渡
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
                .frame(width: region.width, height: region.height)
                .shadow(color: Color.black.opacity(0.35), radius: 10)
                .offset(x: region.minX, y: region.minY)
        }
        .allowsHitTesting(false)
    }
}

/// 全屏矩形挖掉取景框（偶奇填充）
struct ScanHole: Shape {
    var region: CGRect
    var cornerRadius: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        guard region.width > 2, region.height > 2 else { return path }
        path.addRoundedRect(in: region, cornerSize: CGSize(width: cornerRadius, height: cornerRadius))
        return path
    }
}

struct ScanFrameOverlay: View {
    var region: CGRect

    var body: some View {
        Canvas { ctx, _ in
            guard region.width > 2, region.height > 2 else { return }
            // 四角加粗的 L 形角标
            let arm: CGFloat = min(28, min(region.width, region.height) * 0.12)
            var corners = Path()
            // 左上
            corners.move(to: CGPoint(x: region.minX, y: region.minY + arm))
            corners.addLine(to: CGPoint(x: region.minX, y: region.minY + 8))
            corners.addQuadCurve(to: CGPoint(x: region.minX + 8, y: region.minY),
                                 control: CGPoint(x: region.minX, y: region.minY))
            corners.addLine(to: CGPoint(x: region.minX + arm, y: region.minY))
            // 右上
            corners.move(to: CGPoint(x: region.maxX - arm, y: region.minY))
            corners.addLine(to: CGPoint(x: region.maxX - 8, y: region.minY))
            corners.addQuadCurve(to: CGPoint(x: region.maxX, y: region.minY + 8),
                                 control: CGPoint(x: region.maxX, y: region.minY))
            corners.addLine(to: CGPoint(x: region.maxX, y: region.minY + arm))
            // 左下
            corners.move(to: CGPoint(x: region.minX, y: region.maxY - arm))
            corners.addLine(to: CGPoint(x: region.minX, y: region.maxY - 8))
            corners.addQuadCurve(to: CGPoint(x: region.minX + 8, y: region.maxY),
                                 control: CGPoint(x: region.minX, y: region.maxY))
            corners.addLine(to: CGPoint(x: region.minX + arm, y: region.maxY))
            // 右下
            corners.move(to: CGPoint(x: region.maxX - arm, y: region.maxY))
            corners.addLine(to: CGPoint(x: region.maxX - 8, y: region.maxY))
            corners.addQuadCurve(to: CGPoint(x: region.maxX, y: region.maxY - 8),
                                 control: CGPoint(x: region.maxX, y: region.maxY))
            corners.addLine(to: CGPoint(x: region.maxX, y: region.maxY - arm))

            ctx.stroke(corners, with: .color(.white.opacity(0.92)),
                       style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 扫描线
struct ScanLine: View {
    let barWidth: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(
                LinearGradient(
                    colors: [
                        Color.green.opacity(0),
                        Color.green.opacity(0.9),
                        Color.green.opacity(0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: barWidth, height: 2)
            .shadow(color: .green.opacity(0.8), radius: 6, x: 0, y: 0)
    }
}


// MARK: - 照片全屏查看
private struct FullPhotoView: View {
    let image: UIImage
    let onClose: () -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.opacity(0.97).ignoresSafeArea()

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .offset(offset)
                .gesture(MagnifyGesture()
                    .onChanged { value in
                        scale = min(max(lastScale * value.magnification, 1), 5)
                    }
                    .onEnded { _ in
                        lastScale = scale
                        if scale <= 1.01 {
                            withAnimation(.easeOut(duration: 0.15)) { offset = .zero }
                            lastOffset = .zero
                        }
                    }
                )
                .simultaneousGesture(DragGesture()
                    .onChanged { value in
                        guard scale > 1 else { return }
                        offset = CGSize(width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height)
                    }
                    .onEnded { _ in lastOffset = offset }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if scale > 1 {
                            scale = 1
                            offset = .zero
                            lastOffset = .zero
                        } else {
                            scale = 2.5
                        }
                        lastScale = scale
                    }
                }

            VStack {
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                Text("双指缩放 · 双击放大 · 上滑关闭")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.45))
                    .padding(.bottom, 28)
            }
        }
        .gesture(DragGesture(minimumDistance: 24)
            .onEnded { value in
                if scale <= 1.01 && value.translation.height > 90 { onClose() }
            }
        )
    }
}

// MARK: - 变焦转盘（对齐系统相机：整块圆盘 + 跟随旋转的刻度与焦段标注）
struct ZoomDialView: View {
    /// 标注档位（升序）：物理镜头 + 2x + 最大数码倍率
    var stops: [CGFloat]
    /// 只给物理镜头准备焦段标注（0.5 → 13MM / 1 → 24MM / 5 → 120MM）
    var mmLabels: [CGFloat: String] = [:]
    var maxZoom: CGFloat
    @Binding var zoom: CGFloat
    var onLive: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void
    var onPick: (CGFloat) -> Void

    @State private var baseNorm: Double?

    private let low: CGFloat = 0.5
    /// 每个对数倍率对应的角度：按系统相机实测约 22°/log，0.5x→25x 约 86°
    private let degPerLog: Double = 22
    /// 细刻度角间距（度）
    private let tickStep: Double = 0.9

    private var spanDeg: Double {
        max(degPerLog * log(Double(max(maxZoom, high) / low)), 24)
    }
    private var high: CGFloat { max(maxZoom, 1) }

    private func norm(_ z: CGFloat) -> Double {
        let l = log(Double(low))
        let h = log(Double(high))
        guard h > l else { return 0.5 }
        let v = (log(Double(min(max(z, low), high))) - l) / (h - l)
        return min(max(v, 0), 1)
    }

    private func zoom(forNorm n: Double) -> CGFloat {
        let l = log(Double(low))
        let h = log(Double(high))
        return CGFloat(exp(l + min(max(n, 0), 1) * (h - l)))
    }

    private func stopLabel(_ z: CGFloat) -> String {
        abs(z - z.rounded()) < 0.05 ? "\(Int(z.rounded()))" : String(format: "%.1f", z)
    }

    var body: some View {
        GeometryReader { geo in
            let width = Double(max(geo.size.width, 1))
            let height = Double(max(geo.size.height, 1))
            // 系统相机：圆盘半径约为屏宽 0.58，弧段盖满整条底边
            let radius = width * 0.58
            let centerY = 8 + 12 + radius
            let center = CGPoint(x: width / 2, y: centerY)
            let half = spanDeg / 2
            let edgeDeg = 74.0

            Canvas { ctx, _ in
                let base = norm(zoom)

                // 圆盘：上半弧 + 铺到画面底部，边缘即刻度所在弧线
                var dome = Path()
                dome.addArc(center: center, radius: radius,
                            startAngle: .degrees(-90 - edgeDeg), endAngle: .degrees(-90 + edgeDeg),
                            clockwise: false)
                dome.addLine(to: CGPoint(x: width + 60, y: height + 60))
                dome.addLine(to: CGPoint(x: -60, y: height + 60))
                dome.closeSubpath()
                ctx.fill(dome, with: .linearGradient(
                    Gradient(colors: [Color(white: 0.16).opacity(0.55), Color(white: 0.09).opacity(0.42)]),
                    startPoint: CGPoint(x: 0, y: centerY - radius),
                    endPoint: CGPoint(x: 0, y: centerY + radius * 0.5)
                ))

                // 弧顶一条细高光，勾出圆盘边缘
                var rim = Path()
                rim.addArc(center: center, radius: radius,
                           startAngle: .degrees(-90 - edgeDeg), endAngle: .degrees(-90 + edgeDeg),
                           clockwise: false)
                ctx.stroke(rim, with: .color(.white.opacity(0.16)),
                           style: StrokeStyle(lineWidth: 1.1, lineCap: .round))

                // 刻度：细刻度等角度分布，每 4 根一根主刻度
                let shift = (base * spanDeg).truncatingRemainder(dividingBy: tickStep)
                let count = Int(ceil((edgeDeg + 4) / tickStep))
                for i in -count...count {
                    let delta = Double(i) * tickStep - shift
                    guard abs(delta) <= edgeDeg else { continue }
                    let rad = (delta - 90) * Double.pi / 180
                    let dx = cos(rad)
                    let dy = sin(rad)
                    let isMajor = i % 4 == 0
                    let len = isMajor ? 11.0 : 5.5
                    let innerR = radius - len
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + dx * innerR, y: center.y + dy * innerR))
                    tick.addLine(to: CGPoint(x: center.x + dx * (radius - 1.5), y: center.y + dy * (radius - 1.5)))
                    ctx.stroke(tick, with: .color(.white.opacity(isMajor ? 0.9 : 0.34)),
                               style: StrokeStyle(lineWidth: isMajor ? 1.9 : 0.85, lineCap: .round))
                }

                // 档位：数字 + 焦段，整体随弧旋转
                for stop in stops {
                    let delta = (norm(stop) - base) * spanDeg
                    guard abs(delta) <= half + 2 else { continue }
                    // 正落在该档位上时，数字让位给中间的黄色当前倍率（和系统相机一致）
                    guard abs(delta) > 2.2 else { continue }
                    let rad = (delta - 90) * Double.pi / 180
                    let r = radius - 46
                    let point = CGPoint(x: center.x + cos(rad) * r, y: center.y + sin(rad) * r)
                    ctx.drawLayer { layer in
                        layer.translateBy(x: point.x, y: point.y)
                        layer.rotate(by: .degrees(delta))
                        layer.draw(
                            Text(stopLabel(stop))
                                .font(.system(size: 16.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.95)),
                            at: CGPoint(x: 0, y: mmLabels[stop] == nil ? 0 : -8)
                        )
                        if let mm = mmLabels[stop] {
                            layer.draw(
                                Text(mm)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.38)),
                                at: CGPoint(x: 0, y: 11)
                            )
                        }
                    }
                }

                // 顶端指针（系统相机那个小黄三角）
                var pointer = Path()
                pointer.move(to: CGPoint(x: center.x - 5.5, y: centerY - radius - 13))
                pointer.addLine(to: CGPoint(x: center.x + 5.5, y: centerY - radius - 13))
                pointer.addLine(to: CGPoint(x: center.x, y: centerY - radius + 1))
                pointer.closeSubpath()
                ctx.fill(pointer, with: .color(.yellow))

                // 当前倍率
                let isInt = abs(zoom - zoom.rounded()) < 0.06
                let current = isInt ? "\(Int(zoom.rounded()))x" : String(format: "%.1fx", zoom)
                ctx.draw(
                    Text(current)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.yellow),
                    at: CGPoint(x: center.x, y: centerY - radius + 40)
                )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if baseNorm == nil { baseNorm = norm(zoom) }
                        guard let base = baseNorm else { return }
                        let moved = Double(value.translation.width)
                        guard abs(moved) > 0.5 else { return }
                        let n = min(max(base - moved / width * 0.9, 0), 1)
                        onLive(zoom(forNorm: n))
                    }
                    .onEnded { value in
                        let moved = abs(value.translation.width) + abs(value.translation.height)
                        baseNorm = nil
                        if moved < 8 {
                            // 点数字直接切档，和系统相机一致
                            let base = norm(zoom)
                            var best: (CGFloat, CGFloat)?
                            for stop in stops {
                                let delta = (norm(stop) - base) * spanDeg
                                let rad = (delta - 90) * Double.pi / 180
                                let r = radius - 46
                                let p = CGPoint(x: center.x + cos(rad) * r, y: center.y + sin(rad) * r)
                                let d = hypot(value.location.x - p.x, value.location.y - p.y)
                                if d < 46, best == nil || d < best!.1 { best = (stop, d) }
                            }
                            if let pick = best?.0 { onPick(pick) }
                        } else {
                            onEnd(zoom)
                        }
                    }
            )
        }
    }
}
