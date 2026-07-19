# DCache secondary miss merge

## 策略

本版提供两个 same-line load waiter，作为 B 类实验特性由 `MYCPU_ENABLE_DCACHE_MISS_MERGE` 开启，默认关闭。当前 direct 样本没有观测到 cycle 收益，但该结构是未来乱序 load 合并的明确基础；默认关闭时不改变 M5 行为，也不更新 waiter 状态。

same-line store merge 不在本版实现。store、LL/SC、different-line miss、uncached/MMIO、CACOP 和 barrier 继续阻塞。

## Waiter 与响应

每个 waiter 保存 valid、generation、word/byte offset、load size、signed/unsigned、alive 和 response_sent。同一正在 refill 的 line 只复用现有 MSHR，不分配新 MSHR，也不发送新 refill AR：

- requested word 已在 received_mask 中时，使用 MSHR refill_data 的寄存值在下一周期响应；
- requested word 尚未返回时，等对应 beat 先写入 MSHR，再从寄存器路径响应；
- 两个 waiter 同时 ready 时按 slot0、slot1 顺序每周期响应一个；
- 任一 waiter 的 generation kill 只清除该 waiter，不取消 fill 或另一个 waiter；
- fill 完整后仍只安装一次 line。

响应仲裁优先级为 secondary waiter、different-set hit、原 miss early/final response。每种响应均使用独立 identity；仿真断言检查 merge 只发生在原 miss 已响应、MSHR valid、非 install 拍的同 line 普通 load，并检查无效 waiter不能响应。

## 统计与 Trace

结构化 Cache trace 对 waiter response 标记 `same_line_existing_miss=1` 和 `relation_to_previous=same-line`。仿真计数包含：

- duplicate load/accept 总数；
- same-word；
- returned-word 与 not-returned-word；
- same-line store 尝试周期；
- multiple-waiter；
- response、kill、waiter-full blocked。

## 验证与性能

开启定向测试覆盖：returned word0 立即转发；同拍把未返回 word1 放入第二 waiter；独立 kill 第二 waiter；重新合并 word1；beat1 到达后响应；剩余 fill 继续且不重复安装。默认关闭定向测试恢复 M5 的整行 tail 行为。两种配置均通过。

开关版本各自强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出，周期逐项一致：

| 测试 | M5/默认关闭 | M6/实验开启 |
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

本轮无可见性能提升，也无回退，因此按 B 类默认关闭保留并继续 M7。正式 nscscc_perf 20/20、板级、timing/resource 和 Linux 证据仍需最终门禁补齐。
