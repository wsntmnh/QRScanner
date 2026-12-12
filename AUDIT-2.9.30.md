# 代码审计 2.9.30（2026-12-12）

用户要求：检查代码，删除没有用的代码，功能是否正常，正常就发布正式版。
审计对象：当前 2.9.30 build 437 的全部源码（16 个 Swift 文件，7,475 行）。
只审计、不改代码、不构建 IPA。

## 声明扫描

- 提取方法：正则提取 func / var / let / struct / class / enum / case /
protocol / typealias 声明 + 函数参数 + 局部 let/var + 闭包参数，
按词边界统计全仓出现次数（含字符串插值 `\(...)` 引用），
count≤1 为候选。
- 声明总数 1,683 个（2.9.28 是 1,619 个；差值主要是本次提取口径
含闭包参数，加上 2.9.29 新增的 quickStops / stopLabel /
lensButtons 三个声明，不是代码膨胀）。
- count≤1 候选 **18 个，全部是误报**，和 2.9.28 的 18 个同一批，
逐个核对过上下文：
- 系统回调（8 个）：captureOutput（QRScannerView.swift:673，
AVCaptureVideoDataOutput 回调）、imagePickerController
（ImagePicker.swift:36）、imagePickerControllerDidCancel
（ImagePicker.swift:42）、locationManagerDidChangeAuthorization
（LocationManager.swift:120）、searchBarSearchButtonClicked
（HistoryView.swift:142）、searchBarTextDidBeginEditing
（HistoryView.swift:134）、searchBarTextDidEndEditing
（HistoryView.swift:138）、documentPicker（HistoryView.swift:1090）。
- WidgetKit（3 个）：QRScannerWidgetBundle
（QRScannerWidget.swift:21，@main 入口）、getSnapshot
（QRScannerWidget.swift:38）、getTimeline（QRScannerWidget.swift:42），
均为 TimelineProvider 协议方法。
- App Intents（2 个）：appShortcuts
（QRScannerShortcuts.swift:13，AppShortcutsProvider 必备属性）、
openAppWhenRun（QRScannerIntents.swift:18，系统读取的静态属性）。
- CaseIterable（1 个）：SettingsTab.about（ContentView.swift:1411，
枚举靠 CaseIterable 遍历使用）。
- UIViewController 覆盖（2 个）：prefersStatusBarHidden、
supportedInterfaceOrientations（QRScannerView.swift:1451-1452）。
- UIViewRepresentable 必须实现（2 个）：makeUIView
（HistoryView.swift:100）、updateUIView（HistoryView.swift:112）。
- **没有发现死代码，没有可删除的代码。**

## 其他检查

- 24 个 @Published 全部在使用中（SettingsManager 13 个，
含 manualPhotoVIN；LocationManager 5 个；HistoryManager.records；
附近地点选择器 5 个：places、isLoading、errorMessage、isSearchMode、
favoritePlaceIDs）。grep 共 25 行，多 1 行是注释里的
“@Published 属性”文字，不是声明。
- ContentView 50 个 @State 全部在使用中。
- 47 个 import 全部在使用中（逐文件按框架类型名核对：
ContentView 的 Vision 用 VNDetectBarcodesRequest、
HistoryManager 的 UIKit 用 UIPasteboard、LocationManager 的 UIKit
用 UIApplication、SettingsManager 的 UIKit 用 UIColor/UIImage、
VINOCR 的 UIKit 用 UIImage/UIGraphicsImageRenderer，
其余均为常规类型引用）。
- 资源只有 AccentColor 和 AppIcon 两个：AppIcon 是
ASSETCATALOG_COMPILER_APPICON_NAME，AccentColor 是
ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME，都在使用。
- 无 TODO/FIXME，无 try!/as!/fatalError；唯一 print 在 dlog 里，
由 #if DEBUG 包着（QRScannerApp.swift:14）；6 处 `best!.` 强制解包
全部由 `best == nil ||` 短路保护（和 2.9.28 同一套：
VINOCR.swift:40、ContentView.swift:2674、QRScannerView.swift:781、
787、811、820）。
- 2.9.28 删除的 vinString(of:) 无残留引用。

