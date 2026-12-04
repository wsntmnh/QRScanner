# 数据页内嵌 — 2.5.4 build 384

用户反馈：数据页（搜索、时间范围、方向、品牌前缀、导出内容项目、文件格式、数据概览、内容预览、复制、备份文件）不要再点进新页面，直接放在设置「数据」分栏下面。

改动：

- `DataExportView`（HistoryView.swift）：`body` 从 `List` 改成 `Group`，去掉本页的 `.listStyle` 和 `.navigationTitle("数据")`；全部 10 个 Section、搜索/筛选/品牌管理/导出/备份逻辑、sheet/alert/复制提示原样保留
- `SettingsView` 的数据分栏（ContentView.swift）：删掉「数据」跳转行，`DataExportView()` 直接嵌在「历史记录」下面；「关于」仍在最底部
- 设置项、品牌表、备份格式均未动，老数据和备份文件完全兼容

注意：数据分栏现在比较长，往下划依次是历史记录、搜索、时间范围、方向、品牌前缀、导出内容项目、文件格式、数据概览、内容预览、复制、备份文件、关于。

版本号：MARKETING_VERSION 2.5.3 → 2.5.4，CURRENT_PROJECT_VERSION 383 → 384（Debug / Release 均已改）
