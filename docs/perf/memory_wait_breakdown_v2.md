# 存储等待归因 v2

日期：2026-07-18

## 测量状态与口径

分支为 `feat/frontend-memory-roadmap-v1`，测量起点 HEAD 为
`37b104e 记录前端供给归因与无损入队实验`。M3 只增加
`MYCPU_ENABLE_PERF_COUNTER` 下、`ifndef SYNTHESIS` 内的统计，没有改变默认硬件
行为。工作区原有 `sram_axi_bridge_2x1.v`、`tlb.v` 修改未由 M3 改动或提交；本表
反映当前最新工作区行为，不冒充纯 HEAD 数据。

团体赛程序以精确提交的两次 `rdtimel.w` 为窗口边界，启用 plusarg
`MYCPU_PERF_RDCNT_WINDOW`；不使用动态 PC 匹配。官方 ELF 经 `objcopy -O verilog`
生成临时 RAM 镜像，并转为小写以适配仿真 RAM 读取器。CoreMark 报告
`5,011,600 ticks`，统计得到 `5,011,599 win_cycle`，边界仅差 1 拍。

定义如下：

- `memory_wait_cycle` 是 `EX wait addr_ok` 与 `MEM wait data_ok` 的周期并集，避免重叠相加。
- `handshake_bubble_savable` 是地址请求有效但尚未获得 `addr_ok` 的保守上界，不等于都能消除。
- `load_hit_early_return_savable` 只统计命中且数据本可返回却未返回；当前 Cache 组合式命中返回使其为 0。
- `load_forward_early_savable` 要求数据已有效但仍因该依赖阻塞；当前 MEM 前递已覆盖，严格值为 0。
- `store_wait_actionable` 是 store data 等待与被 Cache busy 阻止接受的周期并集，是 store buffer 的保守上界。
- 延迟从 EX 请求被接受算到 MEM 观察到 `data_ok`，同一时刻只跟踪流水中唯一的 LSU 请求。

## 正确性

| 程序 | 结果 |
| --- | --- |
| Dhrystone | 100 轮结束，所有可比 final value 与 should-be 一致 |
| CoreMark | 四项 CRC 正确，`Correct operation validated` |
| stream_copy | `stream copy PASS!` |
| inner_product | `inner product PASS!` |
| lookup_table | `lookup table PASS!` |
| fireye_D1 | `fireye D1 PASS!` |

六项都满足 `latency_complete == win_lsu_req_total`，没有请求遗漏或重复完成。仿真在
程序完成并进入终止循环后由统一 time limit 结束；time limit 不在统计窗口内。

## 总览

| 程序 | cycle | commit | IPC | memory wait | 占周期 | load actionable | 占周期 | store actionable | 占周期 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 58,928 | 28,061 | 0.476 | 6,499 | 11.03% | 101 | 0.17% | 4,459 | 7.57% |
| CoreMark | 5,011,599 | 2,447,923 | 0.488 | 171,478 | 3.42% | 40,962 | 0.82% | 5,834 | 0.12% |
| stream_copy | 134,767 | 63,865 | 0.474 | 28,117 | 20.86% | 3,713 | 2.76% | 4,135 | 3.07% |
| inner_product | 3,044,019 | 1,462,054 | 0.480 | 1,001,267 | 32.89% | 121 | <0.01% | 1,000,471 | 32.87% |
| lookup_table | 1,226,383 | 604,208 | 0.493 | 236,029 | 19.25% | 453 | 0.04% | 224,870 | 18.34% |
| fireye_D1 | 3,875,731 | 1,899,872 | 0.490 | 924,740 | 23.86% | 7,751 | 0.20% | 290,766 | 7.50% |

`slot1_load_actionable` 对 stream_copy 有局部价值，但其余五项均小于 1%；store 等待
在三个长程序中显著更大，因此当前不满足优先进入 M5 的条件。

## 请求与 Cache

| 程序 | LSU 请求 | cached load | uncached load | cached store | load miss | store miss |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 13,128 | 7,815 | 0 | 5,313 | 3 | 9 |
| CoreMark | 870,982 | 652,227 | 0 | 218,755 | 0 | 29 |
| stream_copy | 40,008 | 30,004 | 1 | 10,003 | 337 | 267 |
| inner_product | 480,643 | 296 | 1 | 480,346 | 50 | 53,252 |
| lookup_table | 165,695 | 51,014 | 1 | 114,680 | 73 | 11,583 |
| fireye_D1 | 488,865 | 129,150 | 1 | 359,714 | 39,128 | 17,265 |

窗口内的单个 uncached load 是计数边界附近的 `get_count` 访问，不代表 benchmark
数据流。inner_product 几乎完全由 store 构成；lookup_table 和 fireye_D1 也有大量
store。fireye_D1 的 cached load miss 为 `39,128/129,150 = 30.30%`，是另一个明确
的后续 early-restart 候选，但不应和 store buffer 在同一轮实现。

## 等待拆分

| 程序 | hit 可提前返回 | cached load miss wait | refill wait | addr_ok wait | data_ok wait | response 后压 | store wait |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 0 | 45 | 181 | 5,201 | 2,603 | 0 | 1,962 |
| CoreMark | 0 | 0 | 428 | 159,078 | 17,067 | 0 | 2,667 |
| stream_copy | 0 | 5,443 | 8,369 | 14,004 | 19,304 | 0 | 4,134 |
| inner_product | 0 | 782 | 714,513 | 758,657 | 861,114 | 0 | 860,329 |
| lookup_table | 0 | 1,120 | 156,496 | 204,981 | 190,105 | 0 | 188,972 |
| fireye_D1 | 0 | 606,683 | 760,609 | 168,080 | 900,860 | 0 | 277,549 |

