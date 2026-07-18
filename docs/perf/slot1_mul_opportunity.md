# slot1 普通乘法机会审计

日期：2026-07-18

## 口径

M6 临时增加了仅仿真存在的 `opportunity_mul` 计数，统计
`mul.w/mulh.w/mulh.wu`，排除 div/mod。计数要求连续 packet、slot0 是可配对 simple
ALU、无 same-pair RAW/WAW、无在途依赖、无预测和提交后压，与 M5 load actionable
使用同一严格 issue context。计数采集完成后已撤回，不增加综合资源或调试接口。

## 结果

| 程序 | 宽松 frontend mul/div 候选 | 严格 slot1 mul 机会 | 占周期 |
| --- | ---: | ---: | ---: |
| Dhrystone | 301 | 0 | 0 |
| CoreMark | 30,557 | 0 | 0 |
| stream_copy | 0 | 0 | 0 |
| inner_product | 0 | 0 | 0 |
| lookup_table | 21,245 | 0 | 0 |
| fireye_D1 | 16,490 | 1,765 | 0.046% |

六项均按固定随机总线延迟运行到统一结束点；Dhrystone should-be、CoreMark CRC 和
四个代表项 PASS 均保持正确。宽松候选大多在 slot0 类型、依赖或顺序约束之前观察，
不能作为增加第二乘法结果通路和 DSP 的收益上界。

## M6 其他方向

当前 slot1 simple ALU 已覆盖普通单周期 ALU。严格 conditional branch 机会在六项中
为 `2/6/0/0/0/10`，unconditional branch 为 `0/0/0/0/16/0`，store 为
`399/939/0/1/10/3`；相对窗口均不足以支撑新增独立预测 metadata、redirect、精确
store 异常和 MMIO ordering。

M6 因此不开放乘法、branch 或 store，也不留下恒定关闭的半成品 RTL。下一步进入
M7：分支不是 slot1 类型扩展机会，但 CoreMark/fireye_D1 的现有 slot0 direction
错误和 redirect 恢复损失可能显著，需要按错误来源重新评估 BHT 与显式 gshare。
