# 双发 v1 simple ALU bring-up 记录

## 版本定位

当前工作基于稳定基线：

| 项目 | 内容 |
| --- | --- |
| branch | `feat/dual-issue-gshare-roadmap` |
| baseline commit | `990ca93 放宽同线第二指令访存入队策略` |
| 默认行为 | 默认启用 slot1 simple ALU 发射框架；`MYCPU_DISABLE_SLOT1_DUAL_ISSUE` 仅作隔离调试宏 |

这一版是 correctness bring-up，不是最终性能版双发。外部 debug/Difftest 仍是单提交表达能力，因此 slot1 结果没有直接双写 GPR，而是进入内部 pending queue，在 slot0 older 指令完成后串行写回并上报 debug/Difftest。

## 实现范围

| 文件 | 改动 |
| --- | --- |
| `if_stage.sv` | Fetch Queue 增加 head/head+1 two-peek，支持在 ID 确认成对发射时 pop2。 |
| `id_stage.sv` | 增加 slot1 候选译码、simple ALU legality、RAW/WAW/在途目的寄存器保守检查、slot1 ALU 结果生成。 |
| `regfile.v` | 增加第 3/4 读端口供 slot1 读取源寄存器。 |
| `mycpu_core_sram.sv` | 增加 slot1 pending queue，把 slot1 写回/debug/Difftest 串行接入现有单提交路径。 |

当前成对发射条件是 `slot0 full/head + slot1 simple ALU` 的保守版本：

1. slot0 必须是有效 head 指令，没有取指/译码异常，且不是 predicted-taken branch 的 head。
2. slot1 必须是普通 simple ALU，不允许 load/store、branch/jump、CSR/TLB、CACOP/IBAR/DBAR、mul/div、syscall/break/ertn/idle、rdcnt/cpucfg 或异常类指令。
3. 两条指令 PC 必须连续，不能有 RAW/WAW，slot1 源寄存器不能命中 EX/MEM/WB/当前 ID 的在途写回。
4. slot1 pending queue 必须为空；slot1 仍串行接入单写回/单 debug 路径。

## 验证结果

