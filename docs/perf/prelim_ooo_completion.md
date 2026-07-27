# 初赛轻量乱序路线完成记录

## 1. 目标与选择标准

本路线以初赛实际执行时间为唯一最终性能标准：

```text
execution_time = cycles / frequency
```

所有候选同时报告 CPU/SoC count、IPC、最高稳定频率、routed setup/hold、资源和
20 项单项回退。最终在 M0、O1、O2、O3 中选择实际执行时间最短且通过完整门禁的
配置；乱序候选未达标时默认配置回退到 M0。

## 2. M0 顺序双发冻结基线

### 2.1 源码与构建身份

| 项目 | 冻结值 |
| --- | --- |
| Chiplab 框架 | `614c047a1961ad505cb86755115d1dc28229b22a` |
| myCPU HEAD | `b5ef05dc72ba0435638a06037b34fc83c8ad9a21` |
| 回退分支 | `baseline/prelim-m0` |
| 开发分支 | `feat/prelim-ooo` |
| SoC 配置 | `RUN_PERF_TEST`，`RUN_FUNC_TEST` 关闭 |
| CPU 频率 | 70.000 MHz |
| allbench 镜像 SHA-256 | `282f5973ec19b0bd9f735b4f9dd62d319cd6df5d6e530985d14af346c43fa128` |
| bitstream SHA-256 | `0f427f77e53b3a33ef979f9b7dc577a1498839758e937a79a61ac9f90615339a` |

M0 是五级顺序非对称双发：slot0 支持完整指令，slot1 支持 simple ALU；前端为
Fetch Queue、BTB、2-bit BHT 和 RAS，后端真双提交。高级 DCache 特性和 blocking
L2 默认关闭。

### 2.2 当前框架实测

当前保存的 70 MHz bitstream 完成一次官方性能测试 20/20：

| 指标 | 结果 |
| --- | ---: |
| CPU count 总和 | 1,144,261,687 |
| SoC count 总和 | 1,636,737,093 |
| 初赛实际执行时间 | 16.36737093 s |
| routed WNS/WHS | +0.051/+0.053 ns |
| LUT/FF | 30,846/27,146 |
| BRAM tile/DSP | 4.5/8 |

该次原始 CSV 位于 Chiplab 顶层
`fpga/nscscc-team/perf_allbench_hw.csv`。当前精确源码和 bitstream 的第二遍
20 项测试仍待补齐，因此本节暂不把单遍波动当作最终 A/B 结论。

### 2.3 已有回归证据

同一默认行为在 60 MHz 的 Cache 路线中已有两遍 20/20，CPU count 总和分别为
998,934,471 和 1,000,677,092；该组测试的逐项几何波动为 0.063254%。60 MHz
实现 WNS/WHS 为 +0.695/+0.050 ns，资源为 30,864 LUT、27,154 FF、4.5 BRAM
tile、8 DSP。默认配置还通过 direct Difftest 10/10、功能测试 58/58、
Dhrystone、CoreMark CRC 和 Linux 5.14 `/ #`。

历史 PMU 的代表性计时窗口数据如下。它用于建立 IPC 基线和判断优化方向，不代替
当前最终候选的重新测量：

| 程序 | window cycles | commits | IPC |
| --- | ---: | ---: | ---: |
| Dhrystone | 1,865 | 503 | 0.270 |
| CoreMark | 521,948 | 275,329 | 0.528 |

## 3. RIDECORE 参考映射

参考仓库为 `ridecore/ridecore`。本路线只采用与当前 LoongArch 核匹配的组织原则：

| RIDECORE 结构 | 本路线采用点 | 本路线差异 |
| --- | --- | --- |
| `arf.v` renaming table | 每个架构寄存器保存最新 ROB tag 和 busy | 使用 16-entry ROB tag，不引入 64-entry RRF |
| `reorderbuf.v` | 完成位、双顺序提交、store 提交约束 | ROB 同时保存结果、异常和 LoongArch 提交副作用 |
| `rs_alu.v`/`alloc_issue_ino.v` | dispatch 捕获值或 tag，ready 后 oldest-first 选择 | 第一版统一 8-entry integer IQ |
| `srcopr_manager.v` | completion 广播唤醒等待源 | 最多两路 completion，并检查 ROB generation |
| branch/MPFT | 分支完成后清除年轻推测状态 | 使用 ROB age 和 generation，不移植 speculative tag 表 |
| DP/SW/EX/COM 边界 | rename/dispatch、issue/operand、execute、completion/commit 分级 | 保留当前 Fetch/BPU/FQ、LoongArch 译码和 Cache 接口 |

不移植 RIDECORE 的 RISC-V 译码、ARF/RRF 参数、MPFT、存储模型、Cache、总线和
时钟目标。LoongArch CSR、异常、中断、TLB/DMW/MAT、ERTN、CACOP、LL/SC 和
barrier 以当前 myCPU 和本地 openLA500 为语义依据。

## 4. 目标后端

目标流水级为：

```text
Fetch/BPU/FQ
-> Decode
-> Rename/Dispatch
-> Issue/Operand Capture
-> Execute/AGU
-> Memory or Completion/Writeback
-> Commit
```

固定参数：

| 结构 | 参数 |
| --- | --- |
| rename/dispatch | 2-wide |
| ROB | 16 entries |
| integer IQ | 8 entries |
| LSQ | 8 entries |
| 执行单元 | ALU0 full + ALU1 simple + 单 LSU + 现有 mul/div |
| completion | 最多两路 |
| commit | 严格顺序双提交 |

O1 先允许整数、分支和 mul/div 与独立 ALU 乱序执行，memory 与系统指令串行。
O2 再开放保守乱序 load；store、uncached/MMIO、LL/SC、CSR、TLB、CACOP、DBAR、
IBAR 和 ERTN 仍按提交边界严格串行。

## 5. 里程碑状态

| 里程碑 | 状态 | 正式证据 |
| --- | --- | --- |
| M0 顺序双发冻结 | 进行中 | 分支和单遍 20/20 已冻结；当前精确 bitstream 第二遍待补 |
| M1 乱序外壳 | 未开始 | - |
| M2 O1 整数/分支乱序 | 未开始 | - |
| M3 O2 保守 LSQ | 未开始 | - |
| M4 性能与提频 | 未开始 | - |
| M5 Cache 复评 | 未开始 | - |

## 6. 最终选择

尚未完成。最终配置、回退配置、中文提交链、20 项多遍 A/B、Linux、频率和剩余
瓶颈将在各里程碑完成后更新。
