# DCache early restart v1 可行性结论

日期：2026-07-19

## 数据条件

M1 六项合计 `early_restart_savable=555,311` cycles，且每次 load miss 的 critical
word 与最终安装 bank 映射明确。单从延迟看，M2 值得实现：baseline 在 beat3 后才
响应，requested beat 较早到达时平均仍等待 2.65～4.00 cycles。

## 必需身份

安全版本至少需要两个互相独立的状态：

1. fill identity：line address、victim way、received mask、beat count，可在原指令
   被 kill 后继续完成并安装；
2. architectural response identity：request generation、alive/killed、response sent，
   只允许仍有效的原始 load 收到一次 `cpu_data_ok`。

当前 `cache.v` 只有地址、op 和单 outstanding 隐含 token。EX 在地址握手后把请求交给
MEM，WB redirect 会清掉 `ms_valid`，因此迟到数据不会写 GPR；但 WB flush/exception/
ERTN/interrupt generation 没有跨过 `mycpu_core` 端口，`core_Cache_wrap` 和 DCache
都无法判断原 load 是否已被 kill。

单 outstanding 保证 early `data_ok` 不会被另一条已接受 data 请求误认，但它不能
证明“killed request 不产生 CPU response”。把无条件 critical-beat pulse 当作安全实现
会违反本路线明确的不变量，并使 `killed_request_cpu_response_suppressed` 永远无法验证。

## 工作区约束

正确修复需要从 core 暴露稳定的 data request generation/kill，经过
`mycpu_core_sram.sv` 和 wrapper 送到 Cache。该文件在本路线开始前已有用户修改，要求
不读取差异、不覆盖、不提交。本阶段不能在同一文件上安全隔离接口修改，也不使用层次
引用、动态 PC、debug bus 或提交 PC 猜测 kill。

## 决策

M2 **不实现、不默认启用**。没有留下 early-response、半 valid line 或新宏；因此也
不虚构 `MYCPU_DISABLE_DCACHE_EARLY_RESTART`。M1 仿真统计保留，默认综合行为与 M0
一致。

这不是“机会太小”的否定，而是精确响应身份接口不完整。若未来该用户修改被合并，最小
重新进入条件是：

- core 输出被接受 data request 的 generation 和 kill；
- Cache 分开 fill-alive 与 response-alive；
- directed test 能实际命中 refill 中 flush/interrupt，并看到 fill complete 增加而
  CPU response suppressed 增加；
- 开启/关闭宏同源码完成完整 A/B。

在此之前直接进入 M3 的 burst 可行性审计；M4 tail decouple 不能假设一个不存在的安全
early response。

## 验证边界

本阶段只有文档决策，没有 RTL 变化。沿用 M1 已通过的 Verilator build、10/10 direct
Difftest、Dhrystone、CoreMark CRC 和四个代表项；不生成行为相同的重复 bitstream，
不声明新的正式性能收益。