| 项目 | 结果 |
| --- | --- |
| Verilator 默认构建 | 通过 elaboration/C++ build。 |
| Verilator 默认 Dhrystone | slot0-full 条件后 PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273`。早先 simple/simple 条件结果为 `47551`。 |
| Verilator slot1 禁用隔离 Dhrystone | 输出正确性能数据，`Dhrystone/s = 47870`，`cycles = 16028053`，`IPC = 0.334929`；结果打印后未自动退出，手动中断。 |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，结束时间 `2026-07-06 15:00:21`，Vivado run elapsed `00:02:02`。 |
| nscscc-team 上板功能测试 | 当前 bit 为 `RUN_FUNC_TEST`，VIO `func` 读数 `3a00003a`，对应 58 点全部通过。 |
| `func_lab*` Verilator direct Difftest | 2026-07-11 使用当前 IF redirect cut RTL 重编译 `RUN_FUNC + TRACE_COMP` testbench，运行时关闭 golden trace；`func_lab3/4/6/7/8/9/14/15/19/advance` 10/10 到达 test end，10 次 `Difftest enabled`、10 次 `END by Syscall`，无 mismatch。早先 `func_lab3/4` 未结束是误用了 `RUN_C` testbench，不作为结果。 |
| `nscscc_perf` | 已补跑真实上板 VIO 20 项。`soc_config.vh` 切到 `RUN_PERF_TEST`，`jtag_axi_master.tcl` 下载 `software/examples/nscscc_perf/obj/allbench/inst_data.bin`，重新生成 bit 后执行 `vio.tcl perf`。`perf_vio.csv` 共 20 行，20/20 `correct_flag=1`。 |
| CoreMark standalone | PASS，程序打印 `Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`；包装层自然到达 end PC，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |
| Linux system_run bit | 已用当前代码重建 `fpga/loongson/2023.2/system_run` 并下载到板；2026-07-11 连续串口重试确认 Linux boot-progress 通过。 |
| Vivado nscscc-team WNS/WHS | 功能 bit routed timing 通过，WNS `0.088 ns`、WHS `0.041 ns`；性能 bit routed timing 通过，WNS `0.186 ns`、WHS `0.052 ns`。 |
| Vivado Linux system_run WNS/WHS | 当前 system_run routed timing 通过，WNS `0.630 ns`、WHS `0.059 ns`，bit 生成时间 `2026-07-06 15:22`。 |

后续 metadata-only gshare plumbing 加入后，nscscc-team `RUN_PERF_TEST` bit
已在当前工作区重新生成：

| 项目 | 结果 |
| --- | --- |
| bitstream | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`，生成时间 `2026-07-07 13:23:44`。 |
| probes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.ltx`，生成时间 `2026-07-07 13:23:44`。 |
| timing | WNS `0.263 ns`、WHS `0.057 ns`，all user specified timing constraints met。 |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，`----PASS!!!`，Vivado 结束时间 `2026-07-07 13:35:06`。 |
| nscscc_perf VIO | PASS，当前 metadata-only gshare 工作区 bit 上板 20/20 `correct_flag=1`，结果文件 `fpga/nscscc-team/run_vivado/project/perf_vio.csv`，Vivado 结束时间 `2026-07-07 13:30:12`。 |
| 频率口径 | nscscc-team 上板 PLL 配置为 `cpu_clk = 60 MHz`；`soc_config.vh` 中 `91MHz` 注释对应 `SIMULATION && SIMU_USE_PLL==0` 的仿真路径。 |

metadata-only gshare 加入后，相对上一版双发 v1 的上板 20 项性能基本持平；相对
`b40016c` 固定频率基线仍为负收益：

| 对比对象 | SoC geometric mean speedup | CPU geometric mean speedup | 结论 |
| --- | ---: | ---: | --- |
| 双发 v1、gshare metadata-only 之前 | `1.000321x` | `1.000321x` | 基本无变化，符合“只接入元数据、不改变预测选择”的预期。 |
| `b40016c` baseline | `0.979891x` | `0.979758x` | 同频 count 仍慢，不能作为性能优化点。 |

这里的性能判断按当前 board PLL 固定 60MHz 处理。若后续实际提高频率，需要用
`time ~= count / frequency` 重新比较；本阶段只把 WNS 作为 timing 余量记录。
也就是说，仅凭 cycle/count 变多不能在所有频率配置下断言实际时间变差；但在
当前没有改 PLL、频率固定的阶段，nscscc_perf 的 SoC/CPU count 仍是主要性能
判断口径，WNS 只说明 timing headroom。

gshare speculative-history/prediction-latch 修复后，当前源码又补跑了正式功能和性能上板：

| 项目 | 结果 |
| --- | --- |
| nscscc-team `RUN_FUNC_TEST` | PASS，VIO 返回 `3a00003a`、`led0=1`、`led1=1`；timing WNS `0.247 ns`、WHS `0.050 ns`。 |
| nscscc-team `RUN_PERF_TEST` | PASS，VIO `nscscc_perf` 20/20 `correct_flag=1`；timing WNS `0.542 ns`、WHS `0.050 ns`。 |
| 结果文件 | `fpga/nscscc-team/run_vivado/project/perf_vio_current_latch.csv`。 |
| 相对 metadata-only | SoC geometric mean speedup `1.000178x`，CPU geometric mean speedup `1.000173x`，固定频率基本持平。 |
| 相对 `b40016c` | SoC geometric mean speedup `0.980065x`，CPU geometric mean speedup `0.979928x`，固定频率仍为负收益。 |

官方功能测试入口确认如下：

1. 功能测试源目录是 `software/examples/nscscc_func/`。
2. 性能测试源目录是 `software/examples/nscscc_perf/`。
3. `sims/verilator/run_prog/func/func_lab*` 是 Chiplab/课程阶段性或 smoke 用例，不等价于团体赛正式功能测试。

## 性能结论

当前默认双发 v1 对 Dhrystone 没有提升，反而比禁用 slot1 慢。slot0-full 条件比早先 simple/simple 条件更接近目标结构，但由于 slot1 pending queue 会阻塞 ID，Dhrystone 更差：

| 版本 | Dhrystone/s | cycles | IPC |
| --- | ---: | ---: | ---: |
| slot1 disabled / baseline-like | 47870 | 16028053 | 0.334929 |
| default simple/simple 旧条件 | 47551 | 16034595 | 0.334484 |
| default slot0 full + slot1 simple ALU | 46104 | 16035149 | 0.334273 |

主要原因是当前为了适配单提交 debug/Difftest，slot1 pending queue 会让 ID 在 pending 未提交时停顿；放宽 slot0 后会制造更多 pending，反而更容易阻塞前端。这抵消了 simple ALU 第二槽带来的发射收益。该版本的价值是验证结构能跑通 58 点和上板/timing，不应被包装成性能提升。

CoreMark standalone 本轮只用于正确性 smoke 和粗略性能观察，尚未与 slot1 disabled 做 A/B 对比。当前 `slot0 full + slot1 simple ALU` 结果为 `154.898031 Iterations/Sec`、`1.548980 CoreMark/MHz`、`IPC = 0.339477`。

2026-07-08 额外做过一次“WB drain + pending 期间放开 ID”的结构实验，目标是减少
`slot1_commit_busy` 对前端/ID 的全局阻塞。实验结果：

| 版本 | Dhrystone | CoreMark | 结论 |
| --- | --- | --- | --- |
| drain 放开实验 | 两次 240s 限时均未到达 UART/结束点 | 未继续跑 | 不保留。年轻 redirect/flush 与 older pending slot1 的 age 关系不完整。 |
| drain + simple-ALU-only age 栅栏 | 240s 限时未到达 UART/结束点 | 未继续跑 | 不保留。局部 `ds_allowin`/`ws_allowin` 栅栏仍有前进性/背压问题。 |
| drain + PC 匹配 flush + pending RAW stall | 180s 限时未到达 UART/结束点 | 未继续跑 | 不保留。收窄 flush 仍不能解决单提交下的前进性问题。 |
| drain + simple-ALU-only 类型门控 + pending RAW stall | 180s 限时未到达 UART/结束点 | 未继续跑 | 不保留。补齐年轻指令类型栅栏后仍卡死，说明局部门控路线不足以表达 retire age。 |
| 撤回 drain 后恢复版 | PASS，`cycles = 16035149`，`IPC = 0.334273` | PASS，`cycles = 10304048`，`IPC = 0.339477`，`CoreMark/MHz = 1.548980` | 回到已知稳定状态。 |

这次实验说明，仅靠在现有单提交口旁边插一个 drain 空拍不足以安全减少
pending 阻塞。后续要么做完整 retire/commit queue age 管理，要么扩展真正双提交
debug/Difftest；不应把未通过 standalone 的 drain 门控留在默认 RTL 中。

2026-07-09 已补做“年轻指令只允许 simple ALU”的完整局部门控版本，仍然超时。
因此下一步不再建议继续组合 `ds_allowin`、`ws_allowin`、flush 条件的小修小补；
应把顺序退休显式建模为 retire queue/commit arbiter，再谈减少
`slot1_commit_busy` 对 ID 的阻塞。

随后做了一个默认等价的结构重构：把已经验证稳定的 slot1 pending 提交逻辑从
`mycpu_core_sram.sv` 提取为独立 `slot1_commit_queue.sv`。该版本不放宽 ID
阻塞，也不改变 debug/Difftest 单提交流程，只把 retire/commit 边界模块化，
作为后续显式 age/retire queue 的落点。

| 版本 | Dhrystone | CoreMark | 结论 |
| --- | --- | --- | --- |
| `slot1_commit_queue.sv` 提取后 | PASS，`cycles = 16035149`，`IPC = 0.334273` | PASS，`cycles = 10304048`，`IPC = 0.339477`，`CoreMark/MHz = 1.548980` | 与提取前稳定结果一致，属于行为等价的结构重构。 |

同日继续把 slot1 提交包封装为 `slot1_commit_entry_t`。ID 不再向顶层输出分散的
`slot1_wait_pc`、`slot1_pc`、`slot1_rf_*` 线，而是输出一个完整 entry；
`slot1_commit_queue.sv` 保存这个 entry 并串行退休。该改动为后续显式
retire queue/commit arbiter 扩展 age token 和 flush age 信息预留了边界。

| 版本 | Dhrystone | CoreMark | 结论 |
| --- | --- | --- | --- |
| `slot1_commit_entry_t` 封装后 | PASS，`cycles = 16035149`，`IPC = 0.334273` | PASS，`cycles = 10304048`，`IPC = 0.339477`，`CoreMark/MHz = 1.548980` | 与封装前稳定结果一致，仍是行为等价的结构重构。 |

同一版继续补跑官方 `nscscc_func` xsim。第一次启动仿真时 Vivado 工程未包含新增的
`slot1_commit_queue.sv`，elaboration 报 `Module <slot1_commit_queue> not found`；
这不是 RTL 行为失败。随后在仿真 TCL 中显式 `add_files` 该文件并重新运行：

| 项目 | 结果 |
| --- | --- |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，最后一项 `Number 8'd58 Functional Test Point PASS!!!`，随后 `Test end!` / `----PASS!!!`。 |
| Vivado xsim 时间 | `2026-07-09 15:01:17` 结束，simulation elapsed `00:01:24`。 |
| 配置恢复 | 仿真结束后 `chip/soc_demo/nscscc-team/soc_config.vh` 已恢复为 `RUN_PERF_TEST`，不作为本轮持久改动。 |

