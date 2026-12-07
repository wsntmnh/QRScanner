# 正式版 2.9.20 build 427（2026-12-07）

## 审计结果：没有要删的代码

15 个 Swift 文件，6,927 行，884 个声明。检查结果：

- **18 个 count≤1 的候选，全部是误报**，和 2.9.14 审计时同一批：
  系统回调（`captureOutput`、`documentPicker`、`locationManagerDidChangeAuthorization`、
  `makeUIView` / `updateUIView`、UISearchBarDelegate 三个、ImagePicker 两个）、
  App Intents（`appShortcuts`、`openAppWhenRun`）、WidgetKit
  （`QRScannerWidgetBundle`、`getSnapshot` / `getTimeline`）、
  UIViewController 覆写（`prefersStatusBarHidden`、`supportedInterfaceOrientations`）、
  `SettingsTab.about`（经 `CaseIterable.allCases` 渲染）。
- **12 个 @Published 设置全部在用**（每个 7–13 处引用）。
- **44 个 ContentView @State 全部在用**（无 ≤1 引用的）。
- **无 TODO / FIXME / XXX / HACK；无 try! / as! / fatalError**。
- 唯一的 `print` 在 `dlog` 里（`#if DEBUG` 保护），`dlog` 有 9 处调用。
- **6 处强制解包全是 `best!.`**，都有 `best == nil ||` 短路保护。
- 资源只有 AccentColor 和 AppIcon，都在用。
- 2.9.18 的多轮对焦代码已删干净（`runFocusRounds` / `waitForFocusRound` 无残留引用）。
- 2.9.12 的 `correctedVIN`、2.9.13 的 `incompleteReason`、2.9.17 的
  `focusOnScanCenter` / `applyFocusMode` / `takePhotoNow` 都有调用点。

## 本版包含的修复（自 2.9.14 正式版以来）

- **2.9.15**：拍照前对扫码框中心单次对焦；低 / 中档开启高分辨率拍照。
- **2.9.16**（未单独发）：高质量缩放插值、全档位锐化、等停稳放宽到 1.5 秒。
- **2.9.17**：拍照时锁定焦点；扫码重置时兜底恢复连续自动对焦。
- **2.9.18**（未单独发）：拍照前连对 3 轮。
- **2.9.19**：对焦改回单次（按用户要求），三轮对焦代码删除。
- **2.9.20**：本次审计，无代码改动，仅版本号提升为正式版。

## 未改的

- VIN 识别与确认规则（2.9.12 / 2.9.13）没动。
- 桌面显示名仍是“车架号识别”（不带版本号），安装文件名带版本号。
