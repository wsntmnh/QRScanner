# 取消手电筒，只留相机式闪光灯 — 2.8.4 build 405

用户要求：取消手电筒，只添加闪光灯，和手机照相机一样的闪光灯。

## 删掉的手电筒（全部）

- 底部手电筒按钮、扫描界面顶部的手电筒模式开关
- 设置 → 扫码分栏里的手电筒模式选择器
- SettingsManager 里的 TorchMode 枚举、torchMode 设置项和备份键
- 相机层整套手电逻辑：setTorch / toggleTorch / torchModeDidChange /
  updateTorchForBrightnessIfNeeded、desiredTorchOn、自动判断用的 ISO 状态、
  换镜头/回前台/停取景时的补灯逻辑、手电筒状态通知
- 旧版本备份里如果还有 torch_mode 键，导入时直接忽略（白名单里已去掉）

## 留下的闪光灯（和手机相机一样）

- 扫描界面顶部、设置齿轮左边一个闪光灯按钮：闪电图标 + 自动/开/关，
  点一下循环 自动 → 开 → 关；开是黄色，自动/关是白色。
- 拍照时按这个模式闪光（自动 = 光线暗时闪，开 = 每次都闪，关 = 不闪），
  和设置 → 拍照分栏里的闪光灯选择器是同一个开关，两边同步。
- 不支持闪光灯的机型上该档位不生效（先判断 supportedFlashModes，和原来一样防抛异常）。

版本号：MARKETING_VERSION 2.8.3 → 2.8.4，CURRENT_PROJECT_VERSION 404 → 405（Debug / Release 均已改）
