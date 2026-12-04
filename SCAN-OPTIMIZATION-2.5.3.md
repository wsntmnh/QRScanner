# 扫描界面优化 — 2.5.3 build 383（方案一：轻量打磨）

用户从三个方案中选了方案一。布局、按钮位置、方向选择流程全部不动，只补三处：

1. **框下提示**（ContentView.swift，取景框叠加层）
   - 取景框正下方加两行字：「将车架号放入框内」+「支持二维码 / 条形码 / 钢印识别」
   - 位置按取景框实时计算（`rect.maxY + 34`，小屏自动上收），不挡底部按钮，不参与触摸

2. **扫到反馈**（`finishScan` + `ScanFrameOverlay`）
   - 相机扫到码时，取景框四角 0.7 秒内变绿 + 发光，同时已有成功震动
   - 只在相机扫码时触发，相册导入不闪取景框

3. **今日计数**（顶部按钮栏左上角）
   - 「今日已扫 N」胶囊，`HistoryManager.records` 按 `timestamp` 当天过滤
   - ContentView 新增 `@ObservedObject historyManager`，记账后计数实时更新

实现注意：

- `ScanFrameOverlay` 新增 `highlight: Bool = false` 参数，默认白色角标不变
- 版本号：MARKETING_VERSION 2.5.2 → 2.5.3，CURRENT_PROJECT_VERSION 382 → 383（Debug / Release 均已改）
