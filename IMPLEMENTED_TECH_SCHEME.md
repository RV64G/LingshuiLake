# IP/myCPU 已实现技术方案

## 1. 方案概述

`IP/myCPU` 实现了一颗面向 Chiplab/LoongArch32 实验 SoC 的 32 位非对称双发 CPU。
稳定提交点是经典五级顺序核：slot0 支持完整指令，slot1 只发射无副作用 simple
ALU。`feat/prelim-ooo` 分支在相同前端、执行级、Cache 和 AXI 接口之间接入了
轻量 O2 乱序后端，用于验证 16 项 ROB、4 项 IQ 和 8 项 LSQ；O3 又在该后端
启用 DCache early restart 与 hit-under-miss。乱序路线完整通过功能、性能、
Linux 和时序门禁，但实际执行时间仍回退，最终推荐配置为顺序 M0。

当前实现重点覆盖：

- LoongArch32 基础整数指令、访存指令、分支跳转指令、乘除法指令。
- CSR、异常、中断、定时器、`ERTN` 返回。
- TLB、直接映射窗口 DMW、分页/直连地址转换。
- ICache/DCache、非缓存访问、Cache 维护指令 `CACOP`、指令屏障 `IBAR`。
- 128 项 BTB、128 项 2-bit BHT、RAS、BTB miss 返回预译码、Fetch Queue，以及 4R2W 真双写回和双提交。
- 实验 O2/O3 后端：双 rename/dispatch、16-entry ROB、4-entry IQ、8-entry LSQ、
  最多双完成和严格顺序双提交。
- 显式 blocking MSHR、I/DCache critical-word early restart、DCache 脏行写回缓冲、连续写命中流水化、默认开启的统一 L2 和一组默认关闭的 Cache 并发实验结构。
- Linux 运行所需的 `LL.W/SC.W`、`IDLE`、`DBAR/IBAR`、`PRELD`、`CPUCFG` 等指令支撑。
- Chiplab trace、Difftest 提交/CSR/GPR 总线和 ILA 调试观测信号。

## 2. 总体架构

### 2.1 顶层集成

顶层模块为 `core_top.sv`，对外提供 Chiplab 规定的 AXI 总线、写回 trace、调试寄存器读取占位端口和 ILA 探针端口。内部由两部分构成：

- `core_Cache_wrap.v`：CPU 核、ICache、DCache 与缓存/非缓存路由。
- `sram_axi_bridge_2x1.v`：将 ICache 和 DCache 两路读写请求汇聚到一套 AXI 读写通道。

数据路径可以概括为：

```text
core_top
  |-- core_cache_wrap
  |     |-- mycpu_core
  |     |     |-- IF(BPU/Fetch Queue) -> ID(双发配对)
  |     |     |     |-- M0: EX -> MEM -> WB
  |     |     |     |-- O2: Rename/ROB/IQ/LSQ -> EX -> MEM -> Commit/WB
  |     |     |-- slot0 full + slot1 simple ALU，4R2W，commit0/commit1
  |     |     |-- CSR_regfile / TLB / vaddr_trans
  |     |-- ICache
  |     |-- DCache
  |     |-- 64KB unified blocking L2
  |
  |-- sram_axi_bridge_2x1
        |-- AXI AR/R/AW/W/B
```

### 2.2 流水线组织

CPU 核位于 `mycpu_core_sram.sv`，采用五级顺序主流水：

- IF：BTB/BHT/RAS 预测、Fetch Queue、PC 选择、取指异常、取指地址转换。
- ID：双指令译码、四读口寄存器读取、立即数生成、配对合法性、相关性检测、CSR/TLB hazard 检测。
- EX：ALU/乘除法执行、分支最终判定、数据地址转换、访存请求生成、异常初判。
- MEM：数据返回对齐、load/store 结果整理、异常与 TLB/CSR 信息继续传递。
- WB：双寄存器写回、commit0/commit1、CSR 精确提交、TLB 精确提交、异常/ERTN/IDLE 提交、Difftest 提交。

slot0 始终比同包 slot1 更老。slot1 结果物理附着于 slot0 的级间包经过 EX/MEM/WB，不使用动态 PC 匹配身份；CSR、TLB、访存、乘除法、异常和维护指令仍由 slot0 单发。流水线级间通过 SystemVerilog struct 打包 bus 传递控制和数据，类型集中定义在 `mycpu_bus_types.svh`。

`MYCPU_ENABLE_OOO_BACKEND` 打开时，ID 输出先经过一项弹性寄存，再进入
`ooo_backend_adapter` 和 `ooo_window`。ROB 负责 rename tag、完成状态、异常和
提交副作用，IQ 采用 oldest-ready 选择，并把选择与操作数读取拆为两拍；普通 cached
load 可在没有更老 store 时提前发射。store、MMIO、LL/SC、CSR、TLB、CACOP、
barrier 和 ERTN 仍保持严格串行，最终由原 WB 路径完成架构副作用。

### 2.3 关键规模参数

