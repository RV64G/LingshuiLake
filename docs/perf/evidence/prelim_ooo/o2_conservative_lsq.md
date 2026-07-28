# O2 保守 LSQ 证据

## 实现边界

O2 增加 8-entry LSQ，用 ROB tag 跟踪在途 load/store。第一版只开放可静态证明安全
的 load：

- 仅 `RUN_PERF_TEST + MYCPU_DISABLE_TLB_MMU` 生效。
- 必须是普通 load，排除 store、LL/SC、CACOP。
- 有效地址由 ready base 与立即数形成，且必须落在 `0x1xxxxxxx` cached DDR。
- LSQ 中不能存在更老 store。
- MMIO、全 MMU/Linux、store 和系统指令继续只在 ROB 头发射。
- load completion 释放 LSQ 项；branch/global flush 按 ROB 年龄清理项。

因此该版本不会让未知 MAT/TLB 属性的 load 投机访问，也不会让 load 越过未决 store。

## 验证

PERF/no-MMU 整核 lint 通过。`ooo_window_tb` 新增 early-load 用例并输出
`OOO_WINDOW_TB PASS`，覆盖：

- cached load 越过尚未完成的更老 ALU 发射；
- load completion 后 LSQ count 从 1 降为 0；
- load 完成后仍不能越过更老 ALU 提交。

全 MMU direct Difftest 10/10 均到达 `END by Syscall`。十项 cycles 与 O1
逐项完全一致，证明 O2 的条件开关没有改变功能/Linux配置：

| 测试 | O1 cycles | O2 cycles |
| --- | ---: | ---: |
| func_lab3 | 1,131,791 | 1,131,791 |
| func_lab4 | 330,722 | 330,722 |
| func_lab6 | 481,706 | 481,706 |
| func_lab7 | 635,611 | 635,611 |
| func_lab8 | 637,504 | 637,504 |
| func_lab9 | 712,893 | 712,893 |
| func_lab14 | 735,367 | 735,367 |
| func_lab15 | 747,301 | 747,301 |
| func_lab19 | 750,944 | 750,944 |
| func_advance | 7,346 | 7,346 |

## 最终板测补充

前述 PERF/no-MMU 仿真限制不影响板上正式测量。最终时序收敛版将 IQ 缩到 4 项，
增加选择/读取流水级与一项 dispatch 弹性寄存；完整实现和门禁见
`o2_final_validation.md`。

70 MHz 性能位流连续两遍完成 20/20，平均 CPU count 为 134,670,507，相对同频
M0 回退 `16.433%`，且 20 个单项全部回退。功能测试 58/58、direct Difftest
10/10 和 Linux `/ #` 均通过。O2 因实际执行时间更长而不作为初赛提交点。
