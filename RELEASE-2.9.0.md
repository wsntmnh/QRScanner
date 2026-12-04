# 正式版 2.9.0 build 407 — 无用代码清理

用户要求：检查有没有没用的代码，删掉；确认各项功能正常后发布正式版。

## 审计范围

6,603 行 / 13 个 Swift 文件，全量扫描：每个声明（func/var/let/struct/class/enum/case）
在全工程里的引用次数；全部 @Published 设置项、LocationManager 对外接口、
ContentView 全部 @State、HistoryManager / RecordStore / ScanRecord / VINOCR
全部方法、全部枚举 case、全部 import、全部资产；另查 TODO / 调试打印 /
try! / as! / 空 catch。

## 删掉的无用代码（1 处）

- `QRScannerView.resetZoom(on:)`：唯一调用方是 2.8.5 删掉的微距退出路径
  （`setMacroMode(enabled: false)` 里的变焦复位），微距删掉后它就没人调了，
  本体只是一行 `applyZoom(1.0, on: device)`。已删除。

## 核实为假阳性、保留的

- `SettingsTab.about`：引用次数显示只有声明，但设置页用 `allCases` 循环渲染
  5 个分栏，`tabContent` 的最后 else 分支就是关于页——正常使用。
- 系统回调（出现次数少是因为由系统调用，不是由代码调用）：HistoryView 的
  `makeUIView` / `updateUIView`、UISearchBarDelegate 三个方法、documentPicker；
  ImagePicker 的两个 delegate 方法；LocationManager 的
  `locationManagerDidChangeAuthorization`；QRScannerView 的 `captureOutput`；
  App Intents 的 `QRScannerShortcuts` / `OpenScannerIntent`。
- 两个空 `catch {}`（QRScannerView 对焦代码里 `lockForConfiguration()` 失败时
  静默跳过）：设备忙时抢不到锁是常态，跳过即是正确处理，不是无用代码，保留。
- `dlog` 里的唯一一个 `print` 是 `#if DEBUG` 包住的，正式包不输出。

## 其余审计结果（全部正常）

- 全部 13 个设置项（自动保存照片、识别任意码、磨砂透明度、闪光灯、快门音、
  照片质量、水印字号、位置水印、自定义位置、水印颜色、字号缩放、自定义颜色、
  常去地点）都有 7 次以上引用。
- LocationManager 全部对外接口（地址、授权、精度、坐标、区域、开始/停止/
  刷新）都在用；ContentView 全部 @State 都在用；HistoryManager /
  RecordStore / ScanRecord / VINOCR 没有 0 次调用的方法。
- 全部枚举 case 都在用；全部 import 都在用（ContentView 的 Vision 用于相册
  照片条码识别，Photos 用于保存到相册；HistoryManager 的 UIKit 用于剪贴板；
  LocationManager 的 UIKit 用于前后台通知；SettingsManager 的 AVFoundation
  用于会话预设）；资产只有 AppIcon + AccentColor。
- 无 TODO / FIXME / try! / as!；无空 else。

## 功能复核（只读检查）

- 扫码三通道都在：硬件元数据输出、Vision 条码兜底、VIN 钢印 OCR（相机路
  径和相册照片路径各一套）。
- 拍照全流程都在：识别成功自动拍（等对焦 + 防抖）、手动拍、保存到相册、
  水印绘制、照片预览。
- 闪光灯：扫描界面右上角闪电按钮循环 自动/开/关，拍照时按模式闪光。
- 5 个设置分栏（扫码/拍照/水印/数据/关于）都在；位置自动停（≤10 m 或 30 秒
  超时）还在；OCR 确认规则（≥16 分直接采纳，低分两次一致）没变。
- 变焦转盘、0.5x/1x/3x 镜头切换、手动对焦滑杆都在（微距已按用户要求删掉）。

版本号：MARKETING_VERSION 2.8.5 → 2.9.0，CURRENT_PROJECT_VERSION 406 → 407（Debug / Release 均已改）
