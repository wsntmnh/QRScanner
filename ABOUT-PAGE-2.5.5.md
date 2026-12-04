# 关于改为单独一页 — 2.5.5 build 385

用户反馈：数据分栏底部的「关于」（版本 / 作者 / 邮箱）单独成页，不要直接嵌在数据分栏里。

改动（ContentView.swift）：

- 新增 `AboutView`：单独一页，内容与原来一致（版本、作者、邮箱，点邮箱发邮件），标题「关于」
- 设置数据分栏：原来的「关于」Section 改成一行入口「关于 + 版本号 ›」，点进 `AboutView`
- 版本号读取逻辑抽成文件内共用的 `appVersionText`（入口行和关于页共用）

数据页本身仍内嵌在数据分栏下面，不变。

版本号：MARKETING_VERSION 2.5.4 → 2.5.5，CURRENT_PROJECT_VERSION 384 → 385（Debug / Release 均已改）
