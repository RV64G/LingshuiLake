# ICache next-line L2 预取评估

## 候选行为

M14 第一候选只面向指令流，并优先填入统一 L2，不污染 L1。模型规则为：

- 只训练 cached demand fetch；
- 忽略同一 line 内的连续取指；
- 连续观察两个 `line + 1` 转移后取得稳定置信度；
- degree 1，只请求下一 line；
- 不跨 4 KiB page；
- demand 先于同拍 prefetch；
- 只保留 1 个 pending prefetch；
- 按 trace refill latency 延迟安装，缺少实测延迟时用 40 cycles；
- demand 在完成前访问同 line 计为 late，并取消模型中的 pending fill；
- L2 RRIP 配置下预取使用 distant insertion。

这不是上一轮已经正式回退的“相邻指令无损入队”。它不向 FQ 推送第二条指令，也不修改 slot1 发射条件。

## 冷启动模型结果

10 项 M10 I/D trace 按测试冷启动汇总，L1 为 8 KiB 2-way exact LRU，L2 为 64 KiB 4-way Tree-PLRU。

| 指标 | 无预取 | stable next-line L2 |
| --- | ---: | ---: |
| L1 demand miss / L2 demand access | 254,532 | 254,532 |
| L2 demand hit | 490 | 208,243 |
| L2 demand miss | 254,042 | 46,289 |
| prefetch trigger | 0 | 247,897 |
| prefetch line fill | 0 | 239,573 |
| useful prefetch | 0 | 207,754 |
| late | 0 | 20,276 |
| duplicate cached/pending | 0 | 6,847 / 1,421 |
| busy throttle / page block | 0 | 56 / 964 |
| demand-line eviction by prefetch | 0 | 31,015 |
| useless prefetch eviction | 0 | 9,704 |

理论 coverage 为 81.62%，accuracy 为 86.72%。需求 miss 减少 207,753 次，与 useful 计数一致。

memory line fills 从基线 254,042 增到 `46,289 + 239,573 = 285,862`，增加 31,820 次或 12.52%。模型允许 prefetch fill 异步完成，没有模拟单 memory port 的排队，因此这是独立 prefetch MSHR 存在时的乐观上界，不是当前 RTL 的周期预测。

## RTL 可行性边界

M12 L2 是 blocking、单 memory port。它一旦接受 prefetch miss，在 refill 完成前不能接受随后到来的 demand miss。把上述 239,573 个 prefetch fill 直接接入现有 FSM 会让预取阻塞 fetch，违反 M14 的 demand priority、非阻塞和“不覆盖 demand MSHR”要求。

当前也没有独立 prefetch request identity、prefetch MSHR、可取消的下游请求或 stream buffer。只在 L2 idle 时启动仍不成立：idle 后发出的 AXI read 不能被新 demand 抢占。

因此 M14 按 C 类处理：不定义 `MYCPU_ENABLE_ICACHE_PREFETCH`，不留下只覆盖空闲窗口的半完成 RTL。默认行为和 M13 完全相同，direct cycles 不变。

## 重新进入条件

实现前至少需要：

- L2 demand MSHR 与独立 prefetch entry；
- memory arbiter 对尚未发送的 prefetch 可撤销，已发送请求有完整 identity；
- demand miss 可在 prefetch outstanding 时查询/合并或优先发送；
- refill 安装携带 demand/prefetch 属性，支持 distant insertion；
- useful/late/useless、带宽和 pollution RTL 计数；
- redirect 不要求取消无副作用 fill，但 stale prefetch 不得产生架构响应。

满足这些条件后再实现 `MYCPU_ENABLE_ICACHE_PREFETCH`，并用正式 nscscc_perf/Linux trace 验证 12.52% 额外 line traffic 是否可接受。当前不实现 instruction stream buffer 或动态 throttling，因为它们依赖同一 non-blocking 前置结构。
