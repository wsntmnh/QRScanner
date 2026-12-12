# 代码审计 2.9.28（2026-12-11）

用户要求：检查代码，检查功能是否正常。
审计对象：当前 2.9.28 build 435 的全部源码（16 个 Swift 文件，7,434 行）。

## 声明扫描

- 提取方法：正则提取 func / var / let / struct / class / enum / case /
  protocol / typealias 声明 + 函数参数 + 局部 let/var，按词边界统计
  全仓出现次数（含字符串插值 `\(...)` 引用），count≤1 为候选。
- 声明总数 1,619 个（2.9.26 是 1,622 个，差 3 个是提取口径波动，
  不是代码缩水；7,434 行比 2.9.26 的 7,269 行多了今日数据页和品牌筛选）。
- count≤1 候选 **18 个，全部是误报**，和 2.9.26 的 20 个同一批：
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

- 24 个 @Published 全部在使用中（SettingsManager 13 个，
  含 manualPhotoVIN；LocationManager 5 个；HistoryManager.records；
  附近地点选择器 4 个）。
- ContentView 50 个 @State 全部在使用中（含新增的 showTodaySummary）。
- 20 个 import 全部在使用中（初筛 5 个疑似未用全部是探针误判：
  ContentView 的 Vision 用 VNDetectBarcodesRequest、
  HistoryManager 的 UIKit 用 UIPasteboard、LocationManager 的 UIKit
  用 UIApplication 通知、SettingsManager 的 UIKit 用 UIColor/UIImage、
  VINOCR 的 UIKit 用 UIImage/UIGraphicsImageRenderer）。
- 资源只有 AccentColor 和 AppIcon 两个，都在使用。
- 无 TODO/FIXME，无 try!/as!/fatalError；唯一 print 在 dlog 里，
  由 #if DEBUG 包着；6 处 `best!.` 强制解包全部由
  `best == nil ||` 短路保护（和 2.9.26 同一套）。

## 功能复查（只读）

- 今日数据页 + 品牌筛选（2.9.27/2.9.28 新增）：选择器选项带条数，
  选品牌后总计、各方向小计、记录列表同步过滤；删到所选品牌没记录
  了自动回「全部」；删记录后列表和计数实时刷新（2.9.28 已改成
  @ObservedObject 订阅）；品牌识别抽成 BrandLookup，数据整理页
  改调它，行为不变，旧的 vinString(of:) 已删，无残留引用。
- 扫码页左上角按钮外观和位置没变，弹窗打开暂停扫码、关闭恢复，
  和设置、相册、全屏看图同一套逻辑。
- 其余流程（VIN 识别与完整性校验、手动拍照加车架号、备份加密、
  位置选择、导出）自 2.9.26 正式版后没有改动。
- 2.9.28 的 IPA 已在 Actions 上构建成功并验证过（run 48689423025，
  2.9.28/435，未签名，5,141,924 字节），代码能正常编译打包。

## 结论

代码没有死代码，功能逻辑复查没有发现问题。
是否发布正式版，等 Ws 定。
