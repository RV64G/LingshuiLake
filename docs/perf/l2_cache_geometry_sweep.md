# L2 Cache 几何扫描

## 方法

使用 M10 采集的 10 项 direct trace，每项测试从冷 L2 独立运行后再汇总，避免把不同程序串接造成虚假跨程序命中。模型把 L1 miss 作为 L2 demand access，并把 L1 dirty eviction 建模为 L2 writeback access。

总 trace 为 968,211 次 L1 访问，其中 254,532 次进入 L2；L1 writeback 只有 4 次。候选均使用 16 B line，比较 64/128/256 KiB、4/8-way 和 Tree-PLRU。

## 结果

| 容量 | way | L2 hit | L2 miss | local miss rate | global miss rate |
| --- | ---: | ---: | ---: | ---: | ---: |
| 64 KiB | 4 | 490 | 254,042 | 99.8075% | 26.2383% |
| 128 KiB | 4 | 498 | 254,034 | 99.8043% | 26.2375% |
| 128 KiB | 8 | 500 | 254,032 | 99.8036% | 26.2373% |
| 256 KiB | 4 | 510 | 254,022 | 99.7996% | 26.2362% |
| 256 KiB | 8 | 512 | 254,020 | 99.7988% | 26.2360% |

64 KiB 4-way 模型还记录 4 次 L1 writeback 和 3 次 L2 dirty eviction。容量增至 256 KiB、8-way 只额外得到 22 次命中，无法抵消容量、tag compare、替换状态和 FPGA BRAM 成本。

## 选择

M12 选 64 KiB 4-way 作为最小资源的功能原型。这个选择不表示 64 KiB 已被正式性能证明最优，而是所有候选在当前 direct trace 上都几乎无效，继续增加容量没有数据依据。

后续需要用 nscscc_perf 和 Linux trace 重新扫描。只有出现明显跨 L1 miss reuse 后，才比较 128/256 KiB、SRRIP/DRRIP、不同 line size 和 demand/prefetch insertion bias；当前数据不支持默认扩大 L2。
