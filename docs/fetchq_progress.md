# Fetch Queue / 2-wide Exploration Notes

## Baseline before Fetch Queue

- Branch: `perf/fetchq-after-bpu-v1`
- Baseline commit: `4d15934` (`bpu v1 btb bht ras`)
- BPU version: v1, BTB + 2-bit BHT + RAS
- Scope rule: only commit intentional changes under `IP/myCPU`; existing dirty files `cache.v`, `core_Cache_wrap.v`, `sram_axi_bridge_2x1.v`, and `tlb.v` are treated as external worktree state.

### Functional simulation

Command:

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=10000000
```

Result: pass. All selected functional tests reached end PC after a forced Verilator rebuild.

### Performance simulation

Command:

```sh
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000
```

Results:

| 性能测试 | Score | Cycle | Instruction | IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 45045 | 16037371 | 5362153 | 0.334354 |
| CoreMark/MHz | 1.692219 | 10246778 | 3499221 | 0.341495 |

### Vivado implementation

Command: full `synth_1` reset and `impl_1 -to_step write_bitstream` in `fpga/nscscc-team/run_vivado`, with incremental mode disabled.

Result: pass. Bitstream generated successfully.

Timing:

- WNS: `0.665 ns`
- WHS: `0.050 ns`

### Linux boot

Difftest-enabled Linux run:

- Command used `--run linux --output-uart-info` with `-DDIFFTEST_EN`.
- Linux reached kernel boot logs and Mount-cache initialization.
- Difftest stopped at `pc=0xa03415d8` with `llbctl` mismatch:
  - DUT `LLBCTL=0x00000001`, `cpu.ll_bit=1`
  - NEMU `LLBCTL=0x00000000`, `cpu.ll_bit=0`

Non-Difftest Linux run:

- Command used `--run linux --disable-trace-comp --output-uart-info` without `-DDIFFTEST_EN`.
- Linux progressed past the Difftest stop point to IPMI driver probing.
- The 300 second wall-clock timeout stopped the run before userspace; no design error was reported before timeout.

Known baseline issue: Linux Difftest is not a clean acceptance gate on this baseline because of the LLbit/LLBCTL mismatch. For Fetch Queue work, functional and performance Difftest remain required, and Linux boot should be checked without mixing this baseline LLbit issue into frontend queue changes.

## Stage 1: Fetch Queue after BPU v1

- Base commit: `4d15934` (`bpu v1 btb bht ras`)
- Branch: `perf/fetchq-after-bpu-v1`
- Implementation scope:
  - `if_stage.sv`: add a 4-entry Fetch Queue between ICache return and ID input.
  - `mycpu_bus_types.svh`: add `br_pred_btb_hit` to the IF-to-ID payload.
  - `mycpu_core_sram.sv`: add Fetch Queue performance counters.
  - `mycpu_profile.vh`: expand `perf_debug_bus` to 22 32-bit counters.
- New document: `docs/fetchq_progress.md`

### Design notes

The queue stores one `fs_to_ds_bus_t` per entry and still sends at most one instruction per cycle to ID. ID backpressure pops only when `ds_allowin` is high. New fetch requests are stopped when the queue has no free entry after accounting for a possible pop and an outstanding ICache response.

The queue is cleared on the existing frontend cancel path. Branch mispredict, exception, ERTN, IBAR, and CACOP redirects are already merged into `fetch_ctrl.cancel_req` / redirect control before IF. If a request was already issued before cancel, the old response is marked stale and is dropped instead of being pushed into the queue.

The Fetch Queue entry stores `br_pred_taken`, `br_pred_target`, and `br_pred_btb_hit`. It does not store a BHT index because the current BPU v1 update path re-indexes BTB/BHT from the EX-stage branch PC.

There is no run-time disable parameter in this first implementation. The clear fallback is the baseline commit `4d15934` on this branch before the Fetch Queue commit.

### Added counters

New counters:

- `fetchq_push_count`
- `fetchq_pop_count`
- `fetchq_full_cycle`
- `fetchq_empty_cycle`
- `fetchq_flush_count`
- `fetchq_old_resp_drop_count`

Enable `MYCPU_ENABLE_PERF_COUNTER` and read `perf_debug_bus` as 32-bit slices. The lower 16 existing counters keep their old positions; the six Fetch Queue counters are appended above them:

| Bits | Counter |
| ---: | --- |
| `[31:0]` | `cycle` |
| `[63:32]` | `commit` |
| `[95:64]` | `if_wait_data` |
| `[127:96]` | `if_backpressure` |
| `[159:128]` | `id_stall_total` |
| `[191:160]` | `id_stall_load_use` |
| `[223:192]` | `id_stall_ex_forward` |
| `[255:224]` | `id_stall_csr` |
| `[287:256]` | `id_stall_tlb` |
| `[319:288]` | `ex_wait_addr_ok` |
| `[351:320]` | `ex_wait_md` |
| `[383:352]` | `mem_wait_data_ok` |
| `[415:384]` | `branch_flush` |
| `[447:416]` | `wb_redirect` |
| `[479:448]` | `inst_req_fire` |
| `[511:480]` | `data_req_fire` |
| `[543:512]` | `fetchq_push` |
| `[575:544]` | `fetchq_pop` |
| `[607:576]` | `fetchq_full_cycle` |
| `[639:608]` | `fetchq_empty_cycle` |
| `[671:640]` | `fetchq_flush` |
| `[703:672]` | `fetchq_old_resp_drop` |

### Functional simulation

Command:

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=10000000
```

