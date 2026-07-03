# Memory stall breakdown counters

This checkpoint only adds observation logic under `MYCPU_ENABLE_PERF_COUNTER`.
The default macro-off build keeps the new ports, counters, and `MYCPU_DUMP_PERF`
printing removed by preprocessing.

## Counter groups

LSU request type counters are generated in `exe_stage.sv` when a data-side
request is accepted into the EX-to-MEM path:

| Counter | Source |
| --- | --- |
| `lsu_req_total` | `es_to_ms_valid && data_addr_handshake_needed` |
| `lsu_load_req` | accepted request and `data_load_active` |
| `lsu_store_req` | accepted request and `data_store_active && !cacop_valid` |
| `lsu_cached_load_req` | load request with `data_mem_type == 1` |
| `lsu_cached_store_req` | store request with `data_mem_type == 1` |
| `lsu_uncached_load_req` | load request with `data_mem_type == 0` |
| `lsu_uncached_store_req` | store request with `data_mem_type == 0` |
| `lsu_cacop_req` | accepted CACOP request |
| `lsu_ll_req` | accepted LL request |
| `lsu_sc_req` | accepted SC request |

DCache wait counters are generated from `cache.v` and `core_Cache_wrap.v`:

| Counter | Source |
| --- | --- |
| `dcache_load_hit_wait_cycle` | DCache `LOOKUP`, load hit, data not returned yet |
| `dcache_load_miss_wait_cycle` | DCache `MISS/REPLACE/REFILL`, load miss |
| `dcache_store_hit_wait_cycle` | DCache `LOOKUP`, store hit, store not ready yet |
| `dcache_store_miss_wait_cycle` | DCache `MISS/REPLACE/REFILL`, store miss |
| `dcache_uncached_load_wait_cycle` | uncached data request pending, load, no `data_ok` |
| `dcache_uncached_store_wait_cycle` | uncached data request pending, store, no `data_ok` |
| `dcache_cacop_wait_cycle` | pending CACOP and no `data_ok` |
| `dcache_refill_wait_cycle` | DCache `REFILL` |
| `dcache_writeback_wait_cycle` | dirty replacement or invalidate writeback waiting for write channel |
| `dcache_replace_wait_cycle` | DCache `REPLACE` |

Handshake split counters are generated in EX/MEM:

| Counter | Source |
| --- | --- |
| `data_req_wait_addr_ok_cycle` | existing EX `perf_ex_wait_addr_ok` |
| `data_req_wait_data_ok_cycle` | existing MEM `perf_mem_wait_data_ok` with data request |
| `load_wait_addr_ok_cycle` | address wait and load |
| `load_wait_data_ok_cycle` | data wait and load |
| `store_wait_addr_ok_cycle` | address wait and store |
| `store_wait_data_ok_cycle` | data wait and store |
| `uncached_wait_addr_ok_cycle` | address wait and `data_mem_type == 0` |
| `uncached_wait_data_ok_cycle` | data wait and `data_mem_type == 0` |

Load-use counters are generated in `id_stage.sv`. `load_use_total` matches the
real `load_use_data_wait` stall-cycle condition. `load_use_from_mem_data_ready`
and `load_use_from_wb` are dependency observation counters: they show that the
producer has reached a forwardable stage and are not included in
`load_use_total`.

| Counter | Source |
| --- | --- |
| `load_use_total` | `ds_valid && load_use_data_wait` |
| `load_use_from_ex` | total stall caused by EX load dependency |
| `load_use_from_mem_waiting_data` | total stall caused by MEM load with `!ms_ld_valid` |
| `load_use_from_mem_data_ready` | MEM load dependency with `ms_ld_valid` |
| `load_use_from_wb` | WB load dependency visible to ID forwarding |
| `load_use_cached_hit` | EX load-use stall where the load is cached |
| `load_use_cached_miss` | MEM waiting-data load-use stall where the load is cached |
| `load_use_uncached` | EX or MEM waiting-data load-use stall where the load is uncached |

Store wait counters are generated from MEM/cache wrapper signals:

| Counter | Source |
| --- | --- |
| `store_wait_total` | store waiting for `data_ok` in MEM |
| `store_cached_hit_wait` | cached store hit wait |
| `store_cached_miss_wait` | cached store miss wait |
| `store_uncached_wait` | uncached store wait |
| `store_blocked_by_cache_busy` | fresh cached store request cannot get `addr_ok` because DCache owns data port |
| `store_blocked_by_writeback` | above condition while DCache writeback wait is active |

