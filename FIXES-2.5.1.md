# QRScanner 2.5.1 修复说明（基于 2.5.0 build 380）

## 已修复（共 8 项）

### P0 — 崩溃
1. `QRScanner/QRScannerView.swift` `watermarked()`：`UIGraphicsGetCurrentContext()!` 强制解包，上下文为 nil（零尺寸图片等）时直接闪退。改为 guard 返回原图，并加零尺寸图片守卫。
2. `QRScanner/SettingsManager.swift` `scaleImage()`：零宽/零高图片会算出 inf 尺寸。加 `width > 0 && height > 0` 守卫。

### P0 — 数据丢失
3. `QRScanner/ContentView.swift` `handleScanResult()`：原来对所有扫码结果都用 `vinInText()`，URL、商品码等长文本里恰好有 17 个字母数字时会被截成一段假 VIN、丢掉原文。改为：只有“车架号”通道才用 `vinInText()` 全文找 VIN，普通通道只认严格 17 位 VIN（`vinString`）。
4. `QRScanner/ScanRecord.swift` `vinInText()`：原来返回第一个 17 位候选，不校验。改为优先返回校验位正确的候选（新增 `isValidCheckDigit`，与 VINOCR 同规则），否则返回第一个。

### P1 — 数据库
5. `QRScanner/RecordStore.swift` `replaceAll()`：名字是“整表替换”，旧实现只 INSERT OR REPLACE、不删旧行，旧记录会残留；BEGIN/COMMIT 不检查返回值，失败不回滚。改为 `DELETE FROM records` + `BEGIN IMMEDIATE` + 逐条检查 `SQLITE_DONE`，失败 `ROLLBACK`。`insertSync()` 改为返回 Bool。
6. `QRScanner/RecordStore.swift` `saveBrandMap()`：先 DELETE 再逐条 INSERT，中途失败品牌表会被清空。改为同一事务内执行，失败回滚。

### P1 — 备份文件安全
7. `QRScanner/SettingsManager.swift` `applyFromBackup()`：旧实现不校验 key，任意备份文件可往 UserDefaults 写任意键。改为只接受 `backupSettingKeys` 白名单内的键，`b:` 只接受 0/1，`d:` 拒绝非有限数；`reloadFromDefaults()` 里 `scanGlassTransparency` 钳制到 0...1，`watermarkFontScale` 钳制到 0.6...2.0。

### P1/P2 — 构建与打包
8. `.github/workflows/build-ipa.yml`：删除硬编码的 `SIGNING_PROFILE_UUID: 2bad320b-...`，改为从 mobileprovision 文件本身用 `security cms -D` 解析 UUID；签名步骤开头先检查 4 个 secrets 是否配全，缺失时直接报错而不是在 base64 解码处报看不懂的错。
9. `gh_build_ipa.py`：`SKIP_DIRS` 加上 `xcuserdata`、`__pycache__`，之前会把个人 Xcode 状态（用户名在路径里）上传到默认公开的仓库；轮询次数 60 次改成 40 次，与“最多等 10 分钟”注释一致（40×15 秒）；非私有仓库时打印公开提示。
10. `SettingsManager.swift` `sharpenImage()`：每次调用都新建 `CIContext`（重新编译内核）。改为静态共用一个 `sharedCIContext`。
11. 打包清理：删除 `QRScanner.xcodeproj/xcuserdata/`（.gitignore 本来就忽略它，但原 zip 里带进来了）。

## 版本
- `MARKETING_VERSION` 2.5.0 → 2.5.1，`CURRENT_PROJECT_VERSION` 380 → 381（Debug/Release 两处）。

## 未改（有意保留，需你决定后再动）
- `ContentView.swift` 2,132 行“上帝视图”拆分、换 `PhotosPicker` 替代已废弃的 `UIImagePickerController`、补单元测试：改动面大，没有 Xcode 编译验证前不动，怕改出回归。
- `HistoryManager` 全表读入内存：几十万条时才有压力，日常量级没问题，未改。
- 没有新增联网、统计、第三方依赖；隐私模型不变（纯本地）。

## 验证（本机 Linux，无 Xcode）
- `python3 -m py_compile gh_build_ipa.py` 通过；workflow YAML 解析通过；各 Swift 文件括号平衡检查通过；`diff` 已逐项核对。
- 真正的 Swift 编译验证只能在 macOS/Xcode 或 GitHub Actions 上做——见导出 IPA 部分，需要你的 GitHub Token 才能触发。
