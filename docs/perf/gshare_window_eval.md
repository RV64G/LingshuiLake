# gshare window evaluation

Date: 2026-07-07

## Status

This document records an attempted first gshare integration on top of the
current `feat/dual-issue-gshare-roadmap` working tree.

There are two separate states:

1. Directly switching the selected direction predictor from BHT to gshare was
   tried and reverted.
2. Metadata-only gshare plumbing is kept: the RTL now carries and trains
   gshare metadata, but the selected `br_pred_taken` direction still comes from
   the existing BHT.

Therefore this is a structural refactor for the next gshare stage, not a
performance optimization yet.

## Failed direct-switch attempt

The attempted version replaced the 64-entry PC-indexed BHT direction table with:

| item | attempted value |
|---|---:|
| GHR width | 8 bits |
| PHT entries | 256 |
| PHT counter | 2-bit saturating counter |
| PHT initial state | tried `2'b10` weak-taken and `2'b01` weak-not-taken |
| index | `PC[9:2] xor GHR` |
| update point | EX branch resolve |
| GHR update | non-speculative, only when a conditional branch resolves |

BTB target prediction and RAS return prediction were left unchanged. Slot1
branches were still forbidden, so the backend still resolved at most one real
branch per issued instruction group.

## Verification result

The modified RTL built with Verilator, but failed the quick standalone
Dhrystone smoke:

| check | result |
|---|---|
| Verilator build | PASS |
| standalone Dhrystone | FAIL: did not naturally reach end PC within 240 seconds |

After reverting the gshare code, the same Dhrystone command passed again:

| metric | restored BHT result |
|---|---:|
| Dhrystone/s | `46104` |
| cycles | `16035149` |
| instructions | `5360124` |
| IPC | `0.334273` |

This makes the attempted gshare change unfit for default enablement.

The selected direction source was tried again after the metadata plumbing existed,
using an explicit `MYCPU_USE_GSHARE_DIRECTION` build option:

| variant | Verilator build | standalone Dhrystone |
|---|---|---|
| gshare direction, PHT initialized weak-taken `2'b10` | PASS | FAIL: did not reach end PC within 240 seconds |
| gshare direction, PHT initialized weak-not-taken `2'b01` | PASS | FAIL: did not reach end PC within 240 seconds |
| default BHT direction after reverting selection | PASS | PASS, reached end PC |

The restored default BHT result after the explicit gshare-direction experiments:

| metric | restored BHT result |
|---|---:|
| Dhrystone/s | `46104` |
| cycles | `16035149` |
| instructions | `5360124` |
| IPC | `0.334273` |

## Likely cause of direct-switch failure

The first attempt changed the direction predictor before building a robust
prediction metadata boundary. In this frontend, the single outstanding fetch
request means branch prediction for an instruction's successor is made when the
instruction returns and enters the fetch queue, not when that instruction's own
request is accepted.

For gshare, the design must make this boundary explicit:

1. the PHT index used for the actual prediction must be carried with the fetch
   queue entry;
2. EX must train the same PHT entry;
3. GHR update and redirect recovery must be defined against that exact
   prediction point;
4. wrong-path fetch queue entries must not update PHT/GHR.

The failed attempt did not prove those invariants strongly enough before
default-enabling gshare.

## Metadata-only plumbing kept

After reverting the failed direct-switch path, a conservative metadata-only path
was implemented:

| file | metadata-only change |
|---|---|
| `mycpu_bus_types.svh` | Adds `{gshare_idx, old_ghr, gshare_pred_taken}` metadata to IF->ID, ID->EX, and EX->IF update bundles. |
| `if_stage.sv` | Adds 8-bit GHR and 256-entry 2-bit PHT; computes `PC[9:2] xor GHR`; stores metadata in Fetch Queue entries; trains PHT/GHR on resolved conditional branches. |
| `id_stage.sv` | Passes gshare metadata from Fetch Queue entry into the EX branch bundle. |
| `exe_stage.sv` | Returns the metadata in `bpu_update` so IF trains the same PHT entry that was observed at prediction time. |

