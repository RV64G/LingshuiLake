# 窗口内前端/分支瓶颈拆分

## 范围

本轮只在 `MYCPU_ENABLE_PERF_COUNTER` / `MYCPU_DUMP_PERF` 下增加观测逻辑，默认宏关闭时不增加端口、寄存器和 `$display`。没有修改预测策略、取指策略、Cache 行为、除法 IP 或外部调试接口。

基线提交：

```text
2af6321 新增性能测试计时窗口 PMU
```

当前分支：

```text
perf/fetchq-after-bpu-v1
```

## Counter 语义和映射

| Counter | 含义 | RTL 来源 |
| --- | --- | --- |
| `win_branch_count` | 窗口内 EX 阶段有效分支数 | `exe_stage.sv: perf_branch_valid` |
| `win_branch_cond_count` | 条件分支数 | `exe_stage.sv: es_br_is_cond` |
| `win_branch_uncond_count` | 非条件分支数 | `exe_stage.sv: !es_br_is_cond` |
| `win_branch_call_count` | `bl` 调用类分支数 | `exe_stage.sv: es_br_is_call` |
| `win_branch_ret_count` | 返回类 `jirl r1` 数 | `exe_stage.sv: es_br_is_return` |
| `win_branch_jirl_count` | `jirl` 数 | `exe_stage.sv: es_inst_jirl` |
| `win_branch_mispredict_count` | 分支 flush 数 | `exe_stage.sv: perf_branch_mispredict` |
| `win_branch_mispredict_*` | 按分支类型拆分的误预测 | `exe_stage.sv` 类型位和 flush 同周期 |
| `win_branch_direction_wrong` | taken/not-taken 错 | `es_br_taken != es_br_pred_taken` |
| `win_branch_target_wrong` | taken 且预测 taken，但目标错 | `es_br_target != es_br_pred_target` |
| `win_branch_btb_miss_on_taken` | 实际 taken 且 IF 预测 BTB 未命中 | `br_pred_btb_hit` 从 IF 传到 EX |
| `win_branch_btb_hit_target_wrong` | BTB 命中但目标错 | `br_pred_btb_hit && target_wrong` |
| `win_branch_ras_wrong` | 返回分支目标错 | `es_br_is_return && target_wrong` |
| `win_branch_slot1_or_second_word_wrong` | 误预测分支位于 8B 第二个 word 的近似计数 | `es_pc[2] && perf_branch_mispredict` |
| `win_btb_lookup/hit/miss` | IF 接受取指时的 BTB 查找结果 | `if_stage.sv: inst_fetch_accept` 和 `bpu_pred_hit` |
| `win_bht_lookup/taken_pred/not_taken_pred` | BTB 命中条件分支时的 BHT 预测 | `if_stage.sv: bpu_pred_is_cond` |
| `win_ras_push/pop/empty_pop/overflow` | RAS 更新行为 | `if_stage.sv: bpu_update` |
| `win_fetchq_empty_by_*` | Fetch Queue empty 周期的优先级分类 | `mycpu_core_sram.sv` 窗口分类逻辑 |
| `win_inst_req_fire` | ICache 取指请求被接受 | `if_stage.sv: inst_req_fire` |
| `win_inst_addr_ok_wait` | 等待 `inst_sram_addr_ok` 周期 | `if_stage.sv` |
| `win_inst_data_ok_wait` | 等待 `inst_sram_data_ok` 周期 | `if_stage.sv` |
| `win_icache_hit_return` | 非 refill wait 的取指返回 | `mycpu_core_sram.sv: perf_inst_data_ok_valid && !perf_icache_refill_wait` |
| `win_icache_miss` | ICache miss 数 | 既有 `cache.v` perf 端口 |
| `win_icache_refill_wait_cycle` | ICache refill 等待周期 | `cache.v: perf_refill_wait` |
| `win_icache_old_resp_drop` | 旧取指响应被丢弃 | `if_stage.sv: fetchq_old_resp_drop` |
| `win_same_line_slot1_*` | 同 8B 取回第二条指令的推入/阻塞拆分 | `if_stage.sv` slot1 decode 和 push 条件 |

`win_fetchq_empty_by_*` 使用优先级分类：branch redirect、old response drop、ICache miss/refill、ICache data wait、cancel/refetch、no inst request、other。`other` 表示 Fetch Queue 为空，但当周期不属于前面这些可直接归因的事件，主要反映前端请求/返回节奏和队列消耗之间的空泡。

## 运行命令

宏关闭默认性能测试：

```sh
cd sims/verilator/run_prog
make -B testbench TRACE_COMP=y RUN_C=y RUN_FUNC=n EXTRA_VFLAGS='-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=200000000 > /tmp/frontend_branch_macrooff_run.log 2>&1
```

宏打开 PMU dump：

