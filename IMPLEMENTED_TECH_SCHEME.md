# IP/myCPU 已实现技术方案

## 1. 方案概述

`IP/myCPU` 实现了一颗面向 Chiplab/LoongArch32 实验 SoC 的 32 位单发射顺序 CPU。设计采用经典五级流水线，内部以类 SRAM 握手机制连接取指和访存端口，外部通过 Cache 包装层和二路 SRAM-AXI 桥接模块接入 SoC AXI 总线。

当前实现重点覆盖：

- LoongArch32 基础整数指令、访存指令、分支跳转指令、乘除法指令。
- CSR、异常、中断、定时器、`ERTN` 返回。
- TLB、直接映射窗口 DMW、分页/直连地址转换。
- ICache/DCache、非缓存访问、Cache 维护指令 `CACOP`、指令屏障 `IBAR`。
- Linux 运行所需的 `LL.W/SC.W`、`IDLE`、`DBAR/IBAR`、`PRELD`、`CPUCFG` 等指令支撑。
- Chiplab trace、Difftest 提交/CSR/GPR 总线和 ILA 调试观测信号。

## 2. 总体架构

### 2.1 顶层集成

顶层模块为 `core_top.sv`，对外提供 Chiplab 规定的 AXI 总线、写回 trace、调试寄存器读取占位端口和 ILA 探针端口。内部由两部分构成：

- `core_cache_wrap.v`：CPU 核、ICache、DCache 与缓存/非缓存路由。
- `sram_axi_bridge_2x1.v`：将 ICache 和 DCache 两路读写请求汇聚到一套 AXI 读写通道。

数据路径可以概括为：

```text
core_top
  |-- core_cache_wrap
  |     |-- mycpu_core
  |     |     |-- IF -> ID -> EX -> MEM -> WB
  |     |     |-- CSR_regfile / TLB / vaddr_trans
  |     |-- ICache
  |     |-- DCache
  |
  |-- sram_axi_bridge_2x1
        |-- AXI AR/R/AW/W/B
```

### 2.2 流水线组织

CPU 核位于 `mycpu_core_sram.v`，采用五级顺序流水：

- IF：取指、PC 选择、取指异常、取指地址转换。
- ID：指令译码、寄存器读取、立即数生成、相关性检测、CSR/TLB hazard 检测。
- EX：ALU/乘除法执行、分支最终判定、数据地址转换、访存请求生成、异常初判。
- MEM：数据返回对齐、load/store 结果整理、异常与 TLB/CSR 信息继续传递。
- WB：寄存器写回、CSR 精确提交、TLB 精确提交、异常/ERTN/IDLE 提交、Difftest 提交。

流水线级间通过打包 bus 传递控制和数据，bus 宽度集中定义在 `mycpu_defs.vh`，便于扩展 CSR、TLB、Difftest 相关字段。

### 2.3 关键规模参数

| 项目 | 当前实现参数 | 说明 |
| --- | --- | --- |
| 数据宽度 | 32 bit | GPR、ALU、CSR、AXI 数据通道均按 32 位组织 |
| 流水线 | 5 级单发射顺序流水 | IF、ID、EX、MEM、WB |
| GPR | 32 x 32 bit | `regfile.v`，双读一写 |
| TLB | 32 项 | `TLBNUM=32`，索引宽度 5 bit |
| TLB 查找端口 | 3 个 | 取指、数据/TLBSRCH、EX 数据地址转换 |
| ICache | 8 KB | 2 路组相联，256 组，16B cache line |
| DCache | 8 KB | 2 路组相联，256 组，16B cache line，写回/写分配 |
| Cache line | 128 bit / 16 B | 4 个 32 bit bank |
| Cache refill/writeback | 4 beat AXI burst | `ARLEN/AWLEN=3`，每 beat 32 bit |
| Uncached/MMIO | 单 beat AXI | 根据 byte/halfword/word 生成 `ARSIZE/AWSIZE` |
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

乘法结果在 `md_alu.v` 中打一拍寄存，除法使用 Xilinx 有符号/无符号除法 IP 包装模块，执行单元通过 `md_alu_valid` 控制 EX 阶段停顿，保证多周期运算结果稳定提交。

### 3.3 数据相关与流水线控制

流水线实现了来自 EX/MEM/WB 的目的寄存器和值前递，并对 load-use、CSR 写后读、TLB 操作、Cache 维护、异常、`IDLE` 等场景进行停顿或冲刷控制。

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

`core_cache_wrap.v` 根据地址转换得到的 `mem_type` 选择缓存访问或非缓存访问：

- cached 访问进入 DCache。
- uncached/MMIO 访问绕过 DCache，直接通过 AXI 桥发单次读写。
- `CACOP` 可对 ICache/DCache 路由，且将 type/level 2 维护合并到 DCache 处理，以适配 Linux DMA cache 维护场景。
- 对非缓存小宽度读写保留地址低位和访问宽度，保证 byte/halfword MMIO 返回对齐正确。

