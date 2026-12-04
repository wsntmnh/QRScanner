# 定位更准 + 可选择位置 — 2.6.7 build 393

用户反馈：定位检查下，位置要更准确，还要可以选择。

## 原来的问题（LocationManager.swift）

- `distanceFilter = 500`：走出 500 米才更新一次位置，站在场地里不动就永远不刷新，第一次的粗定位一直用到最后
- `desiredAccuracy` 只是 10 米档，也没有过滤：误差几百米的基站粗定位照样拿去反解析
- 60 秒节流会挡住更准的 fix；`pausesLocationUpdatesAutomatically = true` 站着不动时系统还会暂停定位
- 没有缓存过期判断，旧位置也照用

## 精度修复（LocationManager.swift）

- 精度改为最高档（Best），距离筛选取消（每次 fix 都收），静止时不再暂停定位
- 只收新鲜（10 秒内）、有效的 fix，只保留最准的一次；误差大于 100 米的不反解析
- 首个可用 fix 立即解析；之后准了 10 米以上立即重新解析，或 5 秒后有更准的再解析
- 新增 `currentAccuracy`（界面显示“精度 ±X 米”）、`isAuthorized`、`requestRefresh()`（强制重新定位）
- 定位只在扫码界面打开且位置水印开关打开时工作，退出即停

## 可以选择位置（SettingsManager / ContentView / QRScannerView）

- 水印分栏「位置信息」里新增一行：显示水印实际用的位置（手动选的优先，否则自动定位），点「选择位置」进新页面
- 选择位置页：自动定位（当前地址 + 精度 + 刷新定位 / 恢复自动）、最近使用（最近 5 条，点一下就用）、手动输入（自己写位置文字，如“一号库”）
- 手动选的位置存在设置里，跟着备份文件走，换机恢复也不丢；最近使用只记最近 5 条，不进备份
- 水印绘制改用 `watermarkLocationText`（手动优先，否则自动定位地址）

版本号：MARKETING_VERSION 2.6.6 → 2.6.7，CURRENT_PROJECT_VERSION 392 → 393（Debug / Release 均已改）
