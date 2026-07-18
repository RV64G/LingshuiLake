# 双发利用率与存储系统路线完成记录

日期：2026-07-18

## 里程碑

| 阶段 | 结果 | 默认行为 |
| --- | --- | --- |
| M0 | 冻结 `8d7eb4b`：slot0 完整、slot1 simple ALU、真双提交 | 保持 |
| M1 | 排他前端供给归因；发现大量相邻字丢弃和重复取指 | 仅仿真统计 |
| M2 | 相邻指令无损入队完整 A/B，官方 CPU 几何平均 `-0.5892%` | 回退 |
| M3 | 六项存储等待、Cache、load-use、请求延迟归因 | 仅仿真统计 |
| M4 | 严格有序 store buffer；官方 CPU 几何平均 `+0.0091%` | 噪声内，回退 |
| M5 | slot1 load 严格机会仅 stream_copy 超过 1% | 数据否定，不实现 |
| M6 | slot1 mul 仅 fireye_D1 0.046%，branch/store 机会接近 0 | 数据否定，不实现 |
| M7 | 固定参数 gshare；官方 CPU/SoC `+0.0318%/+0.0036%` | 噪声内，保持 BHT |

所有行为实验都有同源码开关或显式实验宏。M2、M4、M7 都完成正确性、正式性能和
routed timing 门禁后才作决定；失败行为没有遗留在默认 RTL。M4 当前 RTL 还完成
10 项 direct Difftest、Dhrystone、CoreMark CRC、58/58、开关各两遍 20/20 和 Linux
`/ #`。M7 gshare 三轮 20/20，两个有效性能样本均完整。

路线结束后已从当前源码强制重建最终默认 BHT bitstream：60 MHz 全设计/CPU 域
WNS 均为 `+0.134 ns`，WHS 为 `+0.050/+0.064 ns`，u_cpu 为 17,976 LUT、
12,650 FF、4 BRAM18、8 DSP；工程 define 仅保留既有
`MYCPU_DISABLE_ADJACENT_FQ_PREFETCH`，没有 gshare 方向实验宏。

## 退出条件

本路线满足长期目标退出条件 D：M2 相邻字无损入队产生明确回退，M4 store buffer
和 M7 gshare 的正式聚合收益均落在实测波动内。前端供给、现有 memory latency、
slot1 load/mul/branch/store 和方向预测都已按 actionable 数据审计，不再在同一顺序
双发结构上无证据扩张。

相对 M0，当前默认行为没有变化，因此不虚报累计性能收益。保留的是归因能力、完整
A/B 证据和明确的否定结论；此前已经验证并保留的 slot1 在途前递收益仍属于 M0
之前的基线。

## 当前主瓶颈与下一路线

CoreMark 仍有大量 FQ 空和 single-outstanding 供给间隙，但直接扩大相邻字驻留已经
在官方 20 项回退。memory 方面，普通 load hit 已接近一拍；store buffer 只改善定点
程序而没有比赛聚合收益。fireye_D1 的 cached load miss 率约 30.30%，其
`load miss/refill wait` 显著，是下一条最具体的局部候选。

下一路线不应继续放宽 slot1 类型或扫 gshare 参数。优先选择以下之一，并重新建立
独立目标：

1. DCache critical-word-first/early restart，先解决 response 身份、refill word
   选择和 flush 后旧响应；
2. 有明确 request ID/generation 的非阻塞取指或 line fill，避免继续依赖单
   outstanding；
3. 若上述结构成本不可接受，重新设计更深的 LSU/Cache 流水或 non-blocking Cache。

任何新路线仍需保持真双提交、精确异常、older-first、请求唯一性、58/58、20/20、
时序和 Linux 门禁。