The selected direction prediction remains:

```text
br_pred_taken = BTB hit && (!is_cond || BHT counter predicts taken)
```

The gshare result is currently metadata only unless `MYCPU_USE_GSHARE_DIRECTION`
is explicitly defined for an experiment:

```text
br_gshare_pred_taken = PHT[PC[9:2] xor GHR][1]
```

This keeps architectural behavior and redirect decisions on the known-good BPU
v1 path while proving that the metadata/training boundary can compile and run.
The explicit direction-source macro is not a keepable default in the current
design.

## Metadata-only verification

| check | result |
|---|---|
| `git diff --check` | PASS, existing CRLF warning only for `mycpu_core_sram.sv` |
| Verilator build | PASS |
| standalone Dhrystone | PASS, reached end PC |
| official `nscscc_func` xsim | PASS, 58/58 functional test points, `----PASS!!!`, Vivado exited `2026-07-07 13:35:06` |
| nscscc-team `RUN_PERF_TEST` bit | PASS, bit generated from current working tree |
| nscscc-team routed timing | PASS, WNS `0.263 ns`, WHS `0.057 ns` |
| nscscc_perf VIO board run | PASS, 20/20 `correct_flag=1` |

Standalone Dhrystone result after metadata-only plumbing:

| metric | value |
|---|---:|
| Dhrystone/s | `46104` |
| cycles | `16035149` |
| instructions | `5360124` |
| IPC | `0.334273` |

The result matches the restored BHT behavior for this quick smoke, which is
expected because gshare is not yet selected as the frontend direction source.

The current nscscc-team performance bit was rebuilt on 2026-07-07 13:23:44:

