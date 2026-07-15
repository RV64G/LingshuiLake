# 真双提交 v2 里程碑记录

日期：2026-07-15

## 当前状态

| 项目 | 当前值 |
| --- | --- |
| 分支 | `feat/dual-commit-v2` |
| 起始 HEAD | `f5ae8b3 完成双发与gshare目标审计` |
| 路线 | A：4R2W + commit0/commit1 + debug1 + Difftest index=1 |
| 默认预测器 | BTB + 2-bit BHT + RAS |
| 发射/写回/提交 | slot0 full + slot1 simple ALU / 双写回 / 双提交 |
| attached replay | 默认关闭；仅 `MYCPU_USE_SERIAL_SLOT1_REPLAY` 对照宏保留 |

## 默认行为变化

1. slot1 的 `valid/pc/inst/rf_we/waddr/wdata` 物理附着于 slot0，经过
   DS/ES/MS/WS 到达 WB，不再用动态 PC 匹配身份。
2. regfile 从 4R1W 改为 4R2W；write0 是 older slot0，write1 是 younger slot1。
3. WB 同拍产生两路提交；debug0/debug1 和 Difftest index0/index1 顺序一致。
4. attached replay 不再占用额外 WB 周期，WB 每拍可接收下一条 slot0 包。
5. CSR/TLB/CACOP/barrier/ERTN/异常类 slot0 保持完整单发能力，但第一版不携带
   slot1；slot1 仍只允许无副作用 simple ALU。
6. ES/MEM 驻留的 slot1 结果独立参与年轻 slot0 的前递，不能用级间 handoff
   valid 代替 resident valid。

## 仿真不变量

仿真使用单调 slot1 issue ID 和 flush generation，不使用 PC 作为 retire token。

- commit1 必须与正常 commit0 同拍，且物理附着关系保持 younger 顺序；
- issue token 只能提交一次，并必须按发射顺序提交；
- 已进入 EX 的 slot1 必须在 500 万周期内提交或被 EX/MEM/WB 合法 flush；
- EX/MEM resident stage 显式上报 kill token，避免从暂存输出包反推生命周期；
- flush 后被杀 token/generation 再提交会触发队列不匹配；
- slot0 exception/ERTN/refetch/IDLE 时 commit1 必须无效；
- 两写口不得同写同一非零 GPR；
- write0/write1 必须分别与 debug0/debug1 完全一致；
- 默认模式下 attached replay 若触发则直接失败。

这些 ID/generation 和 scoreboard 只在 `SIMULATION` 下存在，不进入综合硬件。

## Correctness smoke

构建参数包含 `CPU_2CMT=y`，Difftest 按 index0 后 index1 检查。

| 用例 | cycles | instructions | IPC | 结果 |
| --- | ---: | ---: | ---: | --- |
| func_lab3 | 1,113,486 | 197,297 | 0.177189 | PASS |
| func_lab4 | 328,794 | 56,293 | 0.171211 | PASS |
| func_lab6 | 478,443 | 83,443 | 0.174405 | PASS |
| func_lab7 | 631,808 | 107,612 | 0.170324 | PASS |
| func_lab8 | 633,420 | 107,956 | 0.170434 | PASS |
| func_lab9 | 705,765 | 139,730 | 0.197984 | PASS |
| func_lab14 | 722,342 | 145,365 | 0.201241 | PASS |
| func_lab15 | 733,337 | 147,548 | 0.201201 | PASS |
| func_lab19 | 736,418 | 148,299 | 0.201379 | PASS |
| func_advance | 6,774 | 1,396 | 0.206082 | PASS |

结论：当前精确 RTL 和最终版监视器下 10/10 到达 test end，无 Difftest mismatch、
无双提交不变量失败。

额外构建检查：默认 `CPU_2CMT=y` 完整 Verilator/testbench build 通过；取消
`SIMULATION` 后 lint 通过；同时打开 `MYCPU_USE_SERIAL_SLOT1_REPLAY` 的 legacy
对照形态 lint 通过。

## Standalone benchmark

最终源码重新构建 Verilator 模型后，使用 AXI 随机延迟种子 `5570815` 复测：

| 项目 | cycles/ticks | instructions/score | 结果 |
| --- | ---: | ---: | --- |
| Dhrystone | 16,027,850 cycles | 5,368,942 inst，IPC 0.334976 | 所有 should-be 值一致，到达 test end |
| CoreMark（10 iterations） | 5,017,387 ticks | 1.993069 CoreMark/MHz | `Correct operation validated`，PASS |

