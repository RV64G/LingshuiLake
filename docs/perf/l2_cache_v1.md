# 统一 L2 v1 结果

## 实现状态

M12 实现 64 KiB、4-way、16 B line、Tree-PLRU 的统一 blocking L2。宏为 `MYCPU_ENABLE_L2_CACHE`，默认关闭。虽然路线初稿给出 `MYCPU_DISABLE_L2_CACHE`，但实测性能明显回退，按特性保留政策必须归入 B 类，不能默认开启。

定向测试覆盖 cold miss/hit、I/D 统一命中、L1D full-line writeback、dirty L2 replacement、CACOP、uncached read/write、dirty alias drain，以及 read/write backpressure。Verilator 定向仿真通过，Cache 模型 6 项单测通过。

## Direct Difftest

L2 开启和默认关闭均强制重建仿真器，10 项测试全部到达结束 PC，无 Difftest mismatch 或 dead clock。

| 测试 | 默认关闭 | L2 开启 | 差值 | 回退 |
| --- | ---: | ---: | ---: | ---: |
| func_lab3 | 1,113,486 | 1,443,933 | +330,447 | 29.68% |
| func_lab4 | 328,794 | 428,158 | +99,364 | 30.22% |
| func_lab6 | 478,396 | 620,170 | +141,774 | 29.64% |
| func_lab7 | 631,808 | 850,626 | +218,818 | 34.63% |
| func_lab8 | 633,315 | 852,481 | +219,166 | 34.61% |
| func_lab9 | 705,051 | 926,310 | +221,259 | 31.38% |
| func_lab14 | 721,004 | 943,651 | +222,647 | 30.88% |
| func_lab15 | 732,148 | 958,037 | +225,889 | 30.85% |
| func_lab19 | 735,512 | 962,013 | +226,501 | 30.80% |
| func_advance | 6,774 | 9,195 | +2,421 | 35.74% |
| **合计** | **6,086,288** | **7,994,574** | **+1,908,286** | **31.35%** |

默认关闭版逐项 cycles 与 M10 exact-LRU 基线完全一致，证明关闭宏恢复原行为。

## 结论

当前 direct workload 的 L2 local miss rate 约 99.8%，而 blocking L2 为几乎每个 L1 miss 增加 lookup、仲裁和状态机延迟，因此 31.35% 回退符合模型结果。该版本的价值是建立可独立验证的统一层级、维护和别名一致性边界，为后续 non-blocking L2 与未来更高访存并行度保留接口，不是当前默认性能优化。

M12 保留为默认关闭 B 类原型。进入默认开启候选至少需要真实性能 trace 显示可利用的 L2 reuse，并通过 non-blocking 改造消除串行 lookup 成本。

## 未完成门禁

L2 开启版 C smoke 也已通过 Difftest 并到达结束 PC：Dhrystone 为 16,038,223 cycles，CoreMark 为 11,612,912 cycles。当前项目 CoreMark Makefile 实际配置 `ITERATIONS=1`，且本次仿真没有保留 CRC UART 文本，因此不能把它记为要求的 10 iterations + CRC 正式门禁。

58/58 和正式 20/20 尚未运行。bitstream、上板多遍、routed WNS/WHS、资源和 Linux 需在 06:00 后有电时执行。在这些门禁完成前，不把 M12 描述为板级验收完成。
