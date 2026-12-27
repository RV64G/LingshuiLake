# myCPU 代码阅读版

本提交是独立的中文代码阅读版。原始阅读版对应 80 MHz 比赛提交 `62800bd`；当前
版本在此基础上实现了 ICache 命中返回同拍续发。当前实现在主仓库通过 10/10
功能测试和 20/20 性能测试，70 MHz routed 实现 WNS 为 `+0.014 ns`、TNS 为 `0`；
80 MHz 实现的 WNS 为 `-1.152 ns`。阅读版删去了历史实验结构和性能计数器，并加入
密集注释，可能改变 Vivado 的网表命名和物理布局，因此不作为比赛 bitstream 的生成版本。

阅读版只保留两类内容：

1. 当前顺序 M0 CPU 真正使用的 Verilog/SystemVerilog 源码和头文件；
2. 架构、性能设计取舍和逐行代码讲解文档。

已经排除 `.git`、testbench、Python trace 模型、缓存文件、仿真输出、Vivado 生成网表、
时序/利用率报告、CSV 原始数据，以及 Linux/Difftest 临时排障笔记。为了避免打开根目录
看到的仍是少注释代码，根目录同名 RTL 直接就是中文讲解版。需要生成当前实现的综合
提交版本或复现实验时，请回到主仓库；本目录主要用于阅读和架构讲解。

第 16 节清理掉了所有 `MYCPU_ENABLE_PERF_COUNTER` 寄存器、事件线和调试总线。因此开发
过程中用于细分 FQ-empty ICache/L2 wait 的 `core_top.sv` 诊断计数器没有带入阅读版 RTL；
其结论和命中续发前后对比如下节及 `IMPLEMENTED_TECH_SCHEME.md` 第 17 节所述。

第一次打开本目录请先看 [`00_先读这里.md`](00_先读这里.md)。

## 当前硬件定位

这是一颗面向 Chiplab LoongArch32 SoC 的 32 位、五级、顺序、非对称双发处理器：

- slot0 是完整流水线，可执行整数、分支、访存、CSR、TLB、乘除法和系统指令；
- slot1 只接收经过严格合法性检查的 simple ALU 指令；
- 两条指令共享一个顺序提交包，slot0 永远比 slot1 老；
- 寄存器堆为 4 读口、2 写口，WB 可在同一拍提交两条 GPR 写回；
- 异常、ERTN、CSR、TLB、LL/SC、IDLE 等架构副作用只在 WB 精确提交；
- 前端包含 128 项 BTB、128 项传统 taken 2-bit BHT、8 项 RAS 和 4 项 Fetch Queue；
- 存储层次为 8 KiB ICache + 8 KiB DCache + 64 KiB 统一 L2；
- MMU 包含直连、DMW 和 32 项三查询端口 TLB；
- 最外层通过 32-bit AXI 五通道接入 Chiplab SoC。

## 顶层结构

```text
core_top.sv
├── core_cache_wrap                         CPU/L1/uncached/CACOP 路由
│   ├── mycpu_core                          五级非对称双发 CPU
│   │   ├── if_stage                        BPU、Fetch Queue、取指翻译
│   │   ├── id_stage + decode_unit          译码、配对、冒险和前递
│   │   ├── exe_stage + alu + md_alu        运算、分支、LSU 地址生成
│   │   ├── mem_stage                       等待数据、load 整理
│   │   ├── wb_stage                        精确提交和双写回
│   │   ├── regfile                         32×32，4R2W
│   │   ├── CSR_regfile                     CSR、异常、中断、timer
│   │   └── tlb + vaddr_trans               32 项 TLB 与 VA→PA
│   ├── cache(IS_ICACHE=1)                  8 KiB L1I
│   └── cache(IS_ICACHE=0)                  8 KiB L1D
├── l2_cache                                64 KiB、4-way、32 B line
└── sram_axi_bridge_2x1                     内部请求→AXI AR/R/AW/W/B
```

## 一条指令的主路径

```text
PC/BPU
  ↓
IF：生成 nextpc，查询 TLB/DMW，向 ICache 发 req，返回后写 Fetch Queue
  ↓ fs_to_ds_bus_t
ID：译码，读 GPR，做 EX/MEM/WB 前递，检查 load-use/CSR/TLB/双发约束
  ↓ ds_to_es_bus_t
EX：ALU/乘除法/分支解析；load/store 生成 VA，翻译为 PA，并请求 DCache
  ↓ es_to_ms_bus_t
MEM：等待 data_ok，完成 byte/halfword 对齐与符号扩展
  ↓ ms_to_ws_bus_t
WB：写 GPR；精确提交异常、CSR、TLB、LLbit、IDLE；输出 trace/Difftest
```