Result: pass. The selected function tests, including exception/TLB/CACOP-related labs, reached end PC with Difftest enabled.

### Performance simulation

Command:

```sh
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000
```

Results:

| 性能测试 | Version | Score | Cycle | Instruction | IPC | Delta vs v1 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Dhrystone | v1 baseline | 45045 | 16037371 | 5362153 | 0.334354 | - |
| Dhrystone | Fetch Queue | 43725 | 16032557 | 5362002 | 0.334445 | score -2.93%, cycle -0.03%, IPC +0.03% |
| CoreMark/MHz | v1 baseline | 1.692219 | 10246778 | 3499221 | 0.341495 | - |
| CoreMark/MHz | Fetch Queue | 1.667450 | 10255762 | 3499530 | 0.341226 | score -1.46%, cycle +0.09%, IPC -0.08% |

The Fetch Queue version passes performance Difftest. It does not show a 性能测试速度 improvement over BPU v1. Dhrystone cycle/IPC are almost unchanged while its score drops, so this stage should be treated as frontend decoupling infrastructure rather than a performance win.

### Vivado implementation

Command: reset `synth_1` and `impl_1`, then run `impl_1 -to_step write_bitstream` in `fpga/nscscc-team/run_vivado`.

Result: pass. Bitstream generated at `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`.

Timing summary:

- WNS: `0.164 ns`
- TNS: `0.000 ns`
- WHS: `0.050 ns`
- THS: `0.000 ns`
- CPU clock constraint: `60.000 MHz`

### Linux boot

Command:

```sh
./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info
make -B testbench VFLAGS='--top-module simu_top -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 300s make soft run TIME_LIMIT=500000000
```

Result: the run timed out at 300 seconds, but Linux printed kernel boot logs without a design error before timeout. The log progressed through UART, CPU/cache probing, memory setup, Mount-cache, devtmpfs, NETLINK/PF_ROUTE, PPS, clocksource switch, FS-Cache, PF_INET setup, and TCP/UDP/UNIX protocol initialization.

### Current judgment

Fetch Queue v1 is functionally correct and timing-clean, but it does not improve Dhrystone/CoreMark. The likely reason is that this frontend still has only one outstanding ICache request and ID remains single-issue, so the queue mainly absorbs short ID backpressure instead of increasing steady-state supply.

Next minimal stage should be conservative dual-issue opportunity counters near the Fetch Queue / ID input. Do not implement real dual issue yet. First count adjacent dynamic instruction pairs, classify block reasons, and decide whether dual issue, frontend supply, DCache/memory, or Fmax is the next real bottleneck.

## Stage 2: Conservative dual-issue opportunity counters

- Base commit: `ba01645` (`perf: add fetch queue after BPU v1 frontend`)
- Branch: `perf/fetchq-after-bpu-v1`
- Implementation scope:
  - `id_stage.sv`: observe adjacent accepted instructions near the Fetch Queue -> ID boundary and classify conservative dual-issue blockers.
  - `mycpu_core_sram.sv`: add pair counters and append them to `perf_debug_bus`.
  - `mycpu_profile.vh`: expand `perf_debug_bus` to 33 32-bit counters.
  - `docs/fetchq_progress.md`: record the counter definitions, bit mapping, and validation results.

### Statistic placement

