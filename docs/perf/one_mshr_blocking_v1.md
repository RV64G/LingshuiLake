# 单项 MSHR 阻塞式 DCache v1

## 结构

原先分散在 rq、replace way 和 refill 指针中的 miss 状态已收拢为一项显式 MSHR。它保存 valid、line address、victim way/dirty、writeback done、累计 received mask、128-bit refill data、critical offset、request generation、response alive/sent、beat count、RLAST、install pending、load/store 类型、load size/sign 和原始 byte offset。

本版仍只允许一个 miss。miss 期间不接收后续 CPU 请求，不做 merge、hit-under-miss 或 early restart；第四拍到达后才产生旧有完成信号，下一拍按旧 bank 写节拍写 bank3，并一次性安装 tag/valid/dirty metadata。因此它是后续并发优化的正确性基础，不是性能优化版。

## 协议约束

- refill AR 每项 MSHR 只能握手一次；dirty victim 完成 writeback 前禁止 install。
- received mask 只能单调增加，每个 beat 只能消费一次，beat 3 必须且只有它携带 RLAST。
- 四个 beat 和 RLAST 齐全后才能响应和 install；metadata 只在最终 install 拍写一次。
- response 最多发送一次；generation 匹配的 killed fill 可以继续安装，但不得向 DCache CPU 端发送 data_ok。
- MSHR valid 时禁止第二个 miss 覆盖它，install 前 victim way 不可重用。

以上规则由 cache 内仿真断言和 cache_request_identity_tb.sv 检查。定向测试覆盖 killed fill 继续安装且不响应，以及同 set 第二条 line 选择 way1 后返回正确关键字。

## 回归与性能对比

最终代码强制重编译后，10 项 direct Difftest 均未出现状态不一致、Cache 断言或错误退出。M2 与 M1 周期如下：

| 测试 | M1 | M2 | 差值 |
| --- | ---: | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 | 0 |
| func_lab4 | 328,794 | 328,794 | 0 |
| func_lab6 | 478,443 | 478,443 | 0 |
| func_lab7 | 631,808 | 631,808 | 0 |
| func_lab8 | 633,420 | 633,420 | 0 |
| func_lab9 | 705,765 | 705,765 | 0 |
| func_lab14 | 722,342 | 722,342 | 0 |
| func_lab15 | 733,337 | 735,460 | +2,123 |
| func_lab19 | 736,418 | 735,382 | -1,036 |
| func_advance | 6,774 | 6,774 | 0 |
| 合计 | 6,090,587 | 6,091,674 | +1,087 (+0.018%) |

本版没有性能提升，整体可视为基本持平。lab15 增加 0.289%，lab19 减少 0.141%；M2 的目标是建立后续 early restart、hit-under-miss 和多 MSHR 所需的明确状态与协议基线，因此按路线继续迭代。
