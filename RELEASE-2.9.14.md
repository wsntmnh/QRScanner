# 正式版 2.9.14 build 421 — 代码审计（2026-12-07）

## 审计方法

- 正则提取全部声明（func / var / let / struct / class / enum / case），
  统计每个名字在全部 Swift 文件里的词边界出现次数；次数 ≤ 1 为候选。
- 再逐项核查：全部 @Published 设置、LocationManager 公开 API、ContentView
  @State、HistoryManager / RecordStore / ScanRecord / VINOCR 的方法、枚举 case、
  资源、TODO / FIXME、try! / as! / fatalError、print、强制解包。

## 审计结果：无可删代码

- 15 个 Swift 文件，共 6,839 行，1,096 处声明（810 个唯一名字）。
- 18 个次数 ≤ 1 的候选，全部是误报：
  - 系统回调：captureOutput、documentPicker、imagePickerController、
    imagePickerControllerDidCancel、locationManagerDidChangeAuthorization、
    makeUIView、updateUIView、searchBar 三件套、prefersStatusBarHidden、
    supportedInterfaceOrientations；
  - App Intents / WidgetKit：appShortcuts、openAppWhenRun、getSnapshot、
    getTimeline、QRScannerWidgetBundle；
  - CaseIterable 渲染：SettingsTab.about。
- SettingsManager 12 个 @Published、ContentView 46 个 @State、
  HistoryManager 13 个、RecordStore 14 个、ScanRecord 4 个、VINOCR 10 个
  方法，全部在用；枚举 39 个 case 仅 about 是上述误报。
- 无 TODO / FIXME / XXX / HACK，无 try! / as! / fatalError。
- 唯一一处 print 在 dlog 里，受 #if DEBUG 保护，Release 包无日志开销；
  dlog 本身有 7 处调用（镜头 / 对焦 / 变焦 / 拍照 / 定位失败日志）。
- 6 处强制解包全是 `best!.`，前面都有 `best == nil ||` 短路保护，
  不是 bug。
- 资源：只有 AccentColor（代码里在用）和 AppIcon，无多余图片。
- 2.9.12 的 correctedVIN、2.9.13 的 incompleteReason 都有调用点，均在用。

结论：和 2.9.2 那次审计一样，没有死代码可删，本次只做版本号升级发布正式版。

## 版本

2.9.14 build 421。桌面显示名仍为“车架号识别”（无版本号），
安装文件名为“车架号识别 2.9.14.ipa”。