```sh
cd sims/verilator/run_prog
make -B testbench TRACE_COMP=y RUN_C=y RUN_FUNC=n EXTRA_VFLAGS='-DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF' > /tmp/frontend_branch_pmu_run.log 2>&1
```

## 默认性能测试结果

| 性能测试 | Score | Cycle | Instruction | IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 45475 | 16029215 | 5366038 | 0.334766 |
| CoreMark/MHz | 1.892728 | 10170340 | 3501088 | 0.344245 |

这组是宏关闭默认结果，用于确认本轮观测逻辑不改变默认行为。

## 窗口摘要

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_cycle` | 1865 | 521948 |
| `win_commit` | 503 | 275329 |
| `win_ipc` | 0.269 | 0.527 |
| `win_branch_count` | 122 | 55681 |
| `win_branch_mispredict_count` | 58 | 8949 |
| `win_branch_mispredict_rate` | 47.541% | 16.072% |
| `win_fetchq_empty_cycle` | 1293 | 235418 |
| `win_fetchq_empty_rate` | 69.330% | 45.104% |
| `win_icache_miss` | 71 | 1424 |
| `win_icache_refill_wait_cycle` | 652 | 12828 |
| `win_mem_wait_data_ok` | 120 | 1015 |
| `win_pair_dual_eligible_rate` | 11.515% | 18.589% |

Dhrystone 的窗口很短，冷启动和函数边界影响很大。CoreMark 窗口更适合作为下一步微结构判断依据。

## 分支拆分

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_branch_cond_count` | 89 | 51443 |
| `win_branch_uncond_count` | 33 | 4238 |
| `win_branch_call_count` | 21 | 241 |
| `win_branch_ret_count` | 11 | 241 |
| `win_branch_jirl_count` | 11 | 241 |
| `win_branch_mispredict_cond` | 30 | 7567 |
| `win_branch_mispredict_uncond` | 28 | 1382 |
| `win_branch_mispredict_call` | 20 | 117 |
| `win_branch_mispredict_ret` | 7 | 103 |
| `win_branch_mispredict_jirl` | 7 | 103 |
| `win_branch_direction_wrong` | 58 | 8948 |
| `win_branch_target_wrong` | 0 | 1 |
| `win_branch_btb_miss_on_taken` | 54 | 5062 |
| `win_branch_btb_hit_target_wrong` | 0 | 1 |
| `win_branch_ras_wrong` | 0 | 1 |
| `win_branch_slot1_or_second_word_wrong` | 44 | 3693 |

CoreMark 的误预测几乎全部是方向错，目标错只有 1 次。按类型看，条件分支贡献 `7567/8949 = 84.56%` 的误预测；按原因看，taken 分支 BTB 未命中贡献 `5062/8949 = 56.57%`，说明当前最大分支问题不是 RAS，也不是 BTB 命中后的目标错误，而是 taken 分支没有足够早拿到有效目标/预测。

## BTB/BHT/RAS

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_btb_lookup` | 508 | 248864 |
| `win_btb_hit` | 48 | 46039 |
| `win_btb_miss` | 460 | 202825 |
| `win_btb_hit_rate` | 9.449% | 18.500% |
| `win_bht_lookup` | 42 | 43180 |
| `win_bht_taken_pred` | 37 | 15729 |
| `win_bht_not_taken_pred` | 5 | 27451 |
| `win_ras_push` | 17 | 238 |
| `win_ras_pop` | 11 | 241 |
| `win_ras_empty_pop` | 0 | 0 |
| `win_ras_overflow` | 4 | 3 |

CoreMark 的 BTB hit rate 只有 `18.50%`。BHT 只在 BTB 命中条件分支时被有效使用，因此直接上更复杂的方向预测器会被 BTB 覆盖率限制。RAS empty pop 为 0，RAS wrong 为 1，当前不是主瓶颈。

## Fetch Queue Empty 拆分

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_fetchq_empty_by_icache_wait` | 702 | 14104 |
| `win_fetchq_empty_by_icache_miss` | 64 | 1215 |
| `win_fetchq_empty_by_branch_redirect` | 33 | 368 |
| `win_fetchq_empty_by_old_resp_drop` | 13 | 112 |
| `win_fetchq_empty_by_no_inst_req` | 0 | 0 |
| `win_fetchq_empty_by_if_cancel_or_refetch` | 0 | 0 |
| `win_fetchq_empty_by_other` | 481 | 219619 |

CoreMark 的 `fetchq_empty` 最大来源是 `other`，占 `219619/235418 = 93.29%`。这不是 ICache refill 本身直接占满：`icache_wait + icache_miss` 合计约占 `6.51%`。当前更像是前端取回粒度、预测 flush 后重新填队列、以及一拍一请求/一拍一返回节奏叠加造成的供给空泡。

