# Victim Cache 评估

## 触发条件

M11 只在 M0/M10 模型证明 conflict miss 显著时实现 4-entry fully associative Victim Cache。10 项 direct ICache trace 的 8 KiB、2-way、16 B exact LRU 基线为 254,498 misses，其中 conflict miss 248；原 random 基线 conflict miss 485，也只占 misses 的 0.19%。

DCache trace 只有 111 条 cached 访问，不足以支持 DCache Victim Cache 决策。

## 理论上界

对同一组约 98 万 ICache 访问叠加 Victim Cache：

| 配置 | misses | miss rate | victim hits | 理论 AMAT |
| --- | ---: | ---: | ---: | ---: |
| 无 Victim Cache | 254,498 | 26.2884% | 0 | 11.51536 |
| 4-entry | 254,485 | 26.2871% | 13 | 11.51482 |
| 8-entry | 254,467 | 26.2852% | 31 | 11.51408 |

4/8-entry 只消除 0.0051%/0.0122% 的基线 misses。即使忽略 fully associative compare、swap、dirty/CACOP 维护和 timing 成本，理论 AMAT 改善也不足 0.0013 cycles。

## 决策

不定义 `MYCPU_DISABLE_ICACHE_VICTIM` 或 `MYCPU_DISABLE_DCACHE_VICTIM`，因为没有新增 Victim Cache RTL。M11 默认行为与 M10 exact LRU 完全相同，10 项 direct 总周期保持 6,086,288，没有新增提升或回退。

未来只有在性能测试或 Linux trace 显示某侧 conflict miss 明显上升时才重入。若后续加入统一 L2，Victim Cache 还需重新证明其 swap 命中收益不会被 L2 覆盖；当前证据不足以增加独立 full-line 存储、并行 tag compare、dirty writeback 和 CACOP 双重维护路径。
