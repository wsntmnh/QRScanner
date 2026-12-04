# 水印底框改回半透明 — 2.7.1 build 398

用户反馈：水印背景半透明，不影响显示照片内容。

## 改动（只改 QRScannerView.swift 一行）

- 底框黑色不透明度 0.72 → 0.45：后面的照片内容能透出来，不会被底框挡住
- 字清楚不靠加深底框，靠 2.6.9 的三点：去掉描边、字色完全不透明、位置行加粗

版本号：MARKETING_VERSION 2.7.0 → 2.7.1，CURRENT_PROJECT_VERSION 397 → 398（Debug / Release 均已改）
