# DCache 硬件预取评估

## Trace 与模型口径

M15 重新采集当前 RTL 的 standalone Dhrystone 和 CoreMark DCache trace。两项均由 Verilator Difftest 正常 `END by Syscall`：

| 程序 | cycles | committed instructions | DCache access | load / store |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 16,038,222 | 4,423,847 | 36,824 | 21,877 / 14,947 |
| CoreMark | 11,612,968 | 4,679,510 | 901,673 | 657,509 / 244,164 |

这不是正式 nscscc_perf 20 项，不能据此默认开启特性。采集可执行文件开启实验性的 `MYCPU_ENABLE_L2_CACHE + MYCPU_CACHE_REPL_DRRIP`，表中 cycles 只说明 trace 正常跑完，不是默认版本性能结果；较慢的 demand 流还会给预取更多提前量。功能测试旧 trace 只有 111 条 cached DCache access，不用于候选排序。

模型固定 8 KiB 2-way 16 B L1D、64 KiB 4-way Tree-PLRU L2、distant prefetch insertion、1-entry pending prefetch 和独立 40-cycle fill latency。只训练 committed、未 killed 的 cached demand load；store、uncached/MMIO 和错误路径不训练。degree 1、不跨 4 KiB page，demand 在每个 trace 记录中先处理。`demand_blocked=0` 是独立 prefetch entry 存在时的上界假设。

## 三类候选

- next-line：每次有效 load 尝试下一 line，作为最简单上界。
- PC-stride：32 项 direct-mapped 表，保存完整 load PC、last address、stride 和 2-bit confidence；连续两次相同非零 stride 后触发。
- small stream：4 项 LRU stream 表，连续两次同方向相邻 line 后触发。

PC-stride 的 16/32/64 项结果接近。distance 1/2 明显过近：Dhrystone useful/late 分别为 `1/248`、`62/187`，CoreMark 为 `1/249`、`14/236`。distance 4 把它们改善为 `248/1` 和 `254/1`；distance 8 只多覆盖 CoreMark 5 条 line，却进一步增加流量，因此用 32-entry、distance 4 代表该候选。

## 结果

`issued` 是实际占用下游带宽的 prefetch fill；`attempt` 包含命中 L2 或 pending 的冗余查询。`traffic` 为 demand memory fill 加 prefetch fill，相对无预取基线计算。

| 程序 / 候选 | demand L2 miss | attempt | issued | useful / late | useless | redundant | dropped | traffic delta | coverage | accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Dhrystone / none | 1,310 | 0 | 0 | 0 / 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Dhrystone / next-line | 1,055 | 21,869 | 260 | 255 / 1 | 4 | 21,609 | 8 | +5 (+0.38%) | 19.47% | 98.08% |
| Dhrystone / PC-stride d4 | 1,062 | 9,123 | 250 | 248 / 1 | 1 | 8,873 | 4 | +2 (+0.15%) | 18.93% | 99.20% |
| Dhrystone / 4-stream | 1,060 | 644 | 251 | 250 / 0 | 1 | 393 | 1 | +1 (+0.08%) | 19.08% | 99.60% |
| CoreMark / none | 778 | 0 | 0 | 0 / 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| CoreMark / next-line | 520 | 657,500 | 261 | 258 / 0 | 3 | 657,239 | 9 | +3 (+0.39%) | 33.16% | 98.85% |
| CoreMark / PC-stride d4 | 524 | 103,419 | 266 | 254 / 1 | 11 | 103,141 | 376 | +12 (+1.54%) | 32.65% | 95.49% |
| CoreMark / 4-stream | 529 | 66,419 | 250 | 249 / 0 | 1 | 66,169 | 1 | +1 (+0.13%) | 32.01% | 99.60% |

模型中没有 prefetch 导致的 demand-line eviction，`demand_blocked` 均为 0。small stream 在这两项 trace 上以最少的下游流量和查询次数达到接近最高 coverage；PC-stride 的跨 PC 隔离更适合复杂混合工作负载，但必须由正式 20 项 trace 再判断。L1 prefetch 没有进入评估，因为 L2-only 已覆盖主要机会且避免直接污染 L1。

## RTL 决策

当前不定义 `MYCPU_ENABLE_DCACHE_PREFETCH`，M15 按 C 类保留模型、接口规则和测试，不加入半完成 RTL。

本轮没有 RTL diff，也没有增加任何综合宏，默认硬件行为和 M14/M13 完全相同，因此默认功能 cycles、WNS 和资源均无变化；上述 standalone cycles 不用于声称 M15 性能提升。

M12 L2 是 blocking、单 memory port。它接受任一 prefetch miss 后，在 refill 完成前无法接受新的 demand miss；已发 AXI read 也不能被 demand 抢占。即使只在 idle 时发送，模型中的 `demand_blocked=0` 仍无法成立。当前还缺少独立 prefetch request identity、可取消的 pending entry、prefetch MSHR、demand/prefetch 合并和带宽反馈。直接接入会把模型中的潜在 L2 命中换成 demand 阻塞，且 M12 L2 本身尚未成为默认收益特性。

## 重新进入条件

- L2 demand MSHR 与独立低优先级 prefetch entry 可同时存在；
- demand 可命中、合并或越过 outstanding prefetch，未发送 prefetch 可撤销；
- refill identity 携带 demand/prefetch 属性并支持 distant insertion；
- RTL 提供 issued/useful/late/useless/redundant/dropped/pollution/demand-blocked/bandwidth 计数；
- MSHR 满或 AXI 带宽超过阈值时 throttle；
- 正式 nscscc_perf 20 项和 Linux trace 复核 4-stream 与 32-entry PC-stride d4；
- directed test 覆盖 store、uncached/MMIO、跨页、错误路径、表冲突、late、flush 和 AXI backpressure。

满足结构条件后先实现默认关闭的 L2-only B 类版本；只有正式性能、timing/resource、58/58、Linux 和板上重复运行全部通过，才允许改为 A 类默认开启。
