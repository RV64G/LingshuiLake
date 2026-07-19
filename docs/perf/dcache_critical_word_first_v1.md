# DCache critical-word-first v1 可行性结论

日期：2026-07-19

## M1 机会

六项 `critical_word_first_savable` 合计 56,229 cycles，远小于 early restart 的
555,311 cycles，其中 fireye_D1 独占 52,737 cycles。Dhrystone、CoreMark、
stream_copy 和 inner_product 的该指标分别只有 112、64、18、329 cycles；这不是一个
广泛主导的瓶颈。

## AXI 路径审计

| 层级 | 结论 |
| --- | --- |
| Cache | `rd_addr={tag,index,4'b0}`，返回 beat 直接映射 bank0/1/2/3 |
| wrapper | cached refill 固定 `ARLEN=3`、每 beat 4 B |
| CPU bridge HEAD | `arburst=2'b01`，即 INCR；没有 Cache 侧 burst type 输入 |
| 仿真 SRAM slave | 内部实现 FIXED/INCR/WRAP 地址逻辑 |
| FPGA memory path | 本路线没有证明与仿真 slave 完全一致的 WRAP 配置/板测证据 |

从 requested word 地址发普通 INCR burst 会在 offset1/2/3 时越过 16 B cache line，不能
映射成 wrap。要实现方案 A，至少需要修改 bridge 接口、锁存 burst type、在返回侧按
critical offset 做 modulo-4 bank 映射，并用同一配置验证仿真、正式性能工程和 Linux
工程。

`sram_axi_bridge_2x1.v` 在本路线开始前已有用户修改，要求不读取差异、不覆盖、不提交。
即使仿真 slave 支持 WRAP，也不能在未知的当前 bridge 工作区状态上叠加协议变化，更
不能把仿真通过推断为 MIG/板级支持。

## 禁止的替代方案

- 不从 critical 地址发 INCR 后跨 line 并假装 wrap；
- 不拆成多个独立读而缺少每个子请求的 ID、完成 mask 和错误恢复；
- 不只改仿真 SRAM 模型；
- 不通过 PC 或返回数据内容猜 bank；
- 不在 M2 response identity 尚未解决时同时增加 early response。

## 决策

M3 **不实现、不默认启用**，不定义虚假的
`MYCPU_DISABLE_DCACHE_CRITICAL_FIRST`。默认仍从 line base 发 4-beat INCR，M1 的
协议错误为 0。

重新进入 M3 的最低条件是 bridge 用户修改先形成干净提交，并由 FPGA memory
controller/互连配置证明 WRAP burst 可用；随后先做只改变 refill 顺序、不 early
response 的 directed bank-content test，再与已解决 identity 的 M2组合。

本阶段只有协议可行性文档，没有 RTL 行为变化；验证沿用 M1。下一步审计 M4 是否能在
没有安全 early restart 的前提下独立成立。