随后继续把 queue -> ID 的 pending 信息整理为 `slot1_commit_status_t`。当前 ID
仍只使用 `status.valid` 作为原 `slot1_commit_busy`，所以不放开任何年轻指令，
也不改变 pair legality；新增的 `older_seen`、`wait_pc`、slot1 PC 和 GPR 写回
字段只是为后续显式 retire/commit queue 的 age-aware hazard 与提交仲裁预留接口。

| 版本 | Dhrystone | CoreMark | 结论 |
| --- | --- | --- | --- |
| `slot1_commit_status_t` 提取后 | PASS，`cycles = 16035149`，`IPC = 0.334273` | PASS，`cycles = 10304048`，`IPC = 0.339477`，`CoreMark/MHz = 1.548980` | 与提取前稳定结果一致，属于行为等价的结构重构。 |

`slot1_commit_status_t` 提取后又补跑官方 `nscscc_func` xsim：

| 项目 | 结果 |
| --- | --- |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，最后一项 `Number 8'd58 Functional Test Point PASS!!!`，随后 `Test end!` / `----PASS!!!`。 |
| Vivado xsim 时间 | `2026-07-09 21:49:37` 结束，simulation elapsed `00:01:24`。 |
| 配置恢复 | 仿真结束后 `chip/soc_demo/nscscc-team/soc_config.vh` 已恢复为 `RUN_PERF_TEST`，不作为本轮持久改动。 |