| 项目 | 当前实现参数 | 说明 |
| --- | --- | --- |
| 数据宽度 | 32 bit | GPR、ALU、CSR、AXI 数据通道均按 32 位组织 |
| 流水线 | 5 级顺序非对称双发 | slot0 full，slot1 simple ALU |
| 实验 O2 后端 | 16 ROB + 4 IQ + 8 LSQ | 双分配/双提交，单 LSU |
| GPR | 32 x 32 bit | `regfile.v`，四读二写 |
| 分支预测 | 128 项 BTB + 128 项 2-bit BHT + 8 项 RAS | BHT 为默认方向预测器，BTB miss 时返回预译码补充 redirect |
| Fetch Queue | 4 项 | 同一 64-bit 返回可保守入队两条指令 |
| TLB | 32 项 | `TLBNUM=32`，索引宽度 5 bit |
| TLB 查找端口 | 3 个 | 取指、数据/TLBSRCH、EX 数据地址转换 |
| ICache | 8 KB | 2 路组相联，256 组，16B cache line |
| DCache | 8 KB | 2 路组相联，256 组，16B cache line，写回/写分配 |
| L1 Cache line | 128 bit / 16 B | 4 个 32 bit bank |
| L1 refill/writeback | 4 beat 内部 burst | `ARLEN/AWLEN=3`，每 beat 32 bit |
| Uncached/MMIO | 单 beat AXI | 根据 byte/halfword/word 生成 `ARSIZE/AWSIZE` |
| 统一 L2 | 64 KB、4 路、512 组、32B line | 256 bit line，blocking，最终默认开启 |
| L2 refill/writeback | 8 beat 读、两次 4 beat 写 | DDR refill `ARLEN=7`；dirty victim 分两个 16B burst 写回 |
| CSR 可见集合 | 25 项导出到 Difftest | CRMD、PRMD、ECFG、ESTAT、ERA、BADV、TLB/DMW、timer、LLBCTL 等 |

## 3. 已实现关键技术

### 3.1 指令系统

ID 阶段已实现的主要指令类型包括：

- 算术逻辑：`ADD.W`、`SUB.W`、`SLT/SLTU`、`NOR/AND/OR/XOR`、立即数逻辑和比较指令。
- 移位：`SLL.W`、`SRL.W`、`SRA.W` 及立即数移位。
- 乘除法：`MUL.W`、`MULH.W`、`MULH.WU`、`DIV.W`、`MOD.W`、`DIV.WU`、`MOD.WU`。
- 访存：`LD.B/H/W`、`LD.BU/HU`、`ST.B/H/W`，并包含 `LDL.W/LDR.W/STL.W/STR.W` 相关处理字段。
- 分支跳转：`JIRL`、`B`、`BL`、`BEQ/BNE`、`BLT/BGE`、`BLTU/BGEU`。
- 系统与特权：`CSRRD/CSRWR/CSRXCHG`、`ERTN`、`SYSCALL`、`BREAK`。
- TLB：`TLBSRCH`、`TLBRD`、`TLBWR`、`TLBFILL`、`INVTLB`。
- Linux/系统支撑：`LL.W`、`SC.W`、`DBAR`、`IBAR`、`IDLE`、`PRELD`、`CPUCFG`、`CACOP`、`RDCNT*`。

### 3.2 分支与时序优化

设计将部分分支判定从 ID 延后到 EX。ID 阶段向 EX 传递分支类型和偏移，EX 阶段产生 `es_br_flush` 和 `es_br_target`，再冲刷流水线并重定向 IF。这样避免了 ID 比较、EX 前递、IF nextpc、TLB/异常路径之间形成过长组合路径。

IF 内实现 128 项直接映射 BTB、128 项 2-bit BHT 和 8 项 RAS。BTB 保存目标和分支类型，BHT 提供默认条件分支方向，RAS 预测函数返回；EX 回传真实结果更新预测器。redirect 目标先锁存一拍再进入取指翻译和 ICache 路径，已发出但被 redirect 作废的响应通过 stale 标记丢弃。BTB miss 且指令数据返回后，IF 预译码 `B/BL` 和满足 BHT 阈值的条件分支并直接形成较早 redirect；这相当于在当前单 outstanding 前端中使用“快速 BTB/BHT + 返回后慢覆盖”，不再额外叠加 MicroBTB。BTB 从 64 项扩为 128 项后，70 MHz 两遍完整 20 项 SoC count 平均改善 `0.320775%`，因此作为最终配置保留。

源码保留 8-bit GHR、256 项 PHT 的 gshare 实验路径，但正式 20 项 A/B 收益没有超过重复运行波动，默认仍使用 2-bit BHT，不把 gshare 放入默认关键路径。

乘法结果在 `md_alu.v` 中打一拍寄存，除法使用 Xilinx 有符号/无符号除法 IP 包装模块，执行单元通过 `md_alu_valid` 控制 EX 阶段停顿，保证多周期运算结果稳定提交。

### 3.3 数据相关与流水线控制

流水线实现了来自 EX/MEM/WB 的目的寄存器和值前递，并对 load-use、CSR 写后读、TLB 操作、Cache 维护、异常、`IDLE` 等场景进行停顿或冲刷控制。

