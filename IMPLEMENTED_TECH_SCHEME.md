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
- IF 支持 ICache 命中返回同拍续发：ICache hit 的 `data_ok` 与下一请求 `addr_ok` 可同拍握手，同时仍保持单 outstanding。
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

在第 8 节 80 MHz 基线上，当前 IF 又实现了命中响应同拍续发（见第 17 节）。
它只在 ICache 命中的返回拍使用 lookup-hit 接受下一请求，下一 PC 由当前返回指令
的双取、预测/晚分支或顺序结果确定；不会增加外部 outstanding，也不改变 miss/refill
控制。

早期实现过 8-bit GHR、256 项 PHT 的 gshare 实验路径，但正式 20 项 A/B 收益没有超过重复运行波动；最终源码删除该失败实验，只保留 2-bit BHT。

乘法结果在 `md_alu.v` 中打一拍寄存，除法使用 Xilinx 有符号/无符号除法 IP 包装模块，执行单元通过 `md_alu_valid` 控制 EX 阶段停顿，保证多周期运算结果稳定提交。

### 3.3 数据相关与流水线控制

流水线实现了来自 EX/MEM/WB 的目的寄存器和值前递，并对 load-use、CSR 写后读、TLB 操作、Cache 维护、异常、`IDLE` 等场景进行停顿或冲刷控制。

ID 同时检查同包 RAW/WAW、EX/MEM/WB 在途 producer、resident slot1 producer 和结构冲突。满足条件时 slot0 与 slot1 同拍发射；WB 使用两个物理写口和两路 debug/Difftest commit，保持 commit0 older、commit1 younger。真双提交相对旧 attached replay 的正式性能改善约 0.79%--0.87%。

CSR 和 TLB 的副作用采用 WB 阶段精确提交：只有指令有效且未异常、未被 `ERTN` 冲刷时才真正写 CSR/TLB。这保证了异常精确性，避免推测执行中的 CSR/TLB 更新污染架构状态。

命中续发会让 ID 更早看到后续指令，因此当前对在途 CSR 写采取更保守的
停顿：任何 EX/MEM/WB CSR 写未提交前都暂停后续指令；`TICLR` 写与 `ESTAT` 读按
中断位别名处理；`CRMD/EAR/ESTAT/TID/TCFG/TVAL/TICLR` 这些影响中断或计时状态的
CSR 写也会阻塞后续指令。该规则只影响时序和停顿，不改变架构语义，详见第 17 节。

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
的 blocking Cache，固定使用 Tree-PLRU。L1 与 L2 的接口仍以
16B 为单位：L1 read miss 选择 32B L2 line 的对应半行返回，L1D dirty writeback
按地址 bit 4 合并到对应半行。L2 miss 从 DDR 读取 8 个 32 bit beat；32B dirty
victim 拆成地址相差 16B 的两个 4-beat burst 写回。

修正性能配置后，16B L2 相对不含 L2 的配置在 70 MHz 两遍完整 20 项 SoC count
上稳定改善 `47.832619%`；进一步扩为 32B line，相对 16B L2 再改善
`1.619919%`，并通过 58/58、时序和 Linux `/ #`，因此最终固定保留 L2 与 32B line。旧的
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
完整复评结论已汇总在本文第 4 节；最终目录不再携带逐轮 CSV、报告和实验脚本。

在第 8 节 80 MHz 基线上，当前 RTL 进一步实现 ICache 命中返回同拍续发。
主仓库当前实现通过 10/10 功能测试和 20/20 性能测试；80 MHz routed WNS 为
`-1.152 ns`，70 MHz routed WNS 为 `+0.014 ns`、TNS/失败端点均为 `0`。由于 70 MHz
实现的最差路径已转到 DCache→统一 L2 请求地址，前端路径在当前频率下不再
是唯一瓶颈。当前阅读版 RTL 包含 IF 和 ID 改动，但不包含第 16 节删除的
性能计数器；详细实验记录、16B line buffer 方案对比和 `core_top` 诊断计数器的去向见第 17 节。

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
  做 A/B 时曾通过独立宏切换，其他三项不受影响。实际复评中关闭 Agree-BHT 同时
  改善约 `0.10%` IPC 和 `0.112 ns` WNS，因此最终版本继续使用传统 taken-BHT；
  Agree-BHT 的失效 profile 开关、BTB bias 位和训练 metadata 已从最终 RTL 删除。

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

