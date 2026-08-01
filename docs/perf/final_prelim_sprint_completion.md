# 初赛最终性能冲刺完成报告

## 1. 范围与结论

本轮基于 `a1d1c76 更新最终缓存配置与完整验证结论` 开展，只修改
`IP/myCPU` 内的 RTL、配置和文档。最终保留统一 L2 的 32B cache line，CPU
继续使用 BHT 分支预测，不保留 gshare，也不进入乱序开发。

最终版本在固定 CPU 70MHz 下完成两轮全部 20 项性能测试，平均 SoC count
由本轮 BHT 对照版本的 `86,242,635.5` 降至 `84,845,574.5`，降低
`1.619919%`。两轮结果的相对极差只有 `0.011667%`，收益明显大于运行噪声。

功能测试上板结果为 `3A00003A`，即 58/58 通过；当前 RTL 重新生成的 Linux
bitstream 已启动到 shell 提示符 `/ #`。性能、功能和 Linux 三套实现均满足各自
时序约束。

## 2. 改动

最终 RTL 改动如下：

- `mycpu_profile.vh`：打开 `MYCPU_ENABLE_L2_32B_LINE`；
- `core_top.sv`：根据配置将统一 L2 的 `LINE_BYTES` 设为 16 或 32；增加仅仿真、
  仅性能计数宏开启时存在的 L2 窗口计数，不增加综合后的调试接口；
- `l2_cache.sv`：将 line、tag/index、回填拍数和阵列宽度参数化为 16B/32B；
  L1 与 L2 接口仍为 16B；32B dirty victim 使用两个 16B burst 写回；DCache
  writeback 按地址 bit 4 合并到对应半行。

没有改动除法器实现，除法仍使用既有配置 IP；没有为适配不必要的调试接口而
修改 CPU 对外接口。

## 3. PMU 归因

计时窗口 PMU CSV 含 20 个程序的窗口样本，聚合结果如下：

| 指标 | 结果 |
| --- | ---: |
| window cycle | 33,457,023 |
| commit | 17,571,655 |
| IPC | 0.525201 |
| branch / mispredict | 5,748,552 / 243,776 |
| 分支误判率 | 4.240651% |
| fetch queue empty | 11,555,358，窗口周期的 34.537915% |
| M3 memory wait | 2,944,078，窗口周期的 8.799581% |
| pair opportunity / dual eligible | 4,819,686 / 1,618,387 |
| dual eligible 占机会比例 | 33.578681% |
| L2 I miss / D read miss | 3,099 / 12,315 |
| L2 demand miss 合计 | 15,414 |
| 相邻 16B miss | 12,488，占 demand miss 的 81.017257% |
| L2 dirty eviction | 0 |
| cached load 平均 M3 完成延迟 | 1.284196 cycle |

结论：窗口内最大的可见损失仍是前端供给不足，但本轮可低风险利用的明确局部性
是相邻 16B L2 miss。将 L2 line 扩到 32B 能合并这类访问，不改变 L1 line 和
CPU 接口，且最终由完整上板成绩证实有效。统一 L2 的 I/D 仲裁和 DDR 等待仍然
存在，但本轮没有 PMU 证据支持更激进的并发重构。

限制：CSV 有 20 行窗口计数，但旧仿真原始日志中只有 11 个程序打印了完整应用
终态，`stringsearch` 未在仿真时限内完成。因此这些数据只用于瓶颈归因，不能称为
“仿真 20/20 通过”；正式功能性与成绩依据是后面的两轮上板 20/20。

## 4. 分支预测 A/B

两种预测器均独立生成 70MHz routed design：

| 版本 | WNS | WHS | 结论 |
| --- | ---: | ---: | --- |
| BHT | +0.071ns | +0.051ns | 时序通过，作为本轮对照 |
| gshare | -1.269ns | +0.050ns | TNS -1243.747ns、2139 个失败端点，淘汰 |

gshare 没有通过固定 70MHz 的前置门槛，因此没有上板，也没有把无效时序下的
数字混入性能比较。BHT 对照版本上板两轮均为 20/20：

| 轮次 | SoC count 总数 | CPU count 总数 |
| --- | ---: | ---: |
| run 1 | 86,240,312 | 60,256,488 |
| run 2 | 86,244,959 | 60,259,735 |
| 平均 | 86,242,635.5 | 60,258,111.5 |

SoC count 极差为 `4,647`，相对极差 `0.005388%`。

## 5. 最终性能结果

32B L2 最终版本在同一 CPU 70MHz 配置下独立实现并上板：

| 轮次 | 通过 | SoC count 总数 | CPU count 总数 |
| --- | ---: | ---: | ---: |
| run 1 | 20/20 | 84,840,625 | 59,288,803 |
| run 2 | 20/20 | 84,850,524 | 59,294,650 |
| 平均 | 20/20 | 84,845,574.5 | 59,291,726.5 |

