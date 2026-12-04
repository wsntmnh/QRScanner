# 正式版 2.9.2 build 409 — 代码完整性复查

用户要求：检查代码完整性，删除不需要的代码；没有问题发布正式版。

## 审计范围

6,680 行 / 13 个 Swift 文件，全量扫描：每个声明（func/var/let/struct/class/
enum/case）在全工程里的引用次数；重点核查 2.9.1 刚恢复的手电筒代码；
另查 TODO / 调试打印 / try! / as! / 资产；功能只读复核。

## 审计结果：没有需要删的代码

- 全量扫描 1,024 个声明，只出现 1 次（仅声明）的有 12 个，和 2.9.0 审计
  时的 13 个相比正好少了已删掉的 `resetZoom`——其余 12 个全部是已知
  的系统回调/循环渲染，逐项核实保留：
  - `SettingsTab.about`：设置页用 `allCases` 循环渲染 5 个分栏。
  - HistoryView 的 `makeUIView` / `updateUIView`、UISearchBarDelegate
    三个方法、documentPicker；ImagePicker 的两个 delegate 方法；
    LocationManager 的 `locationManagerDidChangeAuthorization`；
    QRScannerView 的 `captureOutput`；App Intents 的 `QRScannerShortcuts`。
    这些都是由系统调用，不是代码调用，引用次数少是正常的。
- 2.9.1 恢复的手电筒代码全部在用：toggleTorch 4 处、setTorch 6 处、
  desiredTorchOn 6 处、状态通知 5 处、isTorchOn 5 处；接线完整——
  底部按钮 → ContentView.toggleTorch → 控制器 toggleTorch → setTorch，
  切后台/停取景/换镜头/回前台四处都有状态同步。
- 无 TODO / FIXME / try! / as!；唯一的 `print` 在 `#if DEBUG` 的 `dlog`
  里，正式包不输出；资产只有 AppIcon + AccentColor。

## 功能复核（只读检查）

- 扫码三通道（硬件元数据、Vision 条码兜底、VIN 钢印 OCR）都在；拍照
  全流程（自动拍、手动拍、保存相册、水印、预览）都在。
- 手电筒：底部按钮手动开/关，开着变黄；闪光灯：右上角闪电按钮循环
  自动/开/关，拍照时按模式闪光。两者互不干扰。
- 5 个设置分栏、位置自动停、OCR 确认规则、变焦转盘、镜头切换、
  手动对焦滑杆都在。

版本号：MARKETING_VERSION 2.9.1 → 2.9.2，CURRENT_PROJECT_VERSION 408 → 409（Debug / Release 均已改）