## 9. ICache 响应同拍续发实验

80 MHz 检查点之后，前端增加可独立关闭的
`MYCPU_ENABLE_IF_RESPONSE_REISSUE` 实验。原实现由单比特
`inst_req_pending` 强制等待旧请求返回并清零，下一拍才能重新请求；而 ICache 的
读命中状态机本来允许在返回 `data_ok` 的同拍用 `addr_ok` 接受下一请求。实验把这
两端接通，但仍严格保持最多一个未返回请求，不引入多请求乱序响应。

第一版曾尝试直接用返回指令译码和相邻 word 入队结果选择 `PC+4/PC+8/预测目标`，
Verilator 展开明确报告该路径与现有 cancel/Cache kill 网络形成组合环，因此没有
保留。当前实现只优化请求接受时已经由 BTB 预测 taken 的情况：接受请求时并行查询
BTB/BHT/RAS，把确定的预测目标锁存；旧请求命中返回时只读取该窄 valid 和已寄存目标
以及 ICache 的普通 lookup-hit 旁带同拍续发，不读取返回指令数据。该旁带不承担
架构响应语义，真正入队仍只认原 `data_ok`，从而避免 cancel/kill 组合环。taken 路径不会把顺序相邻 word 入队，因此原有 FQ
信用已足够，新实现也不借用本拍 ID 出队释放的空间。返回和新请求同拍握手时，
`inst_req_pending` 与 `fs_valid` 均保持有效。

该实验只消除可预测 taken 分支后的部分命中空泡，是完整 hit-to-hit 流水化的低风险
第一步。它尚未经过板上性能或完整功能验证；
`MYCPU_DISABLE_IF_RESPONSE_REISSUE` 可恢复 80 MHz 已验证行为，最终取舍应按完整
20 项的 `cycles/frequency` 而不是只看 CPU count 或 WNS。

80 MHz routed 实现结果为 WNS/TNS `-0.667/-32.720 ns`，共有 258 个
setup 失败端点。最差路径从 ICache TagV BRAM 输出经过 lookup hit、
`if_response_reissue` 和接受地址的 BTB 查询，到达
`fs_reissue_known_r`；数据路径为 `12.975 ns`，共16级逻辑。相对上一个
80 MHz `+0.135 ns` 检查点，WNS 恶化约 `0.802 ns`，并且同时扰动了
Fetch Queue、ICache TagV 和 DCache 到 L2 的布线。该结果不满足“保持
80 MHz 且 WNS 非负”的保留门槛，因此已完整撤回该实验的 RTL、
Cache 旁带接口和测试台接线，默认硬件严格恢复到上一个 80 MHz 提交。

本节保留的是当时只覆盖可预测 taken 分支的失败实验；后来重新实现的完整命中续发
（命中返回时直接使用当前返回指令确定下一 PC，并配合 ID CSR 可见性停顿）已通过
功能/性能回归并在当前 RTL 中保留，详见第 17 节。两节的宏、路径和验证状态不同，
不能互相替代。

## 10. slot1 有序 WAW 同包发射实验

在不扩展 slot1 指令类型、不增加执行单元和寄存器端口的前提下，放宽原先
对同包 WAW 的保守拆包。slot0 和 slot1 同写一个非零 GPR 时，slot1 在程序
序上更年轻；EX/MEM/WB 到 ID 的前递已全部优先选择 slot1，双提交调试记录
按 commit0 后 commit1 输出，4R2W 寄存器堆同地址时也由更年轻的写口1最终
覆盖写口0。若 slot1 同时读该寄存器，现有同包 RAW 前递仍先把 slot0 结果交给
slot1，因此可以表示连续两次更新同一寄存器的顺序语义。

已有 20 项计时窗口动态数据中，`primary_WAW` 合计 `405,188` 次，约占
`33,457,023` 窗口周期的 `1.211%`。机会主要集中在 `lookup_table`、
`loop_induction` 和 `minmax_sequence`，分别相当于各自窗口周期的约
`5.123%/4.358%/4.106%`。假设每次新配对都恰好节省一拍，20 项几何平均
理想上限约为 `0.806%`，但实际执行结果说明该统计主要是“被 WAW 条件挡住的
候选窗口”，并不等于解除 WAW 后一定能够双发。

