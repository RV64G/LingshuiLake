# Cache 替换与插入策略评估

## 实现

L1 保留 M10 的 2-way exact LRU 实验结构，定义 `MYCPU_ENABLE_EXACT_LRU` 时启用；
默认使用 random。M13 不为 2-way L1 增加 SRRIP/DRRIP 元数据。

统一 L2 默认使用 Tree-PLRU。实验配置为：

- `MYCPU_CACHE_REPL_PLRU`：显式选择默认 Tree-PLRU；
- `MYCPU_CACHE_REPL_SRRIP`：2-bit RRPV，demand 插入 RRPV 2，hit 提升到 0；
- `MYCPU_CACHE_REPL_DRRIP`：SRRIP/BRRIP set dueling，全 L2 共享 10-bit PSEL，BRRIP 以 31/32 概率插入 RRPV 3；
- SRRIP、DRRIP、显式 PLRU 不能组合定义。

模型支持 prefetch distant insertion，预取行插入 RRPV 3。M12 L2 尚无 prefetch request identity，故 RTL 当前没有伪造 prefetch 分类；该输入在 M14 接入 L2 预取时启用。

## 模型修正与统计

M13 修复原 RRIP 模型的两个错误：插入后调用 `touch()` 会把 RRPV 从 2/3 错改为 0；DRRIP PSEL 被错误放在每个 set 内。现改为插入保持 RRPV，且整个 Cache 共享 PSEL。

新增统计：hit way、eviction reuse age、dead eviction、连续 dead-line scan pollution、prefetch eviction，以及相对相同几何 exact-LRU shadow 的 replacement regret/advantage。regret 不是 Belady oracle，而是“被测策略 miss、exact LRU hit”的可复现计数。

10 项 M10 trace 按测试冷启动汇总，64 KiB、4-way、16 B L2 结果如下：

| 策略 | L2 hit | L2 miss | local miss | dead eviction | scan pollution | 相对 LRU regret | 相对 LRU advantage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Tree-PLRU | 490 | 254,042 | 99.8075% | 216,854 | 154,178 | 0 | 0 |
| SRRIP | 496 | 254,036 | 99.8051% | 216,870 | 154,359 | 0 | 6 |
| DRRIP | 421 | 254,111 | 99.8346% | 217,028 | 158,873 | 81 | 12 |

SRRIP 只增加 6 次命中；DRRIP 净减少 69 次命中，并增加连续 dead-line pollution。当前 trace 没有 prefetch 请求，因此 prefetch eviction 均为 0，不能据此决定预取插入策略。

## RTL Direct A/B

三种配置均强制重建并通过 standalone L2 定向测试与 10/10 direct Difftest。

| 测试 | Tree-PLRU | SRRIP | DRRIP |
| --- | ---: | ---: | ---: |
| func_lab3 | 1,443,933 | 1,443,933 | 1,443,962 |
| func_lab4 | 428,158 | 428,158 | 428,198 |
| func_lab6 | 620,170 | 620,170 | 620,181 |
| func_lab7 | 850,626 | 850,626 | 850,664 |
| func_lab8 | 852,481 | 852,481 | 852,510 |
| func_lab9 | 926,310 | 926,310 | 926,959 |
| func_lab14 | 943,651 | 943,651 | 944,416 |
| func_lab15 | 958,037 | 958,013 | 958,037 |
| func_lab19 | 962,013 | 961,984 | 962,116 |
| func_advance | 9,195 | 9,195 | 9,195 |
| **合计** | **7,994,574** | **7,994,521** | **7,996,238** |
| **相对 PLRU** | **0** | **-53 (-0.00066%)** | **+1,664 (+0.02081%)** |

## 决策

默认保持 Tree-PLRU。SRRIP 的 53-cycle 收益远低于可归因阈值，且需要每 set 8-bit RRPV 及更复杂 victim/update 逻辑；DRRIP 明确回退。两者作为 L2 已开启时的实验宏保留，便于未来 Linux、预取和乱序访存 trace 重新评估。

当前证据表明瓶颈是约 99.8% 的 L2 local miss 和 blocking 访问延迟，不是替换策略。M13 不实现 SHiP，也不做 dead-on-arrival bypass；后者只有在更有代表性的性能/Linux trace 证明 dead fill 可预测时才重入。
