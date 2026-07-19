# DCache writeback/eviction buffer

## 实现

M8 默认启用 1-entry DCache eviction buffer，定义 `MYCPU_DISABLE_DCACHE_WRITEBACK_BUFFER` 可严格恢复 M7 写回路径。buffer 在替换脏行或 CACOP 脏失效前保存 line address、128-bit full line data、valid、sent 和 maintenance owner；只有完整快照成功保存后才允许原 cache way 被 refill 或失效覆盖。

普通 dirty miss 不再等待 AXI 写通道空闲：buffer 保存 victim 后，demand read refill 可先发出；buffer 在 `wr_rdy` 可接收时提交写请求，保持 payload 不变，直到 `wr_rdy` 再次表示 B 响应已经排空。CACOP 使用同一 buffer，但维护完成必须等待对应写回完成。

第一版只有一项：

- buffer full 且新 victim 为 dirty 时，LOOKUP backpressure；
- clean victim 在 buffer full 时仍可继续；
- cached same-line miss 等待 pending writeback 完成；
- wrapper 通过 `writeback_pending` 阻塞所有 uncached/MMIO 请求，采用保守全 drain，避免绕过 DCache 读到旧内存；
- exception/kill 不清除已经接受的 dirty line；系统全局 reset 同时复位 Cache 和 AXI bridge，按平台复位语义清空事务状态；
- CACOP、普通 eviction 和 bridge 始终只有一个写事务归属者。

分配拍的 victim address、data 和 dirty 必须来自同一组当前同步 RAM 输出。实现过程中曾发现旧 `way*_dirty` 保存值与当前 victim 地址错拍，会把 dirty 状态归给另一 way；M8 开启路径改为使用当前 tagv/dirty RAM 输出，关闭宏保留旧路径以提供严格 A/B。

## 验证

专用 `cache_writeback_buffer_tb.sv` 覆盖：两个 dirty way 后的替换；AXI 写阻塞时 demand read 先行；buffer address/data 在等待期间稳定；同地址 cached RAW 阻塞；sent 项等待 B 响应；CACOP 脏失效复用 buffer 且维护完成不提前。原请求身份定向测试、关闭宏定向测试和 Verilator lint 均通过。

默认开启与关闭宏分别强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出：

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

总周期减少约 0.0183%。收益很小且不是逐项单向：lab15 明显改善，lab19 有回退，因此不能把当前 direct 结果解释为稳定的全面提升。结构默认保留并继续 M9；正式 nscscc_perf 20/20、板级、timing/resource 和 Linux 证据仍需最终门禁补齐。

## 后续扩展

扩展到 2～4 项前需要加入 entry 选择、同 line 合并、full-line RAW 查询和完成仲裁。writeback burst 合并必须保持每个 line 的地址/data 原子性；在 bridge 提供更明确的 write response identity 前，不并发提交多个 writeback。
