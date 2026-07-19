# DCache 双 MSHR 内部排队实验

## 实现边界

本版按路线图的 bridge 受限回退方案实现 2-entry MSHR 状态和内部排队，由 `MYCPU_ENABLE_DCACHE_MULTI_MSHR` 开启，默认关闭。当前 myCPU Cache 到 AXI bridge 的读接口没有 request ID，bridge 也只维护一个 pending read transaction，因此本版不发送两个并发 AR，不宣称实现了真实的 different-line miss-under-miss。

原 MSHR 的 critical word 已响应且仍在接收 refill tail 时，可接受一个 different-line 普通 cached load miss。第二项保存：

- line address、victim way 和 dirty 状态；
- critical word/byte offset、load size 和 signed/unsigned；
- request generation、alive 和 response_sent；
- 独立 refill data、received mask、beat count 和 RLAST 状态。

第二项处于排队状态时，data、mask、beat count 和 RLAST 必须保持为零，也不能发出 AR。原 line 完整安装后，第二项提升到主请求寄存器，重新执行正常 lookup，再由唯一活动 MSHR 发出 AR。这样建立了第二项的身份、容量 backpressure 和提升路径，但返回 beat 仍只有一个合法归属者。

store、LL/SC、same-line 请求、uncached/MMIO、CACOP 和 barrier 不进入第二项。第二项已满时继续 backpressure。generation kill 只清除其响应资格，排队请求提升后仍可完成 fill，但不得产生 `cpu_data_ok`。

## 验证

开启配置的定向测试覆盖：主 miss critical word 提前返回；different-line miss 进入第二项；主 refill tail 期间没有第二个 AR；主 line 安装后第二项提升并发出地址正确的唯一 AR；第二个 critical word 正确响应。断言同时检查分配条件、排队项不提前消费 beat、主安装拍不重叠第二个 AR。

开启与默认关闭配置均通过定向测试和 Verilator lint。两种配置分别强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出，周期逐项一致：

| 测试 | M6/默认关闭 | M7/实验开启 |
| --- | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 |
| func_lab4 | 328,794 | 328,794 |
| func_lab6 | 478,443 | 478,443 |
| func_lab7 | 631,808 | 631,808 |
| func_lab8 | 633,420 | 633,420 |
| func_lab9 | 705,765 | 705,765 |
| func_lab14 | 722,342 | 722,342 |
| func_lab15 | 735,460 | 735,460 |
| func_lab19 | 735,382 | 735,382 |
| func_advance | 6,774 | 6,774 |

当前 direct 集没有产生第二个可并发 miss，因而没有性能提升，也没有默认配置回退。该结构按 B 类默认关闭保留。

## 真正并发的重入条件

实现真实的多 outstanding miss 需要先扩展 bridge 与 Cache 契约：

- bridge 支持多个 outstanding read，并提供 AXI ID 或严格 request FIFO；
- 每个 MSHR 独立拥有 beat mask、refill data、waiter 和返回 beat 归属；
- refill install、data/tag RAM、dirty eviction 和 writeback 有明确仲裁；
- MSHR full、uncached/MMIO、CACOP 和 barrier 能可靠 drain/backpressure；
- dirty victim 与同地址 RAW 不会因并发 fill 丢失或乱序。

这些条件满足前，本版只能作为内部排队实验，不能作为真实 miss-under-miss 的性能证据。正式 nscscc_perf 20/20、板级、timing/resource 和 Linux 证据留待最终门禁补齐。
