# BTB / Fetch Queue 审计

## 范围

本轮只修改 `IP/myCPU` 内文件。默认可提交路径新增 BTB resolved/update、Fetch Queue `other`、slot1 not-simple 拆分计数器；这些计数器仍受 `MYCPU_ENABLE_PERF_COUNTER` / `MYCPU_DUMP_PERF` 控制。默认取指策略保持 conservative slot1 ALU-only，不改变除法 IP、Cache 容量、外部 Difftest/debug 接口或非 myCPU 工程文件。

另做了一个显式实验宏：

```text
MYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH
```

它允许同 8B line 的 slot1 load/store 入队。该实验能改善 CoreMark 前端空泡，但未通过全量功能 Difftest，因此没有作为默认行为启用。

基线提交：

```text
6c18260 新增窗口内前端分支瓶颈拆分
```

分支：

```text
perf/fetchq-after-bpu-v1
```

## 新增 Counter

| Counter | 含义 |
| --- | --- |
| `win_resolved_taken_btb_hit/miss` | EX resolved 的实际 taken 分支，按 IF 带来的 BTB hit 位拆分 |
| `win_resolved_cond/uncond/call/jirl/ret_*` | taken BTB hit/miss 按分支类型拆分；call/jirl/ret 是更细类型，会和 uncond 有交集 |
| `win_taken_btb_{hit,miss}_pc_bit2_*` | taken BTB hit/miss 按 `pc[2]` 拆分，观察同 8B 第二 word |
| `win_btb_update_*` | BTB update 的条件/非条件/call/jirl/ret、PC bit、替换类型拆分 |
| `win_btb_{hit,miss,update}_index_bucket_*` | BTB index 低 4 bit 桶，用于粗看冲突集中度 |
| `win_fetchq_empty_other_*` | 原 `fetchq_empty_by_other` 的来源拆分 |
| `win_slot1_not_simple_*` | slot1 因 not-simple 未入队时的指令类型拆分 |

## 默认审计结果

命令：

```sh
cd sims/verilator/run_prog
make -B testbench TRACE_COMP=y RUN_C=y RUN_FUNC=n EXTRA_VFLAGS='-DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
```

结果均到达 test end PC，日志显示 Difftest enabled。

| 性能测试 | Score | Cycle | Instruction | IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 53591 | 16016741 | 6019785 | 0.375843 |
| CoreMark/MHz | 1.915896 | 10148031 | 3891559 | 0.383479 |

CoreMark 窗口摘要：

| 项 | 数值 |
| --- | ---: |
| `win_cycle` | 521948 |
| `win_commit` | 275329 |
| `win_ipc_x1000` | 527 |
| `win_branch_mispredict_count` | 8949 |
| `win_fetchq_empty_cycle` | 235418 |
| `win_same_line_slot1_pushed` | 38901 |

## BTB 结论

CoreMark 窗口中 resolved taken branch 为 23578，其中 BTB hit 18516、BTB miss 5062，真实 taken 分支 BTB hit rate 为 78.5%。这说明此前 IF 侧 lookup 口径看到的低 hit rate 主要被大量顺序 fetch PC 稀释，真实 taken 分支的 BTB 覆盖率不是当前最差瓶颈。

BTB miss 来源：

| 类型 | taken | BTB hit | BTB miss |
| --- | ---: | ---: | ---: |
| 条件 taken | 19340 | 15659 | 3681 |
| 非条件 taken | 4238 | 2857 | 1381 |
| call | 241 | 124 | 117 |
| jirl | 241 | 139 | 102 |
| ret/RAS | 241 | 138 | 103 |

按主类看，条件 taken miss 占 3681 / 5062 = 72.7%，非条件 taken miss 占 27.3%。call/jirl/ret 是细分类，和非条件分支存在重叠。`pc[2]` 拆分为 miss bit2=0: 2622、bit2=1: 2440，没有显示明显的第二 word 特异性问题。

BTB update 分布：

| 项 | 数值 |
| --- | ---: |
| `win_btb_update_total` | 55681 |
| `win_btb_update_cond_taken` | 19340 |
| `win_btb_update_cond_not_taken` | 32103 |
| `win_btb_update_uncond` | 4238 |
| `win_btb_replace_valid_entry` | 55673 |
| `win_btb_replace_invalid_entry` | 8 |
| `win_btb_replace_same_tag` | 45661 |
| `win_btb_replace_different_tag` | 10012 |
| `win_btb_update_index_collision` | 10012 |

