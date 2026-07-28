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

## 性能测量限制

`RUN_PERF_TEST` direct Difftest 在 benchmark 前的 UART 写入即因地址别名口径不同停止：
DUT 使用 no-MMU `0xbfe001e2`，NEMU 折叠为 `0x1fe001e2`。关闭 Difftest 后，
testbench 又没有 syscall trap 退出；改用 syscall PC 作为终点的长仿真运行八分钟
仍未结束，已停止，不能记为性能结果。

O2 当前只有功能与调度定向证据，没有有效的性能 A/B。实际 cycles、频率和
`cycles/frequency` 必须在综合后用板上 20 项脚本测量。