The pair observer is in ID under `MYCPU_ENABLE_PERF_COUNTER`. It records the previous instruction accepted from `fs_to_ds_bus`, then compares it with the next instruction accepted by ID:

```text
pair_accept = fs_to_ds_valid && ds_allowin && !ds_flush_req
pair_event  = pair_accept && pair_prev_valid
```

This counts adjacent dynamic instructions after frontend flush gating. It is intentionally observability-only: it does not make ID, EX, MEM, WB, Difftest, or commit wider. On reset or ID flush the saved previous slot is cleared, so wrong-path queue contents do not become counted pairs.

This placement avoids a wider Fetch Queue data-path change just to observe the next entry. The limitation is that it samples adjacent instructions accepted by ID, not every pair that may temporarily coexist in the queue, and it does not count instructions that are flushed before ID accepts them.

### Conservative legality rules

A pair is counted as `pair_dual_eligible` only if:

- slot0 is a simple integer ALU instruction;
- slot1 is a simple integer ALU instruction;
- slot0 and slot1 PCs are sequential;
- slot0 is not branch/jump;
- neither slot is load/store;
- neither slot is CSR/TLB/CACOP/IBAR/DBAR;
- neither slot is mul/div/mod;
- neither slot is syscall/break/ertn/idle/invalid/fetch-exception;
- there is no slot0 -> slot1 RAW;
- there is no WAW.

The simple ALU definition uses the existing decode result: `dec.alu`, excluding mul/div/mod, counter reads, CPUCFG, and invalid instructions.

If a pair has multiple blockers, only one blocking counter is incremented. The priority is:

```text
branch > exception_like > csr_tlb > mem > muldiv > raw > waw > slot1_type > other
```

`branch` only checks slot0, matching the conservative rule that slot0 branch/jump prevents issuing slot1. A branch in slot1 is classified later as `slot1_type` unless a higher-priority blocker also applies. `other` currently covers cases such as non-sequential PCs or slot0 not being simple ALU after the higher-priority blockers are removed.

### Added counters

New pair counters:

- `pair_total`
- `pair_dual_eligible`
- `pair_block_by_raw`
- `pair_block_by_waw`
- `pair_block_by_branch`
- `pair_block_by_mem`
- `pair_block_by_csr_tlb`
- `pair_block_by_muldiv`
- `pair_block_by_exception_like`
- `pair_block_by_slot1_type`
- `pair_block_by_other`

Enable `MYCPU_ENABLE_PERF_COUNTER` and read `perf_debug_bus` as 32-bit slices. Stage 5 extends the bus to 38 counters by inserting branch and cache-miss counters before the existing flush/request/Fetch Queue/pair counters:

| Bits | Counter |
| ---: | --- |
| `[31:0]` | `cycle` |
| `[63:32]` | `commit` |
| `[95:64]` | `if_wait_data` |
| `[127:96]` | `if_backpressure` |
| `[159:128]` | `id_stall_total` |
| `[191:160]` | `id_stall_load_use` |
| `[223:192]` | `id_stall_ex_forward` |
| `[255:224]` | `id_stall_csr` |
| `[287:256]` | `id_stall_tlb` |
| `[319:288]` | `ex_wait_addr_ok` |
| `[351:320]` | `ex_wait_md` |
| `[383:352]` | `mem_wait_data_ok` |
| `[415:384]` | `branch_count` |
| `[447:416]` | `branch_mispredict_count` |
| `[479:448]` | `icache_miss` |
| `[511:480]` | `dcache_load_miss` |
| `[543:512]` | `dcache_store_miss` |
| `[575:544]` | `branch_flush` |
| `[607:576]` | `wb_redirect` |
| `[639:608]` | `inst_req_fire` |
| `[671:640]` | `data_req_fire` |
| `[703:672]` | `fetchq_push` |
| `[735:704]` | `fetchq_pop` |
| `[767:736]` | `fetchq_full_cycle` |
| `[799:768]` | `fetchq_empty_cycle` |
| `[831:800]` | `fetchq_flush` |
| `[863:832]` | `fetchq_old_resp_drop` |
| `[895:864]` | `pair_total` |
| `[927:896]` | `pair_dual_eligible` |
| `[959:928]` | `pair_block_by_raw` |
| `[991:960]` | `pair_block_by_waw` |
| `[1023:992]` | `pair_block_by_branch` |
| `[1055:1024]` | `pair_block_by_mem` |
| `[1087:1056]` | `pair_block_by_csr_tlb` |
| `[1119:1088]` | `pair_block_by_muldiv` |
| `[1151:1120]` | `pair_block_by_exception_like` |
| `[1183:1152]` | `pair_block_by_slot1_type` |
| `[1215:1184]` | `pair_block_by_other` |

