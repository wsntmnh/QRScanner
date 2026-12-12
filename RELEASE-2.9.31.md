# 正式版 2.9.31 build 438（2026-12-12）

## 审计结果：没有要删的代码

16 个 Swift 文件，7,475 行，1,683 个声明。检查结果：

- **18 个 count≤1 的候选，全部是误报**，和 2.9.28 的 18 个同一批：
  系统回调（captureOutput、imagePickerController、
  imagePickerControllerDidCancel、locationManagerDidChangeAuthorization、
  searchBarSearchButtonClicked、searchBarTextDidBeginEditing、
  searchBarTextDidEndEditing、documentPicker）、WidgetKit
  （QRScannerWidgetBundle、getSnapshot、getTimeline）、App Intents
  （appShortcuts、openAppWhenRun）、CaseIterable
  （SettingsTab.about）、UIViewController 覆盖
  （prefersStatusBarHidden、supportedInterfaceOrientations）、
  UIViewRepresentable 必须实现（makeUIView、updateUIView）。
- **没有发现死代码，没有删除任何代码。**

## 其他检查

- 24 个 @Published 全部在使用中；ContentView 50 个 @State
  全部在使用中。
- 47 个 import 全部在使用中（Vision、UIKit 等初筛疑似未用
  均为探针误判）。
- 资源只有 AccentColor 和 AppIcon 两个，都在使用。
- 无 TODO/FIXME，无 try!/as!/fatalError；唯一 print 在 dlog 里，
  由 #if DEBUG 包着；6 处 `best!.` 强制解包全部由
  `best == nil ||` 短路保护。

## 功能复查（只读）

- 2.9.29 快捷焦距按钮：quickStops = 物理镜头 + 2x（仅长焦
  ≥5x 的机型补 2x），不含最大数码倍率；16 Pro Max 上是
  0.5/1/2/5，用户截图那台机子（0.5x/1x/4x）算出来是
  0.5/1/4，和截图一致；只有一个镜头时按钮行不显示；点按钮
  走 setZoom(stop, switchLens: true)，当前档位黄色高亮，
  点按钮同时收起转盘。
- 2.9.30 两排互换：上面是「自动」对焦 + 变焦小药丸，下面是
  快捷焦距按钮行，再下面是相册 / 拍照 / 手电筒。
- VIN 识别与完整性校验、手动拍照加车架号、备份加密、位置选择、
  导出、今日数据页 + 品牌筛选，复查都没有发现问题。
- 自 2.9.28 以来只有 ContentView.swift 改过（焦距按钮 +
  两排互换），其余 15 个 Swift 文件未动。

## 本版包含的修复（自 2.9.26 正式版以来）

- **2.9.27**：今日数据页（今日已扫 N 点开看今天的记录）。
- **2.9.28**：今日数据页加「选择品牌」筛选；修了删记录后
  列表不刷新的问题。
- **2.9.29**：扫描界面加一排快捷焦距按钮 0.5x / 1x / 2x / 5x。
- **2.9.30**：底部两排按钮互换，对焦在上、焦距按钮在下。
- **2.9.31**：本次审计，无代码改动，仅版本号提升为正式版。

审计详情见 AUDIT-2.9.30.md。
