# 相邻指令无损入队 v1 实验

日期：2026-07-18

## 实验行为

实验版在 ICache 同拍返回 `pc` 与 `pc+4`、FQ 有两个空位、slot0 无取指异常且
预测不跳转时，将两个字作为独立 FQ entry 入队，不再把“进入 FQ”和“当前能否
作为 slot1 执行”绑定。ID 的 slot1 simple ALU 白名单没有放宽。

实验关闭宏为 `MYCPU_DISABLE_ADJACENT_FQ_PREFETCH`。关闭版恢复原有
`slot0 simple ALU && slot1 fetch whitelist` 入队条件。开启、关闭 bitstream 均由
同一份源码强制从 `synth_1` 重建。

更密集的 pair 暴露了定时中断和 CSR 边界问题。实验版曾加入：pair 接受和 DS
最终异常双重 kill、timer 到期窗口门控、interrupt-control CSR 串行化以及
`RDCNTID.W` 对 CSR.TID 的隐式 RAW 检测。加入后 10 项 Verilator Difftest 和
官方 xsim `nscscc_func` 58/58 均通过。

## Standalone A/B

两版均为 `CPU_2CMT=y`、完整 TLB/MMU、固定总线随机种子、NEMU direct
Difftest。

| 测试 | 关闭 | 开启 | 变化 |
| --- | ---: | ---: | ---: |
| CoreMark 10 ticks | 5,021,690 | 4,091,852 | -18.52% |
| CoreMark/MHz | 1.991361 | 2.443881 | +22.72% |
| Dhrystones/s | 56,275 | 55,804 | -0.84% |
| Dhrystone total clocks | 16,015,554 | 16,030,159 | +0.09% |

CoreMark CRC 均为 `e714/1fd7/8e3a/fcaf`；Dhrystone 所有 should-be 正确；四次
均到 Difftest test end。开启版 CoreMark 的 adjacent refetch 从 1,066,045 降至
0，FQ empty 从 2,263,514 降至 1,172,665。Standalone 因此给出很强的正向信号，
但它不能替代官方 20 项。

## 官方 nscscc_perf A/B

固定 60 MHz。开启、关闭版本各自使用同一 bitstream 连跑两遍，四遍均为
20/20，所有 `correct_flag=1`。下表收益按两遍 CPU count 均值计算，正数表示
开启版更快。

| 测试 | CPU count 收益 |
| --- | ---: |
| bitcount | +0.649592% |
| bubble_sort | +0.034188% |
| coremark | -0.386924% |
| crc32 | -0.259868% |
| dhrystone | -0.182584% |
| quick_sort | +0.431930% |
| select_sort | -1.009440% |
| sha | -0.153020% |
| stream_copy | -0.085469% |
| stringsearch | -1.627569% |
| fireye_A0 | -0.048262% |
| fireye_B2 | +0.545707% |
| fireye_C0 | -0.236625% |
| fireye_D1 | -4.019999% |
| fireye_I2 | -1.150847% |
| inner_product | -0.623443% |
| lookup_table | -0.268729% |
| loop_induction | -0.980292% |
| my_memcmp | -1.265604% |
| minmax_sequence | -1.047309% |

两遍均值的 SoC/CPU count 几何平均收益为 `-0.615520%/-0.589246%`，4 项改善、
16 项回退；最大改善是 bitcount `+0.649592%`，最大回退是 fireye_D1
`-4.019999%`。按运行序号配对的 CPU 几何平均分别为 `-0.602358%` 和
`-0.576090%`，方向一致。

开启版自身两遍 CPU 几何平均变化为 `-0.009519%`，关闭版两遍均为 20/20；
开启版单项自身波动范围为 `-0.454074%` 到 `+0.387248%`。聚合回退远大于聚合
波动，不能用运行噪声解释。

## Timing 与资源

| 60 MHz routed | 全设计 WNS/WHS | CPU WNS/WHS | u_cpu LUT/FF | BRAM18/DSP |
| --- | ---: | ---: | ---: | ---: |
| 关闭 | +0.201/+0.051 ns | +0.201/+0.053 ns | 17,994/12,649 | 4/8 |
| 开启 | +0.940/+0.052 ns | +0.940/+0.058 ns | 18,098/12,644 | 4/8 |

两版均满足时序。开启版增加 104 LUT、减少 5 FF。WNS 受独立布局布线结果影响，
不能把 `+0.739 ns` 差异当作该行为带来的可提频收益；本阶段仍按固定 60 MHz
CPU/SoC count 判断。

## 决策

正式 nscscc_perf 证明该方案总体回退，因此不保留为默认行为，也不继续实现
instruction line buffer 或跨 line fetch。实验行为、专用中断保护和关闭宏均已从
默认 RTL 撤回；当前硬件行为回到 `8d7eb4b`，只保留综合外的 M1 归因计数器。

实验版在通过 58/58、20/20 和 routed timing 后因性能门禁失败而终止，没有再构建
Linux bitstream。它不是可提交的默认版本。下一步按路线直接进入 M3，用当前默认
版本重新拆解 memory wait、load-use、handshake、slot1 load 和 store opportunity。