In simulation, compile with `-DMYCPU_ENABLE_PERF_COUNTER` and pass `+MYCPU_DUMP_PERF` to print `MYCPU_PERF key=value` lines from a non-synthesizable final block. The default 性能测试 run keeps the macro off, so it proves no behavior regression but does not print pair-counter values. On FPGA, the same bus can be sampled through an ILA/debug probe.

### Functional simulation

Command:

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=10000000
```

Result: pass. The selected functional tests reached end PC with Difftest enabled.

The perf-counter configuration also compiles with:

```sh
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
```

Result: pass. Verilator reports non-fatal warnings from existing sources plus unused decode fields in the pair-observer decode instances.

### Performance simulation

Command:

```sh
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000
```

Results:

| 性能测试 | Version | Score | Cycle | Instruction | IPC | Delta vs Stage 1 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Dhrystone | Fetch Queue | 43725 | 16032557 | 5362002 | 0.334445 | - |
| Dhrystone | Pair counters | 43725 | 16032557 | 5362002 | 0.334445 | unchanged |
| CoreMark/MHz | Fetch Queue | 1.667450 | 10255762 | 3499530 | 0.341226 | - |
| CoreMark/MHz | Pair counters | 1.667450 | 10255762 | 3499530 | 0.341226 | unchanged |

This stage is observability-only under a disabled-by-default macro, so no 性能测试速度 improvement is expected in the default configuration.

### Linux boot

Command:

```sh
./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info
make -B testbench VFLAGS='--top-module simu_top -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 300s make soft run TIME_LIMIT=500000000
```

Result: the run timed out at 300 seconds, but Linux printed kernel boot logs without a design error before timeout. The log progressed through UART, CPU/cache probing, memory setup, RCU/devtmpfs, NETLINK/PF_ROUTE, PPS, clocksource switch, FS-Cache, PF_INET setup, and TCP/UDP protocol initialization.

### Vivado implementation

Command: reset `synth_1` and `impl_1`, then run `impl_1 -to_step write_bitstream` in `fpga/nscscc-team/run_vivado`. After implementation, run routed timing and utilization reports.

Result: pass. Bitstream generated at `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`.

Timing summary:

- WNS: `0.164 ns`
- TNS: `0.000 ns`
- WHS: `0.050 ns`
- THS: `0.000 ns`
- CPU clock WNS: `0.164 ns`
- CPU clock WHS: `0.052 ns`

All user specified timing constraints are met. The flow still reports existing implementation warnings around DDR/JTAG/debug IP, DSP multiplier pipelining, RAMB async-control checks, and cache TAGV high-fanout optimization. These are not introduced by the disabled-by-default pair counter logic.

### Initial judgment

This stage adds the counters needed to decide whether conservative dual issue is worth implementing, but the current default logs do not expose the pair values. Until those values are sampled from `perf_debug_bus`, the only proven conclusion is that the counter logic compiles and does not regress default functional or performance behavior.

The next minimal step is not full dual issue. It is either:

- sample `perf_debug_bus` through the existing FPGA/hierarchical debug path to get `pair_dual_eligible_rate` and blocker distribution; or
- write the Stage 3 2-wide fetch feasibility analysis, including ICache return width, PC alignment, branch-in-first-slot handling, exception handling, and whether Fetch Queue entries should remain single-instruction or become packets.

## Stage 3: 2-wide fetch feasibility analysis

Base commit: `26546d2 perf: add conservative dual-issue opportunity counters`.

This stage only analyzes whether the frontend can provide two adjacent instructions. It does not propose changing the backend to dual issue yet. ID still accepts one instruction per cycle, and WB/Difftest still commit one instruction per cycle.

### Current frontend facts

- The CPU instruction SRAM/cache interface is single-word: `inst_sram_addr[31:0]`, `inst_sram_rdata[31:0]`, one `addr_ok`, and one `data_ok`.
- IF currently keeps only one outstanding instruction request. `inst_req_pending` and `stale_fetch_pending` are 1-bit state, so the current control cannot naturally track multiple in-flight fetches.
- IF generates one PC, performs one BPU lookup, and builds one `fs_to_ds_bus_t` per returned instruction.
- `fs_to_ds_bus_t` is a single-instruction entry: one `pc`, one `inst`, one set of fetch-exception fields, and one set of branch-prediction metadata.
- Fetch Queue entries are single-instruction entries. Stage 1 pushes at most one entry on each ICache return and pops at most one entry into ID.
- ID has a single `fs_to_ds_valid` / `fs_to_ds_bus` input and therefore remains single-pop without a larger decode/pipeline redesign.

### Current ICache facts

The ICache line is 16 bytes:

- `core_Cache_wrap.v` uses `cache_inst_offset = cpu_inst_addr[3:0]`.
- The cache refill length is `8'h03`, meaning four 32-bit AXI beats.
- `cache.v` has four 32-bit data banks per way, selected by `rq_offset[3:2]`.

