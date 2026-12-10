# 正式版 2.9.26 build 433（2026-12-10）

## 审计结果：没有要删的代码

16 个 Swift 文件，7,269 行，1,622 个声明。检查结果：

- **20 个 count≤1 的候选，全部是误报**：
  系统回调（`captureOutput`、`documentPicker`、`locationManagerDidChangeAuthorization`、
  `makeUIView` / `updateUIView`、UISearchBarDelegate 三个、ImagePicker 两个）、
  App Intents（`QRScannerShortcuts` / `appShortcuts`、`openAppWhenRun`）、WidgetKit
  （`QRScannerWidgetBundle`、`getSnapshot` / `getTimeline`）、
  UIViewController 覆写（`prefersStatusBarHidden`、`supportedInterfaceOrientations`）、
  `SettingsTab.about`（经 `CaseIterable.allCases` 渲染）、`@main` 入口
  （`QRScannerApp`）。
- **13 个 @Published 设置全部在用**（每个 6–13 处引用），含新增的 `manualPhotoVIN`。
- **49 个 ContentView @State 全部在用**（无 ≤1 引用的），含新增的
  `showManualVINConfirm`、`manualVINToConfirm`、`manualPhotoPreview`。
- **无 TODO / FIXME；无 try! / as! / fatalError**。
- 唯一的 `print` 在 `dlog` 里（`#if DEBUG` 保护），`dlog` 有 10 处调用。
- **6 处强制解包全是 `best!.`**，都有 `best == nil ||` 短路保护，
  与 2.9.22 审计时同一组 6 处，无新增。
- 20 个模块 import 全部有实际使用，无冗余；资源只有 AccentColor 和 AppIcon，都在用。
- 2.9.23 旧流程无残留：全仓搜「请检查剪贴板内容」「确认拍照」均为 0 处命中，
  拍照前确认车架号的代码已删干净。
- 计数口径说明：本次声明数 1,622 含 209 个函数参数，2.9.22 的 1,390 不含参数；
  候选数 20 比上次的 29 少，是因为插值引用被正确计入，结论不变。

## 本版顺手清理（非死代码）

- `takeManualPhoto(watermarkContent:)` 的参数自 2.9.25 起只传 nil，
  简化成无参 `takeManualPhoto()`，调用点同步改掉。
- ContentView.swift:1115 的注释「确认后真正拍照」是 2.9.23 旧流程描述，
  已过时，改成「直接拍照」。

## 本版包含的修复（自 2.9.22 正式版以来）

- **2.9.23**：手动拍照水印加车架号（拍照前确认，已被 2.9.25 取代）。
- **2.9.24**：拍照添加车架号开关（设置 → 拍照 → 拍照设置，默认开）。
- **2.9.25**：改成先拍照进预览，点「保存到相册」确认照片后再确认添加车架号。
- **2.9.26**：本次审计 + 上述两处顺手清理，仅版本号提升为正式版。

## 未改的

- VIN 识别与确认规则（2.9.12 / 2.9.13）没动。
- 桌面显示名仍是「车架号识别」（不带版本号），安装文件名带版本号。
