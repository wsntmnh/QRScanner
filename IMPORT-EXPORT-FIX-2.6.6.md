# 修复导入导出打不开 — 2.6.6 build 392

用户反馈：数据分栏里点「导出备份文件」「导入备份文件」没反应。

## 原因

2.5.4 把数据页从独立页面改成嵌在设置「数据」分栏下面时，`DataExportView` 的 body 从 `List` 变成了 `Group`，
`.sheet` / `.alert` / `.overlay` 还挂在这个 `Group` 上。`Group` 被 `List` 拍平成若干行之后，
弹层修饰符没有真实视图做宿主：点按钮只改了状态，弹层一直弹不出来，也不报错，看起来就是“没反应”。
导入结果提示和复制成功的气泡也挂在同一个 `Group` 上，同样出不来。

## 修复（HistoryView.swift，DataExportView）

- `.sheet(item: $backupSheet)` 和导入结果 `.alert` 改挂到「导出备份文件」按钮这一真实行视图上；
  导出、导入两个按钮共用同一个 `backupSheet` 状态，点哪个都能弹出来
- 「已复制 N 条」气泡 `.overlay` 改挂到「复制到剪贴板」那一组上
- `Group` 上只留 `.onAppear`（加载品牌表）

## 其它项目排查

- 历史记录、清空确认、扫码页的弹层、设置页的弹层都挂在 NavigationStack / 根视图这类真实容器上，没这个问题
- 搜索、时间范围、方向、品牌前缀、导出项目、格式这些开关和选择器都是行内的标准控件，不受影响
- 复制到剪贴板本身一直能用（直接写的系统剪贴板），只是成功气泡之前出不来，这次一并修了

版本号：MARKETING_VERSION 2.6.5 → 2.6.6，CURRENT_PROJECT_VERSION 391 → 392（Debug / Release 均已改）