## 功能复查（只读）

### 2.9.29 快捷焦距按钮 + 2.9.30 两排互换（重点）

- quickStops = dialStops 去掉最大数码倍率 = 物理镜头 + 2x
（仅长焦 ≥5x 的机型补 2x）：16 Pro Max 上是 0.5 / 1 / 2 / 5；
用户截图那台机子镜头是 0.5x / 1x / 4x，算出来是 0.5 / 1 / 4，
和截图一致。只有一个镜头时 quickStops 只有 1 项，
`quickStops.count >= 2` 守住了，按钮行不显示。
- stopLabel：整数显示 "1x"，0.5 显示 "0.5x"，2.5 这类非整数
显示 "2.5x"，正确。
- 当前档位高亮：`abs(zoom - stop) < 0.06`，点按钮后 zoom 精确
等于档位，高亮正确；捏合后吸附到档位也会亮；停在非档位倍率
时没有按钮亮，诚实。
- 点按钮：`zoom = stop` + `setZoom(stop, switchLens: true)`，
QRScannerView.setZoom 里 lensFor 取“不超过目标的最高档”，
2x 落到 1x 主摄上做数码 2x（和系统相机一致），5x 切长焦，
切换失败有回滚，不会黑屏；同时转盘如果开着就收起来。
- 2.9.30 互换已在布局里确认：上面是「自动」对焦 + 变焦小药丸，
下面是快捷焦距按钮行，再下面是相册 / 拍照 / 手电筒。
- 其余变焦入口没动：小药丸、转盘、捏合缩放都在。

### 其他核心流程

- VIN 识别与完整性校验：校验位算法标准（权重
8,7,6,5,4,3,2,10,0,9,8,7,6,5,4,3,2，mod 11，10 记 X）；
live 取景 fast 三方向、≥16 分直接出、否则补 accurate 再比；
低分号要连续两次读到同一个才放行；L 前缀过滤（除非开了
识别任意码）；不完整 VIN 提示原因并 resetScan，不入库；
相机 5 秒、相册 5 分钟去重。没有发现问题。
- 手动拍照加车架号：拍照进预览、点“保存到相册”才走剪贴板
VIN 确认，开关关了不读剪贴板，剪贴板没有完整 VIN 直接按
原图保存不卡住；确认添加用原图重绘水印，原图丢了退回
直接保存。没有发现问题。
- 备份加密：AES-GCM + PBKDF2-HMAC-SHA256（10 万次）、
文件头 magic "QRBKP1" + 16 字节 salt、密码存钥匙串
ThisDeviceOnly、旧明文 JSON 备份照常导入。没有发现问题。
- 位置选择：MKLocalPointsOfInterestRequest 2 km 推荐，
失败时回退到“公司 / 工厂”两个关键字并行搜索。没有发现问题。
- 导出 / 备份页：导出失败有提示；设密码两次输入要一致，
存钥匙串后从导出点进来直接去导出；导入解密失败提示
密码不正确。没有发现问题。
- 今日数据页 + 品牌筛选：选品牌后总计、各方向小计、记录列表
同步过滤；删到所选品牌没记录了自动回「全部」；@ObservedObject
订阅，删记录后列表和计数实时刷新。没有发现问题。

### 小提示（不是问题）

- 导入加密备份解密失败时提示写的是“密码不正确”，文件本身
损坏也会走到这句；常见情况就是密码输错，不用改。

## 自 2.9.28 以来的改动范围

- 文件修改时间确认：只有 ContentView.swift 在 2.9.28 之后改过
（2.9.29/2.9.30 的焦距按钮和两排互换），其余 15 个 Swift 文件
未动；另有版本号（2.9.30/437）和说明文件更新。
- 2.9.30 的 IPA 已在 Actions 上构建成功并验证过
（run 48909167286，2.9.30/437，未签名，5,145,900 字节），
代码能正常编译打包。

## 结论

- 没有。
- 没有。
- 代码没有死代码，功能逻辑复查没有发现问题，具备发布正式版
的代码条件。是否发布，等 Ws 定。