| artifact | value |
|---|---|
| bitstream | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit` |
| probes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.ltx` |
| timing report | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/timing_summary_current_metadata_gshare.rpt` |
| WNS/WHS | `0.263 ns` / `0.057 ns` |
| timing status | all user specified timing constraints met |

The matching board VIO run finished on 2026-07-07 13:30:12. The output CSV is
`fpga/nscscc-team/run_vivado/project/perf_vio.csv`:

| # | benchmark | correct | SoC count | CPU count |
| ---: | --- | ---: | ---: | ---: |
| 1 | bitcount | 1 | `0072ded1` | `0044e2c3` |
| 2 | bubble_sort | 1 | `05e45216` | `0388f52d` |
| 3 | coremark | 1 | `095e7113` | `059f044f` |
| 4 | crc32 | 1 | `05530c3a` | `03317289` |
| 5 | dhrystone | 1 | `001fea6a` | `00131d5c` |
| 6 | quick_sort | 1 | `02e13f64` | `01ba4dfa` |
| 7 | select_sort | 1 | `0293cdd9` | `018bd876` |
| 8 | sha | 1 | `06604367` | `03d2f118` |
| 9 | stream_copy | 1 | `006b9249` | `00408180` |
| 10 | stringsearch | 1 | `0091f734` | `00459a9c` |
| 11 | fireye_A0 | 1 | `0274c596` | `01793a0c` |
| 12 | fireye_B2 | 1 | `00af11d6` | `0069015c` |
| 13 | fireye_C0 | 1 | `016b8127` | `00da10fc` |
| 14 | fireye_D1 | 1 | `03a7e8cc` | `02318214` |
| 15 | fireye_I2 | 1 | `0a069936` | `0603eb03` |
| 16 | inner_product | 1 | `13e365bd` | `0beecd62` |
| 17 | lookup_table | 1 | `03d077e2` | `0249d548` |
| 18 | loop_induction | 1 | `0d85ac91` | `081cf720` |
| 19 | my_memcmp | 1 | `04e80554` | `02f1929b` |
| 20 | minmax_sequence | 1 | `06e9d8df` | `0425dc63` |

Compared with the same dual-issue v1 RTL before metadata-only gshare plumbing,
the 20-item board result is effectively unchanged:

| comparison | SoC | CPU |
|---|---:|---:|
| geometric mean speedup | `1.000321x` | `1.000321x` |
| arithmetic average count change | `-0.031972%` | `-0.031963%` |

Compared with the `b40016c` baseline, the current working tree is still slower at
fixed board frequency:

| comparison | SoC | CPU |
|---|---:|---:|
| geometric mean speedup | `0.979891x` | `0.979758x` |
| arithmetic average count change | `+2.073670%` | `+2.087354%` |

For this nscscc-team board build, `chip/soc_demo/nscscc-team/xilinx_ip/clk_pll/clk_pll.xci`
requests `cpu_clk = 60 MHz`. The `91 MHz` value in `soc_config.vh` applies to
the simulation path where `SIMULATION && SIMU_USE_PLL==0` drives `clk_91m`.
Therefore current nscscc_perf VIO comparisons should be treated as fixed-60MHz
cycle/count comparisons unless the PLL frequency is intentionally changed and
all versions are rebuilt at the same target.

If frequency scaling is considered later, WNS should be used only as timing
margin evidence. A rough same-design estimate is:

```text
effective_time ~= count / Fmax
Fmax_upper_estimate ~= 1 / (target_period - WNS)
```

At the current 60MHz target, WNS `0.263 ns` on a `16.667 ns` period corresponds
to only about a 1.6% period margin. Cycle/count alone is not a universal
performance verdict if a later version also proves a higher frequency, but this
stage does not change PLL frequency. Under the current fixed-frequency policy,
the count regression versus `b40016c` remains a real performance regression.

## Speculative-history boundary attempts

Follow-up changes added a speculative-history boundary while keeping BHT as the
default selected direction source:

| file | change |
|---|---|
| `mycpu_bus_types.svh` | Adds `gshare_pred_valid` to IF->ID, ID->EX, and EX->IF metadata. |
| `if_stage.sv` | Speculatively shifts GHR for BTB-hit conditional predictions; restores to `{old_ghr, actual}` on redirect or direction mismatch; appends actual outcome for conditional branches that had no speculative prediction; latches the IF instruction's prediction so the Fetch Queue metadata and actual successor request use the same taken/target/gshare snapshot. |
| `id_stage.sv` | Passes the new valid bit with the existing gshare metadata. |
| `exe_stage.sv` | Returns the new valid bit in `bpu_update`. |

The first speculative-history version still failed the explicit gshare smoke:

| variant | Verilator build | standalone Dhrystone |
|---|---|---|
| default BHT direction | PASS | PASS, reached end PC |
| explicit `MYCPU_USE_GSHARE_DIRECTION` | PASS | FAIL, printed `Execution ends` but did not reach end PC before 240s timeout |

That failure exposed a second boundary bug: the branch metadata saved in the
Fetch Queue could come from one combinational gshare prediction, while the
successor request issued one or more cycles later could use a different gshare
prediction after an intervening BPU/GHR update. The IF prediction latch fixes
that by storing the current instruction's selected taken bit, target, PHT index,
old GHR, gshare direction, and BTB-hit bit at `inst_data_ok_valid`, then using
the latched values until the successor request is accepted.

Verification after adding the prediction latch:

| variant | Verilator build | standalone Dhrystone |
|---|---|---|
| default BHT direction | PASS | PASS, reached end PC |
| explicit `MYCPU_USE_GSHARE_DIRECTION` | PASS | PASS, reached end PC |

Default BHT standalone Dhrystone:

| metric | value |
|---|---:|
| Dhrystone/s | `46104` |
| cycles | `16035149` |
| instructions | `5360124` |
| IPC | `0.334273` |

Explicit gshare-direction standalone Dhrystone:

| metric | value |
|---|---:|
| Dhrystone/s | `45106` |
| cycles | `16035958` |
| instructions | `5357553` |
| IPC | `0.334096` |

Against default BHT on this standalone Dhrystone smoke, explicit gshare used
809 more cycles, about `+0.005%` at fixed frequency. This is effectively neutral
for the smoke test and not enough evidence to default-enable gshare.

Explicit gshare-direction standalone CoreMark was also checked with:

```text
make -B compile EXTRA_VFLAGS='-DMYCPU_USE_GSHARE_DIRECTION -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 240 make simulation_run_prog
```

| metric | explicit gshare value |
|---|---:|
| Iterations/Sec | `153.674984` |
| CoreMark/MHz | `1.536750` |
| cycles | `10310999` |
| instructions | `3496673` |
| IPC | `0.339121` |

Against the default-BHT CoreMark smoke below, explicit gshare used 6,951 more
cycles, about `+0.067%` at fixed frequency. The Verilator `output` binary was
rebuilt back to default BHT after this experiment.

The gshare PHT reset state was then made macro-controllable:

```text
MYCPU_GSHARE_INIT_WEAK_TAKEN
```

The default reset state remains weak-not-taken `2'b01`. Defining the macro
switches only the gshare PHT reset state to weak-taken `2'b10`; the selected
frontend direction still remains BHT unless `MYCPU_USE_GSHARE_DIRECTION` is
also defined.