## perf_debug_bus mapping

The lower 38 slices keep the previous mapping. This stage appends 42 counters:

| Slice | Counter |
| --- | --- |
| 38 | `lsu_req_total` |
| 39 | `lsu_load_req` |
| 40 | `lsu_store_req` |
| 41 | `lsu_cached_load_req` |
| 42 | `lsu_cached_store_req` |
| 43 | `lsu_uncached_load_req` |
| 44 | `lsu_uncached_store_req` |
| 45 | `lsu_cacop_req` |
| 46 | `lsu_ll_req` |
| 47 | `lsu_sc_req` |
| 48 | `dcache_load_hit_wait_cycle` |
| 49 | `dcache_load_miss_wait_cycle` |
| 50 | `dcache_store_hit_wait_cycle` |
| 51 | `dcache_store_miss_wait_cycle` |
| 52 | `dcache_uncached_load_wait_cycle` |
| 53 | `dcache_uncached_store_wait_cycle` |
| 54 | `dcache_cacop_wait_cycle` |
| 55 | `dcache_refill_wait_cycle` |
| 56 | `dcache_writeback_wait_cycle` |
| 57 | `dcache_replace_wait_cycle` |
| 58 | `data_req_wait_addr_ok_cycle` |
| 59 | `data_req_wait_data_ok_cycle` |
| 60 | `load_wait_addr_ok_cycle` |
| 61 | `load_wait_data_ok_cycle` |
| 62 | `store_wait_addr_ok_cycle` |
| 63 | `store_wait_data_ok_cycle` |
| 64 | `uncached_wait_addr_ok_cycle` |
| 65 | `uncached_wait_data_ok_cycle` |
| 66 | `load_use_total` |
| 67 | `load_use_from_ex` |
| 68 | `load_use_from_mem_waiting_data` |
| 69 | `load_use_from_mem_data_ready` |
| 70 | `load_use_from_wb` |
| 71 | `load_use_cached_hit` |
| 72 | `load_use_cached_miss` |
| 73 | `load_use_uncached` |
| 74 | `store_wait_total` |
| 75 | `store_cached_hit_wait` |
| 76 | `store_cached_miss_wait` |
| 77 | `store_uncached_wait` |
| 78 | `store_blocked_by_cache_busy` |
| 79 | `store_blocked_by_writeback` |

`MYCPU_PERF_COUNTER_BUS_WD` is now 2560 bits.

## Dhrystone and CoreMark data

Command:

```sh
cd sims/verilator/run_prog
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
```

Both runs reached the test end PC with Difftest enabled.

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| cycle | 16016741 | 10148031 |
| instruction | 6019785 | 3891559 |
| IPC | 0.375843 | 0.383479 |
| branch_mispredict_rate | 0.4701% | 1.2236% |
| fetchq_empty_cycle | 138665 | 356792 |
| fetchq_full_cycle | 5892550 | 3520017 |
| icache_miss | 2366 | 4981 |
| dcache_load_miss | 394 | 340 |
| dcache_store_miss | 1086 | 562 |
| mem_wait_data_ok | 3955983 | 2363279 |
| mem_wait_data_ok / cycle | 24.70% | 23.29% |

Key memory breakdown:

| Counter | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `lsu_req_total` | 2004756 | 1286604 |
| `lsu_load_req` | 1986933 | 1253503 |
| `lsu_store_req` | 16799 | 32077 |
| `lsu_cached_load_req` | 21863 | 80155 |
| `lsu_cached_store_req` | 14943 | 30964 |
| `lsu_uncached_load_req` | 1965070 | 1173348 |
| `lsu_uncached_store_req` | 1856 | 1113 |
| `lsu_cacop_req` | 1024 | 1024 |
| `lsu_ll_req` | 0 | 0 |
| `lsu_sc_req` | 0 | 0 |
| `dcache_load_hit_wait_cycle` | 0 | 0 |
| `dcache_load_miss_wait_cycle` | 4353 | 3751 |
| `dcache_store_hit_wait_cycle` | 0 | 0 |
| `dcache_store_miss_wait_cycle` | 11989 | 6235 |
| `dcache_uncached_load_wait_cycle` | 3930140 | 2346696 |
| `dcache_uncached_store_wait_cycle` | 7424 | 4452 |
| `dcache_cacop_wait_cycle` | 0 | 0 |
| `dcache_refill_wait_cycle` | 13365 | 8163 |
| `dcache_writeback_wait_cycle` | 9 | 14 |
| `dcache_replace_wait_cycle` | 1497 | 921 |
| `data_req_wait_addr_ok_cycle` | 3937981 | 2361465 |
| `data_req_wait_data_ok_cycle` | 3955983 | 2363279 |
| `load_wait_addr_ok_cycle` | 3930976 | 2356995 |
| `load_wait_data_ok_cycle` | 3934974 | 2351488 |
| `store_wait_addr_ok_cycle` | 6995 | 4460 |
| `store_wait_data_ok_cycle` | 21009 | 11791 |
| `uncached_wait_addr_ok_cycle` | 3933850 | 2348920 |
| `uncached_wait_data_ok_cycle` | 3937564 | 2351148 |

