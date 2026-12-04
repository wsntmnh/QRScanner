//
//  LocationManager.swift
//  QRScanner
//
//  功能: 获取当前位置并反解析为地址文字，供拍照水印使用。
//  说明: 首次使用会请求"使用期间"定位权限；只收新鲜、误差小的 fix，
//  准了 10 米以上才重新反解析。
//

import Foundation
import CoreLocation
import UIKit
import Combine

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager()

    /// 最近一次反解析得到的地址文字（如水印开关关闭或未定位则为 nil）
    @Published private(set) var currentAddress: String?

    private let manager: CLLocationManager

    /// 定位授权状态（供界面显示“定位中”还是“未获得权限”）
    @Published private(set) var isAuthorized = false
    /// 最近一次 fix 的误差半径（米），界面显示“精度 ±X 米”用
    @Published private(set) var currentAccuracy: CLLocationAccuracy?
    /// 最近一次够准的 fix 的坐标（误差 ≤100 米才更新），地点搜索以它为中心
    @Published private(set) var currentCoordinate: CLLocationCoordinate2D?
    /// 当前市区，如“南京市江宁区”（取自最近一次反解析的地标）
    @Published private(set) var currentArea: String?

    /// 目前收到的最准的一次 fix；只保留更准的，旧的、粗的直接丢掉
    private var bestLocation: CLLocation?
    /// 上次成功反解析时那次 fix 的误差；新的 fix 必须比它准 10 米以上才重新解析
    private var bestGeocodedAccuracy: CLLocationAccuracy?
    /// 上次发起反解析的时间（5 秒内不重复发起，除非准了 10 米以上）
    private var lastGeocodeAttempt: Date?

    private override init() {
        self.manager = CLLocationManager()
        
        super.init()
        
        manager.delegate = self
        // 水印位置要准：最高精度 + 不按距离筛选（精度是慢慢收敛的，静止时也要持续收 fix）；
        // 但拿到好 fix（≤10 米）或 30 秒超时就自动停，不让 GPS 一直开着耗电。
        // 定位只在扫码界面打开且位置水印开关打开时工作，退出即停
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = false
        isAuthorized = manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    private var wantsUpdates = false
    /// 定位超时保护：30 秒还没拿到好 fix 就停，拿当时最准的 fix 用，不让 GPS 一直空转
    private var updateStopTimer: Timer?

    @objc private func appDidEnterBackground() {
        updateStopTimer?.invalidate()
        updateStopTimer = nil
        manager.stopUpdatingLocation()
    }

    @objc private func appWillEnterForeground() {
        guard wantsUpdates else { return }
        beginUpdates()
    }

    /// 真正开定位的唯一入口：开硬件更新 + 挂 30 秒超时保护
    private func beginUpdates() {
        wantsUpdates = true
        // 每次新开会话都清掉上一轮的"最准 fix"：换场地后新位置的精度通常不如上次驻点时好，
        // 不清就会一直被精度比较挡掉，水印里的地址永远停在老地方
        bestLocation = nil
        manager.startUpdatingLocation()
        updateStopTimer?.invalidate()
        updateStopTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            self?.stopUpdating()
        }
    }

    /// 开始定位（已授权则直接更新，未授权则弹出系统授权请求）
    func startUpdating() {
        // 先记下"要定位"：授权回调里靠它判断要不要真的开硬件，避免授权一变就无条件开 GPS
        wantsUpdates = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginUpdates()
        default:
            break
        }
    }

    func stopUpdating() {
        wantsUpdates = false
        updateStopTimer?.invalidate()
        updateStopTimer = nil
        manager.stopUpdatingLocation()
    }

    /// 强制重新定位：忘掉之前的最优 fix，下一次好 fix 立即重新解析（「选择位置」里的刷新用）
    func requestRefresh() {
        bestLocation = nil
        bestGeocodedAccuracy = nil
        lastGeocodeAttempt = nil
        startUpdating()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        isAuthorized = status == .authorizedWhenInUse || status == .authorizedAlways
        // 只有确实调用过 startUpdating 才开硬件：否则 App 一启动就会白跑 30 秒 GPS
        if isAuthorized, wantsUpdates {
            beginUpdates()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        // 只要新鲜、有效的 fix：缓存的旧位置（10 秒以上）和无效误差直接丢掉
        let age = -location.timestamp.timeIntervalSinceNow
        guard age <= 10, location.horizontalAccuracy >= 0 else { return }
        // 只挑更准的 fix；但换了位置（移动 150 米以上）即使精度差一点也要收，否则会一直用老坐标
        if let best = bestLocation {
            let moved = location.distance(from: best)
            if location.horizontalAccuracy >= best.horizontalAccuracy && moved < 150 { return }
        }
        bestLocation = location
        currentAccuracy = location.horizontalAccuracy
        if location.horizontalAccuracy <= 100 {
            currentCoordinate = location.coordinate
        }

        // 够准（≤10 米）就停：水印只要一个好 fix，没必要让 GPS 一直开着耗电；
        // 下面这行 fix 仍会正常反解析（反解析和定位硬件无关）。
        // 再定位的触发：回到扫码界面、点「刷新」、重开水印开关，都会调 startUpdating() 重开
        if location.horizontalAccuracy <= 10 {
            stopUpdating()
        }

        // 误差大于 100 米的 fix 不值得反解析（基站/粗定位），等更准的
        guard location.horizontalAccuracy <= 100 else { return }
        // 首个可用 fix 立即解析；之后要么准了 10 米以上立即解析，要么 5 秒后有更准的再解析
        let improved: Bool
        if let last = bestGeocodedAccuracy {
            improved = location.horizontalAccuracy <= last - 10
        } else {
            improved = true
        }
        let sinceAttempt = lastGeocodeAttempt.map { Date().timeIntervalSince($0) } ?? .infinity
        guard improved || sinceAttempt >= 5 else { return }
        lastGeocodeAttempt = Date()
        geocode(location)
    }

    /// 反解析一次：成功才更新地址和“已解析的最准误差”，失败只记日志，下次好 fix 再试
    private func geocode(_ location: CLLocation) {
        // 统一使用 CLGeocoder（iOS 17 起就支持，且在 iOS 26 上依然可用）。
        // 原先的 MKReverseGeocodingRequest 是 iOS 26 新增 API，用 iOS 18 SDK（Xcode 16.x）编译时
        // 该符号根本不存在，#available 也无法兜底，会导致真机构建直接失败。
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, error in
            guard let self = self else { return }
            if let error = error {
                dlog("逆地理失败: \(error.localizedDescription)")
                return
            }
            guard let placemark = placemarks?.first else { return }
            let address = self.formatAddress(placemark)
            self.bestGeocodedAccuracy = location.horizontalAccuracy
            DispatchQueue.main.async {
                self.currentAddress = address
                self.currentArea = Self.areaText(placemark)
            }
        }
    }

    /// 市区文字：市 + 区，如“南京市江宁区”
    private static func areaText(_ placemark: CLPlacemark) -> String? {
        let city = placemark.locality ?? placemark.administrativeArea ?? ""
        let district = placemark.subLocality ?? ""
        let text = city + district
        return text.isEmpty ? nil : text
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        dlog("定位失败: \(error.localizedDescription)")
    }

    // MARK: CLPlacemark 地址格式化
    private func formatAddress(_ placemark: CLPlacemark) -> String {
        var parts: [String] = []
        if let name = placemark.name {
            parts.append(name)
        }
        if let thoroughfare = placemark.thoroughfare, placemark.name != thoroughfare {
            parts.append(thoroughfare)
        }
        if let locality = placemark.locality, !parts.contains(locality) {
            parts.append(locality)
        }
        return parts.joined(separator: " ")
    }
}
