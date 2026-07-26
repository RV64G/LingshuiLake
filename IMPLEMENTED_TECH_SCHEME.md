# IP/myCPU 当前技术方案

本文描述当前 `main` 默认构建，不把仅由实验宏启用的结构写成默认能力。

## 1. 总体结构

`IP/myCPU` 是面向 Chiplab/LoongArch32 SoC 的单核、顺序、非对称双发 CPU。主流水线
仍为 IF、ID、EX、MEM、WB 五级：

```text
core_top
  |-- core_cache_wrap
  |     |-- mycpu_core
  |     |     |-- IF: BPU + Fetch Queue
  |     |     |-- ID: 4R regfile + 双发配对
  |     |     |-- EX -> MEM -> WB: slot0 完整流水
  |     |     `-- slot1 simple ALU 随 slot0 包流动
  |     |-- 8 KiB ICache
  |     `-- 8 KiB DCache
  `-- sram_axi_bridge_2x1 -> SoC AXI
```

slot0 支持完整整数、访存、分支、CSR/TLB、异常和维护指令。slot1 只接受无副作用
simple ALU；两条指令保持 `slot0 older / slot1 younger`，使用 4R2W 寄存器堆、双写回
和双 Difftest commit。特殊指令和不满足 RAW/WAW/资源约束的指令保持单发。

## 2. 默认参数

| 项目 | 当前默认值 |
| --- | --- |
| ISA/数据宽度 | LoongArch32，32 bit |
| 执行方式 | 五级顺序流水，非对称双发 |
| GPR | 32 x 32 bit，4 读 2 写 |
| 分支预测 | 64-entry BTB + 64-entry 2-bit BHT + 8-entry RAS |
| Fetch Queue | 4 entries，同一 64-bit 取指返回可入队两条安全指令 |
| TLB | 32 entries，3 查找端口，WB 精确提交 |
| L1I/L1D | 各 8 KiB，2-way，256 sets，16 B line |
| L1D 策略 | write-back、write-allocate、blocking、单 outstanding |
| L1 替换 | random；exact LRU 仅实验宏开启 |
| refill/writeback | 4 个 32-bit beat，AXI INCR |
| uncached/MMIO | 单 beat，保留 byte/halfword/word 地址与宽度 |
| L2 | 64 KiB unified blocking 原型，默认关闭 |

默认方向预测器是 2-bit BHT。源码保留 gshare 实验结构，但正式 20 项收益未超过重复
运行波动，因此不作为默认方向预测器。

## 3. 前端与双发

### 3.1 分支预测和取指

`if_stage.sv` 内部完成：

- BTB 记录目标、条件分支和 return 类型；
- 2-bit BHT 提供默认条件分支方向；
- RAS 预测函数返回；
- EX 级回传真实结果并训练预测器；
- redirect 先锁存，再进入取指地址翻译和 ICache 路径；
- 已发出但被 redirect 作废的取指响应使用 stale 标记丢弃。

Fetch Queue 保存 `fs_to_ds_bus_t`。同一次 64-bit 返回中的第二条指令只有在不跨 line、
预测不跳转、无取指异常且类型满足当前入队策略时才进入队列。

### 3.2 配对、写回和提交

`id_stage.sv` 译码两条候选指令并检查：

- 同包 RAW/WAW；
- EX/MEM/WB 和 resident slot1 的在途依赖；
- 分支、访存、CSR/TLB、乘除法、异常和维护资源约束；
- slot1 是否为允许的 simple ALU。

slot1 结果物理附着于 slot0 的流水包，不使用动态 PC 匹配身份。WB 同拍产生
commit0/commit1，寄存器写口和 debug0/debug1 与 Difftest index0/index1 一一对应。
正式 A/B 中真双提交相对旧 attached replay 稳定改善约 0.79%-0.87%。

## 4. 执行、异常和特权

- `exe_stage.sv` 完成 ALU、分支最终判定、访存地址生成和数据地址转换。
- 乘法结果寄存一拍；除法使用已有 Xilinx signed/unsigned divider IP。
- `mem_stage.sv` 等待 load/store 返回并整理 byte/halfword/word 数据。
- `wb_stage.sv` 精确提交 GPR、CSR、TLB、异常、ERTN、IDLE 和 LLbit 副作用。

`CSR_regfile.v` 支持 CRMD/PRMD/ECFG/ESTAT、异常入口、timer、TLB/DMW、LLBCTL 等
Linux 所需 CSR。异常、ERTN、地址翻译 refetch 和分支修正均按 older-first 冲刷年轻
指令，slot1 不允许越过 slot0 提交。

`vaddr_trans.v` 支持 direct、DMW 和 TLB 三类地址路径。`tlb.v` 为 32 项 TLB，
支持 4 KiB/大页、ASID/global、双页属性、TLBSRCH/TLBRD/TLBWR/TLBFILL/INVTLB。

## 5. Cache 与访存

### 5.1 默认 L1

`cache.v` 同时用于 ICache 和 DCache。两侧均为 2-way、256 sets、16 B line；
DCache 为 write-back/write-allocate。默认每侧一个显式 blocking MSHR，保存请求
generation、victim、beat mask、refill data、response/install 状态，并保证：

- 每个请求、外部 refill、响应和 fill 最多发生一次；
- killed cached fill 可继续安装，但不得向 CPU 响应；
- dirty victim 可靠保存前不能覆盖；
- line 收齐四个 beat 后才成为完整 valid line；
- MMIO、LL/SC、CACOP 和 barrier 不进入普通合并路径。

Cache trace 和断言只存在于仿真构建。精确 trace 支持地址、set/way、hit/miss、
dirty eviction、generation、kill、refill latency 和访问关系离线分析。

### 5.2 默认关闭的 Cache 实验特性

以下结构实现完整、具有 directed test，但正式性能没有证明当前顺序核受益，因此默认
关闭并由综合裁剪：

| 宏 | 结构 |
| --- | --- |
| `MYCPU_ENABLE_DCACHE_EARLY_RESTART` | critical word 寄存化提前响应 |
| `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS` | 单 miss 尾部的 different-set load hit |
| `MYCPU_ENABLE_DCACHE_MISS_MERGE` | 同行 load secondary waiter |
| `MYCPU_ENABLE_DCACHE_MULTI_MSHR` | 2-entry 内部 miss 队列；受 bridge 无 read ID 限制 |
| `MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER` | 独立 dirty eviction buffer |
| `MYCPU_ENABLE_EXACT_LRU` | L1 2-way exact LRU |
| `MYCPU_ENABLE_L2_CACHE` | 64 KiB、4-way unified blocking L2 |

统一 L2 支持 I/D 仲裁、L1D full-line writeback、dirty replacement、uncached bypass 和
CACOP。DCache type1 维护先完成 L1D，再级联 L2，保证 DMA 描述符最终写回 DDR；
ICache type0 保持 L1-only，显式 type2 直接维护 L2。最终 L2 开启版通过 58/58、
两遍 20/20 和 Linux `/ #`，但固定 60 MHz 回退 1.598301%，所以不能默认开启。

