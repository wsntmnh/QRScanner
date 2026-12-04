# 关于改为第五个分栏 — 2.6.2 build 388

用户反馈：关于不要在每个分栏下面都出现，在顶部那排分栏里单独加一项。

改动（ContentView.swift）：

- 设置分栏从 4 个变成 5 个：扫码 / 拍照 / 水印 / 数据 / 关于
- 点「关于」分栏直接显示版本、作者、邮箱（点邮箱发邮件），内容不变
- 删掉原来每页底部都有的「关于」入口行
- 原来的独立 AboutView 页面不再有入口，改为 AboutSections（分栏内容），避免留死代码

版本号：MARKETING_VERSION 2.6.1 → 2.6.2，CURRENT_PROJECT_VERSION 387 → 388（Debug / Release 均已改）
