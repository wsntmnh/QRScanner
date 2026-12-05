# 小组件 2.9.3（build 410）

用户要求：增加小组件（接上一步"控制中心快捷方式"——要一个不经过快捷指令、
直接带 App 图标的原生按钮）。

## 做了什么

新增 Widget Extension target `QRScannerWidget`（iOS 18+，主 App 仍支持 iOS 17）：

- **控制中心控件**：`ScannerControlWidget`（ControlWidget），二维码图标 +「扫码识别」，
  点一下直接打开扫码界面。
- **桌面小组件**：`ScannerHomeWidget`（小/中两种尺寸），二维码图标 +「扫码识别」，
  点一下打开扫码界面。
- 两个入口都复用主 App 已有的 `OpenScannerIntent`（`openAppWhenRun`，一点即打开 App），
  不经过快捷指令 App。

## 工程改动（手工改 project.pbxproj，脚本 /tmp/add_widget_target.py）

- 新 target `QRScannerWidget`，productType `com.apple.product-type.app-extension`，
  bundle ID `com.shidongliang.qrscanner.QRScannerWidget`，deployment target 18.0，
  `APPLICATION_EXTENSION_API_ONLY = YES`，`INFOPLIST_FILE = QRScannerWidget/Info.plist`
  （`NSExtensionPointIdentifier = com.apple.widgetkit-extension`）。
- 新文件 `QRScannerWidget/QRScannerWidget.swift`（WidgetBundle + 桌面小组件 + 控制中心控件）、
  `QRScannerWidget/Info.plist`。
- `QRScanner/QRScannerIntents.swift` 增加到扩展 target 的 Sources（主 App 与扩展共用同一份 Intent，
  不复制两份）。该文件只放 `OpenScannerIntent` 本身；`QRScannerShortcuts`
  （AppShortcutsProvider）拆到新建的 `QRScanner/QRScannerShortcuts.swift`，只编进主 App。
- 主 target 增加 `Embed App Extensions`（dstSubfolderSpec 13，PlugIns）+ 对扩展的 target 依赖；
  scheme 的 BuildAction 增加扩展条目。
- 版本 2.9.2 → 2.9.3，build 409 → 410（主 target 与扩展一致）。

## 构建失败与修复（run 47508000333）

第一次构建失败在扩展的 `AppIntentsSSUTraining` 步骤：
`appintentsnltrainingprocessor` 报错 `Unable to parse Info.plist`。
原因：扩展的 Info.plist 只有 NSExtension 一项，且扩展里还编进了
`QRScannerShortcuts`（AppShortcutsProvider 属于 App，不属于扩展），
SSU 处理器找到 AppShortcuts 后去解析 Info.plist 生成训练数据时失败。
修复（未改版本号，仍是 2.9.3 build 410）：
1. 扩展 Info.plist 补全标准键（CFBundleDisplayName=QRScanner、CFBundleExecutable、
   CFBundleIdentifier、CFBundleName、CFBundlePackageType=XPC!、版本、平台、设备族等，
   其余用 build setting 变量展开）。
2. `QRScannerShortcuts` 拆到 `QRScannerShortcuts.swift` 只编进主 App；扩展只编
   `OpenScannerIntent`，SSU 处理器找不到 AppShortcuts 时会直接跳过（与普通小组件扩展一致）。

## 使用方法（装好后）

- 控制中心：下拉控制中心 → 长按空白处 → 添加控制 → 找到「扫码识别」→ 添加。
- 桌面：长按主屏幕 → 点左上角 + → 搜索「QRScanner」→ 选「扫码识别」小组件 → 添加。

## 点击无反应修复（2.9.4 build 411）

用户装好 2.9.3 后反馈：小组件添加了，点击没有反应。
原因：小组件 / 控件原来用 `Button(intent: OpenScannerIntent())` /
`ControlWidgetButton(action: OpenScannerIntent())` 打开 App，但
`OpenScannerIntent` 同时编进了主 App（模块 QRScanner）与扩展（模块
QRScannerWidget）两个模块，系统在 App 进程内找不到扩展那个模块的
Intent 类型，点按静默失败。教训：共享 Intent 必须放在两边都链接的
同一个 framework 里，或者干脆不用 Intent。
修复（改走 URL Scheme，最稳妥的老办法）：
1. 主 App 注册 URL Scheme `qrscanner`（`INFOPLIST_KEY_CFBundleURLTypes`，
   Debug/Release 两个配置都有；注意 pbxproj 库会把 dict 列表序列化成
   Python repr 字符串，必须手工改成标准 OpenStep dict 格式）。