CoreMark CRC 为 `e714/1fd7/8e3a/fcaf`。最终 10 轮 CoreMark 与早期 1 轮快速
smoke 的计时窗口不同，不直接拿 ticks 做倍率比较；正式性能判断采用下面同一
bitstream 的 20 项板测。

## 官方功能与性能测试

`nscscc_func` 使用当前源码生成的功能仿真镜像，58/58 全部 PASS，最终打印
`Test end!` 和 `----PASS!!!`。

`nscscc_perf` 使用同一个 bitstream 连续上板两次，两次均为 20/20 正确：

| 对比 | SoC count 几何均值 | CPU count 几何均值 | CPU count 改善项 |
| --- | ---: | ---: | ---: |
| run1 / attached M0 | +0.8086% | +0.7909% | 17/20 |
| run2 / attached M0 | +0.8914% | +0.8745% | 19/20 |
| run1 / b40016c | - | +0.2144% | 17/20 |
| run2 / b40016c | - | +0.2976% | 16/20 |

两次 v2 自身的 CPU count 几何均值只相差 0.0830%，而 v2 相对 attached M0
提升 0.79%--0.87%，约为本轮聚合波动的 9.5--10.5 倍。因此真双提交相对
attached replay 的正收益稳定，且也小幅超过 b40016c。单项 CPU count 最好为
`select_sort`（+2.66%--+2.88%）；最差波动为 run1 的 `fireye_D1`（-0.57%），
run2 仅 `crc32` 低 0.0009%。

## 实现与系统验证

| 工程 | WNS | WHS | 核心资源 | 结果 |
| --- | ---: | ---: | --- | --- |
| nscscc-team 性能工程，60 MHz | +0.196 ns | +0.051 ns | 17,533 LUT，12,550 FF，4 BRAM18，8 DSP | bitstream 成功 |
| Linux 工程，40 MHz | +0.978 ns | +0.050 ns | 17,712 LUT，13,889 FF，4 BRAM18，8 DSP | bitstream 成功 |

两套工程均满足全部时序约束。性能工程 CPU 域最差路径仍有 +0.573 ns 裕量，
无需为了本版增加流水切分。

Linux 位流下载后从 NAND 自动加载内核，Linux 5.14 完成内存、时钟、串口、NAND、
MTD 和网络协议栈初始化，执行 `/init`、处理 `/etc/profile`，最终进入 `/ #` shell；
未观察到 panic 或异常陷入。

## 已修复问题

### 连续双发包之间的 slot1 RAW 遗漏

官方 CoreMark 首次停在循环中。定位到前一包 slot1 写 r1，后一包 slot1 紧接着读
r1；配对合法性检查覆盖了 EX/MEM/WB 的在途 slot1，却漏掉同拍即将离开 DS 的
resident slot1。后一包因此读取旧值。当前检查显式纳入 DS slot1 的 rj/rk/rd
相关，并增加 `pair_issue_fire` 断言；修复后 10 轮 CoreMark、58 项功能测试、
20 项性能测试和 Linux 均通过。

为使双提交 Difftest 能准确报告 slot0 指令，仿真专用总线同步携带 slot0 inst；
该字段位于 `SIMULATION` 条件编译内，不进入综合硬件，也未新增外部调试接口。

### uncached store 后 slot1 前递遗漏

首次 CoreMark 在 `0x1c0000d0` 读取到旧 r14。older uncached store 让 MEM 停顿
时，附着 slot1 已驻留 MEM，但原接线错误使用 `ms_to_ws_valid` 门控前递。改为
ES/MEM resident valid 后 CoreMark 自校验恢复。

### 验证器 MEM 暂存误报

最初监视器从 `ms_to_ws_bus` 的 ID/valid 反推 kill，MEM 结果暂存 mux 会让旧包被
重复观察。改为 resident MEM 在真实 handoff 时显式上报 kill ID/generation，
`func_lab8` 重跑通过。

### 前递断言优先级误报

最初 MEM slot1 命中即强制比较数据，没有排除更年轻 EX producer 同时命中。
断言改为只检查 mux 实际选择的最高优先级来源，并覆盖 rj/rk/rd 后，`func_lab9`
及后续回归通过。

## 里程碑结论

真 4R2W、双写回、双提交路线已完成 M0--M4：默认 attached replay 关闭，独立
benchmark、官方 58 项功能测试、官方 20 项性能测试、双工程时序收敛和 Linux
shell 均通过。正式 A/B 显示相对 attached M0 有稳定正收益，因此保留本路线。

下一阶段不再改提交结构，先统计配对候选被各类条件阻塞的比例，再由数据选择
slot1 行为扩展；仍保持 slot1 仅 simple ALU，CSR/TLB/CACOP/异常等特殊指令在
slot0 单发。
