# Cache 默认特性独立 A/B 证据

> **适用范围修正（2026-07-30）**
>
> 本目录全部性能 CSV 生成于 `3401bea` 修复之前。该时期 `RUN_PERF_TEST`
> 下普通 `0x1xxxxxxx` DDR 数据被错误判为 uncached，因而这些板测结果不能用于
> 判断 DCache early restart、hit-under-miss、writeback buffer 或 exact LRU 的
> 性能收益。CSV、位流身份、20/20 正确性、时序和资源数据仍是有效历史证据，但
> 下文“收益为负”和 A/B 分类只代表旧 uncached 配置，不适用于修复后的性能路径。
> 修复后的复评见 `../prelim_ooo/o3_cache_reevaluation.md`。

## 测试边界

- 源码：`7eb1489 消除MSHR回填缓冲冗余清零路径`。
- 固定 60 MHz，使用同一份 `nscscc_perf/obj/allbench/inst_data.bin`。
- 默认开启版及每个独立关闭版均从头综合、布局布线并生成独立 bitstream。
- 每个 bitstream 连续上板两遍，每遍 20 项的 `correct_flag` 均为 1。
- CSV 行顺序为 bitcount、bubble_sort、coremark、crc32、dhrystone、
  quick_sort、select_sort、sha、stream_copy、stringsearch、fireye_A0、
  fireye_B2、fireye_C0、fireye_D1、fireye_I2、inner_product、lookup_table、
  loop_induction、my_memcmp、minmax_sequence。

CSV 中 count 为十六进制原始值。下表“总和差”按两遍 CPU count 总和的均值计算，
`(关闭均值 - 默认开启均值) / 默认开启均值`；负值表示关闭版 count 更低。
“开启几何收益”按 20 个测试两遍均值逐项计算 `geo(关闭/开启)-1`，正值才表示
开启特性改善性能。

## 历史性能结果（普通数据实际 uncached）

| 配置 | 第一遍 CPU 总和 | 第二遍 CPU 总和 | 自身波动 | 相对默认总和差 | 开启几何收益 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 默认四项开启 | 999,411,378 | 1,000,993,503 | 0.1582% | 0 | - |
| 关闭 early restart | 999,399,975 | 1,000,306,884 | 0.0907% | -0.0349% | -0.039554% |
| 关闭 hit-under-miss | 1,000,608,543 | 999,006,162 | 0.1603% | -0.0395% | -0.032736% |
| 关闭 writeback buffer | 999,730,638 | 999,415,233 | 0.0316% | -0.0629% | -0.028507% |
| 关闭 exact LRU | 999,469,949 | 999,562,736 | 0.0093% | -0.0686% | -0.068782% |

在当时的旧配置下，四个开启特性的几何平均收益均为负。单项最差回退分别为 early restart 的
fireye_D1 `-0.509084%`、hit-under-miss 的 fireye_D1 `-0.507431%`、writeback
buffer 的 lookup_table `-0.309229%`、exact LRU 的 stringsearch `-0.613042%`。
这些数值不能判定修复后的 DCache 特性。它们只说明旧配置下没有任何一项满足
“A 类收益超过自身重复运行波动且无不可接受单项回退”。

## 时序、资源与身份

| 配置 | WNS/WHS (ns) | LUT | FF | BRAM | DSP | bitstream SHA-256 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 默认四项开启 | +0.329/+0.053 | 32,386 | 27,949 | 4.5 | 8 | `847bfb0ac1b7c7b0ceede4ca528e2bf5b648be53ac896f958a54620159deb179` |
| 关闭 early restart | +0.174/+0.053 | 32,338 | 27,915 | 4.5 | 8 | `3622864ee313cc3d55434d337a8d605af3ecc12806dfcb75949a21cccaa477c2` |
| 关闭 hit-under-miss | +0.122/+0.051 | 31,871 | 27,844 | 4.5 | 8 | `4a54010ac88f4795bb0c438146960c71f5a0a9c3fd5789ebc93473feeb988a0b` |
| 关闭 writeback buffer | +0.463/+0.053 | 32,216 | 27,792 | 4.5 | 8 | `e1357488e343944af95560de557eb035b4c782e76cc4d42d13aa48faa04c9be8` |
| 关闭 exact LRU | +0.223/+0.042 | 31,379 | 27,450 | 4.5 | 8 | `a8836c934e862e880b471090846e42ae48d7acc03a7441c5741d8906db163388` |

所有配置均满足全设计 setup/hold。关闭四项分别减少 48/34、515/105、170/157、
1007/499 个 LUT/FF；writeback buffer 和 exact LRU 关闭版还具有更大的 setup 裕量。

## 阶段决策

