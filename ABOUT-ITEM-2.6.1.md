# 关于在设置里单独列一项 — 2.6.1 build 387

用户反馈：关于不要放在数据分栏最下面，在设置里单独列一项。

改动（ContentView.swift）：

- 从数据分栏删掉「关于」入口行
- 在设置列表最底部（分栏内容下面）加了一个独立的「关于」Section，点进 AboutView（版本、作者、邮箱）
- 无论当前选的是扫码 / 拍照 / 水印 / 数据哪个分栏，关于这一项都在设置列表里看得到

版本号：MARKETING_VERSION 2.6.0 → 2.6.1，CURRENT_PROJECT_VERSION 386 → 387（Debug / Release 均已改）
