# nscscc_perf A/B: b40016c vs slot1 fetch dual-issue v1

Date: 2026-07-06

## Scope

This run compares the stable reference commit `b40016c` against the current
`feat/dual-issue-gshare-roadmap` working tree after the slot1 simple-ALU
dual-issue frontend work.

The board test is the official group performance suite:
`software/examples/nscscc_perf/obj/allbench/inst_data.bin`.

Both runs use the `fpga/nscscc-team/run_vivado/project` VIO flow and record
`correct_flag,soc_count,cpu_count` from `perf_vio.csv`.

## Build and timing

| version | source | bitstream | WNS | WHS | timing |
|---|---|---|---:|---:|---|
| baseline | `b40016c` detached worktree at `/tmp/mycpu_b40016c` | `/tmp/nscscc_b40016c_vivado_clean/project/loongson_b40016c_clean.runs/impl_1/soc_top.bit` | `0.157 ns` | `0.052 ns` | met |
| current | `feat/dual-issue-gshare-roadmap`, `990ca93` plus working tree changes | `fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top.bit` | `0.186 ns` | `0.052 ns` | met |

## Correctness

| version | passed |
|---|---:|
| baseline `b40016c` | 20/20 |
| current slot1 fetch dual-issue v1 | 20/20 |

## Performance table

Positive improvement means the current version used fewer cycles/counts than
`b40016c`. In this run all aggregate metrics are negative.

| # | case | b40016c flag | current flag | baseline soc | current soc | soc speedup | soc improve | baseline cpu | current cpu | cpu speedup | cpu improve |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | bitcount | 1 | 1 | `0x00689903` | `0x0072ff65` | `0.9096x` | `-9.94%` | `0x003eb8d4` | `0x0044f5fb` | `0.9095x` | `-9.95%` |
| 2 | bubble_sort | 1 | 1 | `0x05e3a9a4` | `0x05e55ff8` | `0.9989x` | `-0.11%` | `0x03888ed3` | `0x03899703` | `0.9989x` | `-0.11%` |
| 3 | coremark | 1 | 1 | `0x0922f368` | `0x0959e9ef` | `0.9770x` | `-2.35%` | `0x057b52f1` | `0x059c4cf1` | `0.9770x` | `-2.35%` |
| 4 | crc32 | 1 | 1 | `0x0552d90f` | `0x05593bff` | `0.9953x` | `-0.47%` | `0x03315428` | `0x033528e4` | `0.9953x` | `-0.47%` |
| 5 | dhrystone | 1 | 1 | `0x001fa572` | `0x001fead3` | `0.9915x` | `-0.86%` | `0x0012f46b` | `0x00131db0` | `0.9916x` | `-0.85%` |
| 6 | quick_sort | 1 | 1 | `0x02c71eca` | `0x02e18dac` | `0.9642x` | `-3.72%` | `0x01aaa0ac` | `0x01ba7cb6` | `0.9642x` | `-3.72%` |
| 7 | select_sort | 1 | 1 | `0x027ccc0a` | `0x02946ea1` | `0.9642x` | `-3.71%` | `0x017e0a96` | `0x018c391e` | `0.9642x` | `-3.71%` |
| 8 | sha | 1 | 1 | `0x0648e469` | `0x0663ee9a` | `0.9835x` | `-1.68%` | `0x03c4e795` | `0x03d52452` | `0.9835x` | `-1.68%` |
| 9 | stream_copy | 1 | 1 | `0x00692cce` | `0x006b9249` | `0.9777x` | `-2.28%` | `0x003f1196` | `0x00408180` | `0.9777x` | `-2.28%` |
| 10 | stringsearch | 1 | 1 | `0x0090c12b` | `0x0091f734` | `0.9917x` | `-0.84%` | `0x0044d75f` | `0x00459a9c` | `0.9890x` | `-1.11%` |
| 11 | fireye_A0 | 1 | 1 | `0x026f0570` | `0x0274c0b4` | `0.9909x` | `-0.92%` | `0x0175c6d0` | `0x0179371e` | `0.9909x` | `-0.92%` |
| 12 | fireye_B2 | 1 | 1 | `0x00a91e33` | `0x00af349a` | `0.9653x` | `-3.60%` | `0x00656f48` | `0x00691629` | `0.9652x` | `-3.60%` |
| 13 | fireye_C0 | 1 | 1 | `0x01665723` | `0x016b8127` | `0.9858x` | `-1.44%` | `0x00d6f812` | `0x00da10fc` | `0.9858x` | `-1.44%` |
| 14 | fireye_D1 | 1 | 1 | `0x03a4ea7c` | `0x03a97688` | `0.9951x` | `-0.49%` | `0x022fb6c3` | `0x023270b8` | `0.9952x` | `-0.49%` |
| 15 | fireye_I2 | 1 | 1 | `0x09e1c872` | `0x0a069936` | `0.9857x` | `-1.46%` | `0x05edd4ec` | `0x0603eb03` | `0.9857x` | `-1.46%` |
| 16 | inner_product | 1 | 1 | `0x139f564a` | `0x13e0d4dd` | `0.9871x` | `-1.30%` | `0x0bc5f6ef` | `0x0bed4330` | `0.9871x` | `-1.30%` |
| 17 | lookup_table | 1 | 1 | `0x03b3cd2b` | `0x03ccfbcf` | `0.9741x` | `-2.66%` | `0x0238a26a` | `0x0247bdea` | `0.9741x` | `-2.66%` |
| 18 | loop_induction | 1 | 1 | `0x0d4c7f7d` | `0x0d85ac91` | `0.9835x` | `-1.68%` | `0x07faa891` | `0x081cf720` | `0.9835x` | `-1.68%` |
| 19 | my_memcmp | 1 | 1 | `0x04e7ec0e` | `0x04e8015d` | `0.9999x` | `-0.01%` | `0x02f18338` | `0x02f19049` | `0.9999x` | `-0.01%` |
| 20 | minmax_sequence | 1 | 1 | `0x06bcb187` | `0x06e9d8df` | `0.9745x` | `-2.62%` | `0x040ac508` | `0x0425dc63` | `0.9745x` | `-2.62%` |