`slot1_commit_status_t` 提取后还重新生成了 `nscscc-team` 的 `RUN_PERF_TEST`
bitstream。第一次直接执行工程原 `bit.tcl` 时 Vivado 报
`write_bitstream` 已经 up-to-date，因此不能作为当前 RTL 的新证据；随后通过
`reset_run synth_1` 强制从综合开始重建，确认 bitstream、probes 和 timing
report 都来自当前源码。

| 项目 | 结果 |
| --- | --- |
| bitstream | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`，生成时间 `2026-07-09 22:40:45`。 |
| probes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.ltx`，生成时间 `2026-07-09 22:40:45`。 |
| timing report | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/timing_summary_status_t_perf.rpt`，生成时间 `2026-07-09 22:41:02`。 |
| routed timing | Post Routing Timing Summary：WNS `0.057 ns`、WHS `0.055 ns`、TNS/THS 均为 `0.000`。 |
| `cpu_clk` | timing report 中 `cpu_clk = 60.000 MHz`、period `16.667 ns`；clock table 中 WNS `0.057 ns`、WHS `0.058 ns`。 |
| timing 结论 | `All user specified timing constraints are met.` |
| 当前缺口 | 该 bit 尚未补跑最新 RTL 对应的 `nscscc_perf` VIO 20 项；上一轮 VIO 20/20 通过属于 gshare prediction-latch 修复后的版本。2026-07-09 23:09 曾尝试用该 bit 执行 `vio.tcl perf`，Vivado 在 `open_hw_target localhost:3121/xilinx_tcf/Digilent/210251A08870` 阶段报 `No devices detected`，未进入 program/download/benchmark 循环，未生成新的 `perf_vio.csv`。 |

性能判断口径也需要分清：如果未来 WNS 增大并实际调整 PLL，提高频率后应比较
`time ~= count / frequency`。本阶段没有改频率，所以上表和 nscscc_perf A/B 仍按
固定频率下的 cycle/count 与 benchmark 分数判断。

2026-07-10 又补了一步默认等价的 retire policy 边界提取。ID 内部新增
`slot1_retire_policy_block_id`、`slot1_retire_policy_block_pair` 和
`slot1_retire_policy_block_drain` 三个策略信号，当前仍全部等价于
`slot1_commit_status.valid`。因此该改动不放开年轻指令，不改变 pair issue
条件，不改变 `ds_allowin` 的实际行为；它只是把后续 age-aware retire queue 要
替换的控制点集中起来。

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS。`run_prog` 下用临时 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include` 让 `mycpu_profile.vh` include 到 fallback `soc_config.vh`；`compile.log` 无 `%Error`。 |
| CoreMark standalone | PASS，`Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |
| Dhrystone standalone | 本轮临时尝试过一次，已打印 benchmark 变量正确性段，但未保留完整 `test end`/cycle 证据；不计为新的正式 PASS。 |

随后把上述三个策略信号进一步收敛到 `id_stage.sv` 同文件内的
`slot1_retire_policy` 模块。没有新增独立 `.sv` 文件，避免 Vivado 工程遗漏新源
文件；默认输出仍全部等价于 pending valid，行为不变。

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS。使用临时 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include`，`compile.log` 无 `%Error`。 |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273`。 |
| CoreMark standalone | PASS，`Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |

同一 `slot1_retire_policy` 同文件模块版本继续补齐官方验证：

| 项目 | 结果 |
| --- | --- |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，最后一项 `Number 8'd58 Functional Test Point PASS!!!`，随后 `Test end!` / `----PASS!!!`。Vivado 结束时间 `2026-07-10 14:00:48`，仿真 elapsed `00:02:03`。 |
| 配置恢复 | 仿真前临时把 `chip/soc_demo/nscscc-team/soc_config.vh` 切为 `RUN_FUNC_TEST`，结束后恢复为测试前的 `RUN_PERF_TEST`，不作为持久改动。 |
| nscscc-team `RUN_PERF_TEST` bitstream | PASS。强制 `reset_run synth_1` 后重新生成，`soc_top.bit` 时间 `2026-07-10 14:25:03`，`soc_top.ltx` 时间 `2026-07-10 14:25:04`。 |
| timing report | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/timing_summary_policy_module_perf.rpt`，时间 `2026-07-10 14:25:28`。 |
| routed timing | Post Routing Timing Summary：WNS `0.529 ns`、WHS `0.052 ns`、TNS/THS 均为 `0.000`；`All user specified timing constraints are met.` |
| `cpu_clk` | timing report 中 `cpu_clk = 60.000 MHz`、period `16.667 ns`；CPU clock table WNS `0.617 ns`、WHS `0.062 ns`。 |
| nscscc_perf VIO | PASS，`fpga/nscscc-team/run_vivado/project/perf_vio.csv` 共 20 项，20/20 `correct_flag=1`，Vivado 结束时间 `2026-07-10 14:43:28`。 |

当前 `nscscc_perf` CSV 与上一份 `perf_vio_current_latch.csv` 对比，在固定 60MHz
口径下基本持平但没有提升：

| 对比对象 | SoC geometric mean speedup | CPU geometric mean speedup | 结论 |
| --- | ---: | ---: | --- |
| `perf_vio_current_latch.csv` | `0.999964x` | `0.999964x` | 行为等价结构重构，固定频率下无性能提升。 |
| `b40016c` baseline | `0.980030x` | `0.979892x` | 固定频率仍为负收益，不作为性能优化点。 |

2026-07-10 继续处理 Linux `system_run` 的真实负时序。`slot1_retire_policy`
同文件模块版本在 Linux 工程上出现 WNS `-0.628 ns`，最差路径从 EX
地址/异常/TLB 经过 redirect target、IF `nextpc` 和 ICache 地址路径。为切断
这条路径，在 `if_stage.sv` 内把 redirect target 先锁存到 IF 本地 pending
寄存器，下一拍再驱动取指地址选择。该改动是 timing 修复，默认启用。

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS，临时 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include`。 |
| Verilator `func_lab*` direct Difftest | PASS，2026-07-11 当前 RTL 下 10/10 到达 test end，10 次 `Difftest enabled`、10 次 `END by Syscall`，无 mismatch。 |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273`。 |
| CoreMark standalone | PASS，`Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |
| 官方 `nscscc_func` xsim | PASS，58/58，最后一项 `Number 8'd58 Functional Test Point PASS!!!`，随后 `Test end!` / `----PASS!!!`。Vivado 结束时间 `2026-07-10 19:51:41`。 |
| Linux `system_run` timing | 切分前 WNS `-0.628 ns`、WHS `0.053 ns`；切分后 WNS `0.708 ns`、WHS `0.051 ns`，`All user specified timing constraints are met.` |
| Linux `system_run` bit | `fpga/loongson/2023.2/system_run.runs/impl_1/soc_top.bit`，生成时间 `2026-07-10 20:09:04`。 |
| Linux `system_run` 上板 | PASS。2026-07-11 11:07 重新下载同一 bit，PMON 启动并自动完成 `load /dev/mtd0`，entry `a07c5c28`，随后按保存参数执行 `g`。串口进入 Linux 5.14，完成 CPU/cache、EENTRY/TLBR entry、内存、RCU、网络、8250 串口和 NAND 初始化，继续扫描 NAND bad block；采集区间无 panic。此前 `g` 后无输出的记录受分段采集和命令时序影响，不再作为失败证据。 |
| nscscc-team `RUN_PERF_TEST` timing | WNS `0.114 ns`、WHS `0.015 ns`，`cpu_clk = 60 MHz`。 |
| nscscc_perf VIO | PASS，20/20 `correct_flag=1`，Vivado 结束时间 `2026-07-10 20:46:03`。 |

