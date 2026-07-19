# L1 Cache 几何与替换策略筛选

## Trace 与模型修复

M10 使用默认 M8 RTL 采集 10 项 direct 的独立 ICache/DCache JSONL。ICache 共约 98 万条完成访问；DCache 只有 111 条 cached 访问，多数功能测试数据路径为 uncached，因此 DCache 样本不具备容量决策代表性。

原 `reuse_distances` 使用逐访问切片去重，近百万访问为 O(n²)，无法完成真实规模扫描。本版改为 Fenwick tree 维护每条 line 的最后出现位置，得到精确 O(n log n) reuse distance，并增加等价单测。98 万访问的单配置模型可在约 23 秒完成。

## ICache 定向扫描

各配置使用同一组 trace。模型的固定 40-cycle miss penalty 不随 line size 增长，因此 AMAT 只作排序参考；实际 ICache 必须等待整行 refill，不能直接采用该理论值。

| 配置 | policy | miss | miss rate | conflict | capacity | words/line |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 8 KiB, 2-way, 16 B | random | 254,698 | 26.3091% | 485 | 199,238 | 3.52 |
| 8 KiB, 2-way, 16 B | exact LRU | 254,498 | 26.2884% | 248 | 199,277 | 3.52 |
| 16 KiB, 2-way, 16 B | exact LRU | 254,073 | 26.2445% | 102 | 199,000 | 3.52 |
| 32 KiB, 2-way, 16 B | exact LRU | 253,899 | 26.2265% | 57 | 198,873 | 3.52 |
| 16 KiB, 2-way, 32 B | exact LRU | 128,189 | 13.2413% | 72 | 100,347 | 6.95 |
| 16 KiB, 4-way, 32 B | Tree-PLRU | 128,142 | 13.2364% | 29 | 100,343 | 6.95 |
| 32 KiB, 4-way, 32 B | Tree-PLRU | 128,008 | 13.2226% | 22 | 100,216 | 6.95 |
| 32 KiB, 4-way, 64 B | Tree-PLRU | 64,416 | 6.6539% | 25 | 50,446 | 13.83 |

固定 16 B line 时，把容量从 8 KiB 增到 32 KiB 只减少 599 misses；4-way 相对 2-way 的额外收益也很小。32/64 B line 几乎按比例减少 miss 次数，但估算 refill bytes 分别为 4,102,048/4,122,624，高于当前 8K random 的 4,075,168；收益主要是减少 AR 固定开销，不是减少 AXI data beat。

现有 Cache 是 4-bank、4-beat、16 B line，bridge 固定 `ARLEN/AWLEN=3`。改成 32/64 B 需要同步修改 bank 数、MSHR mask/data、beat/RLAST、地址拆分、CACOP、writeback 和 bridge burst，并重新验证 hit latency、BRAM 和 WNS。当前 DCache trace 不足，故不把 I/D 强制改成同一大 line，也不在 M10 实现该高风险候选。

## Exact LRU RTL A/B

2-way exact LRU 每 set 保存 1-bit MRU，普通 hit、hit-under-miss 和 refill install 更新；两 way 都 valid 时选择非 MRU way。`MYCPU_DISABLE_EXACT_LRU` 恢复 random，默认启用 exact LRU。

开关版定向测试、lint 和强制重编译后的 10 项 direct Difftest 均通过：

| 测试 | M8/random | M10/exact LRU | 差值 |
| --- | ---: | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 | 0 |
| func_lab4 | 328,794 | 328,794 | 0 |
| func_lab6 | 478,443 | 478,396 | -47 |
| func_lab7 | 631,808 | 631,808 | 0 |
| func_lab8 | 633,420 | 633,315 | -105 |
| func_lab9 | 705,765 | 705,051 | -714 |
| func_lab14 | 722,342 | 721,004 | -1,338 |
| func_lab15 | 733,311 | 732,148 | -1,163 |
| func_lab19 | 736,418 | 735,512 | -906 |
| func_advance | 6,774 | 6,774 | 0 |
| **合计** | **6,090,561** | **6,086,288** | **-4,273** |

direct 总周期改善约 0.0702%，没有单项回退，因此默认保留。该收益仍很小，正式 nscscc_perf、板级多遍、BRAM/FF 和 routed timing 留待最终门禁；若 exact LRU 的 WNS/资源成本抵消固定频率收益，可用关闭宏恢复 random。
