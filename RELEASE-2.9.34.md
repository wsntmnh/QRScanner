# 加简体中文声明 2.9.34 build 441（2026-12-12）

## 背景

- 荣威预调表编辑时摇手机弹的「Undo 键入」是英文，因为软件
  只声明了英文；1.5.4 加了中文声明后弹窗变中文，撤销保留。
- 车架号识别同样只声明了英文（knownRegions 只有 en / Base，
  无 .lproj），搜索、手动输入位置等文字输入处误晃弹的撤销框
  也会是英文。Ws 要求现在单独打一版加上。

## 改动

- pbxproj knownRegions 加 zh-Hans。
- 源码加 QRScanner/zh-Hans.lproj/InfoPlist.strings
  （CFBundleDisplayName = 车架号识别）。
- 摇一摇撤销保留，不关。
- 其他不变。