early restart、hit-under-one-miss、writeback buffer 和 exact LRU 的 RTL、身份语义和
定向测试仍有效；旧性能板测因普通数据绕过 DCache，无法证明这些结构在当前
cached 性能路径上的收益。四项当时均从 A 类候选降为 B 类候选：后续逐项改用独立
`MYCPU_ENABLE_<FEATURE>` 宏，默认关闭，并逐版验证默认行为及综合裁剪。

本目录的十份 CSV 是原始上板证据。本阶段只完成分类所需的独立 20/20 双遍、时序和
资源对比；B 类最终门禁中的 10/10、Dhrystone/CoreMark、58/58 和 Linux 证据将在
各默认关闭版本及最终默认配置中继续补齐，不能由本表替代。

## Early restart 默认关闭落地

`early_restart_default_off_run1.csv` 是把开关改为
`MYCPU_ENABLE_DCACHE_EARLY_RESTART` 后、不定义任何特性宏重新生成 bitstream 的
一次 20/20 结果。20 个 `correct_flag` 均为 1，CPU count 总和为 `999,055,269`；
相对本目录旧 early-restart-off 两遍均值逐项几何差为 `+0.007847%`，资源和 WNS/WHS
也完全恢复为旧关闭版的 32,338 LUT、27,915 FF、`+0.174/+0.053 ns`。

该 CSV 第 12 行的 SoC count 探针读回 0，但 CPU count 有效。它只用于证明当前默认
源码 20/20 正确和记录 CPU count，不参与 SoC count 统计；前述独立 A/B 结论仍只取
十份双遍 CSV，不受这一采样异常影响。

## Hit-under-miss 默认关闭落地

`hit_under_miss_default_off_run1.csv` 是在 early restart 已默认关闭的基础上，将
hit-under-miss 开关改为 `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS` 后、不定义任何特性宏
重新生成 bitstream 的一次正式结果。20 个 `correct_flag` 均为 1，CPU count 总和为
`998,996,118`，SoC 与 CPU count 均非零。

相对上一提交逐项几何改善 `0.031710%`，相对本目录旧 hit-under-miss-off 两遍均值
改善 `0.046383%`，均未超过旧关闭配置两遍间 `0.106165%` 的几何波动。该次测量只
证明默认行为性能等价，不构成性能提升声明。实现结果为 31,871 LUT、27,809 FF、
4.5 BRAM、8 DSP，WNS/WHS 为 `+0.245/+0.051 ns`。

## Writeback buffer 默认关闭落地

`writeback_buffer_default_off_run1.csv` 是在 early restart 和 hit-under-miss 已默认关闭的
基础上，将 writeback buffer 开关改为 `MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER` 后、不定义
任何特性宏重新生成 bitstream 的一次正式结果。20 个 `correct_flag` 均为 1，SoC 与 CPU
count 均非零，CPU count 总和为 `999,389,445`。

相对上一提交逐项几何回退 `0.035542%`；相对本目录旧 writeback-buffer-off 两遍均值逐项
几何改善 `0.015055%`，旧关闭配置两遍之间的几何波动为 `0.036841%`。两个差值都没有
超出该波动，因而只证明默认行为性能等价，不能声明提升或回退。固定 60 MHz 实现结果为
31,633 LUT、27,653 FF、4.5 BRAM、8 DSP；全设计 WNS/WHS 为
`+0.529/+0.051 ns`，CPU 时钟域为 `+0.529/+0.054 ns`。相对上一版减少 238 LUT 和
156 FF，证明默认关闭后 buffer 状态和数据通路已被综合裁剪。

## Exact LRU 默认关闭落地

`exact_lru_default_off_run1.csv` 和 `exact_lru_default_off_run2.csv` 是继续默认关闭前三项
特性的基础上，将 exact LRU 改为 `MYCPU_ENABLE_EXACT_LRU` 显式开启后、不定义任何特性
宏生成的同一 bitstream 两遍正式结果。两遍均为 20/20，CPU count 总和分别为
`998,934,471` 和 `1,000,677,092`，逐项几何波动为 `0.063254%`。

两遍均值相对上一提交 `writeback_buffer_default_off_run1.csv` 逐项几何改善
`0.043001%`，相对旧 exact-LRU-off 两遍均值改善 `0.017753%`；两者都没有超过本版
自身波动，不能声明性能提升。第二遍 stringsearch 的 SoC count 探针读回 0，但正确标志
为 1、CPU count 有效，故只排除该项 SoC count，不影响 CPU count 对比和 20/20 结论。

固定 60 MHz 实现结果为 30,864 LUT、27,154 FF、4.5 BRAM、8 DSP；全设计
WNS/WHS 为 `+0.695/+0.050 ns`，CPU 时钟域为 `+0.695/+0.069 ns`。相对上一版减少
769 LUT 和 499 FF，证明默认构建中 256-bit MRU 状态及其更新、选择逻辑已被综合裁剪。
性能 bitstream SHA-256 为
`0f26f0617025aaf51606f34341ffd3cb53dd41143aa777b35aac7b9aa6b90b1d`。