Explicit gshare-direction with weak-taken PHT reset was checked with:

```text
make -B compile EXTRA_VFLAGS='-DMYCPU_USE_GSHARE_DIRECTION -DMYCPU_GSHARE_INIT_WEAK_TAKEN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 240 make simulation_run_prog RUN_SOFTWARE=dhrystone TRACE_COMP=n OUTPUT_UART_INFO=y SIMU_TRACE=n DUMP_FST=y
timeout 240 make simulation_run_prog RUN_SOFTWARE=coremark TRACE_COMP=n OUTPUT_UART_INFO=y SIMU_TRACE=n DUMP_FST=y
```

| benchmark | status | score | cycles | instructions | IPC |
|---|---|---:|---:|---:|---:|
| Dhrystone | PASS, reached end PC | `45025` Dhrystone/s | `16034791` | `5357745` | `0.334133` |
| CoreMark | PASS, correct operation, reached end PC | `1.536823` CoreMark/MHz | `10310624` | `3496578` | `0.339124` |

Weak-taken reset is slightly better than weak-not-taken reset in these two
standalone smokes, but it still does not beat default BHT on CoreMark. Against
the default-BHT CoreMark smoke below, weak-taken explicit gshare uses 6,576 more
cycles, about `+0.064%` at fixed frequency. Dhrystone is effectively neutral
and even has conflicting tiny signals: 358 fewer wrapper cycles than default
BHT, but lower benchmark-reported Dhrystone/s. This is not enough evidence to
default-enable gshare.

Default-BHT standalone CoreMark after the same prediction-latch change:

| metric | value |
|---|---:|
| Iterations/Sec | `154.898031` |
| CoreMark/MHz | `1.548980` |
| cycles | `10304048` |
| instructions | `3497989` |
| IPC | `0.339477` |

This matches the earlier dual-issue v1/CoreMark smoke result, as expected while
the default selected direction remains BHT.

After adding the `MYCPU_GSHARE_INIT_WEAK_TAKEN` experiment macro, the default
BHT build was rebuilt without `MYCPU_USE_GSHARE_DIRECTION` and without the
weak-taken macro. The quick smokes matched the earlier default-BHT results:

| benchmark | status | score | cycles | instructions | IPC |
|---|---|---:|---:|---:|---:|
| Dhrystone | PASS, reached end PC | `46104` Dhrystone/s | `16035149` | `5360124` | `0.334273` |
| CoreMark | PASS, correct operation, reached end PC | `1.548980` CoreMark/MHz | `10304048` | `3497989` | `0.339477` |

