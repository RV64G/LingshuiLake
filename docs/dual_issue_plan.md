# Dual-Issue Design Plan

Base commit: `146c628 perf: add conservative same-line two-word fetch`.

This document is a design checkpoint only. It does not authorize a full dual-issue implementation yet.

## Current Structure

- IF can now enqueue an optional adjacent same-line slot1 instruction, but ID still consumes one Fetch Queue entry per cycle.
- The pipeline buses are single instruction: `fs_to_ds_bus_t`, `ds_to_es_bus_t`, `es_to_ms_bus_t`, and `ms_to_ws_bus_t`.
- The register file has two read ports and one write port.
- EX has one full execution pipe, one data-cache request path, one branch-resolution path, and one multiply/divide path.
- WB exposes one architectural commit through debug and Difftest buses.
- CSR, TLB, CACOP, IBAR, IDLE, exception, ERTN, branch redirect, and address-translation refetch are all built around precise single-instruction ordering.

These facts mean the current core is not a simple "turn on two issue" design. A correct dual-issue version needs new per-slot validity, hazard, flush, and commit ordering machinery.

## Recommended First Shape

The lowest-risk shape is asymmetric in-order dual issue:

- Slot0: existing full pipeline, all currently supported instruction classes.
- Slot1: simple integer ALU only at first.
- Pair dispatch: only when both instructions are adjacent, valid, exception-free, and pass conservative dependency checks.
- Commit/debug/Difftest: keep one externally visible commit per cycle initially, using a small internal writeback/commit queue if slot1 produces a result before it can be reported.

This does not maximize peak IPC, but it keeps the change inside `IP/myCPU` and avoids changing external Difftest/testbench interfaces. Full two-commit support would require external interface changes or `CPU_2CMT` integration and is out of scope under the current constraints.

## Pair Eligibility Policy

Initial pair issue should require all of the following:

- slot0 and slot1 PCs are sequential;
- slot0 has no fetch exception and no predicted-taken branch;
- slot1 has no fetch exception;
- slot1 is simple ALU only: no memory, branch, CSR, TLB, CACOP, barrier, counter, multiply/divide, privileged, exception-like, IDLE, or PRELD instruction;
- slot0 is not branch, memory, CSR, TLB, CACOP, barrier, multiply/divide, exception-like, or IDLE for the first implementation;
- no slot0-to-slot1 RAW dependency;
- no WAW dependency;
- no dependence on a result that is still pending from older EX/MEM/WB or from a queued slot1 writeback.

If any check fails, dispatch only slot0 and keep slot1 in the Fetch Queue for the normal single-issue path.

## Required RTL Changes

### Fetch Queue and ID Boundary

The Fetch Queue needs a two-entry peek and variable pop count:

- expose `head0`, `head1`, `head0_valid`, `head1_valid`;
- allow ID to pop one or two entries;
- keep flush behavior precise: any redirect or exception clears all younger queued entries;
- preserve single-pop fallback when slot1 is not legal.

ID then needs two decode instances and a pair-decision block. The Stage 2 pair counters are a starting point, but they are observability logic only and are not sufficient as dispatch control.

### Register File

True two-instruction decode needs up to four source reads. There are three practical choices:

1. Add two more read ports to the register file.
2. Duplicate the register file for read bandwidth and keep writes mirrored.
3. Restrict slot1 so heavily that it only uses already-available operands, which is likely too weak to matter.

The recommended first implementation is either option 1 or option 2, with one architectural write per cycle preserved by a writeback queue. If two writes per cycle are later required, that becomes a separate stage because it affects WB, debug, Difftest, and hazard tracking.

### Execute Path

Slot1 should start as a simple ALU pipe:

- ALU operations only;
- no data SRAM/cache request;
- no branch redirect;
- no CSR/TLB/CACOP side effects;
- no multiply/divide;
- no exception generation beyond carrying a killed/valid bit.

Slot0 keeps the existing EX path. Slot1 can either have a small parallel ALU in EX or an ID/EX-side result path, but it must obey the same flush and older-exception gating as slot0.

### Hazards and Scoreboard

The existing ID hazard logic handles one instruction against EX/MEM/WB. Dual issue needs one more layer:

- intra-pair RAW and WAW checks;
- slot1 source checks against older pipeline stages;
- slot0 source checks unchanged;
- slot1 destination tracked while waiting for serialized writeback;
- branch/exception/ERTN/IDLE redirects kill any younger slot1 work;
- load-use and EX-forward stalls still block both slots unless slot1 can be proven independent and older-safe, which should not be attempted in the first version.

The initial version should treat the pair as an atomic dispatch decision: issue two only when both can advance safely; otherwise issue one.

### Writeback and Commit

Keeping external one-commit behavior is the safest boundary:

- slot0 uses the existing MEM/WB path;
- slot1 simple ALU result enters a small ordered commit queue;
- WB chooses the oldest ready architectural result each cycle;
- debug, Difftest, CSR side effects, and exception reporting remain single commit.

This preserves external compatibility but means the design is not a full two-retire core. It can still reduce frontend/ID bubbles and execute some independent ALU work early, but final benefit must be measured.

Full two-write/two-commit support should be a later stage only if:

- pair eligibility is high enough;
- single-commit serialization becomes the measured bottleneck;
- changing external Difftest/debug integration is allowed.

## Things Not To Do First

- Do not dual-issue memory instructions; there is one DCache/data port.
- Do not dual-issue CSR/TLB/CACOP/IBAR/IDLE/ERTN or exception-like instructions.
- Do not add a second branch predictor lookup before proving slot1 branch handling is worth it.
- Do not change divider IP or replace configured IP cores.
- Do not change testbench or external debug/Difftest interfaces for the first dual-issue attempt.
- Do not speculate slot1 behind a predicted-taken slot0 branch.

## Verification Gate

Before any RTL implementation beyond documentation, the planned Stage must define pass/fail gates:

- selected functional tests with Difftest enabled;
- Dhrystone and CoreMark cycle/IPC comparison against Stage 3;
- Linux non-Difftest boot-progress run;
- Vivado synth/impl/bitstream with timing summary;
- explicit record of pair issue rate, slot1 accepted count, slot1 killed count, writeback queue occupancy, and single-commit serialization stalls if those counters are added.

## Go / No-Go Criteria

Proceed to RTL only if the next implementation remains narrow:

- two-pop Fetch Queue plus ID pair legality;
- slot1 simple ALU only;
- one externally visible commit per cycle;
- all changes remain under `IP/myCPU`.

Stop before RTL if the desired next step requires:

- external Difftest/testbench changes;
- full two architectural commits per cycle;
- dual data-cache access;
- predictor multi-porting;
- modifying configured IP cores.
