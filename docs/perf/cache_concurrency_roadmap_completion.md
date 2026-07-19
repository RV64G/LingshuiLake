# Cache miss 延迟与请求并发路线完成记录

日期：2026-07-19

## 提交链

| 阶段 | 提交 | 结果 |
| --- | --- | --- |
| M0 | `c8e18f0 冻结缓存并发优化基线` | 最终 BHT 默认行为 |
| M1 | `6d3114b 增加DCache回填延迟归因` | 仅仿真统计 |
| M2 | `6d3e108 否定不完整的DCache提前返回` | generation/kill 不可见，不实现 |
| M3 | `3e79348 否定当前关键字优先回填` | bridge 固定 INCR，WRAP 未获板级证明 |
| M4 | `8774b07 否定无提前返回的回填尾解耦` | 无安全 early response，不能独立成立 |
| M5 | `7346c23 否定当前前端双请求并发` | 1.68% 上界，第二请求身份接口不可改 |
| M6 | `3ff6329 规划one-MSHR非阻塞DCache` | 选择下一唯一架构方案 |

所有提交信息为中文。M2～M6 没有留下半成品 RTL或虚假关闭宏；默认综合行为始终与 M0
一致。唯一 RTL 变化是 `cache.v` 中由 `MYCPU_ENABLE_PERF_COUNTER && !SYNTHESIS`
隔离的统计。

## 核心结论

M1 六项共 152,885 次 cached load miss，全部 refill complete，协议错误为 0：

- `early_restart_savable=555,311` cycles；
- `critical_word_first_savable=56,229` cycles；
- `refill_tail_block_savable=402,426` cycles；
- refill 中被阻塞请求 171,316 cycles，其中 other-set 120,644。

因此真实主候选是 DCache early restart + one-MSHR hit-under-miss，不是先做 WRAP，也不是
继续放宽 slot1。M5 CoreMark single-outstanding gap 为 84,415/5,021,689 cycles
（1.68%），存在但不是 FQ empty 45.07% 的主导来源。

## 未保留优化的原因

early restart 必须把原 data request generation/kill 送到 Cache，才能做到 killed fill
可继续、CPU response 必须抑制。当前该接口止于 core 内部，而
`mycpu_core_sram.sv` 已有不属于本路线的用户修改，不能叠加或提交。

critical-first 要求 bridge 接收 WRAP 类型并由板级路径保证一致；当前 bridge 固定
INCR，且 `sram_axi_bridge_2x1.v` 也有用户修改。仿真 SRAM slave 支持 WRAP 不能证明
FPGA MIG 路径可用。绕过这两个接口会破坏请求/响应唯一性和精确异常。

## 验证

本路线实际重跑 `git diff --check`、Verilator 5.046 lint/elaboration、
`CPU_2CMT=y` build、10/10 direct Difftest、Dhrystone、CoreMark 10 CRC，以及
stream_copy、inner_product、lookup_table、fireye_D1 自校验/结束。

M0 在进入本路线前已经完成最终默认 BHT 的 nscscc_func 58/58、nscscc_perf 两遍
20/20、Linux 5.14 `/ #`、最终 bitstream、timing 和资源。因为本路线没有综合行为变化，
没有重复生成行为相同的开/关 bitstream，也没有新的正式 A/B 或性能收益。最终默认仍为
60 MHz，全设计/CPU WNS +0.134/+0.134 ns，WHS +0.050/+0.064 ns，17,976 LUT、
12,650 FF、4 BRAM18、8 DSP。

## 退出条件

满足退出条件 **E**：AXI/Cache 请求身份、精确 kill response 和当前工作区隔离约束证明
无法安全继续扩展，并已完成替代路线文档 `docs/arch/cache_lsu_next_stage.md`。

这不是累计 1% 收益退出，也没有两个默认启用优化；相对 M0 的正式收益为 0。下一次先
把两个已有用户工作文件形成干净提交，再依次实现 generation/kill、blocking MSHR、
early restart、different-set hit-under-miss，每项使用独立关闭宏和完整正式 A/B。

结束时未提交文件仍只有开始前已有的 `CSR_regfile.v`、`mycpu_core_sram.sv`、
`sram_axi_bridge_2x1.v`、`tlb.v`；本路线未暂存或提交它们。