切分后的正式 `nscscc_perf` 20 项相对上一份 `perf_vio_current_latch.csv` 在固定
60MHz 口径下仍基本持平但没有提升：

| 对比对象 | SoC geometric mean speedup | CPU geometric mean speedup | 结论 |
| --- | ---: | ---: | --- |
| `perf_vio_current_latch.csv` | `0.999825x` | `0.999835x` | 固定频率略慢，约 `0.0166%` CPU count。 |
| 切分前 `slot1_retire_policy` 同文件模块版 | `0.999861x` | `0.999871x` | IF redirect cut 性能代价很小。 |

因此这轮不把 IF redirect cut 记作性能优化；保留它的理由是 Linux 工程 timing
从负 slack 修到正 slack，并且官方功能/性能正确性通过。

## nscscc_perf 上板结果

本次有效性能测试配置：

1. `chip/soc_demo/nscscc-team/soc_config.vh`：`RUN_PERF_TEST`。
2. `fpga/nscscc-team/run_vivado/jtag_axi_master.tcl`：下载 `software/examples/nscscc_perf/obj/allbench/inst_data.bin`。
3. bitstream：`fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`，生成时间 `2026-07-06 15:51:26`。
4. 采样命令：在 `fpga/nscscc-team/run_vivado/project` 执行 `vio.tcl perf`。
5. 结果文件：`fpga/nscscc-team/run_vivado/project/perf_vio.csv`，生成时间 `2026-07-06 15:55:27`。