ID 同时检查同包 RAW/WAW、EX/MEM/WB 在途 producer、resident slot1 producer 和结构冲突。满足条件时 slot0 与 slot1 同拍发射；WB 使用两个物理写口和两路 debug/Difftest commit，保持 commit0 older、commit1 younger。真双提交相对旧 attached replay 的正式性能改善约 0.79%--0.87%。

CSR 和 TLB 的副作用采用 WB 阶段精确提交：只有指令有效且未异常、未被 `ERTN` 冲刷时才真正写 CSR/TLB。这保证了异常精确性，避免推测执行中的 CSR/TLB 更新污染架构状态。

### 3.4 CSR、异常与中断

`CSR_regfile.v` 实现了主要系统 CSR：

- 基础控制：`CRMD`、`PRMD`、`ECFG`、`ESTAT`、`ERA`、`BADV`、`EENTRY`。
- 保存寄存器：`SAVE0` 到 `SAVE3`。
- 定时器：`TID`、`TCFG`、`TVAL`、`TICLR`。
- TLB/分页：`TLBIDX`、`TLBEHI`、`TLBELO0/1`、`ASID`、`TLBRENTRY`、`DMW0/1`、`PGDL/PGDH/PGD`。
- 原子支持：`LLBCTL` 与内部 `LLbit`。

异常入口支持普通异常入口 `EENTRY`、TLB 重填入口 `TLBRENTRY`，并根据 `ECFG.VS` 支持向量化异常偏移。硬件中断输入 `intrpt[7:0]` 与 `ESTAT.IS` 组合生成 `has_int`，可唤醒 `IDLE` 状态。

### 3.5 地址转换与 TLB

`vaddr_trans.v` 实现三类地址转换路径：

- 直连模式：`CRMD.DA=1` 且 `CRMD.PG=0` 时虚实地址一致。
- DMW 窗口：根据 `DMW0/DMW1` 的 `VSEG/PSEG/PLV/MAT` 做窗口映射。
- TLB 分页：根据 VPPN、ASID、页大小、奇偶页选择 PPN，并输出权限、脏位、有效位、命中缺失异常。

`tlb.v` 实现 32 项 TLB，包含 3 个查找端口、1 个写端口、1 个读端口和 `INVTLB` 失效端口。查找端口分别服务取指、ID/TLBSRCH 和 EX 数据地址转换。TLB 条目支持全局位、ASID 匹配、4KB/大页匹配、奇偶页 PPN、PLV/MAT/D/V 属性。

TLB 的具体组织如下：

| 字段/能力 | 当前实现 |
| --- | --- |
| 项数 | 32 项，`TLBNUM=32` |
| 索引宽度 | 5 bit，`TLB_IDX_W=5` |
| 每项虚页字段 | `E`、`VPPN[18:0]`、`PS[5:0]`、`ASID[9:0]`、`G` |
| 每项物理页字段 | 奇偶页两套 `PPN[19:0]`、`PLV[1:0]`、`MAT[1:0]`、`D`、`V` |
| 页大小 | `PS=12` 时按 4KB 页匹配；非 12 时按高位 VPPN 匹配大页路径 |
| 查找端口 s0 | IF 取指地址转换 |
| 查找端口 s1 | ID 阶段数据预查/TLBSRCH |
| 查找端口 s2 | EX 阶段数据地址转换 |
| 写端口 | WB 精确提交 `TLBWR/TLBFILL` |
| 读端口 | `TLBRD` 按 `TLBIDX.Index` 读取条目 |
| 失效端口 | `INVTLB`，支持 op 0 到 6 的全局、非全局、ASID、VPPN 条件失效 |
| 随机填充 | `TLBFILL` 使用 8 bit LFSR 取低 5 bit 作为随机 index |

地址转换异常按优先级输出：TLB miss、页无效、权限不足、脏位不允许写，并将 BADV/TLBEHI 等 CSR 更新推迟到 WB 的异常提交点。

功能测试和性能测试通过 `MYCPU_DISABLE_TLB_MMU` 裁掉全相联 TLB 查询与分页异常，
但不再把所有数据访问强制视为直连。EX 仍读取软件配置的 `CRMD`、`DMW0/DMW1`：
直连访问使用 `CRMD.DATM`，DMW 命中时按 `VSEG/PSEG/PLV` 转换地址并使用窗口的
`MAT`。性能程序启动代码先把 DMW0 配为 uncached 完成 `.data` 搬运和 BSS 清零，
再把同一窗口切到 cached；遵循该切换可避免初始化阶段产生的旧 DCache 行，并使完整
20 项 SoC count 相对原来硬编码 `0x1xxxxxxx` cached 的版本稳定降低
`1.202036%`。Linux profile 不定义该裁剪宏，继续使用完整 TLB、DMW 和异常路径。

`tlb.v` 内的 `tlb_commit` 和 `random_index.v` 支撑 `TLBWR/TLBFILL/TLBRD/TLBSRCH/INVTLB` 的提交、随机索引和 CSR 回写。

### 3.6 Cache 与访存系统

`cache.v` 作为参数化 Cache 模块，同时实例化为 ICache 与 DCache：