所有级间大总线都定义在 `mycpu_bus_types.svh`。阅读某一级时，建议同时打开该类型文件，
先确认“本级拥有的状态”和“向后传递的载荷”，再看组合控制。

## 存储层次

### L1 ICache/DCache

`cache.v` 被参数化实例化两次。每个 L1 为 2-way、256 set、16 B line：

```text
地址 [31:12] = tag     20 bit
地址 [11:4]  = index    8 bit（256 set）
地址 [3:0]   = offset   4 bit（16 B line）

容量 = 2 way × 256 set × 16 B = 8192 B
```

每一路包含一个 256×21 TagV RAM、一个 256×1 dirty RAM 和四个 256×32 data bank。
当前阅读副本中的 `DATA_BANK_RAM.v` 在综合时用 XPM 强制每个 data bank 映射到一个
RAMB18E1；仿真仍使用等价的 WRITE_FIRST 行为模型。dirty RAM 不做数据复位，所有读取
由 tag valid 隔离，避免 256 位复位寄存器和高扇出 reset 网。

DCache 默认打开 critical-word early restart、different-set hit-under-miss、dirty
writeback buffer 和连续 store-hit pipeline。主 MSHR 保存 blocking miss；请求 generation、
alive、sent 字段保证 redirect/kill 后不会把旧响应送给新请求。

### 统一 L2

`l2_cache.sv` 默认配置为 64 KiB、4-way、512 set、32 B line、write-back、write-allocate。
L1 的接口粒度仍是 16 B，因此一次 L2 line 包含两个 L1 half-line。L2 miss 从外部内存读
8 个 32-bit beat；32 B dirty victim 受桥内 128-bit 写缓冲限制，拆成两个 4-beat burst。

### Uncached/MMIO

`core_Cache_wrap.v` 根据地址翻译给出的 `mem_type` 决定进入 DCache 还是绕过缓存。
uncached byte/halfword/word 保留地址低位、size 和 wstrb，最终由 AXI bridge 产生单拍事务。

## 前端与双发

IF 每次最多保留一个未返回取指请求。`addr_ok` 表示地址被接受，`data_ok` 表示该请求的
数据返回；redirect 后已经发出的旧请求不能取消，因此用 `stale_fetch_pending` 等到返回后
丢弃。Fetch Queue 深度为 4，同一条 64-bit 取指窗口在满足边界和预测约束时可写入两条。

ICache 命中返回的同一拍用 lookup-hit 接受下一请求：`fetch_same_cycle_req` 只在
旧请求 pending 且本拍 `data_ok` 有效、没有 cancel/redirect/异常、Fetch Queue 还有信用时
成立；下一地址直接取当前返回指令已经确定的双取 `pc+8`、预测/晚分支目标或顺序 `pc+4`，
不复用旧的 `fs_pred` 寄存器。它不增加外部 outstanding 数，也不改变 miss/refill 路径；
同拍 `addr_ok` 与 `data_ok` 同时发生时，`inst_req_pending` 和 `fs_valid` 都保持有效。
更快的取指会提前暴露 CSR 写可见性问题，因此 ID 对在途 CSR 写采用保守停顿，并单独处理
TICLR→ESTAT 的中断位别名；详见 `IMPLEMENTED_TECH_SCHEME.md` 第 17 节。

ID 只在下列条件全部满足时发射 slot1：

- slot1 是支持的 simple ALU；
- slot0 不是访存、分支、CSR/TLB、乘除法、异常或其他串行指令；
- 两条之间不存在 RAW/WAW；
- 不会读取尚未可前递的 load 结果；
- EX/MEM/WB 中的 resident slot1 producer 也已纳入相关检查。

slot1 不是第二套完整 CPU。它没有独立 LSU、CSR/TLB 或异常提交路径；其结果附着在 slot0
级间包中经过 EX/MEM/WB，并在 WB 作为 younger commit1 写回。

## 精确异常和重定向

同步异常可以在 IF/ID/EX 被发现，但架构状态只在 WB 更新。重定向优先级概念上为：

1. WB 异常、ERTN、TLB/CSR refetch；
2. WB 的 IDLE 恢复语义；
3. EX 地址翻译状态改变后的 refetch；
4. EX 分支预测修正。

更老的事件覆盖更年轻的事件。统一 `fetch_front_ctrl_t` 把 redirect、target、cancel 和 hold
送给 IF；流水线 valid 和请求 generation 共同阻止被冲刷指令产生晚到副作用。

