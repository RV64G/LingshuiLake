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
| integer IQ | M1/O1/O2 初版 8 entries；最终时序收敛版 4 entries |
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

O1 通过整核 lint、M1 directed test、10/10 direct Difftest、功能 58/58 和
Linux `/ #`。70 MHz routed WNS/WHS 为 `+0.117/+0.051 ns`，两遍官方性能测试
均为 20/20，平均 CPU/SoC count 为 151,124,722.5/216,567,125；相对 M0
分别回退 `30.658895%`/`30.691166%`，20 个单项全部回退。因此 O1 是功能
检查点，不是最终性能候选。详细证据见
`docs/perf/evidence/prelim_ooo/o1_integer_branch.md` 和
`o1_final_validation.md`。

### 4.3 O2 保守 LSQ

O2 已增加 8-entry LSQ。只有 PERF/no-MMU 配置下、地址落入 `0x1xxxxxxx`
cached DDR 且不存在更老 store 的普通 load 可以提前发射；MMIO、全 MMU、
store、LL/SC 和 CACOP 保持 ROB 头串行。

为切断 IQ oldest-ready 选择、操作数大 MUX 到 EX 的长组合路径，最终版把 IQ 从
8 项缩到 4 项，并把选择与操作数读取拆成两拍；adapter 前增加一项弹性寄存，维持
普通指令每拍一包的接收能力。串行指令只在 ROB 和 adapter 均空时捕获，提交值旁路
会刷新等待包中的架构回退值，CSR/TLB/LLbit 副作用后保留一拍屏障。

最终 directed test 输出 `OOO_WINDOW_TB PASS`。全 MMU direct Difftest 10/10
均以 syscall 正常结束；功能测试返回 `3a00003a`，即 58/58；Linux 5.14 启动到
`/ #`。PERF 配置在 70 MHz 连续两遍完成官方性能测试 20/20。详细证据见
`docs/perf/evidence/prelim_ooo/o2_conservative_lsq.md` 和
`o2_final_validation.md`。

### 4.4 O2 最终性能与频率

| 指标 | 第 1 遍 | 第 2 遍 | 平均 |
| --- | ---: | ---: | ---: |
| 通过项 | 20/20 | 20/20 | 20/20 |
| CPU count 总和 | 134,700,845 | 134,640,169 | 134,670,507 |
| SoC count 总和 | 193,081,478 | 192,995,712 | 193,038,595 |
| CPU cycles / 70 MHz | 1.92429779 s | 1.92343099 s | 1.92386439 s |
| SoC count / 100 MHz | 1.93081478 s | 1.92995712 s | 1.93038595 s |

同为 70 MHz 时，O2 相对 M0 的 CPU count 平均增加 `16.433%`，SoC count
增加 `16.492%`。20 个单项 CPU count 全部回退，范围为 `+3.387%` 到
`+75.102%`。因此无论按 CPU 时钟归一化，还是按板上 100 MHz SoC 计数器换算，
O2 的实际执行时间都更长。

O2 性能位流 routed WNS/WHS 为 `+0.019/+0.050 ns`，setup/hold failing
endpoint 均为 0。资源为 CPU 43,957 LUT、25,385 FF、8 DSP，其中
`ooo_backend_adapter + ooo_window` 为 22,834 LUT、12,110 FF。最终关键路径仍在
IF/BPU/Fetch Queue 到 ICache data array，而不是 IQ；70 MHz 是本路线统一通过门禁
的 PERF 比较频率。

### 4.5 O3 Cache 复评

M20 及更早的 Cache 性能 A/B 发生在 `3401bea` 修复之前，普通 DDR 数据实际走
uncached，因此不能用于判断这些 DCache 结构。修复后的 O2 触发仿真表明，
Dhrystone/CoreMark 分别有 367/303 次 critical word 早于最后一拍，HUM
各有 1 次有效 accept/response，同线 merge 分别有 3/2 次 accept/response；
victim writeback wait 都为 0。

因此为 early restart、HUM 和 merge 分别生成 70 MHz 位流。early 两遍平均
CPU/SoC count 为 134,427,420/192,691,236.5；在此基础上加入 HUM 的两遍平均为
134,336,280.5/192,560,509.5，CPU count 改善 `0.0678%`。加入 merge 的两个版本
WNS 分别为 `-0.163 ns` 和 `-0.130 ns`，且 HUM 之上的额外改善只有约
`0.019%`，故不保留 merge。writeback buffer 因零触发不生成位流。

最终 O3 开启 early restart 与 hit-under-miss。其两遍平均相对 O2 CPU count
改善 `0.248181%`，但相对 M0 仍回退 `16.144001%`，20 个单项全部回退，不能
改变最终回退 M0 的选择。完整触发、位流身份、时序和 CSV 见
`docs/perf/evidence/prelim_ooo/o3_cache_reevaluation.md`。

### 4.6 同口径最终对比