2. ContentView 增加 `.onOpenURL`：收到 `qrscanner://scan` 时关掉设置 /
   相册 / 全屏看图，回到扫码界面（关设置页会触发已有的 onChange → resetScan）。
3. 小组件与控制中心控件改用 `Link(destination: qrscanner://scan)`；
   扩展不再编 `QRScannerIntents.swift`（从扩展 Sources phase 删掉它的
   build file），也不再 import AppIntents——扩展里没有 Intent，
   ExtractAppIntentsMetadata / SSU 步骤直接跳过。
   但 2.9.4 第一次构建失败（run 47510877599）：`Link` 不能放在控制中心里，
   编译报错 `Link<Label<...>> 不符合 ControlWidgetTemplate`——控制中心的
   内容只能是 ControlWidgetButton / Toggle。修复：桌面小组件继续用 Link，
   控制中心改用 `ControlWidgetButton(action: OpenURLIntent(url: scanURL))`，
   OpenURLIntent 是 AppIntents 系统自带的类型，不存在跨模块找不到的问题。
   但第二次构建又失败（run 47511192675）：OpenURLIntent 只有无参 init，
   `url:` 标签是多余的，编译报错 `extraneous argument label 'url:'`。
   改成先 `OpenURLIntent()` 再给 `intent.url` 赋值（openScanIntent()）。
   第三次构建成功（run 47511461938），但验证 IPA 时发现主 App 的
   Info.plist 里没有 CFBundleURLTypes——`INFOPLIST_KEY_CFBundleURLTypes`
   这个写法在 Xcode 26.6 的生成式 Info.plist 里对 array-of-dicts 的值
   是静默丢弃的（字符串型的 INFOPLIST_KEY_ 都正常进了包，只有它没进）。
   修复：新建 `QRScanner/Info.plist`，只写 CFBundleURLTypes；主 target
   改成 `GENERATE_INFOPLIST_FILE = NO` + `INFOPLIST_FILE = QRScanner/Info.plist`，
   其余键（权限说明、Scene、方向等）仍由 INFOPLIST_KEY_ 设置合并进来，
   并删掉已证实无效的 INFOPLIST_KEY_CFBundleURLTypes。另顺手删掉扩展
   Info.plist 里的 UIDeviceFamily（构建警告说会被 TARGETED_DEVICE_FAMILY 覆盖）。
   但第四次构建又失败（run 47511973798）：`Multiple commands produce
   QRScanner.app/Info.plist`——同步文件夹把 `QRScanner/Info.plist` 当成
   资源文件拷进包里，和 ProcessInfoPlistFile 冲突了（Xcode 不会自动把
   INFOPLIST_FILE 从同步文件夹里排除）。修复：把主 App 的 Info.plist
   移到工程根目录 `Info.plist`（同步文件夹外面），INFOPLIST_FILE 改成
   `Info.plist`，并用 pbxproj 库只建文件引用、不建 build file（资源 phase 为空）。
   但第六次构建又失败（run 47512486066）：`appintentsnltrainingprocessor
   error: Unable to parse Info.plist`——AppIntents SSU 步骤解析不了
   真实文件合并出来的主 App Info.plist（和 2.9.3 扩展 plist 不全时同
   一个报错）。结论：这条路走不通，回到生成式 Info.plist（2.9.3 验证过
   的流程），并把真实 Info.plist 文件、引用和 INFOPLIST_FILE 全部撤掉
   （仓库里的根 Info.plist 也已删除）。URL Scheme 改在构建完成后、
   打包前注入：workflow（build-ipa.yml）和本地脚本（build_ipa.sh）
   的 unsigned 分支都在 xcodebuild 之后、zip 之前用 PlistBuddy 往
   QRScanner.app/Info.plist 里写 CFBundleURLTypes（qrscanner），
   SSU 步骤在构建内已完成，不受影响。
   版本不变，仍是 2.9.4 build 411；这次构建后验证包里既有
   CFBundleURLTypes 又有权限说明和 Scene。
4. 版本 2.9.3 → 2.9.4，build 410 → 411。

## 注意

- 控制中心控件和桌面小组件都需要 iOS 18 及以上；iOS 17 的手机上只有主 App，没有小组件。
- 小组件是纯启动器，不显示今日已扫数量（要显示需 App Groups 共享数据，涉及
  entitlements 与自签兼容，暂不做）。
- 未签名 IPA：扩展随主 App 一起打包在 `QRScanner.app/PlugIns/QRScannerWidget.appex`，
  Sideloadly / AltStore 自签时会一并签名。