- 两路组相联结构。
- 每个 Cache 为 8KB：2 ways x 256 sets x 16 bytes。
- 256 组索引，4 个 32 位 bank 组成 128 位 cache line。
- tag/valid RAM、data bank RAM、dirty 位维护。
- 状态机覆盖 `IDLE`、`LOOKUP`、`MISS`、`REPLACE`、`REFILL`、`INIT`、`INV`、`WBWAIT` 等状态。
- 支持脏行写回、随机替换、cache line burst refill。
- 支持 `CACOP` init、index invalid/writeback、hit invalid/writeback。
- ICache 额外支持 `IBAR` 全量 invalidation，通过遍历 256 个 index 清 valid。
- miss 使用显式 blocking MSHR 保存 request generation、victim、beat mask、refill data、response 和 install 状态。
- 仿真构建提供精确 Cache trace 和请求/响应/beat/install 不变量断言。

Cache 组织参数如下：

| 项目 | ICache | DCache |
| --- | --- | --- |
| 容量 | 8KB | 8KB |
| 相联度 | 2 路组相联 | 2 路组相联 |
| set 数 | 256 | 256 |
| index | 访问地址 `[11:4]`，8 bit | 访问地址 `[11:4]`，8 bit |
| tag | 地址 `[31:12]`，20 bit | 地址 `[31:12]`，20 bit |
| offset | 地址 `[3:0]`，16B 行内偏移 | 地址 `[3:0]`，16B 行内偏移 |
| line 大小 | 16B | 16B |
| bank 组织 | 每路 4 个 256x32 data bank | 每路 4 个 256x32 data bank |
| tagv RAM | 每路 256x21，`{valid, tag[19:0]}` | 每路 256x21，`{valid, tag[19:0]}` |
| dirty | 模块内具备 dirty RAM | 使用 dirty 位进行写回 |
| 写策略 | 基本只读，支持维护操作 | 写回、写分配 |
| 替换策略 | 无效路优先，否则 1 bit LFSR 随机选路 | 无效路优先，否则 1 bit LFSR 随机选路 |
| refill | 4 个 32 bit beat 填满 1 行 | 4 个 32 bit beat 填满 1 行 |
| writeback | 维护/通用逻辑具备 128 bit 行写回路径 | 脏行 128 bit 写回 |
| 维护指令 | `CACOP`、`IBAR` 全量失效 | `CACOP` init/index/hit invalid/writeback |

Cache 地址切分与容量计算：

```text
tag    = addr[31:12]  // 20 bit
index  = addr[11:4]   // 8 bit，256 sets
offset = addr[3:0]    // 16B line

capacity = 2 ways x 256 sets x 16B = 8192B = 8KB
```

每个 Cache 的 RAM 资源大致为：

- TagV：2 路 x 256 x 21 bit。
- Data：2 路 x 4 bank x 256 x 32 bit = 8192B。
- Dirty：2 路 x 256 x 1 bit。

当前源码保留以下独立实验结构。修正性能配置的数据 Cache 属性后，在顺序 M0 上
重新完成逐项 A/B；最终配置打开 I/DCache early restart、hit-under-miss、脏行写回缓冲、连续写命中流水化、统一 L2 和 L2 critical-half early response：

| 宏 | 实验结构 | 当前决策 |
| --- | --- | --- |
| `MYCPU_ENABLE_DCACHE_EARLY_RESTART` | critical word 提前响应 | 默认开启，20 项 SoC count 改善 |
| `MYCPU_ENABLE_ICACHE_EARLY_RESTART` | 取指 critical word 到达后提前恢复前端，整行继续后台安装 | 默认开启；两遍 20/20 平均改善 `0.010299%` |
| `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS` | different-set load hit-under-miss | 默认开启，20 项 SoC count 继续改善 |
| `MYCPU_ENABLE_DCACHE_MISS_MERGE` | 同行 load secondary waiter | 70 MHz WNS 转负，不保留 |
| `MYCPU_ENABLE_DCACHE_MULTI_MSHR` | 2-entry 内部 miss 队列 | `fireye_D1` 可复现失败，不保留 |
| `MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER` | 独立 dirty eviction buffer，refill 不必等待脏行写回结束 | 默认开启；69 MHz 完整 20 项相对复评基线改善 `0.290430%` |
| `MYCPU_ENABLE_DCACHE_STORE_PIPELINE` | 写命中返回时可连续接收下一条写请求 | 默认开启；相对写回缓冲版本改善 `0.245512%`，20/20 通过 |
| `MYCPU_ENABLE_EXACT_LRU` | L1 2-way exact LRU | 20 项平均回退 `2.003785%` |
| `MYCPU_ENABLE_L2_EARLY_RESPONSE` | 32B L2 refill 的请求半行到齐后先响应 L1 | 默认开启；不等待整条 32B line refill 完成 |
| `MYCPU_ENABLE_L2_CACHE` | 64KB 统一 blocking L2 | 默认开启，20 项平均改善 `47.832619%` |
| `MYCPU_ENABLE_L2_32B_LINE` | L2 line 从 16B 扩到 32B | 默认开启，相对 16B L2 改善 `1.619919%` |

