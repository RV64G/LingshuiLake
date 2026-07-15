# 真双提交 v2 里程碑记录

日期：2026-07-15

## 当前状态

| 项目 | 当前值 |
| --- | --- |
| 分支 | `feat/dual-commit-v2` |
| 起始 HEAD | `f5ae8b3 完成双发与gshare目标审计` |
| 路线 | A：4R2W + commit0/commit1 + debug1 + Difftest index=1 |
| 默认预测器 | BTB + 2-bit BHT + RAS |
| 发射/写回/提交 | slot0 full + slot1 simple ALU / 双写回 / 双提交 |
| attached replay | 默认关闭；仅 `MYCPU_USE_SERIAL_SLOT1_REPLAY` 对照宏保留 |

## 默认行为变化

1. slot1 的 `valid/pc/inst/rf_we/waddr/wdata` 物理附着于 slot0，经过
   DS/ES/MS/WS 到达 WB，不再用动态 PC 匹配身份。
2. regfile 从 4R1W 改为 4R2W；write0 是 older slot0，write1 是 younger slot1。
3. WB 同拍产生两路提交；debug0/debug1 和 Difftest index0/index1 顺序一致。
4. attached replay 不再占用额外 WB 周期，WB 每拍可接收下一条 slot0 包。
5. CSR/TLB/CACOP/barrier/ERTN/异常类 slot0 保持完整单发能力，但第一版不携带
   slot1；slot1 仍只允许无副作用 simple ALU。
6. ES/MEM 驻留的 slot1 结果独立参与年轻 slot0 的前递，不能用级间 handoff
   valid 代替 resident valid。

## 仿真不变量

仿真使用单调 slot1 issue ID 和 flush generation，不使用 PC 作为 retire token。

- commit1 必须与正常 commit0 同拍，且物理附着关系保持 younger 顺序；
- issue token 只能提交一次，并必须按发射顺序提交；
- 已进入 EX 的 slot1 必须在 500 万周期内提交或被 EX/MEM/WB 合法 flush；
- EX/MEM resident stage 显式上报 kill token，避免从暂存输出包反推生命周期；
- flush 后被杀 token/generation 再提交会触发队列不匹配；
- slot0 exception/ERTN/refetch/IDLE 时 commit1 必须无效；
- 两写口不得同写同一非零 GPR；
- write0/write1 必须分别与 debug0/debug1 完全一致；
- 默认模式下 attached replay 若触发则直接失败。

这些 ID/generation 和 scoreboard 只在 `SIMULATION` 下存在，不进入综合硬件。

## Correctness smoke

构建参数包含 `CPU_2CMT=y`，Difftest 按 index0 后 index1 检查。

| 用例 | cycles | instructions | IPC | 结果 |
| --- | ---: | ---: | ---: | --- |
| func_lab3 | 1,113,486 | 197,297 | 0.177189 | PASS |
| func_lab4 | 328,794 | 56,293 | 0.171211 | PASS |
| func_lab6 | 478,443 | 83,443 | 0.174405 | PASS |
| func_lab7 | 631,808 | 107,612 | 0.170324 | PASS |
| func_lab8 | 633,420 | 107,956 | 0.170434 | PASS |
| func_lab9 | 705,765 | 139,730 | 0.197984 | PASS |
| func_lab14 | 722,342 | 145,365 | 0.201241 | PASS |
| func_lab15 | 733,337 | 147,548 | 0.201201 | PASS |
| func_lab19 | 736,418 | 148,299 | 0.201379 | PASS |
| func_advance | 6,774 | 1,396 | 0.206082 | PASS |

结论：当前精确 RTL 和最终版监视器下 10/10 到达 test end，无 Difftest mismatch、
无双提交不变量失败。

额外构建检查：默认 `CPU_2CMT=y` 完整 Verilator/testbench build 通过；取消
`SIMULATION` 后 lint 通过；同时打开 `MYCPU_USE_SERIAL_SLOT1_REPLAY` 的 legacy
对照形态 lint 通过。

## Standalone benchmark

| 项目 | attached M0 | dual-commit v2 | 快速对比 |
| --- | ---: | ---: | ---: |
| Dhrystone sim cycles | 16,029,093 | 15,763,090 | cycles -1.66% |
| Dhrystone IPC | 0.334682 | 0.335160 | +0.14% |
| CoreMark ticks | 518,077 | 499,656 | ticks -3.56% |
| CoreMark/MHz | 1.930215 | 2.001377 | +3.69% |
| CoreMark sim cycles | 10,158,002 | 10,134,912 | cycles -0.23% |
| CoreMark IPC | 0.344464 | 0.345422 | +0.28% |

Dhrystone 所有校验值正确；CoreMark 为 `Correct operation validated`，CRC 为
`e714/1fd7/8e3a/e714`。ticks 来自软件 benchmark 计时窗口，sim cycles 来自整个
仿真，两者窗口不同，因此分别列出，不混成一个结论。

上述结果是 M2/M3 快速 smoke 的正信号，不是正式性能结论。是否超过噪声必须等
同一 bitstream 两次运行的 `nscscc_perf` 20 项，以及 b40016c/attached/v2 三方
A/B 后再判断。

## 已修复问题

### uncached store 后 slot1 前递遗漏

首次 CoreMark 在 `0x1c0000d0` 读取到旧 r14。older uncached store 让 MEM 停顿
时，附着 slot1 已驻留 MEM，但原接线错误使用 `ms_to_ws_valid` 门控前递。改为
ES/MEM resident valid 后 CoreMark 自校验恢复。

### 验证器 MEM 暂存误报

最初监视器从 `ms_to_ws_bus` 的 ID/valid 反推 kill，MEM 结果暂存 mux 会让旧包被
重复观察。改为 resident MEM 在真实 handoff 时显式上报 kill ID/generation，
`func_lab8` 重跑通过。

### 前递断言优先级误报

最初 MEM slot1 命中即强制比较数据，没有排除更年轻 EX producer 同时命中。
断言改为只检查 mux 实际选择的最高优先级来源，并覆盖 rj/rk/rd 后，`func_lab9`
及后续回归通过。

## 尚未完成

- 官方 `nscscc_func` 58/58；
- 官方 `nscscc_perf` 20/20，且同 bitstream 重复两次；
- Linux boot-progress；
- Vivado synth/impl/bitstream、WNS/WHS、LUT/FF/BRAM；
- b40016c、attached replay、dual-commit v2 三方正式 A/B。

因此当前达到 M2 并完成 M3 的 Verilator/Dhrystone/CoreMark 子项，不能宣称长期
目标完成。
