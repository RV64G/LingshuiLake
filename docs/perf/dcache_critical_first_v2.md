# DCache critical-word-first v2 可行性结论

## 当前路径

M3 已解决原 load 的 generation、kill、registered response 和 response-once 语义，但没有改变 refill 传输协议。当前 DCache 仍从 16 B line base 发出 ARLEN=3、ARSIZE=4 B 的四 beat INCR burst，返回 beat0/1/2/3 直接对应 bank0/1/2/3。

| 层级 | 审计结果 |
| --- | --- |
| Cache | 只有 rd_req、rd_addr；没有 burst type 输出 |
| core wrapper | cached refill 固定四个 32-bit beat |
| `sram_axi_bridge_2x1.v` | `arburst=2'b01`，硬编码 INCR |
| `sram_axi_bridge_blocking.v` | `arburst=2'b01`，硬编码 INCR |
| 仿真 AXI SRAM | 实现 FIXED、INCR、WRAP 地址推进 |
| AXI delay/CDC/AXI3-to-AXI4 | 传递 ARBURST，不提供 CPU 侧缺失的 burst 选择 |
| FPGA RAM/DDR 路径 | 接收 ARBURST，但当前没有 WRAP 配置证明、仿真等价证明或板级测试证据 |

因此当前 bridge 不满足“可接收 burst type”这一进入条件。仅有下游端口并不等于正式 FPGA memory controller 已被证明支持本项目需要的四 beat、16 B 边界 WRAP 行为。

## 禁止的替代实现

- 不从 critical word 地址发普通 INCR；offset1/2/3 会越过 cache line。
- 不把四 beat 拆成多个没有独立身份和错误恢复的单拍请求。
- 不根据 PC、返回数据内容或动态时序猜测 bank。
- 不只修改仿真 SRAM 后宣称板级可用。
- 不留下默认关闭但协议不完整的半实现 RTL。

## 决策

M4 不实现 `MYCPU_DISABLE_DCACHE_CRITICAL_FIRST`，不改变任何 RTL。M3 early restart 继续使用 line-base INCR refill；critical word 何时返回仍由固定 beat 顺序决定。

重新进入条件：

1. Cache 到 bridge 增加明确 burst type 和 critical offset 协议，并保持每个 MSHR 只发一次 AR。
2. bridge 锁存 WRAP 属性，返回侧使用 modulo-4 bank mapping，且断言不跨 16 B line。
3. 仿真 SRAM、正式 nscscc-team RAM/DDR 工程和板卡使用同一行为完成 directed bank-content 测试。
4. 四种 critical offset、随机 beat backpressure、kill、dirty eviction、Linux 和正式性能测试全部通过。

本阶段是协议否定结论，没有可比较的 cycle 行为；性能与 M3 完全相同。路线继续进入 M5 hit-under-one-miss。
