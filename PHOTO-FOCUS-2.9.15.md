# 识别拍照不清楚修复 — 2.9.15 build 422（2026-12-07）

## 用户反馈

“识别拍照不清楚，检查下什么情况”

## 原因

拍照用的是 `AVCapturePhotoOutput` 全像素原图，但拍之前没保证对在车架号上：

1. **对焦没对在车架号上。** 识别到车架号那一刻相机是连续自动对焦，
   钢印字小、反差低，连续自动对焦常常对到背景 / 金属反光上；
   2.8.1 只等了 `isAdjustingFocus` 停稳，但停稳不等于对在车架号上，
   对错了地方停稳了拍出来还是糊的。
2. **低清晰度档位下照片本身就是低分辨率。** 照片清晰度设了“低 / 中”
   时会话预设是 720p / 1080p，`AVCapturePhotoSettings` 没开高分辨率，
   照片只按会话分辨率拍，本身就是糊的；再经 processPhoto 缩放更糊。

## 修复（QRScannerView.swift）

1. **拍照前对扫码框中心单次对焦**（新增 `focusOnScanCenter()`）：
   `capturePhoto` 里先对扫码框中心（车架号所在位置）做一次单次自动对焦，
   再等停稳才拍。手动对焦模式下不改动（用户已锁焦）。
   刚触发对焦时 `isAdjustingFocus` 可能还没置位，先等 0.15 秒再开始轮询，
   避免镜头还没动就直接拍。
2. **开启高分辨率拍照**（`takePhotoNow`）：
   `photoOutput.isHighResolutionCaptureEnabled` 时把
   `settings.isHighResolutionPhotoEnabled` 设为 true，按传感器全像素拍，
   再由 `processPhoto` 按档位缩放，缩下来反而更锐。
3. **拍完回到连续自动对焦**（`didFinishProcessingPhoto` 的 defer）：
   拍完把对焦模式恢复成连续自动对焦，下一辆车换距离也能对上；
   手动对焦模式下 `applyFocusMode` 会保持用户锁定的焦距，不会改动。

## 未改的

- 等停稳再拍的逻辑（最多 1 秒、generation 防连拍）没变。
- 照片清晰度档位、缩放、锐化、水印流程没变。
- 识别通道（条码 / Vision / 钢印 OCR）没动。