80 MHz routed 实现的 WNS 为 `+0.185 ns`，板上性能测试 `20/20`，SoC/CPU
count 总和分别为 `72,942,157 / 58,262,392`；相对第 8 节基线，几何平均系统
性能仅变化约 `+0.00410%`，CPU-count/IPC 反而约 `-0.00101%`，均属于板测波动。
相对 OpenLA500 的系统加速比和 CPU-count/IPC 比分别为
`2.489891789x / 1.029604563x`。该实验没有兑现动态计数给出的理论机会，因此
同包 WAW 放宽、寄存器堆同地址写优先说明和相关实验宏均已从 RTL 完整撤回；当前
硬件恢复为同包同目的寄存器时拆包的已验证语义。

## 11. BHT owner 切换快速恢复实验

第 4 节说明方向误预测是分支损失的主要来源，但热点并非单纯循环：
`bubble_sort` 的 `0x1c000a70` 到 `0x1c000b00` 是一组前向数据比较，
`fireye_D1` 的 `0x1c000e04/0x1c000e18` 也属于数据相关条件分支。因此本轮不加入
只擅长固定迭代次数的 loop predictor，也不在 BTB/BHT 查询路径上增加新的表、
tag 比较或选择器。

当前 BTB 与 BHT 都是 128 项直接索引，二者共同使用 `PC[8:2]`。实验在 BHT
训练端复用 BTB 已有的 valid、条件分支类型和完整 tag：若本次更新 PC 不是该槽
原来的条件分支 owner，就把 2-bit 计数器直接设为本次真实方向的弱态 `10/01`；
若 owner 相同，仍执行原来的饱和加减。这样旧 owner 留下强相反状态时，不再需要
连续两次结果才能翻转方向。改动只进入分支解析后的训练写入锥，正常取指预测的
数组读取和组合深度完全不变。

80 MHz routed 实现的 WNS/TNS 为 `+0.057 ns / 0`，板上性能测试 `20/20`，
SoC/CPU count 总和分别为 `72,968,354 / 58,283,060`。相对第 8 节基线，
几何平均系统性能和 CPU-count/IPC 分别下降约 `0.160066% / 0.161583%`；相对
OpenLA500 的系统加速比和 CPU-count/IPC 比降至 `2.485804428x / 1.027951264x`。
该实验同时损失性能和时序余量，因此 owner 判定、快速重置和相关宏均已从 RTL
完整撤回，当前恢复原来的纯 2-bit 饱和训练规则。

## 12. 单 waiter 同行 miss merge 实验

第 4 项选择 DCache 的同行 load miss merge，而不重复已经默认开启的 critical-word
early restart，也不启用曾在 `fireye_D1` 上产生板级错误的内部双 MSHR。主 load 的
critical word 提前返回后，Cache 仍在后台接收并安装其余三个 word；若顺序 LSU 的
下一条 load 访问同一条正在回填的 cache line，可把它登记为 secondary waiter，
在对应 word 到达时直接从主 MSHR 的 refill data 返回，避免等整行安装后再查询。

旧双 waiter 版本在 70 MHz 两遍 20/20，平均 SoC count 相对 early-restart +
hit-under-miss 基线改善 `0.034717%`，但 routed WNS 为 `-0.075 ns`，所以没有保留。
当前顺序核只有一个 LSU 请求能够阻塞等待 Cache，secondary 返回前不会再产生第三条
独立 load，因此第二个 waiter 没有可利用的并行来源。本实验只允许分配 `sec0`，把
`sec1` 的有效性固定为零，使第二套 ready 仲裁和响应选择在综合时被裁掉；已有
generation、kill、alive 和 response-once 规则保持不变。工程宏
`MYCPU_DISABLE_DCACHE_SINGLE_MISS_MERGE` 可完整恢复第 8 节基线。

80 MHz routed 实现的 WNS/TNS 为 `-0.163/-0.731 ns`，共有 25 个 setup 失败
端点；板上性能测试 `20/20`，SoC/CPU count 总和分别为
`72,874,050 / 58,207,511`。相对第 8 节基线，几何平均系统性能和
CPU-count/IPC 分别改善 `0.240612% / 0.241110%`；相对 OpenLA500 的系统加速比
和 CPU-count/IPC 比为 `2.495780452x / 1.032097450x`。按最差路径估算最高频率约
为 `78.97 MHz`，降频后的总成绩不足以抵消周期收益。该实验不满足 WNS 非负的保留
条件，因此 single waiter、默认使能和相关宏均已从 RTL 完整撤回；同行 miss merge
重新保持默认关闭。

