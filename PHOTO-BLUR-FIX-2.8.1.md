# 自动拍照模糊修复 — 2.8.1 build 402

用户反馈：识别到车架号自动拍照，照片模糊。

## 原因

自动拍照在识别到的那一刻立刻触发，但那时镜头往往还在追焦：
相机是连续自动对焦，手机刚举稳、对准钢印，`isAdjustingFocus` 还在 true，
立刻按下快门就是糊的。代码里从没判断过镜头是否还在调焦。

已排除的：拍照走的是 AVCapturePhotoOutput 全分辨率原图（不是视频帧），
默认「最高」清晰度不缩放、JPEG 0.98、带锐化；水印重绘也按原图比例，
这些都不糊。

## 改动（只改 QRScannerView.swift）

1. **等对焦停稳再拍**：`capturePhoto` 先看 `device.isAdjustingFocus`，
   还在调焦就每 0.1 秒查一次，停稳就拍，最多等 1 秒（实在稳不下来也拍，
   不让用户一直等）。手动对焦锁定了 `isAdjustingFocus` 本来就是 false，
   直接拍，不受影响。
2. **防重复拍照**：新的拍照请求会让旧的等待链过期（generation 代次），
   不会因为等对焦连拍两张。
3. **手持防抖**：拍照设置打开 `isAutoStillImageStabilizationEnabled`
  （机型支持时），抵消手抖造成的糊。

## 没动的东西

- 拍照质量档位和缩放/锐化逻辑没动；如果把拍照质量设成「低/中」，
  照片本来就是 1280/1920 缩放过的，清晰度会低，那是档位本身的意思，
  不是糊。
- 快门声还是识别到就响，拍照最多晚 1 秒，预览流程不变。

版本号：MARKETING_VERSION 2.8.0 → 2.8.1，CURRENT_PROJECT_VERSION 401 → 402（Debug / Release 均已改）