本轮还验证了往年作品中的剩余候选。2 项 clean victim cache 虽通过定向测试和
direct Difftest，但完整 20 项总数升到 `97,114,368`，回退约 `14.3%`。带 byte
merge 的 store-to-load forwarding 使 quick_sort、stream_copy 失败，缩窄为仅连续
store hit 后才正确并获得上述收益。依赖 load 的 simple ALU delayed execution 通过
七项 direct Difftest，但把 DCache/MEM 返回接到同拍 EX ALU，69 MHz 路由裕量恶化到
约 `-5 ns`，远超可接受范围，因此全部撤回。slot1 branch/load 继续沿用严格机会统计的
否定结论：branch 机会接近零，普通 load 只有 stream_copy 达到 `2.76%`，不足以覆盖
第二路精确访存状态和异常处理成本。

跨 Cache line fetch aligner 已完成两遍 20/20，SoC count 为 `85,215,748` 和
`85,213,844`，相对当时基线回退约 `0.298%`，69 MHz 标准路由 WNS 约
`-0.966 ns`，因此撤回。ICache next-line prefetch 的 10 项 trace 模型显示 memory
line traffic 增加 `87.46%`；当前统一 L2 是 blocking、单 memory port，缺少独立
prefetch MSHR，不能满足 demand 优先且不被预取阻塞的条件。MicroBTB 与当前同拍
128 项 BTB/BHT 快路径重复，返回后 BTB-miss 预译码已经承担慢覆盖，不再增加一层
预测状态。删除 slot1 inflight forwarding 的完整 20 项仿真回退 `0.04460%`，50 MHz
时序也恶化，说明当前关键路径不支持通过裁剪该前递换频率。

ICache critical-word early restart 最终保留。实现复用主 MSHR 的 critical word、
generation 和 response-once 状态；redirect 与 critical word 同拍时先抑制被 kill 的
提前响应，整条 16B line 仍在后台完成安装。Cache 请求身份定向测试和七项 direct
Difftest 均通过；69 MHz aggressive route 的 WNS/WHS 为 `+0.007/+0.049 ns`。

`core_Cache_wrap.v` 根据地址转换得到的 `mem_type` 选择缓存访问或非缓存访问：

- cached 访问进入 DCache。
- uncached/MMIO 访问绕过 DCache，直接通过 AXI 桥发单次读写。
- `CACOP` 可对 ICache/DCache 路由；L2 开启时，DCache type1 在 L1D 完成后级联到 L2，显式 type2 直接维护 L2。
- 对非缓存小宽度读写保留地址低位和访问宽度，保证 byte/halfword MMIO 返回对齐正确。

访存路径分为三类：

- ICache 取指：IF 发起类 SRAM 取指请求，ICache hit 直接返回；miss 时向 L2 发起
  4 beat、16B 行请求。
- DCache 数据访问：EX 发起类 SRAM 数据请求，DCache hit 返回或写入；miss 时若
  替换行 dirty，先向 L2 写回 4 beat、16B 行，再请求 refill。
- Uncached/MMIO：绕过 DCache，保留原始字节地址和访问宽度，经 AXI 桥发单 beat 访问。

统一 L2 为 64KB、4 路、512 组、32B line、write-back/write-allocate、统一 I/D
的 blocking Cache，支持 Tree-PLRU、SRRIP 和 DRRIP 比较。L1 与 L2 的接口仍以
16B 为单位：L1 read miss 选择 32B L2 line 的对应半行返回，L1D dirty writeback
按地址 bit 4 合并到对应半行。L2 miss 从 DDR 读取 8 个 32 bit beat；32B dirty
victim 拆成地址相差 16B 的两个 4-beat burst 写回。

修正性能配置后，16B L2 相对不含 L2 的配置在 70 MHz 两遍完整 20 项 SoC count
上稳定改善 `47.832619%`；进一步扩为 32B line，相对 16B L2 再改善
`1.619919%`，并通过 58/58、时序和 Linux `/ #`，因此两个宏均默认开启。旧的
`99.8%` local miss 和回退结论来自 DDR 数据误走 uncached 的历史配置，不再用于
最终决策。L2 开启时，NAND/APB `1fe7xxxx` 和 SPI `1fe8xxxx` 单拍请求使用寄存
队列保持地址、size、wstrb 和数据，直到下游握手完成。

### 3.7 AXI 桥接

`sram_axi_bridge_2x1.v` 将最终一级存储请求转换为外部 AXI 事务。L2 关闭时请求
直接来自 ICache/DCache；当前 profile 开启 L2，请求来自统一 L2：

- L2 refill 和 dirty writeback 走数据端口并使用 AXI ID 1；L2 关闭时 ICache 读
  使用 AXI ID 0，DCache/uncached 数据读写使用 AXI ID 1。
- 当前 32B L2 refill 为 8 个 32 bit beat；dirty victim 受桥内 128 bit 写缓冲宽度
  限制，拆成两个 4-beat burst。
- 数据写通道包含写缓冲，保证 AW/W/B 时序和 DCache 脏行写回完整性。
- `ARSIZE/AWSIZE` 根据访问宽度生成，适配 MMIO byte/halfword/word 设备。
- 通过 busy、pending slot、same-ID 响应顺序逻辑避免重复发起读请求或错误消费响应。

AXI 转换规则如下：