## 13. L2 请求地址 valid/payload 解耦实验

第 4 项回退后重新实现 80 MHz 基线，WNS/TNS 精确恢复为 `+0.135 ns / 0`。
前 10 条 CPU setup 路径中有 9 条从 DCache 同步读索引出发，经过 L1 tag hit、
后端 allowin、下一条数据请求、DCache refill 发起和 L2 请求仲裁，最终落到 32 位
`req_addr` 的 CE；最差一条为 21 级逻辑，data path `12.079 ns`，其中布线占
`73.391%`。复杂的 accept 条件因此被复制到宽地址寄存器的写使能网络。

L2 的 `req_addr` 只有在状态机离开 `S_IDLE` 后才具有事务含义，而 L2 阵列本来就会
在 `S_IDLE` 用 `cacop > data > inst` 的固定优先级预读 incoming index。本实验把
完整 incoming address 与该 index 统一为同一个组合选择，并在每个 `S_IDLE` 周期
预写 `req_addr`；真正的请求接受、来源、写回属性、维护操作和状态转移仍由原来的
`accept_*` 条件锁存。未接受请求时宽 payload 的变化不可见，因此不增加流水级、
不改变 L1 miss/L2 hit 延迟，也不改变任何 ready/valid 握手。目标是让 `req_addr`
的 CE 只依赖本地已寄存的 `state == S_IDLE`，切断当前 9 条共享长控制路径。

本轮按约定不运行仿真；静态展开通过后，由 80 MHz routed WNS/TNS 决定是否保留。

80 MHz routed 实现的 WNS/TNS 为 `-0.236/-0.810 ns`，共有 10 个 setup 失败
端点。原 `req_addr` CE 路径虽然消失，但 incoming address 直接进入 L2 BRAM 预读
地址，形成多条 `DCache TagV -> 后端请求链 -> L2 BRAM ADDR` 路径；同时布局扰动
使 `DCache TagV -> MEM/EX allowin -> Fetch Queue count` 成为最差路径。板上性能
测试 `20/20`，SoC/CPU count 总和为 `72,939,211 / 58,259,670`，相对第 8 节
基线的几何平均系统性能和 CPU-count/IPC 只变化 `+0.000215% / +0.000174%`，属于
纯板测波动；相对 OpenLA500 为 `2.489795073x / 1.029616729x`。该实验既无周期
收益又破坏 80 MHz 时序，因此 incoming-address 合并和 IDLE 预写已从 RTL 完整
撤回，L2 恢复只在请求真正接受时锁存 `req_addr`。

## 14. DCache tag-hit 控制锥复制实验

第 13 节实验暴露的最差路径仍从 DCache TagV BRAM 开始。路径中的 20 位 tag 比较
本身只占一小部分延迟，比较结果随后形成约 158 扇出的共享控制点，同时驱动 Cache
状态机、CPU 读响应、store 写缓冲、CACOP 维护以及后端握手，最终跨越多个层级到达
Fetch Queue。该路径共 18 级逻辑，布线占 `63.860%`；而第 13 节之前的 80 MHz
基线长路径布线占比也达到 `73.391%`，说明继续压缩布尔表达式的收益有限，首要问题
是共享命中网络的物理扇出和放置跨度。

本实验不增加寄存器或流水级，也不改变 tag、valid、请求身份、命中返回、替换和维护
语义。仅在 DCache 实例中把同一组 `way0/way1` tag 相等判断复制成四个独立控制锥：
请求流转、CPU 读响应、store 写缓冲和 CACOP 维护。每组信号只连接对应消费者，并用
Vivado `keep/max_fanout` 属性保留局部逻辑，使布局器能够把比较锥放在各自消费者
附近。ICache 继续使用原共享命中网络，trace、性能计数和 LRU 等非关键消费者也留在
原比较锥，避免不必要地扰动前端。