This confirms the macro is an experiment knob only; it does not change the
default BHT selected-direction behavior.

Current official `nscscc_func` recheck status:

| item | result |
|---|---|
| config preparation | temporarily switched `soc_config.vh` to `RUN_FUNC_TEST`, then restored it to the original `RUN_PERF_TEST` state |
| Vivado compile/elaborate | PASS, snapshot rebuilt on 2026-07-08 |
| xsim run | BLOCKED by simulator wrapper before entering the testbench: `ERROR: unexpected exception when evaluating tcl command` |
| nscscc-team `RUN_FUNC_TEST` bit | PASS, generated from the current prediction-latch working tree |
| routed timing | PASS, WNS `0.247 ns`, WHS `0.050 ns`, all user specified timing constraints met |
| VIO/JTAG board run | PASS, `num_data=3a00003a`, `led_rg0_OBUF=1`, `led_rg1_OBUF=1` |

The xsim failure happened before `simulate.log` emitted any functional-test
output. Direct `simulate.sh`, direct `xsim --runall`, and a temporary `run all`
Tcl script all stopped at the same xsim wrapper command. Treat this as a local
simulator-environment blocker. The board VIO run provides the current official
functional evidence for this working tree.

The current function-test artifacts are:

| artifact | value |
|---|---|
| bitstream | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit` |
| probes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.ltx` |
| timing report | `fpga/nscscc-team/run_vivado/project/timing_summary_current_func_latch.rpt` |
| VIO CSV | `fpga/nscscc-team/run_vivado/project/func_vio_current_latch.csv` |

Performance comparisons in this branch should continue to separate fixed
frequency and frequency-scaling arguments. At the current nscscc-team board
target, the PLL requests `cpu_clk = 60 MHz`, so same-bit A/B conclusions should
primarily use `nscscc_perf` CPU/SoC counts. A version with more cycles is not
universally slower if its WNS supports a higher validated frequency, but this
stage has not changed the PLL target. Until frequency is intentionally changed
and every compared version is rebuilt at the same policy, WNS is timing-margin
evidence rather than a replacement for fixed-frequency count comparisons.

The matching current-source `RUN_PERF_TEST` bit was rebuilt and run on board
after the prediction latch:

| item | result |
|---|---|
| bitstream | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`, generated `2026-07-08 17:30:33` |
| probes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.ltx`, generated `2026-07-08 17:30:34` |
| timing report | `fpga/nscscc-team/run_vivado/project/timing_summary_current_perf_latch.rpt` |
| routed timing | WNS `0.542 ns`, WHS `0.050 ns`, all user specified timing constraints met |
| VIO board run | PASS, 20/20 `correct_flag=1`, Vivado exited `2026-07-08 17:34:15` |
| VIO CSV | `fpga/nscscc-team/run_vivado/project/perf_vio_current_latch.csv` |

Current-source `nscscc_perf` board result:

| # | benchmark | correct | SoC count | CPU count |
| ---: | --- | ---: | ---: | ---: |
| 1 | bitcount | 1 | `0072df1c` | `0044e2ea` |
| 2 | bubble_sort | 1 | `05e55ff8` | `03899703` |
| 3 | coremark | 1 | `0959e9ef` | `059c4cf1` |
| 4 | crc32 | 1 | `0552ecd7` | `03315fcc` |
| 5 | dhrystone | 1 | `001feb69` | `00131e0d` |
| 6 | quick_sort | 1 | `02e0d88a` | `01ba1047` |
| 7 | select_sort | 1 | `02943b20` | `018c1a3d` |
| 8 | sha | 1 | `065e840a` | `03d1e3c0` |
| 9 | stream_copy | 1 | `006b8bd7` | `00407db1` |
| 10 | stringsearch | 1 | `0091dac4` | `00458e75` |
| 11 | fireye_A0 | 1 | `0276073f` | `0179fadb` |
| 12 | fireye_B2 | 1 | `00af02c2` | `0068f859` |
| 13 | fireye_C0 | 1 | `016b332a` | `00d9e237` |
| 14 | fireye_D1 | 1 | `03a97688` | `023270b8` |
| 15 | fireye_I2 | 1 | `0a069936` | `0603eb03` |
| 16 | inner_product | 1 | `13e0d4dd` | `0bed4330` |
| 17 | lookup_table | 1 | `03ccfbcf` | `0247bdea` |
| 18 | loop_induction | 1 | `0d85ac91` | `081cf720` |
| 19 | my_memcmp | 1 | `04e80554` | `02f1929b` |
| 20 | minmax_sequence | 1 | `06ebe54c` | `042716c1` |

