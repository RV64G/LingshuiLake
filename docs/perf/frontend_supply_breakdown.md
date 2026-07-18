# 前端供给排他归因

日期：2026-07-17

## 口径

统计只在 `MYCPU_ENABLE_PERF_COUNTER` 且非综合环境存在。计数窗口沿用 standalone
benchmark 的两次 timer MMIO load 边界。`slot0_ready_but_no_slot1` 只在 ID 的
`ds_issue` 真正发射脉冲上采样，每条 slot0 最多计一次；原因标签随 FQ entry 和
DS packet 传递，不用 PC 动态匹配代替请求/指令身份。

排他原因编码：1 FQ 单项兜底，2 相邻字不可用/跨行，3 ICache 等待，4 预测
taken 或取指异常，5 队列空间，6 单 outstanding 请求间隙，7 redirect 恢复，
8 类型/控制限制，9 stale/cancel，10 其他。仿真结束时断言原因总和等于
`slot0_ready_but_no_slot1`。

`supply_pair_actionable` 表示 DS 中已有合法 slot1 并与 slot0 同次发射。
`frontend_single_issue_savable` 表示 ICache 已返回 pc+4，FQ 也有空间，但仅因
当前“能否立即作为 slot1 执行”的类型门控而没有入队。`redirect_supply_loss`
统计 redirect/cancel 后到 FQ 恢复非空期间的窗口周期。

## CoreMark 10

复跑结果为 `5,021,690 ticks`、`1.991361 CoreMark/MHz`，四项 CRC 正确，NEMU
Difftest 到 test end；与 M0 完全一致。

### FQ 占用

| 占用 | 周期 | 比例 |
| ---: | ---: | ---: |
| 0 | 2,263,514 | 45.074% |
| 1 | 2,080,770 | 41.435% |
| 2 | 667,233 | 13.287% |
| 3 | 9,813 | 0.195% |
| 4 | 359 | 0.007% |

### 相邻字生命周期

| 指标 | 次数 |
| --- | ---: |
| adjacent available | 1,818,831 |
| adjacent enqueued | 580,121 |
| adjacent dropped | 1,238,710 |
| adjacent refetched | 1,066,045 |
| frontend single issue savable | 1,090,498 |
| redirect supply loss cycles | 204,622 |

### slot0 单发排他原因

| 原因 | 次数 | 占单发比例 |
| --- | ---: | ---: |
| 类型/控制限制 | 1,240,150 | 59.30% |
| 相邻字不可用/跨行 | 520,656 | 24.90% |
| 单 outstanding 请求间隙 | 150,264 | 7.19% |
| 预测 taken/取指异常 | 134,719 | 6.44% |
| redirect 恢复 | 44,424 | 2.12% |
| ICache 等待 | 1,106 | 0.05% |
| FQ 单项、空间、stale/cancel、其他 | 0 | 0% |
| 合计 `slot0_ready_but_no_slot1` | 2,091,319 | 100% |

`supply_pair_actionable=378,137`，与旧统计的 `pair_issued=382,138` 存在 4,001 次
窗口边界差异：部分 pair 在窗口外接受、窗口内发射，或相反。它不改变排他单发
归因。

## 决策

前端最大可行动项不是扩大 slot1 执行类型，而是避免把已经返回的 pc+4 丢弃。
约 97.8% 的 `frontend_single_issue_savable` 随后形成一次新取指接受，说明当前策略
实际消耗额外请求带宽并制造供给间隙。M2 先把安全的相邻字作为未来 slot0 无损
入队，仍由 ID 的原有规则决定是否能同拍双发；分支、load、store、特殊指令不会
因此获得 slot1 执行资格。

## M2 结果回写

相邻指令无损入队实验完成了 standalone、10 项 Difftest、58/58、开启/关闭
bitstream、routed timing 以及官方 20 项各两遍 A/B。虽然 standalone CoreMark
显示 `+22.72%`，官方 nscscc_perf 的 CPU count 几何平均却回退 `-0.589246%`，
且 20 项中有 16 项回退。两组配对结果分别为 `-0.602358%` 和 `-0.576090%`，
不是重复运行噪声。

因此 M1 的 `frontend_single_issue_savable` 只能证明存在重复取指，不能证明增加
FQ 驻留和后续 pair 形成一定减少总周期。M2 行为已经正式回退，不继续 line
buffer 或跨 line fetch；下一步使用当前默认前端进入 M3 存储等待归因。完整 A/B
见 `docs/perf/adjacent_fq_prefetch_v1.md`。