## ICache/IF 请求路径

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_inst_req_fire` | 508 | 248864 |
| `win_inst_addr_ok_wait` | 0 | 0 |
| `win_inst_data_ok_wait` | 795 | 15683 |
| `win_icache_hit_return` | 437 | 247042 |
| `win_icache_miss` | 71 | 1424 |
| `win_icache_refill_wait_cycle` | 652 | 12828 |
| `win_icache_old_resp_drop` | 13 | 510 |

IF 请求地址握手没有等待，瓶颈不在 `addr_ok`。ICache miss 和 refill 有影响，但不是 CoreMark `fetchq_empty` 的第一来源。

## Same-line Slot1 分布

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `win_same_line_slot1_valid` | 327 | 185197 |
| `win_same_line_slot1_pushed` | 45 | 38901 |
| `win_same_line_slot1_blocked_by_queue_space` | 2 | 27 |
| `win_same_line_slot1_blocked_by_pred_taken` | 36 | 11836 |
| `win_same_line_slot1_blocked_by_not_simple` | 244 | 134433 |
| `win_same_line_slot1_blocked_by_line_cross` | 169 | 63157 |
| `win_same_line_slot1_blocked_by_exception` | 0 | 0 |

CoreMark 同行第二条候选中，真正推入 `38901/185197 = 21.01%`；最大阻塞是第二条不属于当前允许的 simple 指令，`134433/185197 = 72.59%`。跨 8B 行无法直接拿第二条的情况也多，`63157` 次。这说明只靠当前保守 same-line two-word fetch，slot1 供给空间有限。

## CoreMark 判断

1. 分支主问题：条件分支误预测是大头，且几乎都是方向错；但 `BTB miss on taken` 又覆盖了超过一半误预测，说明 BTB 覆盖率限制了方向预测器发挥。
2. Fetch Queue empty 主问题：当前分类中 `other` 是最大项，不是 ICache refill 直接等待。下一步需要把 `other` 再拆成“请求节奏空拍、flush 后首包延迟、队列被消费空、ID 允许但无可 pop”等更细事件。
3. BTB：优先级高。CoreMark 窗口 BTB hit rate 只有 `18.50%`，且 taken BTB miss 是主要误预测来源。
4. BHT/GShare：GShare 可以改善条件分支方向判断，但如果 BTB miss 时没有目标，直接替换 BHT 收益会受限。应在 BTB 覆盖率或 BTB miss 行为改善后再做。
5. Tournament：不作为最小下一步。它需要并行预测器和 selector，复杂度高，且会被当前 BTB 覆盖率问题限制。
6. RAS：暂不优化。CoreMark `ras_wrong=1`、`ras_empty_pop=0`。
7. ICache：暂不作为第一优化。CoreMark `icache_refill_wait_cycle=12828`，约占窗口 `2.46%`。
8. Redirect：分支 redirect 空泡可见，但 `fetchq_empty_by_branch_redirect=368` 不是最大项；可在 BTB 之后再看 redirect recovery 延迟。
9. Dual issue：继续暂停完整双发。窗口内 `pair_dual_eligible_rate=18.589%`，但前端 empty 高、slot1 simple 限制强，先做前端/分支更稳。

下一版最小 PR 建议：先把 `fetchq_empty_by_other` 继续拆细，同时审计 BTB 覆盖率和 taken 分支 BTB miss 的来源；如果要做 RTL 优化，优先考虑 BTB 覆盖/更新路径的小步改动，而不是 GShare、Tournament 或完整双发。

## 验证状态

已完成：

- `git diff --check` 通过；
- macro-off Verilator build 通过；
- Dhrystone/CoreMark macro-off + Difftest 跑到 test end，没有 `MYCPU_PERF` 输出；
- macro-on Verilator build 通过；
- Dhrystone/CoreMark macro-on + `+MYCPU_DUMP_PERF` 跑到 test end，日志显示 Difftest enabled，并输出新增窗口 counter。
- 功能测试全量 direct Difftest；
- Linux boot-progress no-Difftest；
- Vivado synth/impl/write_bitstream 完成，`soc_top.bit` 已生成。

Vivado timing 说明：

- 常规 `write_bitstream` 成功，生成 `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`；
- 常规实现的 `timing_summary.rpt` 曾显示 setup 未满足：WNS `-0.749ns`，TNS `-16.085ns`，55 个 setup failing endpoints，WHS `0.061ns`；
- 最差路径是 `btn_key_row[2]` 输入到 `u_confreg/btn_key_r_reg[6]`，属于 confreg/板级按键输入路径，不在本轮只改 `IP/myCPU` 的范围内；
- 未修改 confreg、约束文件或外部板级接口，随后仅用 Vivado 实现 directive 重跑 `impl_1 -to_step write_bitstream`；
- 重跑生成的 `timing_summary_retry.rpt` 显示所有用户时序约束满足：WNS `0.088ns`，TNS `0.000ns`，0 个 setup failing endpoints，WHS `0.041ns`，THS `0.000ns`。
