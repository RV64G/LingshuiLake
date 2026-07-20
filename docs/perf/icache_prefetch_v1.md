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
- prefetch fill 使用独立固定 40-cycle 延迟，不复用触发 fetch hit 的 latency；
- demand 在完成前访问同 line 计为 late，并取消模型中的 pending fill；
- L2 RRIP 配置下预取使用 distant insertion。

这不是上一轮已经正式回退的“相邻指令无损入队”。它不向 FQ 推送第二条指令，也不修改 slot1 发射条件。

## 冷启动模型结果

10 项 M10 I/D trace 按测试冷启动汇总，L1 为 8 KiB 2-way exact LRU，L2 为 64 KiB 4-way Tree-PLRU。

| 指标 | 无预取 | stable next-line L2 |
| --- | ---: | ---: |
| L1 demand miss / L2 demand access | 254,427 | 254,427 |
| L2 demand hit | 490 | 14,104 |
| L2 demand miss | 253,937 | 240,323 |
| prefetch trigger | 0 | 247,919 |
| prefetch line fill | 0 | 235,703 |
| useful prefetch | 0 | 13,615 |
| late | 0 | 210,983 |
| duplicate cached/pending | 0 | 6,288 / 1,993 |
| busy throttle / page block | 0 | 3,935 / 964 |
| demand-line eviction by prefetch | 0 | 22,583 |
| useless prefetch line | 0 | 11,104 |

理论 coverage 为 5.35%，accuracy 为 5.78%。需求 miss 只减少 13,614 次；绝大多数下一 line 在 40-cycle fill 完成前已经成为 demand，因而计为 late。

memory line fills 从基线 253,937 增到 `240,323 + 235,703 = 476,026`，增加 222,089 次或 87.46%。模型允许 prefetch fill 异步完成，没有模拟单 memory port 的排队，因此即使在独立 prefetch MSHR 的乐观上界下也不具备进入 RTL 的带宽条件。

本次修正替代提交 `62d0cbd` 中按触发访问 `refill_latency` 安装预取的旧模型结果。旧模型在 fetch hit 时常把 memory prefetch 当作 1 cycle 完成，系统性高估 timeliness；当前结果由重新采集的 10/10 direct trace 得出，10 项均 Difftest `END by Syscall`。采集可执行文件开启实验 L2 + DRRIP，较慢的 demand 流会给预取更多提前量，因此该 timeliness 仍是相对默认无 L2 配置的乐观上界。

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

满足这些条件后也不能直接实现 `MYCPU_ENABLE_ICACHE_PREFETCH`：还需 stream buffer、可调 distance 或更早的触发源把 late 显著降下来，并用正式 nscscc_perf/Linux trace 证明额外 line traffic 可接受。当前 next-line 候选同时被结构条件和 87.46% 带宽开销否定。