工程宏 `MYCPU_DISABLE_DCACHE_HIT_CONE_REPLICATION` 可把所有分组信号重新接回原
`way0_hit/way1_hit`，用于同一工程约束下的 A/B。该实验只应根据重新综合实现后的
80 MHz WNS/TNS、失败端点数量和资源变化决定是否保留；它按设计不会改变性能测试
周期数。按约定不运行仿真，已对 DCache、ICache 和禁用宏三种静态展开执行检查。

80 MHz routed 实现的 WNS/TNS 为 `-0.370/-11.729 ns`，共有 179 个 setup
失败端点，说明强制保留多套比较锥显著扰乱了 DCache、后端和 Fetch Queue 附近的
整体布局。板上性能测试 `20/20`，SoC/CPU count 总和为
`72,938,901 / 58,259,428`；相对第 8 节基线，几何平均系统性能和
CPU-count/IPC 仅变化 `+0.015353% / +0.015365%`，属于板测波动。相对
OpenLA500 为 `2.490172000x / 1.029773140x`。按最差路径估算最高频率约为
`77.70 MHz`，降频后相对 80 MHz 基线的总性能约下降 `2.86%`。该实验不满足
WNS 非负门槛，因此四组复制比较锥、综合属性和回退宏说明均已从 RTL 完整撤回，
DCache 恢复原共享命中网络。

## 15. L1 到 L2 请求流水级实验

前面的不增周期实验已经覆盖前端信用、宽寄存器使能、BHT、同行 miss merge、L2
payload 预写和 DCache 命中扇出等方向；其中多项能改变最差端点，却没有稳定改善
最终 `frequency/cycles`。本轮作为最后一次结构性提频实验，不再改变同拍组合锥的
综合形态，而是在 L1 Cache 与统一 L2 之间插入真实寄存边界。

ICache 和 DCache 各有一个请求寄存槽。L1 请求进入空槽时立即获得本地 ready，地址、
读写类型、长度、size、strobe 和整行写数据被寄存；下一拍起由寄存槽持续驱动 L2，
直到 L2 接受。L2原有 data 优先于 inst 的仲裁、请求来源锁存和返回路由保持不变，
因此返回方向不需要新增 tag 或响应队列。该边界切断了 `DCache TagV -> 后端 allowin
-> DCache miss/refill -> L2 accept/req_addr/array index` 的同拍路径，也使 L2 BRAM
预读地址只由本地寄存 payload 或原有维护寄存器附近的信号驱动。

data 侧只寄存 `len == 3` 的 cached line refill/writeback；`len == 0` 的
uncached/MMIO 请求继续直通。原因是 uncached 请求在 L2 内还要等待 AXI 的真实
`addr_ok`，CPU在此之前会持续保持同一个请求，若普通请求槽提前接收它，槽释放后会
再次捕获同一事务。DCache 写回的 `wr_rdy` 还同时承担“首次接收”和“事务完成后重新
空闲”两种语义，因此写请求采用 `queued -> wait-complete -> ack` 三阶段控制：首次
进入槽时给 DCache ready，L2 接收后保持 busy，L2重新空闲后再产生独立 ack 拍；ack
拍禁止重新捕获仍未撤销的旧 `wr_req`，避免提前清除或重复写回。

历史 20 项 PMU 窗口内共有 `358,764` 次 L2 接受，其中 ICache 请求 `19,376`
次，data read/write 为 `220,448 / 118,940` 次。若每次请求都净增加一拍，几何平均
周期损失上界约为 `1.1765%`，其中 ICache/data 分别约为 `0.0906% / 1.0854%`。
因此从 80 MHz 出发，至少需要约 `80.94 MHz` 才能抵消平均周期损失；只有 routed
结果稳定达到约 82 MHz 或以上，这次结构性切分才有较明确的综合收益。实际阻塞和
请求排队可能重叠一部分附加拍，最终仍以板上完整 20 项为准。

默认 profile 打开该实验；定义 `MYCPU_DISABLE_L1_L2_REQ_PIPE` 可恢复原来 L1 与
L2 的直连握手。本轮按约定不运行仿真，需先检查 80 MHz WNS/TNS 和新最差路径；
若 80 MHz 余量足够，再提高约束测试 81/82 MHz，并在最终保留前完成正式功能测试
和板上性能测试。

