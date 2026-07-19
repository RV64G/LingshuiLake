# 时序余量管理记录

日期：2026-07-18

## 当前决策

M4 store buffer 的开启/关闭 60 MHz WNS 分别为 `+0.298/+0.177 ns`，均满足时序；
该行为因正式性能无收益撤回。M7 gshare 的全设计 WNS/WHS 为
`+0.048/+0.028 ns`，虽然 CPU 域 WNS 为 `+0.837 ns`，全设计已经进入目标定义的
`0～0.10 ns` 区间；gshare 同时没有正式性能收益，因此直接回退方向选择，不为失败
候选新增流水切分。

最终精确默认 BHT 重新强制综合后的全设计/CPU 域 WNS 均为 `+0.134 ns`，WHS
分别为 `+0.050/+0.064 ns`，资源为 17,976 LUT、12,650 FF。它处于
`0.10～0.30 ns` 谨慎推进区。当前没有保留的新复杂行为，不需要
修改五级流水边界。后续若重新出现负 slack，必须根据 routed top path 定点处理；
不得仅凭估算 WNS 切 IF/ID/EX，也不得为 BPU RAM reset 增加无必要的预测延迟。

## 频率口径

nscscc-team 性能比较固定 60 MHz，周期改善直接用于本轮 A/B；WNS 只记录余量。
Linux `system_run` 固定 40 MHz。只有未来明确修改 PLL，并对全部版本按同一目标重新
实现和验证时，才用 `time = count / frequency` 比较提频后的有效时间。

## Cache 并发路线

2026-07-19 的 Cache miss 路线未保留综合行为，新增计数全部位于
`MYCPU_ENABLE_PERF_COUNTER && !SYNTHESIS`。因此没有用旧 implementation 增量结果
冒充新时序，也没有重复生成行为相同 bitstream；当前门禁仍是最终默认 BHT 的
+0.134 ns WNS。

规划中的 one-MSHR 重点路径为 AXI response 到 MSHR data、critical compare 到响应
寄存器、CPU tag hit 到 MSHR conflict 以及 refill install 仲裁。当前余量只允许谨慎
推进：WNS 低于 0.10 ns 时暂停叠加，WNS < 0 必须先定点修复。
