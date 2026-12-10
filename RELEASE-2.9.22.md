# 正式版 2.9.22 build 429（2026-12-10）

## 审计结果：没有要删的代码

16 个 Swift 文件，7,203 行，1,390 个声明。检查结果：

- **29 个 count≤1 的候选，全部是误报**：
  系统回调（`captureOutput`、`documentPicker`、`locationManagerDidChangeAuthorization`、
  `makeUIView` / `updateUIView`、UISearchBarDelegate 三个、ImagePicker 两个）、
  App Intents（`QRScannerShortcuts` / `appShortcuts`、`openAppWhenRun`）、WidgetKit
  （`QRScannerWidgetBundle`、`getSnapshot` / `getTimeline`）、
  UIViewController 覆写（`prefersStatusBarHidden`、`supportedInterfaceOrientations`）、
  `SettingsTab.about`（经 `CaseIterable.allCases` 渲染）、`@main` 入口
  （`QRScannerApp`）、字符串插值里的引用（`stamp`、`todayCount`、
  `accuracy`、`integer`、五个方向计数）。
- **12 个 @Published 设置全部在用**（每个 7–13 处引用），另有
  `favoritePlaceIDs` 及 LocationManager / HistoryManager 的 @Published 也全部在用。
- **46 个 ContentView @State 全部在用**（无 ≤1 引用的）；HistoryView 29 处、
  QRScannerApp 2 处 @State 也全部在用。
- **无 TODO / FIXME；无 try! / as! / fatalError**。
- 唯一的 `print` 在 `dlog` 里（`#if DEBUG` 保护）。
- **6 处强制解包全是 `best!.`**，都有 `best == nil ||` 短路保护，
  与 2.9.20 审计时同一组 6 处，无新增。
- 20 个模块 import 全部有实际使用，无冗余；资源只有 AccentColor 和 AppIcon，都在用。
- 2.9.21 新增的 BackupCrypto.swift（134 行）已核查：`isEncrypted`、`deriveKey`、
  `encrypt` / `decrypt`、`randomBytes` 及 BackupPasswordStore 的
  `password` / `save` / `load` / `delete` 全部有调用点，加密导出、加密导入、
  密码设置/改密链路完整。
- 计数口径说明：本次声明数 1,390 含局部 let/var 绑定，2.9.20 的 884 是较窄的
  成员级提取；候选数 29 比上次的 18 多，是因为本次计数器更严格（插值引用被
  剥离），核对后全部是误报，结论不变。

## 本版包含的修复（自 2.9.20 正式版以来）

- **2.9.21**：备份数据加密（AES-GCM + PBKDF2，.qrbackup 格式，密码存钥匙串）。
- **2.9.22**：本次审计，无代码改动，仅版本号提升为正式版。

## 未改的

- VIN 识别与确认规则（2.9.12 / 2.9.13）没动。
- 桌面显示名仍是“车架号识别”（不带版本号），安装文件名带版本号。
