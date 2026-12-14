# 车架号识别 2.9.37 build 444（2026-12-14）

Ws 反馈：点击拍照，扫描线会卡一下再动。

## 原因
拍照前的对焦配置、锁焦、拍照调用都在主线程执行，
lockForConfiguration 和 capturePhoto 会短暂阻塞主线程，
扫描线动画（主线程驱动）就冻一下。

## 改动
- 拍照前对焦、锁焦、拍照调用全部移到 sessionQueue
- applyFocusMode（恢复连续对焦/手动对焦）统一走 sessionQueue
