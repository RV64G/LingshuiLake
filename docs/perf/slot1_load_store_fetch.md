# 同线第二指令访存入队

## 范围

本轮只改 `IP/myCPU/if_stage.sv`。这不是双发射：ID/EX/MEM/WB 仍然单发，外部 Difftest/debug 接口不变，也不增加第二 ALU、4R regfile、双提交或写回队列。

基线提交：

```text
b40016c 审计BTB与取指队列空泡
```

分支：

```text
perf/fetchq-after-bpu-v1
```

## 失败复现

目标要求先复现上一阶段 `MYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH` 在 `func_lab19` / `func_advance` 的失败。当前代码上用正确 include 路径强制重编译后，未复现失败：

```sh
./configure.sh --run func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench TRACE_COMP=y RUN_FUNC=y RUN_C=n EXTRA_VFLAGS='-DMYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=10000000
```

结果：2/2 到达 test end PC，2 次 Difftest enabled，2 次 `END by Syscall`。

随后用同一实验宏重跑全量功能测试：

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench TRACE_COMP=y RUN_FUNC=y RUN_C=n EXTRA_VFLAGS='-DMYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=10000000
```

结果：10/10 到达 test end PC，10 次 Difftest enabled，10 次 `END by Syscall`。因此当前证据不支持“func_lab19 / func_advance 必然失败”；上一轮失败更像旧仿真二进制或错误配置污染。由于没有可复现 mismatch，本轮没有失败 PC / 失败指令 / mismatch 寄存器可记录。为后续定位保留了 `MYCPU_DEBUG_SLOT1_FETCH`，打开后会在每次 slot1 push 时打印 slot1 PC、inst、load/store/ALU 类型、cancel/redirect/slot0 exception/stale、Fetch Queue head/tail/count。

## 边界审计

原有 Fetch Queue push 边界保留：

| 边界 | 当前处理 |
| --- | --- |
| slot0 cancel / redirect | `fetchq_push0` 依赖 `inst_data_ok_valid && !fetch_ctrl.cancel_req` |
| slot0 取指异常 | `fetchq_push1` 依赖 `!slot0_fetch_ex` |
| stale response drop | `inst_data_ok_valid` 排除 `stale_fetch_pending` 和 `cancel_wait_data` |
| 只有一个空位 | `fetchq_push1` 依赖 `fetchq_has_two_slots` |
| slot1 push 后跳过 PC+4 | `seq_override_pending` 将下一次请求改为 `fs_pc + 8` |
| slot1 不 push | 顺序 next PC 仍为 `fs_pc + 4` |
| slot1 metadata | slot1 只允许同 8B line 且 slot0 无取指异常；slot1 entry 的预测 taken 固定 0，目标为 `pc+4` |

本轮没有发现需要改 flush/cancel/refetch 状态机的 bug。

## Decoder 收窄

上一阶段实验宏的风险是使用 `dec.load` / `dec.store` 这类粗分类：`dec.load` 包含 `ll.w`，`dec.store` 包含 `sc.w`。本轮改成显式白名单：

允许：

```text
普通 ALU
LD.B / LD.H / LD.W / LD.BU / LD.HU
ST.B / ST.H / ST.W
```

禁止：

```text
branch / jump / call / return / jirl
CSR / TLB / CACOP / IBAR / DBAR
ERTN / IDLE / SYSCALL / BREAK
RDCNT / CPUCFG
LL / SC / PRELD
mul / div
任何取指异常 entry
跨 cache line slot1
```

默认启用 load+store。A/B 用宏控制：

| 宏 | 行为 |
| --- | --- |
| `MYCPU_DISABLE_SLOT1_LOAD_FETCH` | 禁用 slot1 普通 load |
| `MYCPU_DISABLE_SLOT1_STORE_FETCH` | 禁用 slot1 普通 store |
| `MYCPU_DEBUG_SLOT1_FETCH` | 打印 slot1 push 调试信息 |

## A/B 性能

三组配置：

| 配置 | 编译宏 |
| --- | --- |
| A: ALU-only baseline | `MYCPU_DISABLE_SLOT1_LOAD_FETCH`，旧代码等价于无 store |
| B: load-only | 默认 load、禁 store 的等价配置 |
| C: load+store | 最终默认配置 |

macro-off Dhrystone/CoreMark：

| 配置 | Dhrystone | Dhrystone cycle | Dhrystone IPC | CoreMark/MHz | CoreMark cycle | CoreMark IPC |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A ALU-only | 45475 | 16029215 | 0.334766 | 1.892728 | 10170340 | 0.344245 |
| B load-only | 46339 | 16029055 | 0.334866 | 1.934775 | 10155755 | 0.344698 |
| C load+store | 47870 | 16028053 | 0.334929 | 1.993378 | 10138756 | 0.345313 |

CoreMark PMU window：

| 配置 | CoreMark/MHz | `win_cycle` | `win_ipc_x1000` | `win_fetchq_empty_cycle` | empty rate | `slot1_valid` | `slot1_pushed` | `slot1_not_simple` | branch miss | branch miss rate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A ALU-only | 1.915896 | 521948 | 527 | 235418 | 45.10% | 185197 | 38901 | 134433 | 8949 | 16.07% |
| B load-only | 1.959340 | 510375 | 539 | 220973 | 43.30% | 181421 | 44923 | 124627 | 8949 | 16.07% |
| C load+store | 2.019704 | 495121 | 556 | 185479 | 37.46% | 176439 | 55372 | 109141 | 8949 | 16.07% |

结论：load-only 已经有收益；load+store 在功能通过前提下进一步降低 fetchq empty，CoreMark/MHz 相比 ALU-only 提升 5.32%，相比 load-only 提升 3.03%。因此最终保留 load+store。

## 最终验证

功能测试：

```text
func_lab3/4/6/7/8/9/14/15/19/advance
```

结果：10/10 到达 test end PC，10 次 Difftest enabled，10 次 `END by Syscall`，无 mismatch。

Dhrystone/CoreMark：

| 测试 | 结果 |
| --- | ---: |
| Dhrystone | 47870 |
| Dhrystone cycle / IPC | 16028053 / 0.334929 |
| CoreMark/MHz | 1.993378 |
| CoreMark cycle / IPC | 10138756 / 0.345313 |

PMU dump：

| 项 | Dhrystone window | CoreMark window |
| --- | ---: | ---: |
| `win_cycle` | 1779 | 495121 |
| `win_ipc_x1000` | 282 | 556 |
| `win_fetchq_empty_cycle` | 1163 | 185479 |
| `win_same_line_slot1_valid` | 290 | 176439 |
| `win_same_line_slot1_pushed` | 94 | 55372 |
| `win_same_line_slot1_blocked_by_not_simple` | 158 | 109141 |
| `win_branch_mispredict_count` | 58 | 8949 |

Linux no-Difftest boot-progress：

```text
进入 Linux 5.14 banner、内存初始化、PF_INET/PF_UNIX、workingset、IPMI driver probing。
日志无 Difftest enabled，无 kernel panic / mismatch。
```

Vivado：

```text
write_bitstream completed successfully
WNS = 0.088 ns
WHS = 0.041 ns
All user specified timing constraints are met.
```

`git diff --check`：通过。

## 下一步

branch miss 计数没有变化，说明本轮优化主要减少 Fetch Queue empty，不解决方向预测；下一步应继续围绕条件分支方向预测或更精细的前端请求节奏做小步实验。