The current CPU-side hit return is still only 32 bits. Internally, the cache already reads all four banks for the selected index/way, but `rdata` selects exactly one bank:

```verilog
assign rdata = way1_hit ? way1_data_eff : way0_data_eff;
```

Therefore IF cannot currently receive two consecutive instructions without changing the CPU-side ICache wrapper/cache interface inside `IP/myCPU`.

### Alignment and cache-line boundary

LA32 instructions are 4 bytes and the existing IF already raises fetch ADEF when `nextpc[1:0] != 2'b00`.

For a 16-byte ICache line, two adjacent instructions at `pc` and `pc + 4` are in the same line only when `pc[3:2] != 2'b11`:

| `pc[3:2]` | slot0 offset | slot1 offset | Same ICache line |
| --- | ---: | ---: | --- |
| `2'b00` | 0 | 4 | yes |
| `2'b01` | 4 | 8 | yes |
| `2'b10` | 8 | 12 | yes |
| `2'b11` | 12 | next line offset 0 | no |

Checking only `pc[2]` is not enough. Offset 4 and offset 12 both have `pc[2] == 1`, but only offset 12 crosses the 16-byte line.

The first 2-wide fetch implementation should not support cross-line dual fetch. When `pc[3:2] == 2'b11`, it should push only slot0 and let the next normal fetch request handle `pc + 4`.

### Branch and prediction handling

The current BPU predicts only the instruction at `fs_pc`. There is no second same-cycle BPU lookup for `fs_pc + 4`.

The minimal correct policy is:

- push slot0 with the existing BPU metadata;
- if slot0 is predicted taken, do not push slot1;
- if slot0 is not predicted taken and slot1 is same-line, slot1 may be pushed as an independent Fetch Queue entry with conservative prediction metadata: `pred_taken = 0`, `pred_btb_hit = 0`, and fall-through target `pc + 8`;
- if slot1 later turns out to be a taken branch, the existing EX redirect/flush path will clear younger Fetch Queue entries and refetch from the correct target.

This policy preserves correctness but does not predict a branch in slot1 at fetch time. A later improvement could add a second BPU lookup, but that would increase predictor ports and update bookkeeping and should not be part of the first 2-wide fetch step.

### Fetch exception handling

If slot0 has a fetch exception, only slot0 should be pushed. Slot1 must not be pushed behind a known older exception.

For the first same-line-only implementation, slot1 is on the same 16-byte cache line as slot0 and therefore cannot cross a page boundary. The page-boundary case `pc[11:0] == 12'hffc` also has `pc[3:2] == 2'b11`, so it is already handled by single-fetch fallback. If slot0 translation fails, slot1 should not be generated. If slot0 translation succeeds and slot1 is same-line, slot1 can reuse the same translated cache line result for instruction delivery.

### Difftest and trace impact

Keeping Fetch Queue entries as one instruction and keeping ID/WB single issue means architectural commit order does not change. Difftest and trace should remain single-commit and should not require `CPU_2CMT` support for this stage.

The only externally visible timing change should be that the Fetch Queue can accumulate the next sequential instruction earlier on ICache hits. The commit stream remains identical.

### Fetch Queue entry shape

The first 2-wide fetch preparation should keep the existing single-instruction Fetch Queue entry. On a dual-word ICache return, IF can perform up to two queue pushes:

1. slot0 entry for `pc`;
2. optional slot1 entry for `pc + 4`.

This is simpler than packet entries because:

- ID already consumes one instruction;
- exception, flush, and branch metadata stay per instruction;
- Difftest and trace stay naturally single-commit;
- the existing queue can continue to pop one entry per cycle.

