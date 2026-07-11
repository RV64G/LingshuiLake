# 双发与 gshare 参考转化表

## 当前决定

| 问题 / 模块 | 当前 CPU 现状 | openLA500 可参考点 | NutShell 可参考点 | 我们决定怎么做 | 暂不做什么 |
| --- | --- | --- | --- | --- | --- |
| 稳定 baseline | `990ca93 放宽同线第二指令访存入队策略`；当前分支 `feat/dual-issue-gshare-roadmap` 从该提交切出。 | 不适用。 | 不适用。 | `perf/fetchq-after-bpu-v1` 保留为回退点。 | 不把已有 `sram_axi_bridge_2x1.v`、`tlb.v` 脏改纳入 baseline。 |
| Fetch Queue two-peek | `if_stage.sv` 已提供 head/head+1 两条候选和 pop1/pop2；push0/push1 与旧路径 flush 保持兼容。 | IF flush/cancel 状态机必须保守。 | IBF 两路 dequeue socket、flush 清空 ring buffer。 | 已落地 FQ two-peek/pop2；cancel 仍全清。 | 不改变当前 slot1 load/store 入队规则。 |
| ID 双译码 | `id_stage.sv` 已形成 slot0/slot1 双译码与 pair legality，slot1 只允许 simple ALU。 | ID 负责 LoongArch CSR/TLB/异常/branch 分类。 | IDU/ISU 分离，issue 做结构冲突。 | 已在 ID 内落地 two-decode、RAW/WAW/类型/在途依赖阻塞。 | 不立即重构成完整独立 ISU。 |
| slot1 指令范围 | 当前 slot1 load/store 只是前端入队，不进入后端双发执行。 | side effect 都在 WB 精确提交，slot1 不能有副作用。 | 多发 issue 需结构冲突检查。 | v1 只允许 slot1 普通 simple ALU、无异常、无访存、无分支、无 CSR/TLB/cache/barrier/muldiv。 | 不允许 slot1 load/store 真双发，不允许 slot1 branch。 |
| regfile | `regfile.v` 已扩成 4 个组合读口，仍保持单写口。 | 单发设计无 4R2W 参考。 | 多 issue 需要多读口或复制。 | v1 用 4R1W 配合 slot1 序列化提交，优先打通正确性。 | 不在 v1 强行做未经验证的 2W。 |
| writeback / commit | 外部 debug/Difftest 仍是单提交；`slot1_commit_queue.sv` 在 IP 内等待较老 slot0 后序列化 slot1 写回和 debug。 | WB 是精确提交点，CSR/TLB/LLbit/debug 都在这里生效。 | WBU 统一 redirect，commit 后才对架构态生效。 | v1 已采用 serialized commit，architectural state 与 debug 顺序一致。 | 不让架构态双写而 Difftest 只看一条；后续性能版本仍需降低序列化开销。 |
| redirect / flush | `mycpu_core_sram.sv` 仲裁 WB redirect、IDLE、地址翻译 refetch、EX branch flush，打包成 `fetch_ctrl`。 | flush 优先级由 older event 优先，WB 精确事件最强。 | redirect 统一从后端传回前端。 | 保留现有优先级；slot1 flush 服从 slot0/older event。 | 不在 IF/ID 各自散落新增优先级。 |
| LoongArch CSR/TLB/MAT | 当前 CSR/TLB/DMW 语义已可跑 Linux boot-progress。 | `addr_trans.v` 明确 DMW/TLB/MAT 分离。 | NutShell 是 RISC-V，不参考语义。 | 双发/gshare 不改 DMW/TLB MAT，不改设备窗口 cache 属性。 | 不把 `0xbf...` 改 cached，不为性能碰 MAT。 |
| CACOP / IBAR / DBAR | 当前 EX/WB 已有 cache/barrier/refetch/flush 边界。 | CACOP/ICACOP 需要等待 cache，并在提交边界 flush/refetch。 | fence 类 redirect 统一冲刷流水。 | slot1 v1 禁止 cache/barrier；以后若开放，先设计 side effect 序列化。 | 不允许 slot1 CACOP/IBAR/DBAR。 |
| gshare | 8-bit GHR、256 项 2-bit PHT 和恢复 metadata 已接入；默认方向仍是 BHT，显式 gshare A/B 在 CoreMark 上无收益。 | BTB+2-bit counter+RAS 的 LoongArch call/return 边界。 | PHT 2-bit、BTB target、RAS return、metadata 随前端流动。 | 保留 metadata/恢复边界作为结构铺垫，不把无收益的 gshare direct switch 设为默认。 | 在有新的窗口计数或 standalone 正收益前，不做昂贵的正式 gshare 上板 A/B。 |
| 流水线切分 | Linux `system_run` 曾出现 WNS `-0.628 ns`，IF redirect target 注册后为 WNS `0.708 ns`、WHS `0.051 ns`。 | openLA500 单发不提供双发切分方案。 | NutShell 前端/ID/ISU 边界可参考。 | 已按真实 critical path 定点切 IF redirect 入口；flush 同拍、目标下一拍取指。 | 不盲目全局切 ID/EX。 |

## 当前实施状态与下一步

上述双发 v1 最小闭环已经完成，并通过 Verilator 10 项 direct Difftest、
`nscscc_func` 58/58、`nscscc_perf` 上板 20/20、standalone、Linux
boot-progress 和 Vivado timing。固定 60MHz 下相对 `b40016c` 仍约慢 2%，
因此下一步不是扩大 slot1 指令范围，而是先用已有 pair/block 数据定位
serialized commit 和 slot1 eligibility 的收益上限，再决定是否重构提交边界。

## 正式 A/B 并行任务

`b40016c` 与当前双发 v1 的 `nscscc_perf` 20 项正式 A/B 已完成，结果写入：

```text
docs/perf/nscscc_perf_ab_slot1_fetch.md
```
