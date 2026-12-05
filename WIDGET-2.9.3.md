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
   但第五次构建又失败（run 47512232083）：还是同一个
   `Multiple commands produce`——原因是上传脚本只增量更新、从不删除，
   仓库里还留着上一轮上传的旧 `QRScanner/Info.plist`，同步文件夹照样
   把它拷进包里。已用 GitHub API 删掉仓库里的 `QRScanner/Info.plist`
   （commit 8d6b3f9d）。教训：本地移动/删除文件后，必须手动删仓库里的旧文件。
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
   但第七次构建成功却产出一个 20KB 的空 IPA（run 47512928111）：包里
   只有小组件和 Info.plist，主 App 二进制、资源全没了。查日志发现
   构建只用了 21 秒，主 target 一个 Swift 文件都没编——pbxproj 库在
   回退那次保存时把主 target 的 buildPhases 列表弄丢了 Sources 和
   Resources 两个 phase（phase 对象还在，target 不引用它们）。修复：
   从回退前的备份 /tmp/project.pbxproj.bak-2.9.4c 恢复 pbxproj，再用
   纯文本编辑只改主 App 两个配置的 GENERATE=YES、删 INFOPLIST_FILE、
   删根 Info.plist 引用（不再用库保存）。教训：pbxproj 库保存会丢
   phase 引用，改完必须核对 target 的 buildPhases。
   另：构建脚本跳过 .github/workflows/（token 权限注释），所以本地改
   的 workflow 一直没传上去，Inject 步骤一次也没跑过。已直接用
   GitHub API 更新仓库里的 build-ipa.yml（commit 769a79af，token 有
   workflow 权限）。
   第八次构建成功（run 47513348885）：5,063,211 bytes，验证通过
   （CFBundleURLTypes 在，权限说明和 Scene 都在）。
4. 版本 2.9.3 → 2.9.4，build 410 → 411。

## 控制中心图标空白、仍打不开（2.9.5 build 412）

用户装好 2.9.4 后发控制中心截图：QRScanner 控件在，标签「扫码识别」，
但图标是个空白灰圈，点按还是打不开软件。桌面小组件没提，控制中心是
重灾区。结论：OpenURLIntent 这条路在真机控制中心上同样不通（或者控件
是 2.9.3 的旧状态没刷新），图标空白和点按无反应是同一个病根——控件的
动作解析不了。
正解（Apple 官方做法）：共享 framework。新建 framework target
`QRScannerIntents`（bundle com.shidongliang.qrscanner.QRScannerIntents，
iOS 17.0，APPLICATION_EXTENSION_API_ONLY=YES），OpenScannerIntent 只放在
里面（public struct + public init），主 App 与扩展都链接它：
主 App 的 Frameworks phase 链接 + Embed Frameworks phase 嵌进
QRScanner.app/Frameworks/，扩展的 Frameworks phase 链接（runpath 已有
@executable_path/../../Frameworks）。桌面小组件与控制中心都改回
`Button` / `ControlWidgetButton(action: OpenScannerIntent())`。
URL Scheme（qrscanner://scan）与 ContentView 的 onOpenURL 保留作备用，
PlistBuddy 注入步骤也保留。旧的 `QRScanner/QRScannerIntents.swift`
（主 App 模块那份）已删，QRScannerShortcuts.swift 加
`import QRScannerIntents`。工程改动全用纯文本编辑（pbxproj 库保存会
丢 phase 引用，2.9.4 的教训），改完用库只读验证：3 个 target、主 App
5 个 phase、扩展 3 个 phase、framework 2 个 phase、依赖关系都对。
版本 2.9.4 → 2.9.5，build 411 → 412（三个 target 的配置都同步）。

## 装不上：Info.plist 被 PlistBuddy 写成 XML（2.9.6 build 413）

