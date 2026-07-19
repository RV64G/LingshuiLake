# 流水线切分决策记录

## 当前结论

2026-07-10 在 Linux `system_run` 工程上发现真实负 slack 后，已经按 timing
report 做了一次定点 IF 重定向切分。该切分只在 `IP/myCPU/if_stage.sv`
内把 EX/地址翻译侧来的 `fetch_ctrl.redirect_target` 先锁存到 IF 本地
`redirect_target_r`，下一拍再用于 `nextpc`/取指地址选择；redirect/cancel
仍同拍冲掉旧路径和 Fetch Queue。

| 项目 | 切分前 | 切分后 |
| --- | ---: | ---: |
| Linux `system_run` WNS | `-0.628 ns` | `0.708 ns` |
| Linux `system_run` WHS | `0.053 ns` | `0.051 ns` |
| Linux CPU clock | `40 MHz` | `40 MHz` |
| nscscc-team `RUN_PERF_TEST` WNS | `0.529 ns` | `0.114 ns` |
| nscscc-team `RUN_PERF_TEST` WHS | `0.052 ns` | `0.015 ns` |
| standalone Dhrystone | `16035149` cycles | `16035149` cycles |
| standalone CoreMark | `10304048` cycles | `10304048` cycles |
| nscscc_perf CPU geometric speedup vs 切分前 | - | `0.999871x` |

这次切分是 timing bug 修复，不是性能优化。它增加一次 redirect/refetch
路径上的本地 pending 拍，固定频率 `nscscc_perf` 几何平均轻微变慢约
`0.0129%` CPU count，但把 Linux 工程从负时序修到正时序，保留。

## 历史结论

本轮不主动插入新的流水线寄存器。当前稳定基线 `990ca93 放宽同线第二指令访存入队策略` 的上板用 nscscc-team bitstream 已完成实现，`soc_top_timing_summary_routed.rpt` 显示：

| 项目 | 数值 |
| --- | --- |
| WNS | 0.088 ns |
| TNS | 0.000 ns |
| WHS | 0.041 ns |
| THS | 0.000 ns |
| cpu_clk WNS | 0.088 ns |
| cpu_clk WHS | 0.061 ns |

双发 v1 slot0-full 代码实现后，两个上板工程的结果都是正时序：

| 工程 | WNS | TNS | WHS | THS | 说明 |
| --- | ---: | ---: | ---: | ---: | --- |
| nscscc-team `RUN_FUNC_TEST` | 0.088 ns | 0.000 ns | 0.041 ns | 0.000 ns | 已生成 bit，并通过上板 VIO `3a00003a`。 |
| nscscc-team `RUN_PERF_TEST` | 0.186 ns | 0.000 ns | 0.052 ns | 0.000 ns | 已重新生成 bit，并通过上板 VIO `nscscc_perf` 20/20。 |
| loongson Linux `system_run` | 0.630 ns | 0.000 ns | 0.059 ns | 0.000 ns | 已生成 bit，并下载到板；串口进度待观察。 |

metadata-only gshare plumbing 加入后，当前工作区再次重建了 nscscc-team
`RUN_PERF_TEST` bit：

| 工程 | WNS | TNS | WHS | THS | 说明 |
| --- | ---: | ---: | ---: | ---: | --- |
| nscscc-team `RUN_PERF_TEST` + gshare metadata-only | 0.263 ns | 0.000 ns | 0.057 ns | 0.000 ns | bit 生成时间 `2026-07-07 13:23:44`；VIO `nscscc_perf` 上板 20/20 通过，Vivado 结束时间 `2026-07-07 13:30:12`。 |
| nscscc-team `RUN_FUNC_TEST` + gshare prediction latch | 0.247 ns | 0.000 ns | 0.050 ns | 0.000 ns | bit 生成时间 `2026-07-08 13:41:24`；VIO 功能上板返回 `3a00003a`、`led0=1`、`led1=1`。 |
| nscscc-team `RUN_PERF_TEST` + gshare prediction latch | 0.542 ns | 0.000 ns | 0.050 ns | 0.000 ns | bit 生成时间 `2026-07-08 17:30:33`；VIO `nscscc_perf` 上板 20/20 通过，Vivado 结束时间 `2026-07-08 17:34:15`。 |
| nscscc-team `RUN_PERF_TEST` + `slot1_retire_policy` module | 0.529 ns | 0.000 ns | 0.052 ns | 0.000 ns | 强制 `reset_run synth_1` 后重新生成当前 RTL bit，生成时间 `2026-07-10 14:25:03`；VIO `nscscc_perf` 上板 20/20 通过，Vivado 结束时间 `2026-07-10 14:43:28`。 |