两轮 SoC count 极差 `9,899`，相对极差 `0.011667%`。相对本轮 BHT 对照：

- SoC count 降低 `1,397,061`，即 `1.619919%`；
- CPU count 降低 `966,385`，即 `1.603743%`；
- 按 100MHz SoC 计数时钟换算，`0.862426355s -> 0.848455745s`，节省
  `13.970610ms`；
- 按 70MHz CPU 时钟换算，CPU count 对应 `0.860830164s -> 0.847024664s`。

相对任务起始记录的 `86,248,974` 基线，最终 SoC count 降低 `1.627149%`，
约节省 `14.033995ms`。初赛成绩比较继续以完整 20 项 SoC count 总数为准，不以
单项、IPC 或 CPU cycle 单独下结论。

## 6. 时序、频率与资源

最终性能实现的结果：

| 项目 | 结果 |
| --- | ---: |
| CPU 频率 | 70MHz |
| WNS / TNS | +0.018ns / 0 |
| WHS / THS | +0.052ns / 0 |
| LUT | 50,533 |
| Register | 34,362 |
| BRAM tile | 20.5 |
| DSP | 8 |

最差 setup path 从 DCache TAGV BRAM 时钟端到取指队列
`fetchq_mem[2].br_pred_target[1]` 的 CE，要求 `14.286ns`，data path delay
`13.900ns`，21 级逻辑，其中布线 `9.102ns`，占 `65.481%`。这是跨 DCache
状态到前端队列控制的高扇出控制路径，不是 32B L2 data array 的回填数据路径。

以 `14.286ns - 0.018ns` 粗略估计当前实现的理论上限约为 `70.087MHz`。这是由
一次 routed result 推导的上限，不是更高频率通过实现的实测值。71MHz 的周期比
70MHz 缩短约 `0.201ns`，明显超过 `0.018ns` 余量，因此不再做无意义的 71MHz
实现；最终保留 70MHz。资源不能与带额外 PMU 综合逻辑的旧报告直接比较，以上
最终 clean implementation 数字为准。

## 7. 功能与系统验证

### 功能测试

当前 32B L2 RTL 重新生成 50MHz 功能测试 bitstream。实现结果为 WNS
`+0.710ns`、WHS `+0.054ns`，资源为 49,988 LUT、34,038 register、20.5
BRAM tile、8 DSP。上板拉低 reset 时读到 `06000006`，释放 reset 后在 100ms
内读到 `3A00003A`，即 58/58 通过。

### Linux

当前 32B L2 RTL 重新生成 40MHz Linux bitstream，避免复用修改前的旧系统
bitstream。实现结果为 WNS `+0.307ns`、WHS `+0.052ns`，资源为 58,398 LUT、
40,201 register、21.5 BRAM tile、8 DSP。串口日志显示 PMON 完成 DDR、cache
和 NAND 初始化，Linux 5.14 启动，执行 `/init` 和 `/etc/profile`，最终到达
`/ #`，没有 kernel panic。

### RTL 检查

- 16B/32B 配置的 Verilator lint 均通过；
- 原 16B L2 directed testbench 通过；
- 32B directed testbench 覆盖两个半行、dirty victim 两次 16B 写回和 alias，
  结果通过；
- whole-core direct Difftest 的候选运行未出现 mismatch；个别超时程序不作为
  正式完整回归结论；
- `git diff --check` 通过。

## 8. 产物与可追溯性

证据保存在 `docs/perf/evidence/final_prelim_sprint/`：

- BHT 两轮 20 项 CSV、BHT/gshare timing 和 utilization；
- 32B L2 两轮 20 项 CSV、70MHz timing 和 utilization；
- PMU 聚合 CSV 与原始仿真日志归档；
- 50MHz 功能测试 timing、utilization 和 reset/终态日志；
- 40MHz Linux timing、utilization 和串口日志。

已验证 bitstream SHA-256：

```text
performance  fbfdc0e2fb737bf7d699dc1811a92fc7aac30acb799951bbdab14ef73fa3e195
function     6e4030b6bd92c38e261ffa09d846f8d117715cbaaefe7fde217a833b62aa55ae
linux        26264017f3a58e856731dd95d9b6e85ae9fc1d09cb9a28f71789dda60a5d753f
```

## 9. 最终决策

保留 BHT + 32B unified blocking L2，保持 CPU 70MHz。该版本在正式完整性能测试
上有约 1.62% 的稳定收益，同时通过 58/58 和 Linux 启动门槛。gshare 因固定频率
时序失败淘汰；更高频率缺少实现余量；乱序、L2 并发化和新的长控制路径拆分不在
本轮继续，避免在初赛前扩大验证风险。

本轮只形成一次中文提交，提交内容包含最终 RTL、配置、证据和本报告。
