# O1 整数/分支乱序证据

## 实现边界

O1 将 M1 的 16-entry ROB、32-entry rename map 和 8-entry IQ 接入现有
ID/EX/MEM/WB。原有 LoongArch 执行、除法 IP、Cache、CSR、TLB 和提交副作用
模块保持不变。

- ID 的完整 slot0 和 simple-ALU slot1 被拆成两条独立 uop。
- ALU0 可执行完整整数、分支和 mul/div，ALU1 只执行 simple ALU。
- completion 进入 ROB，最多两条严格按程序顺序提交。
- load/store/LL/SC/CACOP 只在 ROB 头发射。
- CSR、TLB、异常、ERTN、barrier、IDLE 和计数器类指令在空窗口边界串行。
- 分支误判只冲刷 ROB 中更年轻的项，tag generation 拒绝迟到 completion。
- WAW 或提交 PC 不连续时退化为单提交，保持原 WB 双提交契约。

## 验证

Verilator 整核 O1 配置 lint 通过；`ooo_window_tb` 再次输出
`OOO_WINDOW_TB PASS`。

相同随机 AXI delay seed `5570815` 下，以下 10 个 direct Difftest 均到达
`END by Syscall`，未出现寄存器或内存差异：

| 测试 | cycles |
| --- | ---: |
| func_lab3 | 1,131,791 |
| func_lab4 | 330,722 |
| func_lab6 | 481,706 |
| func_lab7 | 635,611 |
| func_lab8 | 637,504 |
| func_lab9 | 712,893 |
| func_lab14 | 735,367 |
| func_lab15 | 747,301 |
| func_lab19 | 750,944 |
| func_advance | 7,346 |

性能程序也通过 direct Difftest：

| 程序 | M1 cycles | O1 cycles | 变化 | O1 IPC |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 16,027,849 | 16,036,233 | +0.0523% | 0.203358 |
| CoreMark | 11,696,472 | 12,783,004 | +9.289% | 0.329107 |

## 结论

O1 已完成功能接入，但不是性能候选。保守的 head-only memory 和新增
completion/commit 延迟抵消了整数乱序收益，CoreMark 周期明显增加。按目标保留
该版本作为可复现检查点，不在 O1 反复调参；下一步进入 O2 的保守 LSQ，再按实际
`cycles/frequency` 决定最终保留 O1、O2 或 M0。