用户反馈 2.9.4 和 2.9.5 都装不上，提示「文件格式不对」，下载下来的
文件「没有 .ipa」。查包发现具体问题：2.9.3 能装，它的 Info.plist 是
Xcode 正常产出的**二进制**格式；2.9.4/2.9.5 的 Info.plist 是 **XML**
格式——PlistBuddy 注入 URL Scheme 后会把 plist 写成 XML（2.9.4
验证时只确认了内容对，没看格式）。其余结构都正常：zip 完好、
Payload 结构标准、framework 与扩展都在。修复：workflow 与
build_ipa.sh 的 Inject 步骤在 PlistBuddy 之后加
`plutil -convert binary1`，把 Info.plist 转回二进制，再验证
`file` 显示 Apple binary property list。版本 2.9.5 → 2.9.6，
build 412 → 413（三个 target 的配置都同步）。另提醒用户：下载
链接要用 Safari 打开再保存到「文件」，确认文件名以 .ipa 结尾，
再用 Sideloadly / AltStore 自签安装。
但用户说 2.9.6 还是「无法打开，问题依旧」，且强调「和 2.9.3 一样，
直接在这里下载」——意思是聊天里直接下载这条路本身没问题（2.9.3 就是
这样装上的），问题在包本身。2.9.6 已是二进制 plist 仍装不上，剩下
和 2.9.3 的区别只有两项：URL Scheme（CFBundleURLTypes）和 framework。
决定把 URL Scheme 整条去掉：小组件与控制中心现在走 framework 里的
Intent，不再用 URL Scheme 打开 App，注入步骤已无用。workflow 与
build_ipa.sh 的 Inject 步骤整段删除，Info.plist 完全由 Xcode 生成，
和 2.9.3 一致；ContentView 的 onOpenURL 留着（不触发，无害）。版本
2.9.6 → 2.9.7，build 413 → 414（三个 target 的配置都同步）。如果
2.9.7 仍装不上，剩下的唯一区别就是 framework，要另想办法。

## 注意

- 桌面小组件需要 iOS 18 及以上；iOS 17 的手机上只有主 App，没有小组件。
  控制中心控件已在 2.9.8 删除。
- 小组件是纯启动器，不显示今日已扫数量（要显示需 App Groups 共享数据，涉及
  entitlements 与自签兼容，暂不做）。
- 未签名 IPA：扩展随主 App 一起打包在 `QRScanner.app/PlugIns/QRScannerWidget.appex`，
  Sideloadly / AltStore 自签时会一并签名。

## 2.9.7 与 2.9.3 的包级比对（2026-12-05 晚，2.9.7 发出后）

2.9.7 发出约半小时用户尚未回复安装结果，提前把两个包逐项比对了一遍，
免得用户说装不上时再从头查。结论：除 framework 之外没有其他可疑差别。

- 主程序 Info.plist：两者都是二进制格式，无 CFBundleURLTypes；版本
  2.9.3/410 → 2.9.7/414；Bundle ID、MinimumOSVersion 17.0、设备族都相同。
- 扩展 Info.plist：二进制，Bundle ID 与 MinimumOSVersion 18.0 相同，
  NSExtensionPointIdentifier 都是 com.apple.widgetkit-extension。
- 结构差别只有三处：① 新增 Frameworks/QRScannerIntents.framework
  （2.9.7/414，MinimumOSVersion 17.0，含 Metadata.appintents，
  extract.actionsdata 1,312 字节）；② Metadata.appintents 从主程序和扩展
  里移到了 framework 里；③ 扩展二进制 134,232 → 123,688 字节
  （Intent 移出去了，正常），主程序二进制 3,364,024 字节基本不变。
- 主程序与扩展二进制里都能找到 QRScannerIntents / OpenScannerIntent
  的引用（strings 命中 10 处 / 23 处），framework 本体 91 处，链接关系对。
- zip 完整性通过；两个包都没有 _CodeSignature 和 embedded.mobileprovision
  （未签名，符合预期）。

所以如果 2.9.7 仍装不上，剩下的唯一嫌疑就是 framework 本身——下一步
方向：做一个去掉 framework/小组件的纯主 App 对照包，看能不能装；
能装则说明自签工具不认嵌 framework 的结构，再想办法（例如把 Intent
放回主 App 模块、或改回 Shortcuts 路线）。