| # | benchmark | correct | SoC count | CPU count |
| ---: | --- | ---: | ---: | ---: |
| 1 | bitcount | 1 | `0072ff65` | `0044f5fb` |
| 2 | bubble_sort | 1 | `05e55ff8` | `03899703` |
| 3 | coremark | 1 | `0959e9ef` | `059c4cf1` |
| 4 | crc32 | 1 | `05593bff` | `033528e4` |
| 5 | dhrystone | 1 | `001fead3` | `00131db0` |
| 6 | quick_sort | 1 | `02e18dac` | `01ba7cb6` |
| 7 | select_sort | 1 | `02946ea1` | `018c391e` |
| 8 | sha | 1 | `0663ee9a` | `03d52452` |
| 9 | stream_copy | 1 | `006b9249` | `00408180` |
| 10 | stringsearch | 1 | `0091f734` | `00459a9c` |
| 11 | fireye_A0 | 1 | `0274c0b4` | `0179371e` |
| 12 | fireye_B2 | 1 | `00af349a` | `00691629` |
| 13 | fireye_C0 | 1 | `016b8127` | `00da10fc` |
| 14 | fireye_D1 | 1 | `03a97688` | `023270b8` |
| 15 | fireye_I2 | 1 | `0a069936` | `0603eb03` |
| 16 | inner_product | 1 | `13e0d4dd` | `0bed4330` |
| 17 | lookup_table | 1 | `03ccfbcf` | `0247bdea` |
| 18 | loop_induction | 1 | `0d85ac91` | `081cf720` |
| 19 | my_memcmp | 1 | `04e8015d` | `02f19049` |
| 20 | minmax_sequence | 1 | `06e9d8df` | `0425dc63` |

结论：当前双发 v1 simple ALU bring-up 版本通过正式 `nscscc_perf` 上板正确性 20/20。

正式 b40016c baseline A/B 已补充到 `docs/perf/nscscc_perf_ab_slot1_fetch.md`。结果是：

| 指标 | 当前版相对 `b40016c` |
| --- | ---: |
| SoC geometric mean speedup | `0.979576x` |
| CPU geometric mean speedup | `0.979444x` |
| SoC arithmetic average improvement | `-2.106193%` |
| CPU arithmetic average improvement | `-2.119861%` |

因此当前双发 v1 只能作为 correctness bring-up 记录，不作为性能优化提交点。

## 保留判断

建议暂时保留为双发 bring-up 分支状态用于分析，但不作为性能版提交点，也不把它确认为新的正式 baseline。下一步有两条路线：

1. 如果继续双发路线：先重做提交路径，避免 slot1 pending 阻塞 ID；但这会触及双提交 debug/Difftest 表达能力，需要更大范围设计，不能在当前约束下随手改外部 testbench。
2. 如果优先性能基线：回退到 `990ca93`/`b40016c` 附近的稳定前端，再做分支预测或前端优化 A/B。

当前不做：

1. 不开放 slot1 load/store/branch/CSR/TLB/CACOP/IBAR/DBAR/mul/div/exception/ERTN/IDLE。
2. 不修改 DMW/TLB/MAT，也不把设备窗口改 cached。
3. 不改外部调试接口去硬匹配双提交。
4. 不因为 Dhrystone 无提升就停下不可验证地乱放开第二槽。

## 年龄感知提交实验结论