Load-use breakdown:

| Counter | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `load_use_total` | 9834064 | 5876898 |
| `load_use_from_ex` | 5899591 | 3525926 |
| `load_use_from_mem_waiting_data` | 3934473 | 2350972 |
| `load_use_from_mem_data_ready` | 1996660 | 1241525 |
| `load_use_from_wb` | 1965807 | 1177569 |
| `load_use_cached_hit` | 4457 | 5920 |
| `load_use_cached_miss` | 4337 | 4280 |
| `load_use_uncached` | 9825270 | 5866698 |

Store breakdown:

| Counter | Dhrystone | CoreMark |
| --- | ---: | ---: |
| `store_wait_total` | 21009 | 11791 |
| `store_cached_hit_wait` | 0 | 0 |
| `store_cached_miss_wait` | 11989 | 6235 |
| `store_uncached_wait` | 7424 | 4452 |
| `store_blocked_by_cache_busy` | 2257 | 1358 |
| `store_blocked_by_writeback` | 0 | 0 |

## Verification

Default macro-off functional tests were run with Difftest enabled:

```sh
cd sims/verilator/run_prog
./configure.sh --run func/func_lab3,func/func_lab4,func/func_lab6,func/func_lab7,func/func_lab8,func/func_lab9,func/func_lab14,func/func_lab15,func/func_lab19,func/func_advance --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=10000000
```

All selected functional tests reached the test end PC with no Difftest
mismatch.

Default macro-off Dhrystone/CoreMark were run with Difftest enabled:

```sh
cd sims/verilator/run_prog
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000
```

| Metric | Dhrystone | CoreMark |
| --- | ---: | ---: |
| cycle | 16029215 | 10170340 |
| instruction | 5366038 | 3501088 |
| IPC | 0.334766 | 0.344245 |

Linux boot progress was run without Difftest:

```sh
cd sims/verilator/run_prog
./configure.sh --run linux --disable-simu-trace --disable-trace-comp --output-uart-info
make -B testbench VFLAGS='--top-module simu_top -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
timeout 300s make soft run TIME_LIMIT=500000000
```

The run timed out after 300 seconds as intended for a progress check. UART
output reached Linux 5.14 boot logs, serial console setup, NAND/ethernet probe,
and IPv6 tunnel driver initialization with no early simulator failure.

Vivado synth/implementation/bitstream was run with `write_bitstream` enabled.
The implementation completed and generated `soc_top.bit`. Final
`report_timing_summary`:

| Metric | Value |
| --- | ---: |
| WNS | 0.221 ns |
| WHS | 0.051 ns |
| TNS | 0.000 ns |
| THS | 0.000 ns |

## Current conclusion

`mem_wait_data_ok` is dominated by uncached load waits in the current perf-test
configuration. Dhrystone has 3937564 uncached data-ok wait cycles against
3955983 total data-ok wait cycles. CoreMark has 2351148 against 2363279.
Cached load/store miss, refill, replace, and writeback waits are small in this
run.

The load-use stall is also dominated by uncached loads. Classic EX-stage
load-use accounts for about 60% of `load_use_total`, while MEM waiting-data
load-use accounts for about 40%. Cached-hit and cached-miss load-use counts are
tiny compared with uncached load-use.

Low DCache miss counts coexist with high `mem_wait_data_ok` because most data
requests in these perf runs are classified as uncached by `data_mem_type`, so
they bypass the normal cached hit/miss path. The DCache miss counters only see
the much smaller cached subset.

The smallest next optimization PR should not be full dual issue. The next
question is whether the perf-test memory attribute should really make benchmark
data uncached. If that is expected, the smallest RTL optimization is an
uncached/load-use latency reduction, such as making the load data return and
hazard release path earlier where architecturally safe. If the benchmark data
should be cached, fix the memory attribute setup first; otherwise DCache hit
path tuning will not address the dominant stall.
