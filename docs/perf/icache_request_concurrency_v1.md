# ICache 请求并发 v1 可行性结论

日期：2026-07-19

## 当前默认重测

使用最终默认 BHT、`CPU_2CMT=y`、`MYCPU_ENABLE_PERF_COUNTER` 和现有精确计时窗口。
没有启用相邻指令无损入队、gshare 或任何本路线候选行为。

| 指标 | Dhrystone | CoreMark 10 |
| --- | ---: | ---: |
| window cycles | 1,776 | 5,021,689 |
| commits / IPC | 469 / 0.264 | 2,469,457 / 0.491 |
| FQ empty | 1,197 | 2,263,514 |
| inst request fire | 463 | 2,400,944 |
| inst addr_ok wait | 0 | 0 |
| inst data_ok wait | 795 | 142,394 |
| ICache miss | 71 | 12,943 |
| ICache refill wait | 652 | 116,505 |
| old response drop | 14 | 7,140 |
| single-outstanding gap | 37 | 84,415 |
| redirect gap | 24 | 82,223 |

CoreMark single-outstanding gap 占周期 1.681%，old response drop 占请求 0.297%。Dhrystone
窗口只有 1,776 cycles，冷启动的 71 次 ICache miss 占比过高；其 2.083% gap 不作为
主要决策样本。CoreMark 证明机会存在，但它不是 45.07% FQ empty 的主导部分。

## 方案 A：两个顺序 outstanding

Cache hit 路径能够连续 LOOKUP，但 IF 当前只保存一个请求/响应身份。完整两请求版本必须
保存每项 PC、翻译/异常、预测 metadata、flush generation 和 stale 状态，并保证响应
按 FIFO 顺序进入 FQ。

miss 情况还要求 bridge 接受同一 ICache AXI ID 的第二个 pending 请求。当前 bridge 用
`icache_already_pending` 阻止同 ID 重复接收，这是此前修复 duplicate request 的正确性
护栏；直接删除会重新引入 phantom response 风险。bridge 文件已有用户工作区修改，本
路线不能在未知差异上改成两项 request FIFO，也不能只支持 hit 后宣称完成了两个外部
outstanding。

## 方案 B：独立 line-fill buffer

当前 ICache miss 本身已经按 16 B 整行 refill。另加 buffer 若不允许第二个外部请求，
只能提前驻留/推送相邻顺序指令，行为会重新接近上一轮已完成正式 A/B 并回退的相邻指令
无损入队/供给路线。该路线官方 20 项 CPU 几何平均为负，不能在没有新结构性数据时换名
重试。若允许第二个外部 line fill，则仍回到方案 A 的 bridge request ID/FIFO 前置条件。

## flush 与返回顺序

现有 IF 有 redirect pending、cancel wait data 和 stale response drop，单 outstanding 下
已验证。扩展为两项时必须把 generation 存进每个 entry，不能用 PC 匹配。AXI 有 ID，
但当前 ICache 请求共用同一个 ID；bridge 对 I/D 能区分，不提供两个 ICache 子请求 ID。
因此当前只能依赖严格顺序 FIFO，而该 FIFO 正位于不可修改的已有用户工作文件中。

## 决策

M5 **不实现、不默认启用**。不定义 request-concurrency 关闭宏，不留下只覆盖 hit 的
半版本。1.68% 是理论上界，尚不足以绕过请求身份约束；old response drop 比例也不支持
激进扩大 stale 状态空间。

重新进入条件：bridge 用户修改先形成干净提交；随后为两个 ICache 请求提供真实不同 ID
或明确两项有序 FIFO，并先做 redirect/exception/cross-line directed tests。若仍选择
line-fill buffer，必须证明它不是已回退相邻供给行为的等价重试。

M5 仅重测和审计，没有 RTL 行为变化。CoreMark CRC validated、Dhrystone Difftest 到
test end；默认完整门禁沿用 M1/M0。路线进入 M6 one-MSHR/更深 LSU 可行性。