## 建议阅读顺序

1. `00_先读这里.md`：先建立目录用途和推荐路线；
2. `IMPLEMENTED_TECH_SCHEME.md`：理解架构、最终配置与实验取舍；
3. `mycpu_profile.vh`、`mycpu_defs.vh`：确认构建模式和公共宽度；
4. `mycpu_bus_types.svh`：掌握级间载荷；
5. `core_top.sv`、`core_Cache_wrap.v`、`mycpu_core_sram.sv`：建立层次；
6. IF→ID→EX→MEM→WB 顺序阅读五级代码；
7. Cache/TLB/CSR/AXI 等子系统；
8. 结合代码右侧中文注释定位具体组合逻辑和时序状态。

## 文件职责索引

| 文件 | 主要用途 |
| --- | --- |
| `core_top.sv` | Chiplab 顶层、L2、AXI bridge、trace/Difftest 集成 |
| `core_Cache_wrap.v` | CPU 与 L1 的连接、cached/uncached/CACOP 仲裁 |
| `mycpu_core_sram.sv` | 五级流水核心总装、CSR/TLB、redirect 和前递互连 |
| `if_stage.sv` | PC、BPU、Fetch Queue、取指请求身份和取指翻译 |
| `decode_unit.sv` | 单条指令字段切分和 one-hot/分类译码 |
| `id_stage.sv` | GPR 操作数、前递/冒险、双发配对、异常与 CSR/TLB hazard |
| `exe_stage.sv` | 两路整数执行、分支解析、LSU 请求、数据地址转换 |
| `mem_stage.sv` | data_ok 等待、load 对齐扩展、MEM→WB 保持 |
| `wb_stage.sv` | 双 GPR 写回、精确异常/CSR/TLB/LLbit/IDLE 提交 |
| `alu.sv` | 加减、比较、逻辑和移位组合 ALU |
| `md_alu.v` | 乘法寄存和多周期除法控制 |
| `div_ip_wrap.v` | 综合连接 Xilinx divider，仿真提供行为模型 |
| `regfile.v` | 32×32 GPR，四读二写，r0 恒零 |
| `CSR_regfile.v` | CSR、异常现场、中断屏蔽、timer、TLB CSR |
| `csr_addr_decoder.v` | 16-bit CSR 编号到内部 5-bit 存储索引 |
| `tlb.v` | 32 项 TLB，三查找、一写、一读和 INVTLB |
| `vaddr_trans.v` | direct/DMW/TLB 地址选择与权限/有效/脏异常 |
| `cache.v` | 参数化 L1I/L1D、MSHR、refill、writeback、CACOP/IBAR |
| `TAGV_RAM.v` | L1 Tag+Valid 同步 RAM |
| `DATA_BANK_RAM.v` | L1 256×32 byte-write data bank，综合映射 BRAM |
| `random_index.v` | LFSR 随机替换/TLBFILL 索引来源 |
| `l2_cache.sv` | 64 KiB 统一 blocking L2 和每路 BRAM |
| `sram_axi_bridge_2x1.v` | 内部 I/D 类 SRAM 事务到 AXI 五通道 |
| `mycpu_bus_types.svh` | 级间 struct、BPU、TLB、Difftest 载荷类型 |
| `mycpu_profile.vh` | 功能/性能测试的 TLB/MMU 构建模式入口 |
| `mycpu_defs.vh` | CSR 索引、TLB 索引和 Difftest 总线宽度 |
| `mycpu.h` | 兼容 include 入口 |
| `tools.v` | 小型 decoder 等公共组合模块 |

## 关于历史实验

`IMPLEMENTED_TECH_SCHEME.md` 汇总了历史实验结论，其中会提到已经撤回的方案。它们用于
解释设计取舍，不代表相应结构仍在当前 RTL 中。当前 RTL 包含第 17 节的命中续发；第 17 节
同时记录了被否决的 16B instruction line buffer 方案。判断“现在硬件里有什么”时，
以本 README、最终 RTL 和该文档的最终清理章节为准。

## 注释风格

模块职责、状态机、协议和设计动机使用代码上方的大块注释；端口、声明、简单赋值和分支等
局部解释放在对应代码右侧并按列对齐。注释不附带定位编号，也不使用固定模板前缀。
阅读副本不应加入 Vivado 工程；需要综合、仿真或修改时，请回到
主仓库 `/home/raychane/Desktop/chiplab/IP/myCPU`。
