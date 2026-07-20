# L1 VIPT 可行性审计

## 当前地址路径

当前 L1I/L1D 都是 PIPT，Cache 只接收已经选好的单一地址：

- IF 用 `nextpc` 查询 TLB port 0，`vaddr_trans` 处理 direct/DMW/TLB、PIF/PPI/TLBR 后生成 `next_paddr`；`inst_sram_addr=next_paddr`。
- EX 先算 `data_access_vaddr=rj+imm`，查询 TLB port 2，生成 PA、MAT、ALE/TLBR/PIL/PIS/PPI/PME；普通 load/store 和 hit CACOP 向下发送 PA。
- `core_Cache_wrap.v` 再把单一 PA 拆成 `tag=addr[31:12]`、`index=addr[11:4]`、`offset=addr[3:0]`。
- `cache.v` 在请求 `addr_ok` 接受时用 index 启动同步 tag/data RAM，下一拍 LOOKUP 用锁存的物理 tag 比较。

index CACOP 是例外：EX 按架构规则保留原地址字段，不做普通 VA->PA 翻译；hit CACOP 仍翻译并按物理 tag 查找。uncached/MMIO 根据 MAT 绕过 L1 阵列。

因此当前不是“VA index、PA tag”的 VIPT，也没有提前的 speculative array probe。TLB 和 Cache lookup 没有跨流水级重叠：翻译和请求接受在同一组合周期完成，RAM 在接受沿后开始同步读。

## 几何证明

当前每侧 L1 为 8 KiB、2-way、256 sets、16 B line：

```text
offset bits = log2(16) = 4
index bits  = log2(256) = 8
index + offset = 12 bits
capacity / ways = 4096 B
```

最小页为 4 KiB，page offset 是 VA/PA 共同的 `[11:0]`。当前 index=`[11:4]` 完全位于 page offset 内；同一物理页的不同虚拟别名具有相同页内 offset，必然进入同一 set，再由 physical tag 命中，因此不会产生 VIPT synonym duplicate。

一般约束是 `L1 capacity / ways <= minimum page size`：

| L1 候选 | 每 way 容量 | 4 KiB VIPT |
| --- | ---: | --- |
| 8 KiB 2-way | 4 KiB | 可行，当前上限 |
| 16 KiB 2-way | 8 KiB | 不可行，需要 alias 处理 |
| 16 KiB 4-way | 4 KiB | 可行 |
| 32 KiB 4-way | 8 KiB | 不可行 |
| 32 KiB 8-way | 4 KiB | 几何可行，但 L1 不优先采用 8-way |
| 64 KiB 8-way | 8 KiB | 不可行 |

16/32/64 B line 不改变“每 way 不超过 4 KiB”的结论，只改变 offset/index 位数的分配。TLB 的 2 MiB 大页也安全，但设计必须以最小 4 KiB 页约束。

## 地址模式与维护语义

若未来实现 VIPT，以下规则不可省略：

- direct 模式 PA=VA，index 自然相同；
- DMW 只替换高段，保留 VA `[28:0]`，当前 `[11:4]` index 相同；
- 4 KiB/2 MiB TLB 翻译都保留最低 12 bit，当前 index 相同；
- tag compare、refill line address、dirty writeback address必须使用 PA；
- MAT/PLV/V/D/TLBR 异常必须在请求成为 architectural Cache access 前确定；
- index CACOP 继续按地址字段选择 set/way，不能强制套用 PA tag；
- hit CACOP 使用 VA index + PA tag，只有满足 4 KiB 几何约束时才与当前 PIPT 等价；
- ICache invalidate、DCache dirty writeback、LL/SC line identity 和 L2 地址都保持物理地址；
- context switch 不需要全量 flush，因为 L1 tag 是 physical，ASID 不进入 tag。

## 时序证据

最新可用的 nscscc-team routed report 是
`fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top_timing_summary_routed.rpt`，生成于 2026-07-18。它在 60 MHz 下给出：

- 全设计 WNS `+0.134 ns`、WHS `+0.050 ns`；
- CPU clock WNS `+0.134 ns`、WHS `+0.064 ns`；
- CPU 最差 10 条 setup path 都由高扇出 reset 驱动 BTB 寄存器，最差 path 的 15.943 ns data delay 中 15.564 ns 是 reset route；
- 报告列出的最差路径不含 `vaddr_trans`、TLB PPN、Cache index/tag 或 data way mux。

该报告早于 M10 exact-LRU，不能作为当前 HEAD 的最终 routed 门禁；但它也没有提供“翻译路径是瓶颈”的正面证据。M17 的实施条件要求 timing report 证明该路径关键，不能仅凭几何可行就引入接口和维护风险。

## 未来接口

真正的 TLB/array 并行不能只把 `addr[11:4]` 换一根线。Cache 请求应拆成 probe 与确认：

```text
probe:
  valid, vindex[7:0], word_offset, request_id, generation
translate/confirm:
  valid, ptag[19:0], paddr, cacheable, exception, request_id, generation
response:
  valid, data, hit/miss/replay, request_id, generation
```

- probe 可用 VA index 启动同步 RAM，但不代表请求已接受或产生副作用；
- confirm 必须匹配同一 request identity，翻译异常或 kill 时丢弃 probe；
- tag compare 只在 PA tag 有效后完成；
- refill、replacement、LRU、dirty、LLbit 和 trace 只由已确认请求更新；
- bank conflict、MSHR full、CACOP、refill install 与 CPU probe 的仲裁必须返回 replay 或 backpressure；
- IF redirect 和 EX exception 不能让旧 probe 产生 response。

## M17 决策

本轮保持 PIPT，不增加 `MYCPU_ENABLE_VIPT_L1` 或半完成 probe 端口。原因不是几何不满足，而是：

1. 当前 2-way L1 已处于 4 KiB VIPT 容量上限，未来扩容会与相联度决策绑定；
2. 现有单地址 Cache 接口无法表达 probe/confirm identity；
3. routed 报告没有证明翻译路径是关键路径；
4. 当前 60 MHz 暂不以提频换性能，增加一套 speculative probe 不会减少架构周期；
5. CACOP、异常和 kill 语义必须和 M18 流水化一起设计，不能局部改 index。

重新进入条件：用当前 HEAD 生成 routed report，并分别报告 IF `nextpc -> TLB -> ICache request`、EX `rj+imm -> TLB -> DCache request` 和 Cache tag/data path；只有翻译链进入关键路径、目标频率需要改善，且 L1 几何继续满足 4 KiB 约束时，才实现上述 split interface 和 directed alias/CACOP/flush 测试。