| 当前 profile 请求 | 行为 |
| --- | --- |
| L1 ICache/DCache miss | L1 到 L2 的内部 4 beat、16B 请求，不直接访问外部 AXI |
| L1 DCache 脏行写回 | L1 到 L2 的内部 4 beat、16B 写请求 |
| L2 miss refill | `ARID=1`，`ARLEN=7`，`ARSIZE=word`，8 beat 读 |
| L2 32B 脏行写回 | 两次 `AWID/WID=1`、`AWLEN=3` 的 4 beat 写，地址相差 16B |
| Uncached load byte | `ARID=1`，`ARLEN=0`，`ARSIZE=byte` |
| Uncached load halfword | `ARID=1`，`ARLEN=0`，`ARSIZE=halfword` |
| Uncached load word | `ARID=1`，`ARLEN=0`，`ARSIZE=word` |
| Uncached store | `AWID/WID=1`，`AWLEN=0`，`AWSIZE` 由 `WSTRB` 推导 |

### 3.8 原子、屏障与低功耗指令

- `LL.W/SC.W`：WB 阶段精确维护 `LLbit`；`SC.W` 在 `LLbit=0` 时抑制写内存并返回失败。
- `ERTN` 与 `LLBCTL`：按 `KLO/WCLLB` 规则清除或保持 `LLbit`。
- `IDLE`：在 WB 提交后进入 `idle_lock`，直到检测到中断唤醒。
- `DBAR`：在当前单核顺序实现中按无副作用指令处理。
- `PRELD`：保留合法 no-op 语义，不写 GPR、不访问 TLB/Cache/AXI；真实软件预取需等待独立低优先级 prefetch queue/MSHR。
- `IBAR`：触发 ICache 全量失效，并重新取指。

### 3.9 调试与验证支撑

CPU 提供 Chiplab 写回 trace：

- `debug0_wb_pc`
- `debug0_wb_rf_wen`
- `debug0_wb_rf_wnum`
- `debug0_wb_rf_wdata`
- `debug1_wb_pc`
- `debug1_wb_rf_wen`
- `debug1_wb_rf_wnum`
- `debug1_wb_rf_wdata`

同时提供 Difftest 总线：

- commit0/commit1 总线：按 older/younger 顺序导出提交有效、异常、ERTN、PC、寄存器写回、load/store、timer、TLBFILL 等。
- CSR 总线：导出主要 CSR 当前值。
- GPR 总线：导出 32 个通用寄存器。

顶层还将 Cache、AXI、访存地址、DMA/NAND 相关状态打包到 ILA 探针端口，方便 FPGA 上板定位 Cache 维护、外设访问和总线握手问题。

## 4. 部件清单

| 部件 | 主要文件 | 功能 |
| --- | --- | --- |
| SoC 接口顶层 | `core_top.sv` | AXI、trace、Difftest、ILA 探针集成 |
| CPU 核 | `mycpu_core_sram.sv` | 五级流水线、双写回/双提交、CSR/TLB/异常/中断互连 |
| 取指级 | `if_stage.sv` | BTB/BHT/RAS、Fetch Queue、取指异常和重定向 |
| 译码单元 | `decode_unit.sv` | 指令字段、控制和类型分类 |
| 译码级 | `id_stage.sv` | 四读口寄存器、双发配对、相关性检测、CSR/TLB stall |
| 执行级 | `exe_stage.sv` | ALU、访存地址生成、分支判定、地址转换、异常初判 |
| 访存级 | `mem_stage.sv` | load 数据整理、访存等待、异常/提交信息传递 |
| 写回级 | `wb_stage.sv` | 双 GPR 写回、CSR/TLB 精确提交、IDLE/LLbit/Difftest |
| O2 后端适配 | `ooo_backend_adapter.sv` | ID 弹性寄存、发射/完成/WB 接口和串行副作用屏障 |
| O2 乱序窗口 | `ooo_window.sv`、`ooo_backend_types.svh` | rename map、ROB、IQ、LSQ、恢复和顺序提交 |
| 整数 ALU | `alu.sv` | 基础算术逻辑和移位 |
| 乘除法单元 | `md_alu.v`、`div_ip_wrap.v` | 乘法流水、除法 IP 包装 |
| 通用寄存器堆 | `regfile.v` | 32 个 GPR 读写 |
| CSR 寄存器堆 | `CSR_regfile.v`、`csr_addr_decoder.v` | 系统 CSR、异常入口、中断、定时器 |
| 地址转换 | `vaddr_trans.v` | 直连、DMW、TLB 转换和权限异常 |
| TLB | `tlb.v` | 32 项 TLB，多查找端口、读写、失效 |
| TLB 控制 | `tlb.v` 内的 `tlb_commit`、`random_index.v` | TLB 指令提交和随机索引 |
| Cache 包装 | `core_Cache_wrap.v` | CPU SRAM 接口到 I/D Cache、cached/uncached 路由 |
| Cache | `cache.v`、`TAGV_RAM.v`、`DATA_BANK_RAM.v` | ICache/DCache、替换、写回、CACOP/IBAR |
| 统一 L2 | `l2_cache.sv` | 默认开启的 64KB unified blocking L2 |
| AXI 桥 | `sram_axi_bridge_2x1.v` | I/D 两路 Cache 请求到 AXI |
| 定义文件 | `mycpu_bus_types.svh`、`mycpu_defs.vh`、`mycpu.h` | struct bus、CSR 地址、全局 include |