80 MHz routed 实现的 WNS/TNS 为 `-0.007/-0.007 ns`，只有 1 个 setup 失败
端点，但流水级没有产生可用于升频的余量。板上性能测试 `20/20`，SoC/CPU count
总和为 `74,138,336 / 59,217,189`；相对第 8 节基线，几何平均系统性能和
CPU-count/IPC 分别下降 `1.251809% / 1.247197%`。相对 OpenLA500 的系统
加速比和 CPU-count/IPC 比降至 `2.458622309x / 1.016773613x`。该版本至少需要
约 `81.014 MHz` 才能抵消周期损失，而当前最差路径估算频率仅约
`79.955 MHz`；按可实现频率折算，相对原 80 MHz 基线下降约 `1.307%`。
因此 L1/L2 请求寄存槽、写回三阶段握手和 profile 开关均已完整撤回，恢复 L1 与
L2 的原直连实现。

## 16. 最终源码清理

在冻结第 8 节的 80 MHz 架构后，最终源码删除两类不再进入交付配置的调优设施。
第一类是已经 A/B 判负的 Agree-BHT：移除 profile 中互相抵消的 enable/disable
开关、BTB bias 数组、训练包 bias metadata 和全部条件编译分支，传统 taken-BHT
逻辑保持不变。第二类是性能计数器：当前 profile 原本就没有定义
`MYCPU_ENABLE_PERF_COUNTER`，这些寄存器和事件端口不会进入综合网表；最终清理进一步
删除各流水级、Cache wrapper、统一 L2 和总线结构中的计数器、事件线、调试总线及
仅用于计数的 metadata，同时更新 Cache 单元测试的端口连接。历史 PMU CSV 和本文
中的统计结论继续保留，便于追溯优化取舍。

`MYCPU_DISABLE_TLB_MMU` 不属于性能计数或失败实验，必须保留。它在
`RUN_FUNC_TEST/RUN_PERF_TEST` 构建中选择比赛测试所需的无 MMU 数据通路，同时让不带
该宏的系统构建保留 TLB、地址翻译、异常、CSR 和相关流水线字段。直接删除这段派生
逻辑会改变不同构建 profile 的体系结构行为，而不是单纯清理未使用代码。

最终还将所有微架构性能宏固化为第 8 节验证过的唯一配置。early restart、
hit-under-miss、writeback buffer、store pipeline、统一 L2、32B L2 line、L2 early
response、128 项 BTB/BHT 和 late static BTB-miss predictor 的启用分支改为普通
RTL；关闭分支与 enable 宏删除。multi-MSHR、miss merge、exact LRU、L2 RRIP、
gshare 方向选择、串行 slot1 replay 和各类 slot1 disable/debug 实验的条件分支、
状态结构与宏一并删除，保留它们关闭时对应的已验证行为。源码中剩余的条件宏仅用于 include
guard、接口/仿真构建以及 TLB/MMU profile，不再通过宏选择性能微架构。

最终目录同时移除未被任何顶层实例化的旧 `sram_axi_bridge_blocking`、独立 `_tb`
测试模块、Cache trace Python 工具及实验数据目录。正式实现继续使用
`sram_axi_bridge_2x1`；这些目录清理不改变综合网表或处理器行为。

## 17. 2026-12-27 ICache 命中返回同拍续发

第 8 节的 80 MHz 基线保留单个未返回取指请求。旧 IF 在 `data_ok` 返回后先清
`inst_req_pending`，下一拍才能发下一条请求，因此命中返回与下一次请求之间会留下
一个空泡。当前实现把这个空泡缩短为同拍续发，同时保持严格单 outstanding。

### 17.1 RTL 实现

- IF 新增 `fetch_same_cycle_req`：只有旧请求仍在途、本拍 `inst_data_ok` 有效、
  没有 stale/cancel/hold/redirect/取指异常、没有 `seq_override_pending`，并且 FQ
  仍有足够信用时才成立。
- 同拍请求的地址取当前返回指令已经确定的下一 PC：双取成功时为 `pc+8`，否则取
  预测/晚分支目标，再否则取 `pc+4`。它不使用旧的 `fs_pred` 寄存器，避免把旧预测
  带入已经返回的新路径。
- `inst_sram_req` 增加 OR 分支；`inst_req_pending` 和 `fs_valid` 在
  `data_ok` 与新 `addr_ok` 同拍时都保持有效；双取成功且同拍接受了 `pc+8` 时，
  `seq_override_pending` 直接在当拍清除。
