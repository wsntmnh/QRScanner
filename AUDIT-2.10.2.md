# 代码审计 2.10.2（2026-12-17）

范围：16 个 Swift 文件、7,515 行、1,180 个声明。

## 死代码
声明引用计数 ≤1 的候选 18 个，逐个核对全部是系统入口（@main、WidgetKit
TimelineProvider、App Intents、各类 delegate 回调、CaseIterable 枚举 case、
prefersStatusBarHidden 等），没有可删的死代码。无 TODO/FIXME/try!/as!；
唯一的 print 在 DEBUG 专属 dlog 里。@State/@Published 无未使用项，
import 无多余项。

## 识别逻辑检查发现的问题（已修复）
OCR 两帧确认的 pendingVIN 在 resetScan / viewWillAppear 时没有清零：
上一辆车读到的第一帧会残留，下一次扫描只要再读到同一个号一帧就放行，
两帧确认退化成单帧。已在两处清零。

其余识别路径（条码元数据、Vision 条码兜底、OCR fast+accurate 复核、
校验位、完整性校验、去重）逐段核对未发现错误。