## 5. 当前实现定位

顺序 M0、实验 O1、O2 和 O3 都完成基础裸机、官方功能、官方性能、routed timing
和 Linux 验证。乱序 O1-O3 的失败结论继续保留，但当前正式提交点已回到顺序 M0，
并在修正后的 cached 性能路径上开启 early restart、hit-under-miss 和统一 L2。

旧的 70 MHz 阶段性能配置两遍完整 20 项 SoC count 为 `84,571,865` 和
`84,574,957`，均值 `84,573,411`；相对 64 项 BTB 基线均值
`84,845,574.5` 改善 `0.320775%`。在后续 Cache 复评和当前框架下，最新保留版固定
69 MHz 的连续写命中版本完整 20 项 SoC count 为 `84,752,346`；继续开启 ICache
critical-word early restart 后两遍为 `84,743,120` 和 `84,744,115`，均值
`84,743,617.5`，相对上一版减少 `8,728.5` cycles，即改善 `0.010299%`，两遍均
20/20 通过。该版本经过 post-route physical optimization 后 WNS/WHS 为
`+0.007/+0.049 ns`，所有时序约束满足。
继续修正裁剪 profile 的 Direct/DMW 语义后三遍完整 20 项为 `83,725,741`、
`83,725,072` 和 `83,724,092`，均值 `83,724,968.3`，相对上述基线降低
`1,018,649.2` cycles，即改善 `1.202036%`。同一份 routed checkpoint 经
post-route `AggressiveExplore` 后 WNS/WHS 为 `+0.013/+0.050 ns`，并再次通过
58/58 功能测试。
标准 40 MHz Linux system_run 的历史 WNS/WHS 为 `+0.502/+0.056 ns`，当前 RTL 的
Verilator Linux 5.14 也启动到 `/ #`。

最终 RTL 还通过 58/58 正式功能测试、两遍 20/20 正式性能测试和直接 Difftest
10/10。直接 Difftest 的 testbench 以 `TRACE_COMP=y` 编译、以 `TRACE_COMP=n`
运行，从而绕过 golden trace 文件比较但保留 NEMU 逐提交比对；固定总线随机种子
`5570815` 下，补跑的 `func_lab15` 与 `func_lab19` 分别在 `891,176` 和
`894,993` cycles 正常结束。

当前默认定位是“顺序五级非对称双发 + 真双提交 + 精确异常 + TLB +
blocking L1 Cache + I/DCache critical-word early restart + dirty writeback buffer +
连续写命中流水化 + 64KB unified blocking L2 + critical-half early response + AXI
SoC 接入”。同行 merge、内部双
MSHR、victim cache、delayed execution 和 exact LRU 不进入默认配置。
完整复评证据见 `docs/perf/final_cache_reevaluation.md`。

## 6. 2026-08-13 70 MHz 存储映射与晚控制路径优化检查点

在 Direct/DMW 修正版之后，继续只做不改变 CPU 对外接口和体系结构可见行为的
综合映射、寄存器载荷与晚控制锥优化：

- `DATA_BANK_RAM.v` 在综合时显式使用 256x32、byte-write、WRITE_FIRST 的
  `xpm_memory_spram`，每个 data bank 映射到 RAMB18；仿真仍使用等价的可移植行为
  模型。这样避免 partial-byte WRITE_FIRST 描述被展开为大量 LUT/FF。
- DCache 在 `lookup_data_ready` 时预写 MSHR 描述符和候选脏行换出 payload，真正
  miss 只置有效/事务状态；一次性事务字段改在 refill install 后清理。Tag-valid
  始终屏蔽无效行的 dirty 位，因此 dirty payload 不再复位，去掉 512 个 dirty
  状态位上的宽复位网络。
- Fetch Queue 的宽 payload 直接由有效的 SRAM 返回写入，cancel/stale 只阻止
  `head/tail/count` 元数据推进；未被元数据发布的 payload 在体系结构上不可见，
  从而把宽写使能移出 cancel/decode 晚控制锥。

当前 70.000 MHz routed 实现满足全部时序约束：

| 项目 | 结果 |
| --- | ---: |
| WNS / TNS | `+0.004 ns / 0` |
| WHS / THS | `+0.053 ns / 0` |
| Slice LUT / Register | `50,153 / 37,428` |
| BRAM tile / DSP | `27.5 / 8` |
| 性能测试 | `20/20` |
| SoC count 总和 | `82,818,277` |
| CPU count 总和 | `57,882,636` |
| 100 MHz SoC 计时 | `0.828182770 s` |

相对 `T2026101410011328-perf` 的同公式几何平均系统性能比为
`1.078151866x`，相对官方 OpenLA500 参考的系统计数比为 `2.199442534x`、
CPU-count/IPC 比为 `1.039392225x`。本次时序映射优化相对此前 69 MHz 正时序
检查点的 CPU count 基本不变，收益来自恢复 70 MHz，而不是牺牲微架构周期数。

