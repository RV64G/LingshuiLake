# 真双提交 v2 可行性审计

日期：2026-07-15

## 结论

选择路线 A：在 `IP/myCPU` 内实现 4R2W、同拍 commit0/commit1、真实
debug1 和 Difftest index=1。现有接口和 slot1 metadata 足以完成该路线，不需要
修改比赛 SoC 外部接口，也不需要改 DMW/TLB/MAT。路线 B 的显式 retire/replay
状态机仅保留为路线 A 被后续完整回归否定时的退路。

## M0 冻结基线

任务开始时的真实状态如下：

| 项目 | 冻结值 |
| --- | --- |
| 分支 | `feat/dual-commit-v2` |
| HEAD | `f5ae8b3 完成双发与gshare目标审计` |
| 默认预测器 | BTB + 2-bit BHT + RAS；gshare plumbing 保留但默认关闭 |
| 发射/写回/提交 | 受限双发 / 单写回 / attached replay 单提交 |
| Dhrystone | PASS，`16029093 cycles`，IPC `0.334682` |
| CoreMark | PASS，`10158002 cycles`，IPC `0.344464`，`1.930215 CoreMark/MHz` |
| Verilator 功能 | 10/10 PASS |
| `nscscc_func` | 58/58 PASS |
| `nscscc_perf` | 20/20 correct |
| 性能 timing | routed WNS/WHS `0.718/0.053 ns`；CPU domain `0.718/0.060 ns` |
| Linux timing | routed WNS/WHS `0.764/0.053 ns` |
| Linux | 进入 Linux 5.14，无 early panic |

该 HEAD 的 RTL 默认行为与 `a09c756` 的 attached WB replay 版本一致。固定
60 MHz 的 20 项统计中，attached replay 相对早期保守双发约快 `1.45%`，但相对
`b40016c` 仍慢约 `0.57%`。这些数据只作为 M0，不用于证明 v2 的收益。

## 八项接口审计

### 1. `CPU_2CMT` 和 debug1

`chip/config-generator.mak` 已定义 `CPU_2CMT` 配置，`core_top.sv` 也已有
`debug1_wb_*` 端口。原实现把 debug1 常量置零，是因为内部只有单写回和 attached
replay，第二条指令在下一拍复用 debug0 上报，并非外部接口不存在。

v2 让 debug0 表示 older slot0、debug1 表示同拍 younger slot1。未定义
`CPU_2CMT` 的比赛顶层仍只连接原有 debug0，CPU 的架构写回不依赖该宏。

### 2. Difftest 双 index 表达能力

`DifftestInstrCommit` 自带 `index`，本地 testbench 按 index 从 0 到提交宽度减一
依次检查。`core_top.sv` 可以同时实例化 index=0 和 index=1；构建时启用
`CPU_2CMT=y` 后，testbench 会获得两路提交。因此不需要修改测试框架协议。

### 3. 同拍提交时的 GPR 快照

`DifftestGRegState` 读取的是完整寄存器堆快照。两个非阻塞写在同一时钟边沿更新，
`core_top.sv` 再把 commit 事件寄存一拍后交给 Difftest，因此 index0/index1 被检查
时看到的是包含两次合法写入的同一拍最终架构状态。pair legality 禁止两个写口写
同一非零寄存器，避免快照含义不确定。

### 4. debug 顺序

debug0 直接来自 slot0 的 WB 包，debug1 直接来自物理附着于同一包的 slot1 信息。
只有 `commit1_valid` 时 debug1 写使能才有效，且断言要求
`debug1.pc == debug0.pc + 4`。因此 debug0 永远更老，debug1 永远更年轻。

### 5. 仿真接口和比赛接口影响

4R2W regfile 和双提交会改变所有构建中的 CPU 内部架构行为；debug1 和第二个
`DifftestInstrCommit` 只影响启用双提交 trace 的仿真包装。nscscc-team 板级外部
接口仍只使用既有 debug0，不需要修改 `IP/myCPU` 之外的 SoC 文件。

### 6. slot1 metadata 完整度

旧版本已有 `valid/pc/rf_we/waddr/wdata`，但 `inst` 没有贯穿。v2 在
`slot1_commit_entry_t`、DS/ES、ES/MS、MS/WS 中补入 `inst`；EX 在 slot0 异常或
分支纠错时清 `slot1_valid`，MEM 在 slot0 异常时再次清除，WB 只从物理附着字段
形成 commit1，不使用动态 PC 匹配。

### 7. 4R2W 最低风险实现

保留单份 32x32 reg array 和四个组合读口，在同一个时序块中设置 older write0
和 younger write1。两个端口都抑制 r0 写；发射和 WB 断言共同禁止同址非零 WAW。
这比复制寄存器堆更容易保证四个读口与 Difftest 快照一致，综合后再以实际 timing
和资源报告判断是否需要 FPGA 友好的复制结构。

### 8. 允许范围内能否完成

能。改动边界只涉及 `IP/myCPU` 的流水总线、ID/EX/MEM/WB、regfile、内部顶层和
Difftest/debug 包装。Cache、TLB、DMW、MAT 均不需要改变。CSR/TLB/CACOP/
barrier/ERTN/异常类 slot0 在第一版保持单发，slot1 仍只允许普通 simple ALU。

## v2 第一版结构

1. pair 发射时把 slot1 的 `valid/pc/inst/rf_we/waddr/wdata` 存入 DS 附着项。
2. 附着项随 older slot0 经过 ES、MS、WS；older exception/redirect 可清 valid。
3. WB 同拍产生 commit0/commit1，两个 regfile 写口同步更新。
4. debug0/debug1 与写口一一对应；Difftest 使用 index=0/index=1。
5. 默认关闭 attached replay，仅在 `MYCPU_USE_SERIAL_SLOT1_REPLAY` 下保留对照路径。
6. serializing slot0 不携带 slot1，避免 refetch/特权副作用与 younger commit 混淆。

## 已发现并修复的问题

首次 CoreMark 跟踪在 `0x1c0000d0` 暴露 slot1 前递遗漏：older uncached store 让
MEM 停顿时，slot1 已驻留于 MEM，但原前递错误地用 `ms_to_ws_valid` 门控，年轻
store 读取了旧值。v2 改为由 ES/MEM 的 resident valid 独立导出 slot1 前递。

修复后快速 CoreMark 已通过自校验：`499656 ticks`、`10134912 sim cycles`、
`3500820 instructions`、IPC `0.345422`、`2.001377 CoreMark/MHz`。该结果仅证明
问题已修复和方向有正信号；在三方完整 A/B 与重复上板完成前，不称为正式收益。

## M1 决策

路线 A 可行，M1 完成。下一门槛是 M2 的不变量、Verilator 编译与最小回归；
随后必须完成 M3/M4，不能以本次快速 CoreMark 代替完整正确性和正式性能证据。
