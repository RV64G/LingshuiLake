# 同包 ALU 结果旁路验证记录

日期：2026-07-15

## 目标与依据

本版接续 `b226ab7 修复连续双发相关并完成真双提交验证`，不改变真 4R2W、
双写回和双提交结构，只扩展 slot1 simple ALU 的合法配对范围。

行为修改前，CoreMark 10 轮窗口的配对统计为：

| 分类 | 次数 | 占全部相邻指令对 |
| --- | ---: | ---: |
| 全部相邻指令对 | 2,585,908 | 100% |
| 可双发 | 304,071 | 11.759% |
| 同包 RAW | 1,365,938 | 52.822% |
| 在途 slot1 RAW | 82,617 | 3.195% |
| slot1 分支 | 653,896 | 25.287% |
| slot1 访存 | 175,650 | 6.793% |

同包 RAW 是最大的单项阻塞来源，因此先处理 slot0 simple ALU 到 slot1 simple
ALU 的结果依赖，不扩大 slot1 指令类型。

## 实现

1. ID 保留 slot1 的 ALU 操作和两个基础操作数，并分别标记 src1/src2 是否依赖
   同包 slot0 的目的寄存器。
2. slot1 ALU 从 ID 移到 EX。依赖命中时，操作数直接选择同拍 `es_alu1_result`；
   无依赖时仍使用 ID 读出的寄存器值或立即数。
3. 仅当 slot0 和 slot1 都是 simple ALU 时允许该 RAW 配对。load、mul/div、CSR、
   TLB、CACOP、barrier、ERTN、异常和其他特殊指令的单发策略不变。
4. `MYCPU_USE_SERIAL_SLOT1_REPLAY` 对照模式保持原行为，不启用这条新旁路。
5. 仿真计数将同包 RAW、在途 slot1 RAW 和已旁路同包 RAW 分开，避免分类重叠。

没有新增外部调试接口，也没有修改 DMW、TLB、MAT、cache 或除法器实现。

## 行为结果

同一 CoreMark 10 轮窗口下：

| 指标 | b226ab7 | 本版 | 变化 |
| --- | ---: | ---: | ---: |
| 全部相邻指令对 | 2,585,908 | 2,576,950 | -8,958 |
| 可双发 | 304,071 | 357,561 | +53,490 |
| 可双发率 | 11.759% | 13.875% | +2.116 个百分点 |
| 同包 RAW 被阻塞 | 1,365,938 | 645,417 | -720,521 |
| 同包 RAW 使用旁路 | 0 | 719,521 | +719,521 |
| 在途 slot1 RAW 被阻塞 | 82,617 | 91,665 | +9,048 |

可双发次数增加 17.591%。旁路计数不等于新增双发数，因为部分指令对还会同时受
在途相关、slot0 head 能力、PC 连续性或 retire policy 限制。

CoreMark 10 轮保持全部 CRC 正确并打印 `Correct operation validated`：ticks 从
5,017,387 降至 5,014,897，固定仿真条件下改善 0.04965%。Dhrystone 所有预期值
一致并到达 test end，cycles 为 16,027,850，IPC 为 0.334978。

## 回归验证

| 项目 | 结果 |
| --- | --- |
| Verilator 默认模式 lint | PASS |
| `MYCPU_ENABLE_PERF_COUNTER` lint | PASS |
| `MYCPU_USE_SERIAL_SLOT1_REPLAY` lint | PASS |
| CoreMark 1 iteration + NEMU Difftest | PASS，无 mismatch |
| 官方功能仿真 | 58/58 PASS，打印 `Test end!` 和 `----PASS!!!` |
| 官方性能上板 run1 | 20/20 正确 |
| 官方性能上板 run2 | 20/20 正确 |

两遍性能测试使用同一个 bitstream。按 CPU count 几何均值计算：

| 对比 | run1 | run2 | 两遍均值口径 |
| --- | ---: | ---: | ---: |
| 本版 / b226ab7 | +0.0091% | -0.0527% | -0.0218% |
| 本版 / attached replay M0 | +0.8000% | +0.8214% | +0.8106% |

本版两次自身仅相差 0.0212%。相对 b226ab7 的变化落在板测波动内，20 项中按两遍
平均 CPU count 只有 7 项改善，因此不能宣称官方性能有稳定提升；相对 attached
replay M0 的约 0.81% 正收益仍稳定存在。

## 时序、资源与 Linux

| 工程 | WNS | WHS | 核心资源 | 结果 |
| --- | ---: | ---: | --- | --- |
| nscscc-team 性能工程，60 MHz | +0.471 ns | +0.012 ns | 17,655 LUT，12,640 FF，4 BRAM18，8 DSP | bitstream 成功 |
| Linux 工程，40 MHz | +0.324 ns | +0.056 ns | 17,589 LUT，13,985 FF，4 BRAM18，8 DSP | bitstream 成功 |

两套工程均满足 setup/hold 约束。性能工程最差路径仍在取指队列控制，不是新增的
slot0-to-slot1 ALU 组合旁路，因此本版无需增加流水切分。

当前源码重新生成 Linux bitstream 后上板：PMON 从 NAND 加载内核，Linux 5.14
完成启动，执行 `/init`、处理 `/etc/profile`，最终到达 `/ #`，未观察到 panic
或异常陷入。

## 结论

本版在不扩大 slot1 指令类型的前提下消除了大量同包 simple-ALU RAW 阻塞，
CoreMark 有可重复的微小周期改善，时序和完整正确性均通过。官方 20 项性能测试
相对上一提交基本持平，因此本版价值主要是增加后续双发机会，而不是已经形成
稳定的团体赛分数提升。按既定迭代规则保留该实现，不因本轮增益落入噪声而回退。