2026-07-11 尝试在 pending slot1 的 older slot0 已发射后，继续允许年轻的
simple ALU 进入流水线，并在 slot1 提交前预留一个空 WB 周期。10 项 Verilator
功能样例与 Dhrystone 均可运行，Dhrystone 从 `16035149` 降至 `16029055`
cycles；但 CoreMark 自校验出现错误：`crclist=0xd6b0`、`crcstate=0x8e44`，
期望分别为 `0xe714`、`0x8e3a`。给 slot0 PC 命中补充 issued 门控后，寄存器
Difftest 不再报错，但 CoreMark CRC 仍错误，说明该方案没有完整维持年轻结果、
访存副作用和串行 debug 提交之间的架构顺序。

该实验已全部撤回。撤回后的保守版本重新编译并通过 CoreMark 自校验，恢复为
`Correct operation validated`、`10304048 cycles`、`3497989 instructions`、
IPC `0.339477`。因此不保留基于 PC 匹配和临时 WB 空泡的提前放行方案；后续若
继续优化提交路径，必须使用显式年龄 token 和统一的顺序 retire 边界，不能仅靠
动态 PC 相等判断指令身份。

## Linux 独立重试

2026-07-11 11:32 再次下载同一份已通过 timing 的 `system_run` bit。Vivado
确认 `End of startup status: HIGH`，PMON 自动从 `/dev/mtd0` 加载 ELF，入口
为 `a07c5c28`，随后自动执行保存的 `g` 参数。串口再次进入 Linux 5.14，完成
内存、RCU、网络、8250 串口初始化并进入 NAND bad-block 扫描，采集期间无
panic。日志保存在 `/tmp/linux_retry_20260711.log`。这次下载、PMON 倒计时、
NAND load 和内核输出为一次连续采集，可排除先前等待交互造成的时间判断偏差。

## 2026-07-12 WB attached replay

slot1 的 `valid/pc/rf_we/waddr/wdata` 现在随 slot0 经过 DS/ES/MS/WS；slot0
提交后的下一拍，WB 仅回放 slot1 的 GPR 写回和原有单提交 debug 事件。该方案
替换了不可靠的动态 PC 匹配，不修改外部 debug/Difftest 接口。

pending slot1 的旁路优先于 ES/MS/WS；只在 slot0 已发射后放行一条年轻 simple
ALU，并阻止其对 pending 目的寄存器产生 WAW。slot1 仍禁止访存、branch、
CSR/TLB、缓存维护、mul/div、异常、ERTN、IDLE。为兼容不自动收录新 SV 源的
`system_run` 工程，queue 模块放在 `id_stage.sv`，独立文件只保留兼容占位。

| 项目 | 结果 |
| --- | --- |
| Verilator direct Difftest | PASS，`func_lab3/4/6/7/8/9/14/15/19/advance` 10/10 无 mismatch。 |
| standalone CoreMark | PASS，`Correct operation validated`，`10158002 cycles`、IPC `0.344464`、`CoreMark/MHz = 1.930215`。 |
| standalone Dhrystone | PASS，`16029093 cycles`、IPC `0.334682`、`Dhrystones/s = 47259`。 |
| 官方 `nscscc_func` xsim | PASS，58/58，`Test end!` / `----PASS!!!`。 |
| 当前 RTL `nscscc_perf` VIO | PASS，20/20 `correct_flag=1`，结束时间 `2026-07-12 12:54:54`。 |
| `RUN_PERF_TEST` timing | WNS `0.718 ns`、WHS `0.053 ns`；CPU 60MHz 时钟 WNS `0.718 ns`、WHS `0.060 ns`。 |
| Linux timing / 上板 | WNS `0.764 ns`、WHS `0.053 ns`；已进入 Linux 5.14，无早期 panic。 |

60MHz 固定时按 count 判断性能：相对 `perf_vio_current_latch.csv`，SoC/CPU
geometric mean speedup 为 `1.014514x`/`1.014610x`，故保留；相对 `b40016c`
仍为 `0.994289x`/`0.994244x`，落后约 `0.57%`，不能称为超过全局性能基线。