官方 allbench 的实际时间按 100 MHz SoC count 换算；CPU count / 70 MHz
同时列出，用于确认 CPU 周期方向。四个版本的 PERF 配置均在板上稳定验证到
70 MHz；“时序上限”只按 PERF routed CPU period 减去 WNS 外推，不冒充已上板
Fmax。O3 的全功能配置另在精确 60 MHz 下通过 setup/hold 和 58/58，Linux
system_run 在标准 40 MHz 下通过 setup/hold 并启动到 `/ #`。

| 版本 | CPU count 平均 | SoC count 平均 | CPU 时间 | 初赛实际时间 | PERF 70 MHz WNS/WHS | PERF 板验 Fmax | PERF 时序上限 | LUT/FF/DSP |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| M0 | 115,663,555 | 165,709,077 | 1.65233650 s | **1.65709077 s** | +0.064/+0.054 | 70 MHz | 70.315 MHz | 30,908/27,146/8 |
| O1 | 151,124,722.5 | 216,567,125 | 2.15892461 s | 2.16567125 s | +0.117/+0.051 | 70 MHz | 70.578 MHz | 42,600/25,235/8 |
| O2 | 134,670,507 | 193,038,595 | 1.92386439 s | 1.93038595 s | +0.019/+0.050 | 70 MHz | 70.093 MHz | 43,957/25,385/8 |
| O3 | 134,336,280.5 | 192,560,509.5 | 1.91908972 s | 1.92560510 s | +0.168/+0.051 | 70 MHz | 70.833 MHz | 44,285/25,525/8 |

O3 即使按其 routed slack 外推到 70.833 MHz，CPU count / frequency 仍约
1.8966 s，明显慢于 M0 在已验证 70 MHz 下的 1.6523 s，提频余量不能反转结论。

allbench 硬件接口没有提交指令数，不能从 CPU/SoC count 反推出 IPC。可复现的
同程序 Difftest 计数如下：O1 Dhrystone/CoreMark IPC 为
`0.203358/0.329107`；O2 为 `0.169498/0.264498`；O3 early restart 为
`0.169510/0.264528`。M0 另有计时窗口 PMU 的 `0.270/0.528`，但窗口边界不同，
只作瓶颈参考，不与前三项伪作严格 A/B。最终排序使用同镜像、同频率的两遍
CPU/SoC count 和实际时间。

## 5. 里程碑状态

| 里程碑 | 状态 | 正式证据 |
| --- | --- | --- |
| M0 顺序双发冻结 | 完成 | 70 MHz、两遍 20/20、routed setup/hold 通过，修复版证据已冻结 |
| M1 乱序外壳 | 完成 | directed PASS；默认路径 10/10、Dhrystone、CoreMark Difftest |
| M2 O1 整数/分支乱序 | 完成，非性能候选 | lint、direct 10/10、58/58、Linux、两遍 20/20、时序通过 |
| M3 O2 保守 LSQ | 完成，非性能候选 | directed、direct 10/10、功能 58/58、Linux、两遍 20/20 |
| M4 性能与提频 | 完成 | O2 70 MHz WNS/WHS 为正；同频实际时间比 M0 长约 16.5% |
| M5 Cache 复评 | 完成，O3 非最终候选 | cached 路径有触发；early + HUM 小幅改善，merge 时序失败，writeback 零触发 |

## 6. 最终选择

四个检查点的最终判断如下：

| 配置 | 状态 | 频率/性能结论 | 最终判断 |
| --- | --- | --- | --- |
| M0 顺序双发 | 完整门禁通过 | 70 MHz；平均 CPU count 115,663,555 | **胜出配置** |
| O1 整数/分支乱序 | 完整门禁通过 | 70 MHz；平均 CPU count 151,124,722.5，回退 30.659% | 功能检查点 |
| O2 保守 LSQ | 完整门禁通过 | 70 MHz；平均 CPU count 134,670,507，回退 16.433% | 不采用 |
| O3 early + HUM | 完整门禁通过 | PERF 70 MHz；平均 CPU count 134,336,280.5，仍回退 16.144% | 不采用 |

开发提交链如下，提交说明均为中文：

| 阶段 | 提交 |
| --- | --- |
| 路线起点 | `3e958e5` 冻结轻量乱序开发基线 |
| 修复后 M0 | `3401bea` 修复性能测试数据缓存属性 |
| M1 | `490b9d2` 建立轻量乱序后端外壳 |
| O1 | `dbbbb09` 接入整数分支乱序后端 |
| O2 结构 | `d9bc64a` 加入保守乱序访存队列 |
| O2 验证 | `f99a11d` 完成轻量乱序O2验证 |
| O3 | `c2eb958` 完成轻量乱序O3缓存复评 |

最终推荐提交点为 `baseline/prelim-m0`。`feat/prelim-ooo` 保留 M1/O1/O2/O3 的
中文提交链和全部失败证据，便于后续重新设计；它不替代初赛默认提交点。O1-O3 的增加结构
没有转化成 workload IPC 收益，反而增加 dispatch 等待、发射延迟和串行副作用
屏障。下一次若继续乱序，应先补真正非阻塞的访存返回通路、load/store 相关性处理和
更低成本的物理寄存器/唤醒组织，再重做端到端 A/B。