The queue must either have two free entries before accepting a two-slot return, or degrade to pushing only slot0 when only one entry is free. Pushing slot0 only is the lower-risk first implementation because it avoids adding backpressure to a response that has already returned.

### Minimal implementation plan

The smallest useful 2-wide fetch frontend change appears feasible within `IP/myCPU`, but it is not a one-file change:

1. Extend the CPU-side ICache path in `cache.v` / `core_Cache_wrap.v` to expose an optional adjacent same-line word, such as `inst_rdata1` plus `inst_rdata1_valid`.
2. Keep AXI refill, external SRAM-like ports, and configured IP unchanged. This only uses the existing 16-byte cache line already present inside `myCPU`.
3. In `if_stage.sv`, build two independent `fs_to_ds_bus_t` entries when the ICache return contains a same-line slot1.
4. Push slot1 only when slot0 has no fetch exception, slot0 is not predicted taken, the fetch does not cross the 16-byte line, and the Fetch Queue has space.
5. Keep one outstanding request at first. This improves hit-return bandwidth into the Fetch Queue but does not add miss concurrency.

### Current judgment

2-wide fetch preparation is possible without changing external IP or the testbench, but the current structure does not naturally provide two instructions today. The blocking points are the 32-bit CPU-side ICache return, single BPU lookup, single outstanding fetch request state, and one-entry-per-cycle Fetch Queue push logic.

The recommended next step is a narrow same-line 2-word ICache return plus Fetch Queue two-push path, still with ID single-pop. Full dual issue should wait until pair-counter values are sampled or until this frontend change shows that Fetch Queue empty cycles are still a meaningful bottleneck.

### Implementation update

This stage implements the narrow same-line 2-word frontend path described above, while keeping ID/WB single-issue and keeping all external interfaces unchanged.

- `cache.v` exposes an optional adjacent same-line ICache hit word through `rdata_next` and `rdata_next_valid`. It is valid only for ICache lookup hits with `rq_offset[3:2] != 2'b11`; refill/miss responses still behave as a single word.
- `core_Cache_wrap.v` passes the optional adjacent ICache word into `mycpu_core` and masks it during ICache CACOP responses. DCache ties the new cache ports off.
- `if_stage.sv` can push slot0 plus an optional slot1 as two independent Fetch Queue entries. Slot1 uses `pc + 4`, conservative not-taken prediction metadata, and a sequential override to skip refetching the already-queued word.
- Slot1 is deliberately conservative: it is pushed only when slot0 has no fetch exception, slot0 is not predicted taken, the queue has two free entries, the ICache says the next word is same-line valid, and both slot0/slot1 decode as simple ALU instructions. This avoids early prefetching of CSR/ERTN/TLB/cache/barrier/memory/branch/muldiv/exception-like instructions.
- `fetchq_push` performance accounting now counts pushed entries, so a two-entry push increments the counter by two.

No divider IP, debug interface, testbench, or files outside `IP/myCPU` were changed.

### Functional simulation

Command:

```sh
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=10000000
```

Result: pass. The selected functional tests reached end PC with Difftest enabled. Exception-heavy labs were rerun after tightening the slot1 safety policy and passed.

### Performance simulation

Command:

```sh
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000
```

Results:

| 性能测试 | Version | Score | Cycle | Instruction | IPC | Delta vs Stage 2 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Dhrystone | Pair counters | 43725 | 16032557 | 5362002 | 0.334445 | - |
| Dhrystone | 2-wide fetch prep | 45475 | 16029215 | 5366038 | 0.334766 | score +4.00%, cycles -0.02%, IPC +0.10% |
| CoreMark/MHz | Pair counters | 1.667450 | 10255762 | 3499530 | 0.341226 | - |
| CoreMark/MHz | 2-wide fetch prep | 1.892728 | 10170340 | 3501088 | 0.344245 | score +13.51%, cycles -0.83%, IPC +0.88% |

The score deltas are larger than the raw cycle deltas, especially for Dhrystone. The stable architectural signal is that both 性能测试 cycles improved or stayed nearly flat, and CoreMark shows a measurable cycle/IPC gain.

### Linux boot

Command:

```sh
./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info
make -B testbench VFLAGS='--top-module simu_top -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 300s make soft run TIME_LIMIT=500000000
```

Result: the run timed out at 300 seconds, but Linux printed kernel boot logs without a design error before timeout. The log progressed through UART, CPU/cache probing, memory setup, RCU/devtmpfs, NETLINK/PF_ROUTE, PPS/clocksource/FS-Cache, PF_INET/TCP/UDP setup, and IPMI initialization.

