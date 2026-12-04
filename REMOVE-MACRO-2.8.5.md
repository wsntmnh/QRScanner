# 微距删除 — 2.8.5 build 406

用户要求：微距删除。

## 删掉的

- 扫描界面底部「微距」按钮（和自动对焦/变焦同一行）；那一行现在只剩
  自动对焦和变焦两个按钮。
- 相机层整套微距逻辑：setMacroMode / hasMacroLens / onMacroStateChanged，
  以及微距用的状态（isMacroMode、切回原镜头用的 macroReturnIndex /
  macroReturnManualFocus / macroReturnFocusPosition）。
- ContentView 的 isMacro 状态、ScannerWrapperView 的 isMacroOn 绑定和
  微距状态回传回调（这个回调同时也是 manualFocusOn / focusPosition 两个
  绑定的唯一写入方，微距删掉后这两个绑定在包装层里已无用处，一并删掉；
  手动对焦滑杆和对焦按钮本身不受影响，滑杆直接调控制器）。

## 不动的

- 变焦转盘、镜头切换（0.5x / 1x / 3x…）用的 switchCamera / rearLenses /
  currentRearIndex 都还在；微距只是借用超广角的调用方之一。
- 手动对焦滑杆和自动/手动对焦按钮不变。

版本号：MARKETING_VERSION 2.8.4 → 2.8.5，CURRENT_PROJECT_VERSION 405 → 406（Debug / Release 均已改）
