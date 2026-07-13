# 顺序双发与 gshare 路线完成记录

日期：2026-07-13

## 结论

长期目标中的稳定基线、参考架构审计、顺序双发 v1、实际关键路径切分、gshare
第一版及正式 A/B 均已完成。最终默认配置保留 BHT 方向预测与 attached WB replay
顺序双发框架；gshare 因没有超过板级重复运行噪声且时序余量更小，不默认启用。

## 目标映射

| 目标 | 状态 | 证据 |
|---|---|---|
| 稳定 baseline 与独立开发分支 | 完成 | `990ca93` 保留在 `perf/fetchq-after-bpu-v1`；开发位于 `feat/dual-issue-gshare-roadmap` |
| `b40016c` 官方 20 项 A/B | 完成 | `docs/perf/nscscc_perf_ab_slot1_fetch.md` |
| openLA500 / NutShell 实际参考 | 完成 | `docs/arch_ref/openla500_reference_notes.md`、`nutshell_reference_notes.md`、`reference_mapping_for_dual_issue_gshare.md` |
| dual-issue v1 | 完成 | `0936a55` 建立 slot0 full + slot1 simple ALU；`a09c756` 完成 attached WB replay |
| commit/debug 边界 | 完成 | 外部单提交接口不扩展，在 myCPU 内序列化 replay；见 `docs/perf/dual_issue_commit_debug_plan.md` |
| 实际 timing 定点切分 | 完成 | IF redirect path WNS 从 `-0.628 ns` 修复到 `+0.708 ns`；见 `docs/perf/pipeline_cut_decisions.md` |
| gshare 第一版 | 完成 | 8-bit GHR、256-entry PHT、预测 index/old GHR metadata、speculative history/recovery 均已接通 |
| gshare 正式 A/B | 完成 | `nscscc_perf` 20/20；结果处于 BHT 重复运行约 `0.025%` 波动内；见 `docs/perf/gshare_window_eval.md` |
| gshare 保留决策 | 完成 | 默认回退并保留 BHT；gshare 仅保留显式实验宏和结构性 plumbing |

## 最终默认版本验证

当前默认 RTL 与 `a09c756` 的行为版本一致；`cb179c6` 只记录并撤回未通过完整回归的
连续 slot1 队列实验。

| 验证 | 最终结果 |
|---|---|
| Verilator Difftest 功能回归 | 10/10 PASS |
| standalone Dhrystone | PASS，`16029093 cycles` |
| standalone CoreMark | PASS，`10158002 cycles`，`1.930215 CoreMark/MHz` |
| 官方 `nscscc_func` xsim | 58/58 PASS |
| 官方 `nscscc_perf` 上板 | 20/20 PASS |
| 默认 BHT performance timing | WNS/WHS `0.718/0.053 ns`，CPU `0.718/0.060 ns` |
| Linux timing | WNS/WHS `0.764/0.053 ns` |
| Linux 上板 | 进入 Linux 5.14，无 early panic |

当前 attached WB replay 相对保守双发版本约有 `1.45%` 几何平均收益，相对
`b40016c` 仍约慢 `0.57%`。两者均按固定 60MHz count 口径判断；WNS 只作为
时序余量，未在本阶段换算为提频收益。

## 退出条件与后续路线

本目标要求 gshare 无收益时回退 BPU v1 并记录，当前已满足。连续双发队列也已用
两种方案验证：一版阻塞 Dhrystone，另一版改善 Dhrystone 但阻塞 CoreMark，均已
撤回并记录在 `docs/perf/dual_issue_commit_debug_plan.md`。

后续工作不属于本 milestone。若继续双发，应先统一 retire/replay 状态机，再扩展
连续 pair；若重新评估分支预测，应先用分支窗口计数器定位具体相关性或 BTB 问题，
不继续盲扫 gshare 表项参数。