### Vivado implementation

Command: opened the existing `fpga/nscscc-team/run_vivado/project/loongson.xpr`, reset `synth_1` and `impl_1`, then launched `impl_1 -to_step write_bitstream`. A temporary Tcl file under `/tmp` was used only to issue the reset/run commands.

Result: pass. Bitstream generated at `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`.

Timing summary:

- WNS: `0.841 ns`
- TNS: `0.000 ns`
- WHS: `0.051 ns`
- THS: `0.000 ns`
- Failing setup endpoints: `0`
- Failing hold endpoints: `0`

Placed utilization:

- Slice LUTs: `26782` / `133800` (`20.02%`)
- Slice Registers: `26129` / `269200` (`9.71%`)
- Block RAM Tile: `4.5` / `365` (`1.23%`)
- DSPs: `8` / `740` (`1.08%`)

All user specified timing constraints are met. The flow still reports existing implementation warnings around DDR/JTAG/debug IP, DSP multiplier pipelining, RAMB async-control checks, bus-skew reporting, and timing methodology. No new timing violation was introduced by this stage.

## Stage 4: dual-issue design checkpoint

Base commit: `146c628 perf: add conservative same-line two-word fetch`.

该阶段的早期计划已由实际实现与验证记录
[`docs/perf/dual_issue_v1_simple_alu.md`](perf/dual_issue_v1_simple_alu.md) 取代。

Conclusion: do not implement full dual issue yet. The only RTL path that stays inside the current constraints is an asymmetric, in-order, conservative design:

- slot0 keeps the existing full pipeline;
- slot1 starts as simple ALU only;
- Fetch Queue exposes two-entry peek and one-or-two pop;
- ID performs pair legality and hazard checks;
- external debug/Difftest remains one architectural commit per cycle;
- full two-commit, dual memory issue, predictor multi-porting, and external Difftest/testbench changes are explicitly out of scope.

The next implementation stage, if taken, should be limited to the Fetch Queue two-pop plus ID pair legality skeleton before adding a slot1 execute/writeback path.

## Stage 5: performance feedback and next direction

Base commit: `dba0288 docs: outline conservative dual-issue plan`.

This stage adds the missing measurement path before choosing the next RTL direction:

- branch count and branch mispredict count;
- ICache miss count;
- DCache load/store miss count;
- `+MYCPU_DUMP_PERF` simulation printing for `MYCPU_ENABLE_PERF_COUNTER` builds.

The print path is guarded by `MYCPU_ENABLE_PERF_COUNTER` and `ifndef SYNTHESIS`, so default synthesis/FPGA behavior is unchanged.

Command:

```sh
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
```

Result: pass with Difftest enabled.

Counter results:

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| cycle | 16016741 | 10148031 |
| commit | 6019786 | 3891560 |
| IPC | 0.375843 | 0.383479 |
| branch_count | 2012648 | 1260719 |
| branch_mispredict_count | 9461 | 15427 |
| branch_mispredict_rate | 0.47% | 1.22% |
| fetchq_empty_cycle | 138665 | 356792 |
| fetchq_empty_rate | 0.87% | 3.52% |
| fetchq_full_cycle | 5892550 | 3520017 |
| fetchq_full_rate | 36.79% | 34.69% |
| icache_miss | 2366 | 4981 |
| dcache_load_miss | 394 | 340 |
| dcache_store_miss | 1086 | 562 |
| mem_stall_cycle (`mem_wait_data_ok`) | 3955983 | 2363279 |
| mem_stall_rate | 24.70% | 23.29% |
| if_stall_cycle (`if_wait_data + if_backpressure`) | 3951027 | 2396759 |
| if_stall_rate | 24.67% | 23.62% |
| pair_total | 6013083 | 3878358 |
| pair_dual_eligible | 11313 | 64169 |
| pair_dual_eligible_rate | 0.19% | 1.65% |
| top pair blocker | memory / branch / RAW | memory / branch / RAW |

Pair blocker counts:

| Blocker | Dhrystone | CoreMark |
| --- | ---: | ---: |
| raw | 1974799 | 1203715 |
| waw | 0 | 0 |
| branch | 1997654 | 1242022 |
| mem | 2017238 | 1318032 |
| csr_tlb | 1286 | 1286 |
| muldiv | 1186 | 18169 |
| exception_like | 1 | 1 |
| slot1_type | 9606 | 30964 |
| other | 0 | 0 |