这个结果说明当前双发 v1 不需要立即插入新的流水线寄存器。代码仍要按可切分边界组织，但第一版不盲目全局切 IF/ID/EX。

当前 nscscc-team 上板 bit 的 PLL 配置为 `cpu_clk = 60 MHz`，不是仿真路径
注释中的 `clk_91m`。所以本阶段性能结论仍按固定 60MHz 下的 VIO
`soc_count/cpu_count` 比较；WNS 只作为 timing 余量和潜在提频讨论的参考。
如果后续实际调整 PLL 频率，则要改用 `time ~= count / frequency` 比较，不再
只看 cycle/count。

## 决策阈值

| Vivado 结果 | 决策 |
| --- | --- |
| `WNS > 0.20 ns` | 不切流水线，继续推进功能。 |
| `0 < WNS <= 0.20 ns` | 不立即切，但记录 top critical path，下一阶段保守。当前基线属于此类。 |
| `WNS < 0` | 根据 top critical path 定点切 IF、ID 或 EX。 |
| `WNS < -0.50 ns` | 必须结构切分，不靠 directive 硬凑。 |

## 预留边界

| 边界 | 前半级 | 后半级 | 触发条件 |
| --- | --- | --- | --- |
| IF0 / IF1 | PC select、BPU/gshare index、BTB/BHT/GHR 读请求 | prediction result、next PC select、ICache request、FQ push | critical path 是 PC -> BPU/gshare -> next PC -> ICache request |
| ID0 / ID1 | FQ two-peek、双指令预译码、寄存器号提取、类型分类 | pair legality、RAW/WAW、结构冲突、hazard、regfile read、issue decision | critical path 是 FQ two-peek -> decode -> pair legality -> regfile/forward select |
| EX0 / EX1 | operand select、forward mux、simple ALU | branch compare/target、redirect、复杂 ALU 或 timing 修复 | critical path 是 forward mux -> ALU -> branch compare/redirect |

## 双发 v1 的写法要求

1. FQ two-peek/pop2 逻辑先保持在 `if_stage.sv` 内部，输出边界清楚，后续可以在 FQ -> ID 之间插 ID0/ID1。
2. ID 双译码不要散落到多个无名组合块；slot0/slot1 的 decode、类型判断、RAW/WAW、pair legality 要能自然分割。
3. slot1 simple ALU 的 EX/WB 元数据要与 slot0 分离，便于判断 critical path 是执行路径还是提交/debug 路径。
4. redirect/flush/exception/ERTN/IBAR/CACOP 仍走现有 older event 优先的统一仲裁，不在新边界制造第二套优先级。
5. 不因 timing 压力修改 DMW/TLB/MAT，也不把设备窗口改 cached。

## 切分时必须补充的记录

一旦实际插入 pipeline register，必须在本文件追加：

1. 原 critical path 摘要；
2. 为什么切这个位置；
3. 新增 pipeline register 名称和字段；
4. flush/redirect/exception/ERTN/IBAR/CACOP 如何穿过新边界；
5. 对 nscscc_func、nscscc_perf、standalone 的影响；
6. WNS/WHS 前后对比；
7. 是否保留本轮切分。

## 2026-07-10 IF redirect pending 切分

### 原 critical path

Linux `system_run` routed timing report
`timing_summary_policy_module_linux.rpt` 的 WNS 为 `-0.628 ns`。最差路径从
`exe_stage/ds_to_es_bus_r_reg[imm][2]` 出发，经 EX 地址/异常/TLB、
`bpu_update`/redirect target、IF `nextpc`/取指地址选择和 ICache 地址路径，
到达 `icache` data bank 输出寄存器。Data Path Delay 为 `25.265 ns`，
其中 route delay `18.349 ns`、logic delay `6.916 ns`，共 36 级逻辑。

### 切分位置

切在 IF 本地 redirect target 入口：

1. `fetch_ctrl.redirect_req` 仍然同拍 flush/cancel 旧路径。
2. redirect target 进入 `redirect_target_r` 和 `redirect_pending`。
3. `fetch_redirect_active` 只看注册后的 `redirect_pending`。
4. `fetch_redirect_pc` 只使用 `redirect_target_r`。

这样 EX/TLB/redirect target 不再同拍穿过 `nextpc`、取指地址翻译和 ICache
地址路径。