## 删除控制中心控件、只留桌面小组件（2.9.8 build 415，正式版）

用户决定：控制中心控件不要了，只留桌面小组件；代码优化后发正式版。
（2.9.7 发出后用户未回复安装结果，直接下了这个决定。）

做了什么：

- `QRScannerWidget/QRScannerWidget.swift`（94 → 75 行）：`ScannerControlWidget`
  整个结构体删除，`WidgetBundle` 里只剩 `ScannerHomeWidget`；文件头注释
  同步更新。桌面小组件（小/中两种尺寸）与共享 framework 的
  `OpenScannerIntent` 不动，点小组件仍直接打开扫码。
- 全项目 grep 确认：`ScannerControlWidget` / `ControlWidget` 无残留引用。
- 全代码审计（15 个 Swift 文件，6,777 行，1,083 个声明，声明计数 +
  SettingsManager / LocationManager / ContentView @State / HistoryManager /
  RecordStore / ScanRecord / VINOCR / 枚举 case / import / 卫生检查）：
  唯一可删的是 `ContentView.swift` 的 `.onOpenURL` 处理器（6 行）——2.9.7
  已删 URL Scheme，它永远不会触发，已随本次一并删除。其余 18 个
  occ≤1 候选全部是系统回调 / App Intents / WidgetKit 入口误报，保留；
  全部设置、LocationManager 公共 API、@State、方法、枚举 case、import
  均在用；无 TODO / FIXME，无 try! / as!，唯一 print 在 `#if DEBUG` 的
  dlog 里。`ContentView.swift` 2,567 行仍是单文件巨无霸，拆分属重构，
  按用户既往决定暂不做。
- 版本 2.9.7 → 2.9.8，build 414 → 415（三个 target 的配置都同步）。

注意：装上 2.9.8 后，控制中心里原有的 QRScanner 控件将消失（需用户
自行从控制中心移除残留项）；桌面小组件保留，重新添加即可使用。

## 应用改名 QRScanner → 车架号识别（2.9.9 build 416）

用户要求把应用名改成"车架号识别"。主 App 两个配置（Debug / Release）
各加 `INFOPLIST_KEY_CFBundleDisplayName = 车架号识别`，生成的
Info.plist 里 `CFBundleDisplayName` 为"车架号识别"，桌面上显示的名字
就改过来了；Bundle ID（com.shidongliang.qrscanner）、target 名、代码
里的 QRScanner 前缀都不动，改名只影响显示名。桌面小组件的显示名仍是
"扫码识别"（小组件文件里的 configurationDisplayName），与主 App
名字不冲突。版本 2.9.8 → 2.9.9，build 415 → 416（三个 target 的配置
都同步）。

## 显示名加上版本号（2.9.10 build 417）

用户要求软件名称里带版本号。主 App 两个配置的
`INFOPLIST_KEY_CFBundleDisplayName` 改成 `"车架号识别 $(MARKETING_VERSION)"`，
用构建变量引用版本号，桌面上显示"车架号识别 2.9.10"，以后每次升版
显示名里的版本号自动跟着变，不用再手动改。版本 2.9.9 → 2.9.10，
build 416 → 417（三个 target 的配置都同步）。

## 桌面显示名去掉版本号，安装文件名带版本号（2.9.11 build 418）

用户说：桌面上的名字不要版本号，安装时的文件名要带版本号，和之前
一样。改动：主 App 两个配置的 `INFOPLIST_KEY_CFBundleDisplayName`
改回 `"车架号识别"`（去掉 `$(MARKETING_VERSION)`），桌面上恢复只显示
"车架号识别"；安装包文件名改成"车架号识别 2.9.11.ipa"这种带版本号
的形式（和 2.9.8 及之前 QRScanner-2.9.8-unsigned.ipa 带版本号的
做法一样）。版本 2.9.10 → 2.9.11，build 417 → 418（三个 target 的
配置都同步）。
