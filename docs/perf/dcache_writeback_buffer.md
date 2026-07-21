# DCache writeback/eviction buffer

## 实现

M8 实现 1-entry DCache eviction buffer。该结构归为 B 类，默认关闭；定义
`MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER` 后启用。buffer 在替换脏行或 CACOP 脏失效前
保存 line address、128-bit full line data、valid、sent 和 maintenance owner；只有完整
快照成功保存后才允许原 cache way 被 refill 或失效覆盖。

普通 dirty miss 不再等待 AXI 写通道空闲：buffer 保存 victim 后，demand read refill 可先发出；buffer 在 `wr_rdy` 可接收时提交写请求，保持 payload 不变，直到 `wr_rdy` 再次表示 B 响应已经排空。CACOP 使用同一 buffer，但维护完成必须等待对应写回完成。

第一版只有一项：

- buffer full 且新 victim 为 dirty 时，LOOKUP backpressure；
- clean victim 在 buffer full 时仍可继续；
- cached same-line miss 等待 pending writeback 完成；
- wrapper 通过 `writeback_pending` 阻塞所有 uncached/MMIO 请求，采用保守全 drain，避免绕过 DCache 读到旧内存；
- exception/kill 不清除已经接受的 dirty line；系统全局 reset 同时复位 Cache 和 AXI bridge，按平台复位语义清空事务状态；
- CACOP、普通 eviction 和 bridge 始终只有一个写事务归属者。

分配拍的 victim address、data 和 dirty 必须来自同一组当前同步 RAM 输出。实现过程中曾发现旧 `way*_dirty` 保存值与当前 victim 地址错拍，会把 dirty 状态归给另一 way。该修正属于 victim 身份正确性，不属于 buffer 性能特性，因此启用和默认关闭路径都使用当前 tagv/dirty RAM 输出；开关只控制写回是否先进入 eviction buffer。

默认同步写回路径还必须把写请求与 refill 读请求分拍提交。若在 REPLACE 同拍拉高两者，
bridge 选择写请求时，共享的 `rd_rdy` 仍可能被 ICache 事务拉高，使 DCache 误记自己的 AR
已经发送并永久等待不存在的返回。关闭 buffer 时先完成写请求握手，撤销写请求后才允许
refill AR 和 REPLACE 状态推进；启用 buffer 时仍允许已快照的写回与 demand refill 并行。

## 验证

专用 `cache_writeback_buffer_tb.sv` 覆盖：两个 dirty way 后的替换；AXI 写阻塞时 demand read 先行；buffer address/data 在等待期间稳定；同地址 cached RAW 阻塞；sent 项等待 B 响应；CACOP 脏失效复用 buffer 且维护完成不提前。原请求身份定向测试、默认关闭配置定向测试和 Verilator lint 均通过。

启用与关闭配置分别强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出：

| 测试 | M7/关闭 | M8/开启 | 差值 |
| --- | ---: | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 | 0 |
| func_lab4 | 328,794 | 328,794 | 0 |
| func_lab6 | 478,443 | 478,443 | 0 |
| func_lab7 | 631,808 | 631,808 | 0 |
| func_lab8 | 633,420 | 633,420 | 0 |
| func_lab9 | 705,765 | 705,765 | 0 |
| func_lab14 | 722,342 | 722,342 | 0 |
| func_lab15 | 735,460 | 733,311 | -2,149 |
| func_lab19 | 735,382 | 736,418 | +1,036 |
| func_advance | 6,774 | 6,774 | 0 |
| **合计** | **6,091,674** | **6,090,561** | **-1,113** |

总周期减少约 0.0183%。收益很小且不是逐项单向：lab15 明显改善，lab19 有回退，因此不能把当前 direct 结果解释为稳定的全面提升。实现保留但默认关闭；正式 nscscc_perf 20/20、板级、timing/resource 和 Linux 证据由默认关闭落地门禁补齐。

## 默认关闭落地门禁

默认不定义任何实验特性宏，显式开启只定义
`MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER`。两种配置均通过 Verilator lint；默认配置通过
请求身份定向测试，开启配置通过 writeback buffer 专项定向测试。默认配置 10 项 direct
Difftest 全部 `END by Syscall`，无 mismatch、stall 或 timeout；周期依次为
`1,113,486 / 328,794 / 478,396 / 631,808 / 633,315 / 705,051 / 721,004 /
732,173 / 735,512 / 6,774`，合计 `6,086,313`，与上一默认版本逐项完全一致。

仿真软件门禁结果：

- Dhrystone：47,939 runs/s，16,026,929 cycles，5,368,682 instructions，IPC 0.334979；
- CoreMark 10 iterations：197.569461 Iterations/s，CRC 为
  `e714/1fd7/8e3a/fcaf`，11,677,010 cycles，5,063,846 instructions，IPC 0.433659；
- stream_copy 到达结束 PC，255,113 cycles；
- inner_product、lookup_table、fireye_D1 均报告 PASS。

板级门禁结果：nscscc_func 返回 `3a00003a`，即 58/58；正式 nscscc_perf 20 项的
`correct_flag` 全为 1，SoC/CPU count 全部非零，CPU count 总和为 `999,389,445`。
相对上一版本逐项几何回退 `0.035542%`，相对旧 writeback-buffer-off 两遍均值改善
`0.015055%`，均在旧关闭版本两遍 `0.036841%` 的波动内，不构成性能变化结论。原始数据
见 `docs/perf/evidence/cache_ab/writeback_buffer_default_off_run1.csv`。

固定 60 MHz 性能镜像为 31,633 LUT、27,653 FF、4.5 BRAM、8 DSP；全设计
WNS/WHS 为 `+0.529/+0.051 ns`，CPU 时钟域为 `+0.529/+0.054 ns`。相对上一版减少
238 LUT、156 FF，说明默认关闭时 buffer 被综合裁剪。性能、功能和 Linux bitstream 的
SHA-256 分别为
`2ae18cf66511eb59bdd01b5c042a7e1ee91b9ef33565be6d5de7e220affd3b76`、
`0d12d9aa6c8d6a6b9f96a2e71df0739e40b5ce473672767d2247011f26fdcc47` 和
`51dc1179e0c6300fca6ab677107fd2647c85125923ad3cf83970d88cc5fd8561`。
Linux 5.14 镜像全设计 WNS/WHS 为 `+0.978/+0.049 ns`，上板从 NAND 启动到 `/ #`，
没有 panic。

## 后续扩展

扩展到 2～4 项前需要加入 entry 选择、同 line 合并、full-line RAW 查询和完成仲裁。writeback burst 合并必须保持每个 line 的地址/data 原子性；在 bridge 提供更明确的 write response identity 前，不并发提交多个 writeback。