### 5.3 AXI 与 MMIO

`sram_axi_bridge_2x1.v` 汇聚 I/D 请求。ICache 读使用 ID 0，数据读写使用 ID 1；
cached line 为 4-beat burst，uncached 为单 beat。`core_Cache_wrap.v` 根据 MAT 路由
cached/uncached 请求，并保持 CACOP 生命周期。

L2 开启时，`1fe7xxxx` NAND/APB 和 `1fe8xxxx` SPI 的单拍请求使用寄存队列，地址、
size、wstrb 和数据保持到握手完成，避免连续 MMIO 访问错误复用响应。

## 6. 原子、屏障与软件预取

- `LL.W/SC.W`：WB 精确维护 LLbit，失败的 SC 抑制内存写并返回失败。
- `DBAR`：当前单核顺序实现中保持序列化边界。
- `IBAR`：遍历 ICache set 清除 valid 后重新取指。
- `CACOP`：支持 ICache、DCache 和实验 L2 维护。
- `PRELD`：当前为合法、无异常、无 GPR/Cache/AXI 副作用的 no-op。
- `IDLE`：WB 提交后停机，硬件中断唤醒。

PRELD 和硬件预取只有在未来具备独立低优先级 prefetch entry、非阻塞 L2 和 demand
优先仲裁后才重新进入。

## 7. 验证状态

当前默认路线已经完成 direct Difftest、Dhrystone、CoreMark CRC、官方功能 58/58、
官方性能 20/20、routed timing 和 Linux 5.14 `/ #`。最终 L2 实验版也完成同等级
门禁。固定频率下判断性能；WNS 只表示时序余量，不直接折算为未验证的提频收益。

详细结果只保留在以下文档：

- `docs/perf/dual_commit_v2_results.md`
- `docs/perf/frontend_memory_roadmap_completion.md`
- `docs/perf/full_cache_roadmap_completion.md`
- `docs/perf/l2_cache_v1.md`

## 8. 主要文件

| 阅读层次 | 文件 | 作用 |
| --- | --- | --- |
| 全局类型 | `mycpu_bus_types.svh` | 流水 bus、译码、BPU、双提交结构 |
| 顶层 | `core_top.sv` | Chiplab AXI/debug/Difftest 集成 |
| 核心互连 | `mycpu_core_sram.sv` | 五级流水、CSR/TLB、双写回和计数器汇总 |
| 前端 | `if_stage.sv` | BPU、Fetch Queue、取指翻译和 redirect |
| 译码 | `decode_unit.sv`、`id_stage.sv` | 指令分类、相关性和双发 |
| 执行提交 | `exe_stage.sv`、`mem_stage.sv`、`wb_stage.sv` | slot0 执行到双提交 |
| 特权 | `CSR_regfile.v`、`tlb.v`、`vaddr_trans.v` | CSR、异常、中断和地址翻译 |
| L1 | `cache.v`、`TAGV_RAM.v`、`DATA_BANK_RAM.v` | MSHR、替换、回填、维护 |
| 包装/桥接 | `core_Cache_wrap.v`、`sram_axi_bridge_2x1.v` | Cache/MMIO 路由和 AXI |
| 实验 L2 | `l2_cache.sv` | 默认关闭的统一 L2 |

## 9. 当前边界

当前主要性能边界是单 LSU、单 outstanding、blocking refill 和单 memory port，而不是
替换策略。未来乱序四发应先引入 ROB/LQ/SQ request identity 和带 AXI ID 的多
outstanding bridge，再启用多 MSHR、同行合并、writeback buffer 和预取。接口边界见
`docs/arch/cache_lsq_interface.md` 与 `docs/arch/banked_dcache_future_interface.md`。