## Aggregate

| metric | value |
|---|---:|
| SoC geometric mean speedup | `0.979576x` |
| CPU geometric mean speedup | `0.979444x` |
| SoC arithmetic average improvement | `-2.106193%` |
| CPU arithmetic average improvement | `-2.119861%` |

## Conclusion

The current slot1 fetch dual-issue v1 implementation is functionally correct
on the official board performance suite and meets timing, but it is slower than
`b40016c` on aggregate.

Do not keep this exact implementation as a performance optimization. It can be
kept only as a correctness-checked exploration point for the next iteration.
The likely issue is that slot1 opportunities are too restricted and serialized
slot1 commit/writeback adds visible overhead without enough paired useful work.

Next iteration should either increase useful slot1 issue rate without expanding
the external debug interface, or route this line to revert before making the
next performance-bearing commit.

## 2026-07-10 IF redirect timing cut retest

After the dual-issue v1 retire-policy refactor, Linux `system_run` exposed a
real setup violation on the EX/TLB -> redirect -> IF nextpc -> ICache address
path. The fix registers the redirect target in `if_stage.sv` and applies the
redirected fetch address on the next cycle. This is a timing fix, not a
performance optimization.

### Timing

| project | before | after | result |
|---|---:|---:|---|
| Linux `system_run` WNS | `-0.628 ns` | `0.708 ns` | met |
| Linux `system_run` WHS | `0.053 ns` | `0.051 ns` | met |
| nscscc-team `RUN_PERF_TEST` WNS | `0.529 ns` | `0.114 ns` | met |
| nscscc-team `RUN_PERF_TEST` WHS | `0.052 ns` | `0.015 ns` | met |

### Correctness and performance

The retested nscscc-team bitstream was generated at `2026-07-10 20:41:29`.
`vio.tcl perf` finished at `2026-07-10 20:46:03`.