### Default verification

The default macro-off build was rerun after adding the counter ports and simulation-only dump path.

Functional simulation:

- command: `./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace`
- build: `make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'`
- run: `make soft run TIME_LIMIT=10000000`
- result: pass with Difftest enabled.

Default performance, macro off:

| 性能测试 | Score | Cycle | Instruction | IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 45475 Dhrystones/s | 16029215 | 5366038 | 0.334766 |
| CoreMark | 1.892728 CoreMark/MHz | 10170340 | 3501088 | 0.344245 |

These default results match Stage 3. The perf-counter build above is for diagnosis only and is not used as the macro-off performance comparison.

Linux system simulation:

- command: `./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info`
- build: `make -B testbench VFLAGS='--top-module simu_top -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'`
- run: `timeout 300s make soft run TIME_LIMIT=500000000`
- result: boot-progress pass. The 300 s window reached kernel logs through IPMI initialization (`ipmi_si: Unable to find any System Interface(s)`) and ended by timeout, with no early simulation error.

Vivado implementation:

- command: opened `fpga/nscscc-team/run_vivado/project/loongson.xpr`, reset `synth_1` and `impl_1`, then launched `impl_1 -to_step write_bitstream`.
- result: pass. Bitstream generated at `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit`.
- final timing: WNS `0.221 ns`, TNS `0.000 ns`, WHS `0.051 ns`, THS `0.000 ns`, setup failing endpoints `0`, hold failing endpoints `0`.
- timing summary: all user specified timing constraints are met.

### Judgment

Do not proceed to full dual issue next.

The conservative dual-issue opportunity rate is low: only `0.19%` on Dhrystone and `1.65%` on CoreMark. The main blockers are memory instructions, branches, and RAW dependencies. This means the current dynamic stream does not justify adding a second ALU, 4R register-file bandwidth, wider bypassing, and ordered slot1 writeback yet.

The frontend is not the primary bottleneck now. Fetch Queue empty cycles are low to moderate, while Fetch Queue full cycles are high, so the frontend often has instructions ready and is waiting for the backend. ICache miss counts are also small relative to instruction requests.

The strongest measured bottleneck is backend/memory dependence: `mem_wait_data_ok` is about `23%` to `25%` of cycles, and ID load-use stalls dominate `id_stall_total`. DCache miss counts are low, so this is more likely hit/handshake/load-use latency and memory-instruction density than raw cache miss rate.

Fmax is not the immediate limiter for this stage: the latest routed implementation met timing with WNS `0.221 ns` and WHS `0.051 ns`.

Recommended next direction: pause full dual issue and first split the memory/load-use bottleneck more precisely. The smallest useful next PR is a memory-stall breakdown counter set: load hit wait, load miss wait, store wait, CACOP wait, uncached wait, and load-use stall by producer stage. After that, optimize the dominant case, likely load-use forwarding/latency or DCache hit/handshake behavior.

If dual issue must continue anyway, the minimum safe next PR is only the Fetch Queue two-peek plus ID pair-legality skeleton. It should still forbid slot1 execution and should only prove that the control boundary can decide one-pop vs two-pop cleanly.

## 2026-07-18 前端与存储路线回写

M1 证明相邻字丢弃会产生重复取指，但 M2 无损入队在官方 20 项 CPU count 几何平均
回退 `-0.5892%`，已恢复原前端，不继续 line buffer 或跨 line。随后 M4 store
buffer 和 M7 gshare 的正式收益都落在噪声内并回退。完整阶段结论见
`docs/perf/frontend_memory_roadmap_completion.md`。当前 Fetch Queue 行为不再叠加
未经正式收益证明的改动。

## 2026-07-19 Cache 并发路线回写

最终 BHT CoreMark 重测为 5,021,689 cycles、IPC 0.491，FQ empty 2,263,514；其中
single-outstanding gap 84,415 cycles，占总周期 1.68%，old response drop 为
7,140/2,400,944 请求。该空间存在但不是 FQ empty 主因。两个 ICache outstanding
需要 bridge 内同 ID request FIFO 或真实子 ID；当前 bridge 文件有用户工作，未修改。
独立 line-fill 若不增加第二外部请求会重新进入已正式回退的相邻供给路线，因此 M5 未
留下半版本。详见 `docs/perf/icache_request_concurrency_v1.md`。