本检查点仍只有 `4 ps` setup 余量。最差路径从 DCache 请求/Tag 命中与响应控制，
穿过 MEM/EX allowin、双发出队和 Fetch Queue 空间判断，最终到 ICache 请求寄存器
使能；共 26 级逻辑，data path `13.944 ns`，其中 route `10.313 ns`
（`73.960%`）。因此后续提频应优先切断同拍 FQ 信用和后端反压依赖，再处理同步
dirty 读取与宽 slot1 payload 控制，不能把当前正 WNS 当作可重复实现余量。

## 7. 切流水线前的组合逻辑减压实验

以第 6 节的 70 MHz 正时序检查点为独立提交基线，继续实现四项不增加体系结构
流水级的实验优化。它们尚未经过 Vivado 综合、实现或上板功能/性能复评，因此本节
只描述 RTL 语义和预期，不把它们列为已经验证的最终结论。

- Fetch Queue 信用只由寄存的 `fetchq_count` 和 outstanding request 计算，不再把
  本拍 `ds_pop_two` 释放的槽位提前借给新取指请求或相邻指令入队。队列接近满时可能
  保守地晚发一个请求或丢弃一次相邻 word、随后重新取回，但不会溢出；换来的目标是
  切断 `DCache/MEM/EX/ID allowin -> ds_pop_two -> ICache request enable` 的跨核长路径。
- dirty array 改为与 TagV/data bank 相同的一拍同步读和 WRITE_FIRST 行为。
  `crt_index_r == rq_index` 仍是三类 RAM 输出对齐后的统一有效条件，dirty 位继续由
  tag-valid 屏蔽且不复位；目标是去掉 set index 到 miss/CACOP 控制的异步
  RAMS64/F7/F8 读树。
- ID resident slot1 的 `valid` 独立为单比特寄存器。reset、flush、单发替换只更新
  `valid`，宽 payload 只在 `pair_issue_fire` 时写入；无效 payload 不会送入 EX，
  从而移除 slot1 宽寄存器组的清零/选择控制锥。
- 实验实现 Agree-BHT：BTB 为每个分支保存一位“负位移即 taken”的静态偏置，
  2-bit BHT 改为训练实际结果是否同意偏置。预测时只在原 BHT 方向位之后增加一层
  XNOR；训练包直接携带 `br_offs[31]`，不在更新路径做 32 位地址比较。BTB miss 的
  late predictor 用已返回指令的立即数符号位恢复同一语义。若需要与传统 taken-BHT
  做 A/B，在 Vivado Verilog 宏中定义 `MYCPU_DISABLE_AGREE_BHT` 即可关闭，其他三项
  不受影响。实际复评中关闭 Agree-BHT 同时改善约 `0.10%` IPC 和 `0.112 ns` WNS，
  因而当前 profile 已显式定义该宏，继续使用传统 taken-BHT。

本轮按约定不运行仿真；进入下一次保留提交前至少需要检查 70 MHz WNS/TNS、20 项
性能测试、正式功能测试，并分别记录 Agree-BHT 开启/关闭的周期数和时序结果。

## 8. 2026-08-13 80 MHz 正时序检查点

第 7 节的三项组合逻辑减压保留，Agree-BHT 经 A/B 后关闭。随后逐步把 CPU 从
70 MHz 提升到 75 MHz 和 80 MHz。首次 80 MHz routed 实现只有 4 个 setup 失败
端点，WNS/TNS 为 `-0.001/-0.003 ns`；四条路径共享同一个逻辑锥：ICache way1
TagV BRAM 输出经过 tag hit、返回指令译码、相邻 word 合法性判断，最终驱动
`seq_override_pc_r[22:25]` 的 CE。

`seq_override_pc_r` 只在 `seq_override_pending` 有效时才会被读取，因此将两者按
“窄 valid + 宽 payload”拆分：pending 仍由 `fetchq_push1_normal` 精确置位，32 位
顺序覆盖 PC 则每拍从寄存的 `fs_pc + 8` 预计算。这样不改变 Fetch Queue 或 next-PC
语义，却把 ICache tag/decode 晚控制锥从宽 PC 寄存器 CE 上移除。修改后同频性能
变化只有约 `-0.016%`，可视为板测波动，而 WNS 改善 `0.136 ns`。

当前 80.000 MHz routed 和板上性能结果如下：

| 项目 | 结果 |
| --- | ---: |
| WNS / TNS | `+0.135 ns / 0` |
| WHS / THS | `+0.052 ns / 0` |
| 性能测试 | `20/20` |
| SoC count 总和 | `72,939,083` |
| CPU count 总和 | `58,259,578` |
| 100 MHz SoC 计时 | `0.729390830 s` |

相对第 6 节 70 MHz 提交检查点，20 项同公式几何平均系统加速比为
`1.132009449x`，即提升 `13.200945%`；CPU-count/IPC 比为 `0.990593269x`，
即周期效率回退 `0.940673%`。相对官方 OpenLA500 参考，系统加速比为
`2.489789731x`，CPU-count/IPC 比为 `1.029614942x`。因此当前版本以不到 1% 的
周期效率代价换得 80 MHz 正时序，综合系统性能高于 70 MHz 检查点约 13.2%。
