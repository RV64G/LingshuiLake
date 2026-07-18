# slot1 普通 load 审计

日期：2026-07-18

## 前置条件检查

本轮基于 M4 回退后的最新默认版本。`slot1_load_actionable` 只在以下条件同时成立时
计数：当前 packet 连续、slot0 是可配对 simple ALU、slot1 是非 LL 普通 load、无
same-pair RAW/WAW、无在途依赖、无预测和提交后压。它不是所有“第二条看起来像 load”
的宽松计数。

| 程序 | 窗口周期 | slot1 load actionable | 占周期 |
| --- | ---: | ---: | ---: |
| Dhrystone | 58,928 | 101 | 0.17% |
| CoreMark | 5,011,599 | 40,962 | 0.82% |
| stream_copy | 134,767 | 3,713 | 2.76% |
| inner_product | 3,044,019 | 121 | <0.01% |
| lookup_table | 1,226,383 | 453 | 0.04% |
| fireye_D1 | 3,875,731 | 7,751 | 0.20% |

作为对照，宽松的前端 load 候选分别为
`802/62261/3710/101/18774/45082`。宽松候选不能直接转化为双发，因为还会被 slot0
类型、依赖、WAW、预测和顺序提交约束过滤。

## 实现成本审计

当前 attached slot1 metadata 只携带 simple ALU 结果。完整 slot1 load 需要新增独立
vaddr、load 类型、TLB/MAT/权限/ALE 异常、badv、MEM 请求状态、返回数据和 kill
generation；还要让 older slot0 正常提交而 slot1 精确异常，并支持 cached/uncached、
后续 slot0/slot1 前递和真实 debug1/Difftest index1。共享单 LSU 时，pair 还必须整体
保持顺序直到 slot1 请求完成。

这些不是可以用“先发请求、异常以后再补”的 prototype 安全省略的语义。宏
`MYCPU_DISABLE_SLOT1_LOAD_ISSUE` 只在真正实现完整行为时才应加入；本轮不留下恒定关闭
或请求生命周期不完整的 RTL。

## 决策

六项中只有 stream_copy 超过 1%，其余五项均低于 1%，且 CoreMark 也只有 0.82%。
slot1 load 不是当前跨程序最大的 actionable 机会，预期上界不足以覆盖上述精确异常、
LSU 排队和时序风险，因此 M5 的四项实施前置条件没有同时满足。

结论是数据否定本轮实现，不做默认行为，也不保留半成品 prototype。下一步进入 M6，
先补充普通单周期乘法的严格 actionable 统计，并与剩余真实 primary 在途依赖比较；
条件分支和 store 的严格机会在六项中几乎为 0，不按宽松前端候选数直接实现。