### 验证结果

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS，使用临时 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include`。 |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273`。 |
| CoreMark standalone | PASS，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |
| 官方 `nscscc_func` xsim | PASS，58/58，`----PASS!!!`，Vivado 结束时间 `2026-07-10 19:51:41`。 |
| Linux `system_run` bit | 生成成功，`soc_top.bit` 时间 `2026-07-10 20:09:04`。 |
| Linux `system_run` 上板 | PASS。2026-07-11 11:07 重新下载同一 bit 后连续采集串口：PMON 自动完成 `load /dev/mtd0`，entry `a07c5c28`，随后执行保存的 `g` 参数并进入 Linux 5.14；日志走过 EENTRY/TLBR entry、内存、RCU、PF_INET/PF_UNIX、8250 串口和 NAND 初始化，无早期 panic。此前分段操作得到的 `g` 后无输出不能证明 RTL 失败。 |
| Linux `system_run` timing | WNS `0.708 ns`，WHS `0.051 ns`，`All user specified timing constraints are met.` |
| nscscc-team `RUN_PERF_TEST` bit | 生成成功，`soc_top.bit` 时间 `2026-07-10 20:41:29`。 |
| nscscc-team `RUN_PERF_TEST` timing | WNS `0.114 ns`，WHS `0.015 ns`，`All user specified timing constraints are met.` |
| nscscc_perf VIO | PASS，20/20 `correct_flag=1`，Vivado 结束时间 `2026-07-10 20:46:03`。 |

### 性能影响

当前仍按固定 60MHz 的 nscscc-team 上板频率比较 cycle/count，不用 WNS 推断
性能提升。切分后相对 `perf_vio_current_latch.csv`：

| 对比对象 | SoC geometric mean speedup | CPU geometric mean speedup | 结论 |
| --- | ---: | ---: | --- |
| `perf_vio_current_latch.csv` | `0.999825x` | `0.999835x` | 基本持平，固定频率略慢。 |
| 切分前 `slot1_retire_policy` 同文件模块版 | `0.999861x` | `0.999871x` | timing cut 代价很小。 |

保留原因：Linux 工程从 WNS `-0.628 ns` 修到 `0.708 ns`，同时官方功能和性能
正确性都通过；固定频率性能损失小于 `0.02%`。

## 后续切分原则

当前已经打通 `slot0 full + slot1 simple ALU` 的功能测试、性能测试正确性和 bitstream/timing；metadata-only gshare 也已经通过 nscscc-team `RUN_PERF_TEST` bitstream/timing/上板 VIO 20 项。nscscc-team 功能/性能 bit 与 Linux system_run 的 WNS/WHS 均为正，提前切流水线会扩大 flush/exception/debug 状态空间，反而增加功能风险。第一版代码只预留 IF0/IF1、ID0/ID1、EX0/EX1 的组织边界，后续只有在真实 critical path 变成负 slack 时再定点处理。

2026-07-18 M7 复测 gshare 的 routed 全设计 WNS 为 `+0.048 ns`，进入暂停叠加区，
但该候选正式 20 项收益落在噪声内，已恢复 BHT。最终精确默认 BHT 强制重建的
全设计/CPU 域 WNS 均为 `+0.134 ns`，仍属谨慎推进区，不因已回退候选切流水线。详见
`timing_headroom_recovery.md`。

## 2026-07-12 时序复核

WB attached replay 没有引入新的负时序，且本轮不因 WNS 为正而调整 PLL：

| 工程 | CPU 频率 | WNS | WHS | 结论 |
| --- | ---: | ---: | ---: | --- |
| nscscc-team `RUN_PERF_TEST` | 60MHz | `0.718 ns` | `0.053 ns` | 全部约束满足。 |
| Linux `system_run` | 40MHz | `0.764 ns` | `0.053 ns` | 全部约束满足，且已上板进入 Linux 5.14。 |

频率固定时，性能结论只来自板端 count A/B；没有必要为正 slack 预先增加流水级或
调整频率，后续仅在出现真实负 slack 时定点处理。

## 2026-07-19 Cache 并发路线

本路线只有 `!SYNTHESIS` refill 统计，没有综合行为或新流水边界。最终时序继续采用 M0
精确默认 BHT：60 MHz 全设计/CPU WNS +0.134/+0.134 ns，WHS
+0.050/+0.064 ns。one-MSHR 下一阶段必须把 AXI critical response 先寄存进 MSHR，
不得形成 response 到 GPR 的长组合路径；是否切分只依据新的 routed top path。