判断：BTB 仍有 10012 次不同 tag 覆盖，说明存在 index/capacity 冲突；但 45661 次是 same-tag rewrite，真实 taken hit rate 已到 78.5%。本轮不做 BTB 容量/替换策略修改，优先保留观测。

## Fetch Queue 结论

CoreMark 默认窗口中 `fetchq_empty_by_other` 主要来自队列刚被 ID 消耗空、下一条还没供应上：

| 来源 | 数值 |
| --- | ---: |
| `win_fetchq_empty_other_after_pop` | 200639 |
| `win_fetchq_empty_other_single_outstanding_gap` | 8948 |
| `win_fetchq_empty_other_after_redirect_gap` | 8720 |
| `win_fetchq_empty_other_unknown` | 1312 |

slot1 not-simple 拆分：

| 来源 | 数值 |
| --- | ---: |
| branch | 32580 |
| load | 38276 |
| store | 16068 |
| csr/tlb/cache/barrier/privileged | 0 |
| mul/div | 6360 |
| exception-like | 94 |
| other | 41055 |

判断：Fetch Queue `other` 的主因不是没有发请求，也不是 redirect gap，而是 ID 每周期消费、前端单 outstanding/单返回节奏无法持续填满队列。slot1 load/store 机会看起来很大，所以做了实验宏验证。

## 实验宏结果

`MYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH` 仍要求 slot0 是原 conservative ALU-only，slot1 禁止 branch、CSR、counter、TLB、cache、barrier、misc、privileged、exception、mul/div、cpucfg，只放宽 slot1 load/store/普通 ALU 入队。它不改变 ID/EX/MEM/WB 宽度，也不是双发射。

性能 A/B：

| CoreMark 窗口项 | 默认 | 实验宏 | 变化 |
| --- | ---: | ---: | ---: |
| CoreMark/MHz | 1.915896 | 2.019704 | +5.42% |
| `win_cycle` | 521948 | 495121 | -26827 |
| `win_ipc_x1000` | 527 | 556 | +29 |
| `win_branch_mispredict_count` | 8949 | 8949 | 0 |
| `win_fetchq_empty_cycle` | 235418 | 185479 | -49939 |
| `win_same_line_slot1_pushed` | 38901 | 55372 | +16471 |
| `win_fetchq_empty_other_after_pop` | 200639 | 150659 | -49980 |

功能 A/B：

| 配置 | 功能 Difftest |
| --- | --- |
| 默认 conservative slot1 ALU-only | 10/10 通过 |
| `MYCPU_ALLOW_SLOT1_LOAD_STORE_FETCH` | `func_lab19`、`func_advance` 出现 `t3(r15)` mismatch |

结论：这个方向能减少 Fetch Queue empty，但当前实现不够保守，不能作为默认优化提交。本轮只保留计数器和实验开关，后续若继续做，需要先定位 `func_lab19/func_advance` 下 slot1 load/store 入队与异常/TLB/非对齐场景的交互。

## 默认验证

功能测试：

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench TRACE_COMP=y RUN_FUNC=y RUN_C=n EXTRA_VFLAGS='-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=10000000
```

结果：10 个用例均到达 test end PC，10 次 Difftest enabled，10 次 `END by Syscall`，无 mismatch。

默认 macro-off 性能测试：

| 性能测试 | Score | Cycle | Instruction | IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 45475 | 16029215 | 5366038 | 0.334766 |
| CoreMark/MHz | 1.892728 | 10170340 | 3501088 | 0.344245 |

Linux no-Difftest boot-progress：

```sh
./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info
timeout 300s make soft run TIME_LIMIT=500000000
```

结果：进入 Linux 5.14 banner、内存初始化、NET PF_INET/PF_UNIX、`workingset` 初始化；日志无 Difftest enabled，无 kernel panic/mismatch，300 秒墙钟 timeout 停止。

Vivado：

```text
impl_1 -to_step write_bitstream
```

结果：`write_bitstream completed successfully`，`timing_summary_retry.rpt` 显示 WNS 0.088 ns、WHS 0.041 ns，所有用户指定 timing constraints 均满足。

`git diff --check`：无空白错误；`mycpu_core_sram.sv` 有 CRLF 转换提示。