六项 `memory_complete_backpressure`、TLB wait、CACOP wait 都为 0。现有 WB 一拍可
接收，响应到达后没有额外流水后压。`addr_ok wait` 不是独立收益：尤其在
inner_product/lookup_table 中，它与前一 store 占用 Cache 路径高度相关，适合由
严格有序 store buffer 隐藏，而不是直接放宽请求唯一性。

## Load-use 与依赖

| 程序 | EX 数据未回 | MEM 数据未回 | MEM 已前递 | WB 依赖 | load-use stall |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 396 | 198 | 4,404 | 597 | 594 |
| CoreMark | 59,696 | 4,318 | 412,191 | 22,030 | 64,014 |
| stream_copy | 21,566 | 13,854 | 14,986 | 0 | 35,420 |
| inner_product | 161 | 3 | 320,584 | 40 | 164 |
| lookup_table | 9,359 | 379 | 82,591 | 1,285 | 9,738 |
| fireye_D1 | 24,176 | 356,478 | 470,061 | 34,138 | 380,654 |

`MEM 已前递` 是已成功消除的依赖，不计入 stall。same-pair load producer RAW 在
Dhrystone/CoreMark/stream_copy/inner_product/lookup_table/fireye_D1 中分别为
`0/0/1/118/169/4,373`；其中 fireye_D1 有 `4,362` 次属于可同包前递机会。
候选对的在途依赖只在 CoreMark 出现 `EX slot0=459`、fireye_D1 出现
`EX slot0=17,641`，DS slot1、EX slot1、MEM slot0/1、WB slot0/1 均为 0。当前数据
不支持为 MEM/WB 再增加旁路层级。

## 请求延迟分布

| 程序 | 1 | 2 | 4-7 | 8-15 | 16-31 | 32+ | 平均周期 | cached load 平均 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 10,729 | 2,387 | 0 | 4 | 8 | 0 | 1.20 | 1.08 |
| CoreMark | 854,386 | 16,567 | 0 | 7 | 21 | 1 | 1.02 | 1.02 |
| stream_copy | 29,687 | 9,716 | 1 | 214 | 390 | 0 | 1.48 | 1.51 |
| inner_product | 424,968 | 2,401 | 1 | 18,125 | 35,120 | 28 | 2.79 | 3.64 |
| lookup_table | 153,367 | 677 | 1 | 3,645 | 8,002 | 3 | 2.15 | 1.02 |
| fireye_D1 | 409,672 | 22,799 | 1 | 23,200 | 33,169 | 24 | 2.84 | 5.83 |

所有程序的 3-cycle bucket 都为 0。CoreMark/Dhrystone 的 load hit 已接近一拍；
对它们再做 hit early return 没有空间。长尾集中在 store-heavy 程序和 fireye_D1
load miss，符合 refill/store 占用统计。

## 决策

进入 M4，首个行为只做“小型严格有序 store buffer”，不进入 M5 slot1 load，
也不同时实现 critical-word-first。第一版应只吸收可缓存、无异常的普通 store，
MMIO/uncached、LL/SC、CACOP、屏障和异常路径保持同步；buffer 未排空时不能让更年轻
load 越过可能别名的 store。提供独立关闭宏 `MYCPU_DISABLE_STORE_BUFFER`，并用同一
源码完成正式 A/B。

优先验证 inner_product、lookup_table、fireye_D1；若 store wait 明显下降但正式
20 项无收益，则回退该行为，再单独评估 fireye_D1 的 critical-word-first/early
restart。slot1 load 保留为后续候选，只有重新测量后仍是主要机会才进入 M5。

## M4 回测

严格有序 store buffer 开启后，Dhrystone/CoreMark/stream_copy/inner_product/
lookup_table/fireye_D1 的 `memory_wait_cycle` 分别由
`6499/171478/28117/1001267/236029/924740` 降为
`5838/169854/28072/935110/222489/852371`，六项 `store_wait` 均降为 0；capture 与
complete 严格相等，未接受响应前的误完成计数为 0。

但官方 nscscc_perf 20 项两遍上板 CPU count 几何平均只改善 `+0.0091%`，低于
自身波动，最大回退为 `-0.5970%`。因此 M4 已按本文件原定规则撤回该行为。当前默认
memory 统计仍采用本文件的无 store buffer 数据；M5 先审计 slot1 load，不沿用开启
store buffer 后发生归因转移的 `addr_ok` 数值。

## 2026-07-19 DCache refill 补充

后续路线用逐 miss 生命周期重新测量六项：152,885 次 cached load miss 全部完成，
`RLAST`/beat protocol error 为 0。`early_restart_savable`、
`critical_word_first_savable`、`refill_tail_block_savable` 分别为
555,311/56,229/402,426 cycles，证明长尾确实包含等待整行 refill。

当前 Cache 看不到 core request generation/kill，bridge 又固定 INCR 且有用户工作区
修改，因此没有保留不完整 early restart 或 WRAP RTL。下一步改为带 generation 的
one-MSHR DCache，详见 `dcache_refill_breakdown.md` 和
`docs/arch/cache_lsu_next_stage.md`。
