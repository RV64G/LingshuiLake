# M0 提交级直接 Difftest

## 构建说明

框架 `614c047a1961ad505cb86755115d1dc28229b22a` 的
`sims/verilator/run_prog/Makefile` 默认只收集 `IP/myCPU/*.v`。本次未修改框架，
通过命令行 `VERILATOR_SRC` 显式加入生产用 `*.sv`，并指定
`--top-module simu_top`。testbench 以 `TRACE_COMP=y` 编译，运行时使用
`TRACE_COMP=n`，由 NEMU direct Difftest 检查提交状态。

## 结果

| 用例 | cycles | 结果 |
| --- | ---: | --- |
| func_lab3 | 1,113,486 | PASS |
| func_lab4 | 328,794 | PASS |
| func_lab6 | 478,443 | PASS |
| func_lab7 | 631,808 | PASS |
| func_lab8 | 633,420 | PASS |
| func_lab9 | 705,765 | PASS |
| func_lab14 | 722,342 | PASS |
| func_lab15 | 733,337 | PASS |
| func_lab19 | 736,418 | PASS |
| func_advance | 6,774 | PASS |

汇总：

- `Reached test end PC`：10/10；
- `Difftest enabled`：10/10；
- `END by Syscall`：10/10；
- `different at pc`、`Both Error`、寄存器 mismatch：0。

`func_lab14`、`func_lab15` 和 `func_lab19` 会主动覆盖非法指令、非对齐访问、
INVTLB 和 CACOP 等异常路径，NEMU 的对应诊断属于测试内容，最终均
`HIT GOOD TRAP` 并由 syscall 正常结束。
