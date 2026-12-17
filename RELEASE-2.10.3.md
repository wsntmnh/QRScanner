# 车架号识别 2.10.3（build 455）

夜间拍照容易模糊的修复（Ws 2026-12-17 18:16 反馈「晚上拍照的时候容易模糊」）。

## 根因

1. 拍照设置未设 `photoQualityPrioritization`，系统默认均衡档，夜间多帧融合处理没用满，暗光下糊 + 噪点。
2. 拍照前只等对焦停稳（`isAdjustingFocus`），不等曝光停稳；夜里自动曝光调整慢，曝光未稳就按下快门，快门拖长，手抖就糊。
3. 对焦等待上限 1.5 秒，夜里对焦拉风箱更久，超时也照样拍；测光点未对准扫码框中心，按全画面测光标签容易过曝或快门过长。

## 修复（只动拍照链路，识别不变）

- `takePhotoNow`：`settings.photoQualityPrioritization = .quality`（先判断 `maxPhotoQualityPrioritization` 支持），开启系统夜间多帧融合。
- `focusOnScanCenter`：测光点同步对准扫码框中心（`exposurePointOfInterest` + `.autoExpose`）；拍完 `applyFocusMode` 恢复连续自动曝光。
- `waitForFocusThenCapture`：对焦和曝光都停稳才拍。
- `capturePhoto`：暗光（ISO > 800）时等待上限 1.5 秒放宽到 2.5 秒。

## 代价

- 夜里拍照到预览可能稍慢（多帧融合处理 + 等曝光停稳），换清晰度。
- 白天行为基本不变（ISO 低时上限仍 1.5 秒；高质量处理白天也略慢一点）。

## 待 Ws 真机验证

- 晚上拍标签/钢印是否还糊；开手电筒时效果。
- 拍照到预览的等待是否可接受。
