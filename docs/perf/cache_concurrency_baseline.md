# Cache miss 延迟与请求并发基线

日期：2026-07-19

## 版本边界

| 项目 | 内容 |
| --- | --- |
| 分支 | `feat/cache-miss-concurrency-roadmap-v1` |
| M0 HEAD | `5a7ae1e 完成前端与存储优化路线审计` |
| 默认预测器 | BTB + 2-bit BHT + RAS |
| 发射与提交 | slot0 完整，slot1 simple ALU；4R2W、真双写回和双提交 |
| 固定比赛频率 | 60 MHz |
| 默认工程 define | 仅既有 `MYCPU_DISABLE_ADJACENT_FQ_PREFETCH` |

开始 M0 时，`CSR_regfile.v`、`mycpu_core_sram.sv`、
`sram_axi_bridge_2x1.v` 和 `tlb.v` 已有不属于本路线的工作区修改。本路线不读取这些
修改的差异，不覆盖且不提交它们。除这些文件外，M0 开始时 `IP/myCPU` 工作区干净。

默认不启用相邻指令无损入队、store buffer、slot1 load/mul/branch/store、attached
replay 或 gshare direction。本路线不修改 DMW、TLB、MAT、设备窗口属性、除法 IP、
比赛 SoC 外部接口和稳定的双路 debug/Difftest 结构。

## 已冻结的验证结果

M0 没有行为变化，复用当前 HEAD 在上一条路线结束时完成并写入仓库文档的正式证据。
原始 `/tmp` 日志不再存在，因此本文件不把它们列为仍可访问的产物；可追溯结论以
`frontend_memory_roadmap_completion.md`、`branch_redirect_reevaluation_m7.md` 和
`timing_headroom_recovery.md` 为准。

| 门禁 | 当前最终默认 BHT 结果 |
| --- | --- |
| direct Difftest | func_lab3/4/6/7/8/9/14/15/19/advance，10/10 |
| Dhrystone | 正确结束；上一轮固定窗口基线 58,928 cycles |
| CoreMark 10 | CRC `e714/1fd7/8e3a/fcaf` 正确；固定窗口基线 5,011,599 cycles |
| 代表项 | stream_copy、inner_product、lookup_table、fireye_D1 均 PASS |
| nscscc_func | 58/58 |
| nscscc_perf | 默认行为两遍均 20/20；固定 60 MHz |
| Linux 5.14 | 上板进入 `/ #`，无 panic |
| 最终 bitstream | 从最终默认 BHT 源码强制重建并回写板卡 |

正式性能按两遍 CPU/SoC count 的几何平均判断，不根据 WNS 推算提频收益。上一轮 BHT
两遍自身最大波动达到 1.0268%，后续小于该量级的变化不能单独作为默认保留依据。

## Cache 与 refill 结构

当前 ICache/DCache 共用 `cache.v`：2 路、256 组、每行 4 个 32-bit bank，即 16 B
cache line。DCache cached miss 从 `{tag,index,4'b0}` 发起长度 3 的 4-beat word
burst。现有状态机按 `MISS -> REPLACE -> REFILL` 串行执行，refill 固定写 bank0、
bank1、bank2、bank3；普通 miss 在第四个 beat 到达时产生 `cpu_data_ok`。refill 期间
`addr_ok` 为 0，不能接受其他 Cache 访问。

脏 victim 在 refill 前写回完整 128-bit line。tag/valid 和 dirty RAM 在 REFILL 阶段
被更新；普通 cached load/store、uncached/MMIO 和 CACOP 在 wrapper 中串行仲裁。
当前 Cache 接口没有 request ID、flush generation 或 kill 输入，因此不能在 Cache
内部识别“原始请求已被 older flush 杀死”；这一接口事实必须在 early restart 前解决
或证明流水线不会在未完成 data 请求上形成该状态。

## 已有性能归因

上一轮相同默认行为的六项窗口数据如下。这里的 load/store miss 和等待用于选择 M1
样本，不代替本路线新增的逐 miss refill 统计。

| 程序 | cycles | cached load miss | cached store miss | cached load miss wait | refill wait |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 58,928 | 3 | 9 | 45 | 181 |
| CoreMark | 5,011,599 | 0 | 29 | 0 | 428 |
| stream_copy | 134,767 | 337 | 267 | 5,443 | 8,369 |
| inner_product | 3,044,019 | 50 | 53,252 | 782 | 714,513 |
| lookup_table | 1,226,383 | 73 | 11,583 | 1,120 | 156,496 |
| fireye_D1 | 3,875,731 | 39,128 | 17,265 | 606,683 | 760,609 |

CoreMark 窗口 IPC 为约 0.488，FQ empty 仍约 45%；较早的同配置快照中
single-outstanding gap 为 84,415 cycles。DCache load miss 的明确压力集中在
fireye_D1 和 stream_copy；M1 必须测量 critical beat、最终响应和 refill tail 的真实
间隔，不能从总 refill wait 直接推断 early restart 收益。

## 时序与资源

| 60 MHz 最终默认 BHT | 全设计 | CPU 时钟域 |
| --- | ---: | ---: |
| WNS | +0.134 ns | +0.134 ns |
| WHS | +0.050 ns | +0.064 ns |

`u_cpu` 使用 17,976 LUT、12,650 FF、4 BRAM18、8 DSP。当前 WNS 位于
0.10～0.30 ns 的谨慎推进区；M1 统计必须只存在于仿真，M2 之后每个行为版本都要读取
真实 routed critical path。

## M0 决策

冻结当前 BHT 默认行为作为唯一 M0 比较点。M1 只增加仿真统计，采集至少上述六项，
并按 `early_restart_savable`、`critical_word_first_savable` 和
`refill_tail_block_savable` 选择唯一行为实验。M1 不以“完成统计”为路线终点。