At the fixed 60MHz board frequency, the prediction-latch working tree is
effectively unchanged from the 2026-07-07 metadata-only result:

| comparison | SoC | CPU |
|---|---:|---:|
| geometric mean speedup vs metadata-only | `1.000178x` | `1.000173x` |
| arithmetic average count improvement vs metadata-only | `+0.017710%` | `+0.017228%` |

Relative to `b40016c`, the current working tree still has a fixed-frequency
aggregate regression:

| comparison | SoC | CPU |
|---|---:|---:|
| geometric mean speedup vs `b40016c` | `0.980065x` | `0.979928x` |
| arithmetic average count improvement vs `b40016c` | `-2.055189%` | `-2.069350%` |

## Decision

Do not keep the failed direct-switch implementation. The default selected
direction remains BHT; gshare remains metadata/speculative-history plumbing plus
an explicit experiment macro.

Keep the default-BHT gshare plumbing as a structural step toward gshare if the
branch accepts non-performance structural commits. The metadata-only version
passed standalone Dhrystone, nscscc-team timing, and nscscc_perf board
correctness; the speculative-history plus prediction-latch follow-up has now
passed Verilator build, standalone Dhrystone, standalone CoreMark, nscscc-team
`RUN_FUNC_TEST` timing, nscscc_func board VIO, nscscc-team `RUN_PERF_TEST`
timing, and nscscc_perf board VIO 20/20. It is still not a performance
optimization at the current fixed board frequency, because the aggregate result
remains slower than `b40016c`.

The next gshare step is to run official `nscscc_func` first, then standalone
CoreMark and official `nscscc_perf` A/B. The standalone Dhrystone/CoreMark A/B
does not currently justify that expensive board path: explicit gshare is
correct on both smokes for both tested PHT reset states, but CoreMark is still
slower than default BHT. Only after a later gshare change shows a standalone
improvement or branch-counter evidence that targets a specific `nscscc_perf`
regression should `MYCPU_USE_GSHARE_DIRECTION` enter official board A/B or
become the default direction source.

## Required A/B before keeping gshare

Before any future gshare code is committed as an optimization, collect:

1. `nscscc_perf` 20-item board result against the current BPU v1 baseline;
2. branch window counters, especially direction wrong, BTB miss-on-taken, and
   fetch queue empty by branch redirect;
3. standalone Dhrystone and CoreMark;
4. Vivado WNS/WHS.

Keep gshare only if correctness passes and the aggregate result is positive or
the regression is explicitly accepted as a structural milestone.

## 2026-07-12 参数复测

在 WB attached replay 当前 RTL 上重新编译并直接选择 gshare 方向，8-bit/256 项、
weak-taken PHT 的 standalone Dhrystone 为 `16029897 cycles`；默认 BHT 的同一
版本为 `16029093 cycles`，因此仍慢 `804 cycles`。随后将 gshare 改为旧路线的
6-bit/64 项 PHT，仅作为编译宏实验；结果为 `16030260 cycles`，比 8-bit 版本再慢
`363 cycles`，比默认 BHT 慢 `1167 cycles`。两个版本均到达 test end，说明是性能
而不是 correctness 问题。

