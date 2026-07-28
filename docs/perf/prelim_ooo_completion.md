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
| myCPU 版本 | `baseline/prelim-m0`（本节修复提交） |
| 回退分支 | `baseline/prelim-m0` |
| 开发分支 | `feat/prelim-ooo` |
| SoC 配置 | `RUN_PERF_TEST`，`RUN_FUNC_TEST` 关闭 |
| CPU 频率 | 70.000 MHz |
| allbench 镜像 SHA-256 | `282f5973ec19b0bd9f735b4f9dd62d319cd6df5d6e530985d14af346c43fa128` |
| bitstream SHA-256 | `ef60fd832dc962921a554148bfe802649b1c232622da39e9767f72ad7efb3dc4` |

M0 是五级顺序非对称双发：slot0 支持完整指令，slot1 支持 simple ALU；前端为
Fetch Queue、BTB、2-bit BHT 和 RAS，后端真双提交。高级 DCache 特性和 blocking
L2 默认关闭。

### 2.2 当前框架实测

修复性能配置的数据 Cache 属性后，当前保存的 70 MHz bitstream 连续完成两遍
官方性能测试 20/20：

| 指标 | 第 1 遍 | 第 2 遍 | 平均 |
| --- | ---: | ---: | ---: |
| 通过项 | 20/20 | 20/20 | 20/20 |
| CPU count 总和 | 115,702,377 | 115,624,733 | 115,663,555 |
| SoC count 总和 | 165,764,707 | 165,653,447 | 165,709,077 |
| 初赛实际执行时间 | 1.65764707 s | 1.65653447 s | 1.65709077 s |

两遍 CPU count 总和相差 `0.067107%`，最大单项波动为测试 16 的
`0.230793%`。实现后的 routed WNS/WHS 为 `+0.064/+0.054 ns`，0 个
setup/hold failing endpoint；资源为 30,908 LUT、27,146 FF、4.5 BRAM tile
和 8 DSP。

原始结果保存在
`docs/perf/evidence/prelim_ooo/m0_cached_70mhz_run1.csv` 和
`m0_cached_70mhz_run2.csv`。修复前的单遍结果保留为问题复现证据，不再作为
M0 性能基线。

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

### 2.4 OpenLA500 十倍差距根因

OpenLA500 与 M0 使用同一份 bitcount 诊断镜像，均完成 10 轮 workload，排除了
SIMU_FLAG、少跑循环和测试镜像差异。同一结束 PC 的 Verilator 对照如下：

| CPU | cycles | instructions | IPC |
| --- | ---: | ---: | ---: |
| OpenLA500 | 376,790 | 312,763 | 0.830 |
| M0，PERF 配置 | 484,312 | 312,763 | 0.646 |

因此两者纯微架构差距约为 1.29 倍，不能解释板上 13.93 倍的 CPU count 差距。
M0 PMU 进一步确认 PERF 配置下 28,577 次 load 和 8,477 次 store 全部走
uncached，cached load/store 均为 0。原因是裁掉 TLB/MMU 后仍直接使用
`CRMD.DATM[0]`；性能启动代码配置的 DMW/MAT 值使普通 DDR 数据访问落入
uncached 路径。零延迟 SRAM 仿真掩盖了该问题，真实 DDR 延迟则把 37,054 次
阻塞访问放大为数百万周期。

临时 A/B 将 `0x1xxxxxxx` DDR 窗口恢复为 cached 后，在相同随机 AXI 延迟下，
cycles 从 553,867 降至 451,719，DCache 只剩 35 次 load miss 和 45 次 store
miss。正式修复仅作用于 `RUN_PERF_TEST`：`0x1xxxxxxx` 走 DCache，`0xbfafxxxx`
等 MMIO 继续 uncached。

70 MHz 修复版实现的 routed WNS/WHS 为 `+0.064/+0.054 ns`。原始 allbench
bitcount 板测从 `4,644,925` 周期降至 `452,899` 周期，提升 `10.256x`；相比
OpenLA500 的 `348,811` 周期只慢 `1.298x`，与同程序仿真的 `1.29x` 微架构差距
一致。完整 20 项两遍实测的平均 SoC 时间为 `1.65709077 s`，相比修复前
`16.36737093 s` 提升 `9.877x`。该结果闭环证明十倍差距来自错误的 uncached
数据路径。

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

### 4.1 M1 乱序外壳

M1 已建立独立的 16-entry ROB、32-entry rename map、8-entry integer IQ、双
completion 和双顺序提交外壳。ROB tag 使用 4-bit index 和 8-bit generation；
分支 checkpoint 恢复 rename map 并只保留分支及更老项，全局 flush 提升全部槽位
generation，迟到 completion 不能完成复用后的槽位。

定向测试覆盖双分配/双发射、乱序完成/顺序提交、同包 RAW、completion 唤醒、分支
恢复、flush 握手抑制、stale completion、memory 到头发射，以及提交和分支快照同拍
的映射清理。默认 `mycpu_core` 尚未实例化该模块，因此 M1 不计为 O1 性能候选，
生产行为和 M0 相同；详细证据见
`docs/perf/evidence/prelim_ooo/m1_ooo_shell.md`。

### 4.2 O1 整数/分支乱序

O1 已把乱序窗口接入生产流水：ID 双 uop 经 rename/dispatch 后由 IQ
oldest-ready 选择，沿用原 EX/MEM 完成，再由 ROB 严格顺序双提交。CSR、TLB、
异常和控制副作用保持串行；访存暂时只在 ROB 头发射。

O1 通过整核 lint、M1 directed test 和 10/10 direct Difftest。Dhrystone 为
16,036,233 cycles，相比 M1 增加 0.0523%；CoreMark 为 12,783,004 cycles，
增加 9.289%。因此 O1 是功能检查点，不是当前性能候选。详细证据见
`docs/perf/evidence/prelim_ooo/o1_integer_branch.md`。

### 4.3 O2 保守 LSQ

O2 已增加 8-entry LSQ。只有 PERF/no-MMU 配置下、地址落入 `0x1xxxxxxx`
cached DDR 且不存在更老 store 的普通 load 可以提前发射；MMIO、全 MMU、
store、LL/SC 和 CACOP 保持 ROB 头串行。

新增 early-load directed test 通过；全 MMU direct Difftest 10/10 通过且 cycles
与 O1 逐项相同。PERF/no-MMU direct Difftest 存在 NEMU 地址别名不兼容，关闭
Difftest 的长仿真又没有可靠退出，因此尚无可用的 O2 性能 A/B，必须由后续板测
补齐。详细证据见 `docs/perf/evidence/prelim_ooo/o2_conservative_lsq.md`。

## 5. 里程碑状态

| 里程碑 | 状态 | 正式证据 |
| --- | --- | --- |
| M0 顺序双发冻结 | 完成 | 70 MHz、两遍 20/20、routed setup/hold 通过，修复版证据已冻结 |
| M1 乱序外壳 | 完成 | directed PASS；默认路径 10/10、Dhrystone、CoreMark Difftest |
| M2 O1 整数/分支乱序 | 完成，非性能候选 | 整核 lint、direct 10/10、两项性能 Difftest |
| M3 O2 保守 LSQ | 完成，待板测性能 | directed PASS；全 MMU direct 10/10且与O1等周期 |
| M4 性能与提频 | 未开始 | - |
| M5 Cache 复评 | 未开始 | - |

## 6. 最终选择

尚未完成。最终配置、回退配置、中文提交链、20 项多遍 A/B、Linux、频率和剩余
瓶颈将在各里程碑完成后更新。
