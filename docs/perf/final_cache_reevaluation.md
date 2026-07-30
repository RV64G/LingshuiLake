# 最终顺序核 Cache 特性复评

## 测试口径

本轮以 `3401bea` 修正性能配置数据 Cache 属性后的顺序双发 M0 为起点，只复评
已经完整实现且可独立开关的 Cache 特性。所有性能决策使用主办方 allbench 的
20 项板测 SoC count 总和；Dhrystone、CoreMark 和定向测试只用于功能及触发检查，
不代替完整性能测试。

固定环境如下：

- Chiplab 框架：`614c047a1961ad505cb86755115d1dc28229b22a`
- SoC 配置：`RUN_PERF_TEST`
- 时钟：CPU/SoC/DDR = 70/100/200 MHz
- M0 两遍平均：SoC count `165,709,077`，CPU count `115,663,555`

## M0 + DCache early restart

检查点 `bec2886` 只开启 `MYCPU_ENABLE_DCACHE_EARLY_RESTART`。Cache 请求身份
定向测试通过，强制重编译后的 direct Difftest 为 10/10，无状态差异。

同一位流连续运行两遍完整 allbench：

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 165,453,705 | 115,484,548 |
| run2 | 20/20 | 165,343,229 | 115,407,438 |
| 平均 | 20/20 | 165,398,467 | 115,445,993 |

SoC count 相对 M0 改善 `0.187443%`，两遍差异为 `0.066794%`。70 MHz routed
WNS/WHS 为 `-0.001/+0.051 ns`，只有 2 ps setup 违例；该配置暂列性能最佳，
若最终胜出需重新布局布线取得非负 WNS。

位流 SHA-256 为
`8b9c53e125b7b2a3bb2216ed3a2a34a84b316a3d37f785ceee199ef8d1955de8`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_70mhz_run1.csv` 和
`m0_early_70mhz_run2.csv`。

## M0 + early restart + hit-under-miss

检查点 `312a817` 在 early restart 上增加
`MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS`。Cache 定向测试和强制重编译后的
direct Difftest 10/10 均通过。

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 165,315,492 | 115,388,360 |
| run2 | 20/20 | 165,346,975 | 115,410,379 |
| 平均 | 20/20 | 165,331,233.5 | 115,399,369.5 |

该配置相对 early-only 的 SoC count 再改善 `0.040649%`，相对原始 M0 改善
`0.228016%`；两遍差异为 `0.019042%`。70 MHz routed WNS/WHS 为
`+0.232/+0.052 ns`，因此更新为当前性能最佳基线。

位流 SHA-256 为
`7155ca4f945456e3e086e7831ef2bc223ed9366732f0a69786afe9093fbb59f1`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_70mhz_run1.csv` 和
`m0_early_hum_70mhz_run2.csv`。

## Writeback buffer

检查点 `d296fbd` 在 early + HUM 上增加
`MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER`。专用 dirty eviction/CACOP 定向测试、
请求身份测试和 direct Difftest 10/10 均通过。

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 165,346,193 | 115,409,578 |
| run2 | 20/20 | 165,371,842 | 115,426,788 |
| 平均 | 20/20 | 165,359,017.5 | 115,418,183 |

平均 SoC count 相对 early + HUM 回退 `0.016805%`，故不采纳。70 MHz routed
WNS/WHS 为 `+0.001/+0.053 ns`。位流 SHA-256 为
`04328aae7d3e9e8a8e3c78943b1c002a70bf1cc7b6ed9440d332c3431e637e2d`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_wb_70mhz_run1.csv`
和 `m0_early_hum_wb_70mhz_run2.csv`。

## Exact LRU

检查点 `1492be1` 从 early + HUM 基线上增加 `MYCPU_ENABLE_EXACT_LRU`。
替换策略定向测试、Cache 请求身份测试和 direct Difftest 10/10 均通过。

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 168,644,599 | 117,860,298 |
| run2 | 20/20 | 168,643,633 | 117,859,874 |
| 平均 | 20/20 | 168,644,116 | 117,860,086 |

两遍差异仅 `0.000573%`，但平均 SoC count 相对 early + HUM 回退
`2.003785%`，故不采纳。70 MHz routed WNS/WHS 为 `+0.110/+0.050 ns`。
位流 SHA-256 为
`393dfac94dd69cd7d0134df5eb7016c7cac803716699bdf757ba6688c252abf6`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_lru_70mhz_run1.csv`
和 `m0_early_hum_lru_70mhz_run2.csv`。

