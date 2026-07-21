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

2-way exact LRU 每 set 保存 1-bit MRU，普通 hit、hit-under-miss 和 refill install 更新；两 way 都 valid 时选择非 MRU way。该结构归为 B 类，定义
`MYCPU_ENABLE_EXACT_LRU` 时启用；默认使用 random，且不生成 MRU 状态和更新逻辑。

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

direct 总周期改善约 0.0702%，没有单项回退，但正式 20 项独立 A/B 的几何收益为
`-0.068782%`，并出现 stringsearch `-0.613042%` 的单项回退，未达到 A 类门槛。
因此保留完整 RTL 和定向测试供未来更高 miss 压力配置使用，当前默认关闭并恢复 random。

## 默认关闭落地门禁

默认构建和定义 `MYCPU_ENABLE_EXACT_LRU` 的构建均通过定向测试与完整 Verilator
lint；默认构建不生成 `lru_mru_way` 寄存器和更新块，层次探针只保留常量 0，用于证明
宏关闭行为。CPU_2CMT=y 构建和 10/10 direct Difftest 均通过。默认 random 的 direct
总周期为 `6,090,587`，上一提交 exact LRU 为 `6,086,313`，random 多 `4,274`
周期（约 `0.0702%`），与前述定向 A/B 结论一致，但不改变正式板级分类。

Dhrystone 为 46,882 runs/s、16,027,850 cycles、5,368,996 instructions、IPC
`0.334979`；CoreMark 10 iterations 为 196.890625 Iter/s，CRC
`e714/1fd7/8e3a/fcaf` 正确，11,696,473 cycles、5,063,519 instructions、IPC
`0.432910`。stream_copy 到达结束 PC，inner_product、lookup_table、fireye_D1 均 PASS。

官方功能 bitstream 上板返回 `3a00003a`，即 nscscc_func 58/58；其 SHA-256 为
`39487bed20032c4dabf369f0b652a1780b80b7a9c53afc1dd15c6a505340eddd`。正式性能同一
bitstream 两遍均为 20/20，CPU count 总和为 `998,934,471`、`1,000,677,092`，自身
逐项几何波动 `0.063254%`。两遍均值相对上一提交改善 `0.043001%`，仍处于噪声内，
结论为没有可证明的提升或回退。

固定 60 MHz routed 实现为 30,864 LUT、27,154 FF、4.5 BRAM、8 DSP；全设计
WNS/WHS `+0.695/+0.050 ns`，CPU 时钟域 `+0.695/+0.069 ns`。Linux 工程
WNS/WHS `+0.404/+0.051 ns`，bitstream SHA-256 为
`9ce8a6f8db07756b9c938fafa59525095c3d7005e40f94d4126de35a88aa27dc`；上板启动
Linux 5.14 到 `/ #`，串口日志无 panic。以上结果满足 B 类默认关闭门禁。
