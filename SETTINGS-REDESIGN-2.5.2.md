# 设置页 redesign — 2.5.2 build 382（方案三：分栏导航）

用户从三个方案中选了方案三。设置页 `SettingsView`（ContentView.swift）改为顶部四分栏：

- **扫码**：识别规则开关、框外玻璃透明度滑杆（原样保留）
- **拍照**：照片清晰度改为行内分段选择（低/中/高/最高）+ 档位说明，扫描后拍照预览、快门声音两个开关
- **水印**：效果预览（复用原有 `WatermarkPreview`）、文字大小行内分段选择（小/中/大）+ 字号倍率滑杆 + 恢复默认、预设颜色点选行 + 自定义 ColorPicker + 位置信息开关
- **数据**：历史记录、数据导入导出（`DataExportView`）、关于（版本/作者/邮箱）

删掉的页面（不再有任何引用，已全量 grep 确认）：

- `PhotoQualitySelectionView`（照片清晰度二级页）
- `WatermarkFontSizeSelectionView`（水印大小二级页）
- `WatermarkColorSelectionView`（水印颜色二级页）

保留未动：

- `SettingsManager` 全部设置项、存储键、备份白名单不变，老用户设置和备份文件完全兼容
- `WatermarkPreview`、`DataExportView`、`HistoryView` 均复用
- 顶部仍是「设置」标题 + 右上角「完成」按钮

实现注意：

- 分栏用 `Picker` + `.segmented` 样式；分栏内容切换用 `@ViewBuilder` + if/else 链（项目 `SWIFT_VERSION = 5.0`，List 里不用 switch，避免老语言模式编译问题）
- 版本号：MARKETING_VERSION 2.5.1 → 2.5.2，CURRENT_PROJECT_VERSION 381 → 382（Debug / Release 均已改）