## Same-line miss merge

检查点 `78cc15f` 从 early + HUM 基线上增加
`MYCPU_ENABLE_DCACHE_MISS_MERGE`。Cache 请求身份测试和 direct Difftest
10/10 均通过。

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 165,306,586 | 115,382,178 |
| run2 | 20/20 | 165,241,084 | 115,336,262 |
| 平均 | 20/20 | 165,273,835 | 115,359,220 |

平均 SoC count 相对 early + HUM 改善 `0.034717%`，两遍差异为
`0.039632%`。但 70 MHz routed WNS/WHS 为 `-0.075/+0.053 ns`，setup
时序不合格，故当前不采纳为默认配置。位流 SHA-256 为
`ca2bc9e9c126e4e55421d1b400e21d0c9dff7240f7332103d6bb03954c6a795d`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_merge_70mhz_run1.csv`
和 `m0_early_hum_merge_70mhz_run2.csv`。

## Internal dual MSHR

检查点 `f1d617a` 从 early + HUM 基线上增加
`MYCPU_ENABLE_DCACHE_MULTI_MSHR`。Cache 请求身份测试和 direct Difftest
10/10 均通过，70 MHz routed WNS/WHS 为 `+0.008/+0.052 ns`。

完整 allbench 连续两遍均只有 19/20：`fireye_D1` 都以 `done` 结束且 LED0
为 `2`，不是 pass。两遍 SoC count 总和分别为 `165,255,049` 和
`165,311,637`，但失败运行的 count 不参与性能比较。该配置存在可复现的板级
功能问题，故不采纳。

位流 SHA-256 为
`631c1072f5238714ccc3a755c737034cded035d6443416b13dc7b269d70ac4ef`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_multimshr_70mhz_run1.csv`
和 `m0_early_hum_multimshr_70mhz_run2.csv`。

## Unified blocking L2

检查点 `361ec53` 从 early + HUM 基线上增加 `MYCPU_ENABLE_L2_CACHE`。
L2 专用定向测试和 direct Difftest 10/10 均通过。

| 运行 | 通过项 | SoC count 总和 | CPU count 总和 |
| --- | ---: | ---: | ---: |
| run1 | 20/20 | 86,252,509 | 60,264,863 |
| run2 | 20/20 | 86,245,439 | 60,260,170 |
| 平均 | 20/20 | 86,248,974 | 60,262,516.5 |

平均 SoC count 相对 early + HUM 改善 `47.832619%`，两遍差异仅
`0.008197%`。70 MHz routed WNS/WHS 为 `+0.071/+0.051 ns`，功能、性能和
时序均满足采纳条件，因此更新为当前性能最佳配置。

位流 SHA-256 为
`2f141937ca59975af387be6e3858b58f81087d0dd780872169b7d32ab2bdd678`。
完整逐项结果位于
`docs/perf/evidence/final_cache_reevaluation/m0_early_hum_l2_70mhz_run1.csv`
和 `m0_early_hum_l2_70mhz_run2.csv`。

## Final gates

最终默认 profile 开启 early restart、hit-under-miss 和 unified blocking L2。
除上面的两遍完整性能测试外，最终配置还通过：

- L2 directed test 和 direct Difftest 10/10；
- 60 MHz `nscscc_func` 返回 `3a00003a`，LED0/LED1 均为 `1`，即 58/58；
- 40 MHz system_run 从 PMON 启动 Linux 5.14，完成 NAND/MTD、`/init` 和
  `/etc/profile`，进入 `/ #`，无 panic；
- 70 MHz 性能 WNS/WHS `+0.071/+0.051 ns`；
- 60 MHz 功能 WNS/WHS `+0.255/+0.052 ns`；
- 40 MHz Linux WNS/WHS `+0.502/+0.056 ns`。

功能位流 SHA-256 为
`b6c8f6fa15abd4ad273966d36aee42dc5633d8351d7cb815727f0aebf81afecc`；
Linux 位流 SHA-256 为
`8dfcc5dba34433f6f14eeb6b303d466f14924e1eb16ca9b61b15e867b2964cee`。
验证结束后，nscscc 工程和板卡均恢复为 SHA-256
`2f141937ca59975af387be6e3858b58f81087d0dd780872169b7d32ab2bdd678`
的 70 MHz 性能最优位流。