访存路径分为三类：

- ICache 取指：IF 发起类 SRAM 取指请求，ICache hit 直接返回；miss 时向 AXI 桥发 4 beat 行填充。
- DCache 数据访问：EX 发起类 SRAM 数据请求，DCache hit 返回或写入；miss 时若替换行 dirty 先写回，再 refill。
- Uncached/MMIO：绕过 DCache，保留原始字节地址和访问宽度，经 AXI 桥发单 beat 访问。

### 3.7 AXI 桥接

`sram_axi_bridge_2x1.v` 将 ICache 和 DCache 请求转换为 AXI 事务：

- ICache 读事务使用 AXI ID 0，DCache/uncached 数据读写事务使用 AXI ID 1，便于读响应返回时区分。
- 支持 cache line burst 读写与 uncached 单次读写；cache line burst 长度为 4 个 32 bit beat。
- 数据写通道包含写缓冲，保证 AW/W/B 时序和 DCache 脏行写回完整性。
- `ARSIZE/AWSIZE` 根据访问宽度生成，适配 MMIO byte/halfword/word 设备。
- 通过 busy、pending slot、same-ID 响应顺序逻辑避免重复发起读请求或错误消费响应。

AXI 转换规则如下：

| CPU/Cache 请求 | AXI 行为 |
| --- | --- |
| ICache miss refill | `ARID=0`，`ARLEN=3`，`ARSIZE=word`，4 beat 读 |
| DCache miss refill | `ARID=1`，`ARLEN=3`，`ARSIZE=word`，4 beat 读 |
| DCache 脏行写回 | `AWID/WID=1`，`AWLEN=3`，4 beat 写，写回 128 bit cache line |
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

同时提供 Difftest 总线：

- commit 总线：提交有效、异常、ERTN、PC、寄存器写回、load/store、timer、TLBFILL 等。
- CSR 总线：导出主要 CSR 当前值。
- GPR 总线：导出 32 个通用寄存器。

顶层还将 Cache、AXI、访存地址、DMA/NAND 相关状态打包到 ILA 探针端口，方便 FPGA 上板定位 Cache 维护、外设访问和总线握手问题。

## 4. 部件清单

| 部件 | 主要文件 | 功能 |
| --- | --- | --- |
| SoC 接口顶层 | `core_top.sv` | AXI、trace、Difftest、ILA 探针集成 |
| CPU 核 | `mycpu_core_sram.v` | 五级流水线、CSR/TLB/异常/中断互连 |
| 取指级 | `if_stage.v` | PC、取指 SRAM 接口、取指异常和重定向 |
| 译码级 | `id_stage.v` | 指令译码、寄存器读、相关性检测、CSR/TLB stall |
| 执行级 | `exe_stage.v` | ALU、访存地址生成、分支判定、地址转换、异常初判 |
| 访存级 | `mem_stage.v` | load 数据整理、访存等待、异常/提交信息传递 |
| 写回级 | `wb_stage.v` | GPR 写回、CSR/TLB 精确提交、IDLE/LLbit/Difftest |
| 整数 ALU | `alu.sv` | 基础算术逻辑和移位 |
| 乘除法单元 | `md_alu.v`、`div_ip_wrap.v` | 乘法流水、除法 IP 包装 |
| 通用寄存器堆 | `regfile.v` | 32 个 GPR 读写 |
| CSR 寄存器堆 | `CSR_regfile.v`、`csr_addr_decoder.v` | 系统 CSR、异常入口、中断、定时器 |
| 地址转换 | `vaddr_trans.v` | 直连、DMW、TLB 转换和权限异常 |
| TLB | `tlb.v` | 32 项 TLB，多查找端口、读写、失效 |
| TLB 控制 | `tlb.v` 内的 `tlb_commit`、`random_index.v` | TLB 指令提交和随机索引 |
| Cache 包装 | `core_Cache_wrap.v` | CPU SRAM 接口到 I/D Cache、cached/uncached 路由 |
| Cache | `cache.v`、`TAGV_RAM.v`、`DATA_BANK_RAM.v` | ICache/DCache、替换、写回、CACOP/IBAR |
| AXI 桥 | `sram_axi_bridge_2x1.v` | I/D 两路 Cache 请求到 AXI |
| 定义文件 | `mycpu_defs.vh`、`mycpu.h` | bus 宽度、CSR 地址、全局 include |

## 5. 当前实现定位

该方案已经具备运行基础裸机程序、性能测试程序和 Linux 仿真的核心硬件能力。设计重心是“顺序五级流水 + 精确异常 + TLB/Cache + AXI SoC 接入”，适合在 Chiplab 框架下继续做功能验证、Linux 启动验证、FPGA 上板调试和性能优化。