- 只在 ICache lookup-hit 状态下期望 `addr_ok`；miss/refill 不会产生第二个外部
  outstanding。Cache/wrapper/AXI bridge 不需要新增窄接口。
- 更快的前端会让 ID 更早看到 CSR 写之后的指令。当前实现增加三类 ID 停顿：
  任何在途 CSR 写、`TICLR` 到 `ESTAT` 的中断位别名、以及
  `CRMD/EAR/ESTAT/TID/TCFG/TVAL/TICLR` 等中断/计时相关 CSR 写的可见性等待。
  这些停顿不改变架构行为，只把 CSR 写后读的时序风险显式化。
- 开发期间在 `core_top.sv` 增加过 FQ-empty ICache/L2 wait 细分计数器，用于区分
  L1I hit/miss、L2 hit/miss、L2 busy 与 I/D 仲裁。第 16 节已删除全部性能计数器和
  `MYCPU_ENABLE_PERF_COUNTER` 基础设施，因此这些诊断代码仅保留在主仓库开发树，
  没有带入当前阅读版 RTL；它们也不是当前功能路径的一部分。

### 17.2 验证结果

当前实现在主仓库通过 10/10 功能回归和 20/20 性能回归；20 项全部比原 80 MHz 基线快。
性能仿真周期和 SoC count 对比如下（同一套软件、同一仿真参数）：

| 指标 | 原 80 MHz 基线 | 当前实现 |
| --- | ---: | ---: |
| 总 CPU 周期 | 10,604,412 | 8,874,899 |
| 相对基线周期变化 | — | -16.31% |
| 总 SoC count | 6,514,788 | 5,059,185 |
| 相对基线 SoC 变化 | — | -22.34% |
| 聚合 IPC | 0.48296 | 0.57712 |
| 算术平均 IPC | 0.48396 | 0.59566 |
| 几何平均周期加速 | — | 1.2165x |

时序结果：

- 80 MHz routed：WNS/TNS `-1.152/-401.400 ns`，1,074 个 setup 失败端点；按最差
  路径估算最高频率约 `73.2 MHz`。
- 70 MHz routed：WNS/TNS `+0.014/0 ns`，0 个 setup 失败端点，WHS `+0.036 ns`；
  当前估算最高频率约 `70.07 MHz`，最差路径为 DCache `rq_index` 到统一 L2
  `req_addr`，数据路径 14.104 ns、21 级逻辑、布线 11.052 ns。IF 路径在
  70 MHz 已不是最差路径。
- 按频率折算，当前实现在 70 MHz 的实际 CPU 时间约为原 80 MHz 基线的
  `(8,874,899/70)/(10,604,412/80) = 0.9565`，即仍快约 4.55%。如果两边都在
  70 MHz，对比结论就是上表的 16.31% 周期下降。

### 17.3 被否决的 16B line buffer 方案

在命中续发实现之后还独立实现并仿真过 16B line buffer 方案：关闭命中续发，ICache
命中时一次返回完整 16B line，IF 使用 line buffer 顺序供数，不做 8 发射 matched
frontend，也不做下一行预取。该方案的 10/10 功能和 20/20 性能均通过，但总周期为
9,186,667、SoC count 为 5,305,511、几何平均周期加速为 1.1683x，均慢于命中续发。
该方案的 80 MHz routed WNS 首版为 `-2.791 ns`（5,035 个失败端点），去除
cancel/redirect 组合门控后进一步变为 `-2.946 ns`（5,495 个失败端点），关键路径
落到 ICache TAGV → IF 调度 → `fs_pc`。因此 line buffer 方案未进入当前 RTL；
本阅读版只保留命中续发。该记录用于说明 line buffer 的 16B 整行复用收益不足以
抵消命中流水和时序代价。

### 17.4 当前阅读版状态

当前 RTL 包含 IF 命中续发和 ID CSR 可见性停顿；历史实验宏、性能计数器和 line
buffer 方案均不在阅读版中。由于第 16 节已移除性能计数器、且本目录的密集注释会
改变 Vivado 布局，上述 70/80 MHz 时序和性能结论来自主仓库当前实现开发树，而不是
直接对当前阅读副本重新生成的 bitstream。需要综合、仿真或回板验证时，请在主仓库中复现。