该参数实验已完全撤回，默认仍是 BHT。没有对当前 BHT 作正式 20 项上板 A/B 的
收益证据前，不把 gshare 方向选择设为默认；下一次 gshare 工作应先解决分支相关性
或 BTB 覆盖的具体证据，而不是继续扫表项数。

## 2026-07-13 正式上板 A/B

前述“下一步再做正式 20 项上板 A/B”的状态已在本节补完。实验没有修改源码，
而是在 Vivado fileset 中临时定义：

```text
MYCPU_USE_GSHARE_DIRECTION
MYCPU_GSHARE_INIT_WEAK_TAKEN
```

实验完成后已移除临时 define，强制重新综合并生成默认 BHT bitstream。当前工程和
板上最终下载的均为默认 BHT 版本。

### 正确性与时序

| 版本 | `nscscc_perf` | WNS | WHS | CPU WNS | CPU WHS | 频率 |
|---|---:|---:|---:|---:|---:|---:|
| gshare，8-bit GHR / 256-entry PHT / weak-taken | 20/20 | `0.118 ns` | `0.013 ns` | `0.118 ns` | `0.038 ns` | 60 MHz |
| 默认 BHT，重新完整实现 | 20/20，两次重复运行均通过 | `0.718 ns` | `0.053 ns` | `0.718 ns` | `0.060 ns` | 60 MHz |

两版均满足时序，但 gshare 明显压缩了 setup/hold 余量。

### 性能与重复性

同一个默认 BHT bitstream 连续运行两次，已经观察到以下板级采样波动：

| 对比 | SoC geometric speedup | CPU geometric speedup | SoC arithmetic change | CPU arithmetic change |
|---|---:|---:|---:|---:|
| BHT repeat / BHT first | `1.000261x` | `1.000253x` | `+0.02571%` | `+0.02487%` |

gshare 分别与两次 BHT 结果比较：

| 对比 | SoC geometric speedup | CPU geometric speedup | SoC arithmetic change | CPU arithmetic change |
|---|---:|---:|---:|---:|
| gshare / BHT first | `1.000003x` | `1.000167x` | `-0.00060%` | `+0.01586%` |
| gshare / BHT repeat | `0.999742x` | `0.999914x` | `-0.02635%` | `-0.00905%` |

gshare 在 20 项中有 9 项 count 改善，但其聚合结果夹在同一 BHT bitstream 的两次
运行结果之间，幅度没有超过约 `0.025%` 的实测重复运行波动。因此不能声称 gshare
带来性能提升。

### 最终决策

- 默认方向预测继续使用 BPU v1 的 BHT；
- gshare metadata、PHT、speculative GHR 与恢复边界保留为结构性实验能力；
- `MYCPU_USE_GSHARE_DIRECTION` 只作为显式实验宏，不进入默认配置；
- 不再通过扫描 GHR/PHT 尺寸继续当前路线，后续只有在分支计数器指出具体相关性
  问题时才重新评估；
- 当前 `perf_vio.csv` 对应第二次默认 BHT 运行，板上最终也是默认 BHT bitstream。

这满足本阶段“gshare 无收益则回退到 BPU v1、记录结果”的退出条件。

## 2026-07-18 M7 最新路线复测

前端和双发路线最新默认版本重新测得 CoreMark/fireye_D1 方向错误占误预测绝大多数，
因此没有扫参，只复测现有 8-bit/256 项 weak-taken gshare。六项固定延迟仿真几何平均
改善 `+0.3291%`，但 CoreMark 回退 `-0.7285%`。正式 20 项有效两遍均 20/20，CPU/
SoC count 几何平均只改善 `+0.0318%/+0.0036%`，低于自身波动；全设计 WNS/WHS
为 `+0.048/+0.028 ns`。默认继续使用 BHT，详见
`branch_redirect_reevaluation_m7.md`。