| item | result |
|---|---|
| `nscscc_perf` correctness | 20/20, all `correct_flag=1` |
| vs `perf_vio_current_latch.csv` SoC geometric mean speedup | `0.999825x` |
| vs `perf_vio_current_latch.csv` CPU geometric mean speedup | `0.999835x` |
| vs pre-cut same-line policy module SoC geometric mean speedup | `0.999861x` |
| vs pre-cut same-line policy module CPU geometric mean speedup | `0.999871x` |

At the current fixed 60MHz nscscc-team board frequency, the timing cut is
slightly slower by cycle/count. The regression is less than `0.02%` geometric
mean CPU count, and is accepted because it fixes Linux timing from negative to
positive while keeping official function/performance tests correct.

Linux boot-progress was rechecked on the same routed `system_run` bitstream on
2026-07-11. PMON loaded `/dev/mtd0`, reported entry `a07c5c28`, and entered
Linux 5.14. Serial output progressed through CPU/cache discovery, EENTRY/TLBR
entry setup, memory and RCU initialization, networking, the 8250 console, and
NAND probing without an early panic. An earlier split serial capture that saw
no output after `g` is not treated as a correctness failure.

### Retest CSV

| # | case | correct | soc count | cpu count |
|---:|---|---:|---:|---:|
| 1 | bitcount | 1 | `0x0072e0e3` | `0x0044e3e3` |
| 2 | bubble_sort | 1 | `0x05e45216` | `0x0388f52d` |
| 3 | coremark | 1 | `0x095a09fc` | `0x059c5fc0` |
| 4 | crc32 | 1 | `0x0552ecd7` | `0x03315fcc` |
| 5 | dhrystone | 1 | `0x001fead3` | `0x00131db0` |
| 6 | quick_sort | 1 | `0x02e18dac` | `0x01ba7cb6` |
| 7 | select_sort | 1 | `0x0293cdd9` | `0x018bd876` |
| 8 | sha | 1 | `0x0663ee9a` | `0x03d52452` |
| 9 | stream_copy | 1 | `0x006bc674` | `0x0040a0bb` |
| 10 | stringsearch | 1 | `0x0092044a` | `0x00459efe` |
| 11 | fireye_A0 | 1 | `0x0274c730` | `0x01793b02` |
| 12 | fireye_B2 | 1 | `0x00af8c6f` | `0x00694ac4` |
| 13 | fireye_C0 | 1 | `0x016b332a` | `0x00d9e237` |
| 14 | fireye_D1 | 1 | `0x03a7e8cc` | `0x02318214` |
| 15 | fireye_I2 | 1 | `0x0a0a80b4` | `0x060642fa` |
| 16 | inner_product | 1 | `0x13d523f9` | `0x0be63f74` |
| 17 | lookup_table | 1 | `0x03caf31b` | `0x024685de` |
| 18 | loop_induction | 1 | `0x0d811668` | `0x081a36a1` |
| 19 | my_memcmp | 1 | `0x04ec122a` | `0x02f400b2` |
| 20 | minmax_sequence | 1 | `0x06e9d8df` | `0x0425dc63` |

## 2026-07-12 WB replay A/B

当前 RTL 重新生成 `RUN_PERF_TEST` bitstream 后，由 VIO 执行 20 个
`nscscc_perf` 项；全部为 `correct_flag=1`，采样结束时间 `2026-07-12 12:54:54`。
CPU PLL 固定为 60MHz，WNS 不直接计作运行时间收益。

| 对比对象 | SoC geometric mean speedup | CPU geometric mean speedup | SoC arithmetic improvement | CPU arithmetic improvement |
| --- | ---: | ---: | ---: | ---: |
| `perf_vio_current_latch.csv` | `1.014514x` | `1.014610x` | `+1.416761%` | `+1.426096%` |
| `b40016c` baseline | `0.994289x` | `0.994244x` | `-0.576610%` | `-0.581155%` |

attached WB replay 回收了保守 slot1 pending 阻塞带来的约 1.4% 回退，故在双发
链路中保留；它尚未追平 `b40016c`，后续仍以该基线为参照。
