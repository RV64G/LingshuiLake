# Refill tail 解耦 v1 可行性结论

日期：2026-07-19

## 前置条件

M4 的定义是：原始 load 的 critical word 已经安全响应，剩余 beat 在后台继续，同时只
放行可证明安全的 hit。当前 baseline 中 `cpu_data_ok` 与 `refill_complete` 同拍，不
存在 response 后的 tail；M2 又因为 Cache 看不到 request generation/kill 而没有建立
安全 early response。

因此 M1 的 `refill_tail_block_savable=402,426` 是“假设 critical word 可以作为完成点”
的结构上界，不是当前已经存在、可单独解耦的 response 后等待。

## 为什么不能绕过 M2

若在原 load 仍阻塞 MEM 时直接让 Cache 接受其他 set 的访问，需要同时保存并仲裁：

- 原 miss line、victim way、received mask 和 refill data；
- 原 load response identity 与后续访问 identity；
- refill bank write 与 hit read/write；
- same-set/same-way replacement 冲突；
- 后续 store 与半完成 line 的顺序；
- CACOP/invalidate、uncached/MMIO 和新 miss 序列化。

这已经是 hit-under-miss 的 one-MSHR blocking/non-blocking 边界，不是“小型 tail
decouple”。在没有 generation 的情况下，后续请求还可能把无条件 early `data_ok`
误认成自己的响应，直接违反 request/response 各最多一次。

## 数据提示

M1 中 refill 阻塞的请求尝试共 171,316 cycles，其中 other-set 为 120,644、same-line
为 50,667。stream_copy 和 fireye_D1 以 other-set 为主，lookup_table 以 same-line
为主。数据证明后续 one-MSHR/hit-under-miss 值得建模，但不能证明无需 MSHR 身份状态
即可安全放行。

## 决策

M4 **不实现、不默认启用**，不定义
`MYCPU_DISABLE_REFILL_TAIL_DECOUPLE`。没有新增半 valid line、refill buffer 或 bank
仲裁 RTL。默认综合行为与 M0 一致。

M4 的重新进入条件是先完成带 generation 的 M2；否则该方向归入 M6 one-MSHR
non-blocking DCache 可行性，而不是在 M4 留下缩减语义的版本。下一阶段按路线要求转入
M5，重新测量默认前端 single-outstanding gap。

本阶段仅形成结构否定文档，验证沿用 M1，不声明新性能结果。
