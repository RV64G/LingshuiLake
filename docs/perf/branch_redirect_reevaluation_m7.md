# M7 分支与 redirect 再评估

日期：2026-07-18

## 默认 BHT 瓶颈

最新默认版本中，方向错误占误预测绝大多数：CoreMark 为 `78,561/78,562`，
fireye_D1 为 `27,497/27,497`。六项 target wrong 只有
`99/1/0/0/0/0`，RAS wrong 同样仅 Dhrystone 99、CoreMark 1；因此本轮不改 BTB、
target 或 RAS，满足数据条件后只复测现有 8-bit GHR、256-entry PHT、weak-taken
gshare。没有扫描参数。

| 程序 | BHT mispredict | gshare mispredict | BHT redirect loss | gshare redirect loss |
| --- | ---: | ---: | ---: | ---: |
| Dhrystone | 1,943 | 1,552 | 4,066 | 3,308 |
| CoreMark | 78,562 | 88,768 | 196,468 | 220,538 |
| stream_copy | 39 | 41 | 137 | 146 |
| inner_product | 296 | 309 | 847 | 858 |
| lookup_table | 1,368 | 1,390 | 3,532 | 3,673 |
| fireye_D1 | 27,497 | 21,391 | 54,802 | 42,301 |

gshare 对 Dhrystone/fireye_D1 有效，但明显恶化 CoreMark，不能从“direction wrong
占比高”直接推出全局历史一定更好。

## 固定延迟仿真 A/B

| 程序 | BHT cycle | gshare cycle | 改善 |
| --- | ---: | ---: | ---: |
| Dhrystone | 58,928 | 57,793 | +1.9639% |
| CoreMark | 5,011,599 | 5,048,374 | -0.7285% |
| stream_copy | 134,767 | 134,748 | +0.0141% |
| inner_product | 3,044,019 | 3,042,872 | +0.0377% |
| lookup_table | 1,226,383 | 1,227,012 | -0.0513% |
| fireye_D1 | 3,875,731 | 3,846,494 | +0.7601% |
| 六项几何平均 |  |  | **+0.3291%** |

六项正确性均通过，CoreMark CRC validated。该信号足以进入正式上板，但不足以预先
决定默认方向。

## 正式 20 项上板

gshare 三轮均为 20/20；第一轮 loop_induction CPU probe 一次读到 0，仅记正确性，
性能比较使用第二、第三轮。BHT 使用同一最新默认行为的两轮有效数据。

| 指标 | CPU count | SoC count |
| --- | ---: | ---: |
| 20 项两遍均值几何平均改善 | **+0.0318%** | **+0.0036%** |
| 最大改善 | fireye_D1 `+0.6814%` | 同方向 |
| 最大回退 | fireye_A0 `-0.5989%` | 同方向 |
| gshare 最大两遍波动 | `0.4717%` | 同量级 |
| BHT 最大两遍波动 | `1.0268%` | 同量级 |

CoreMark 上板回退 `-0.0920%`。聚合改善远小于两遍自身波动，不能宣称正式收益。

## 时序资源与决策

| 60 MHz | WNS/WHS | CPU WNS/WHS | u_cpu LUT/FF | BRAM18/DSP |
| --- | --- | --- | --- | --- |
| 最终精确默认 BHT | +0.134/+0.050 ns | +0.134/+0.064 ns | 17,976/12,650 | 4/8 |
| gshare | +0.048/+0.028 ns | +0.837/+0.028 ns | 18,645/13,155 | 4/8 |

gshare 相对最终默认增加 669 LUT、505 FF，且全设计 WNS 落入 `0～0.10 ns` 暂停叠加区。正式性能
又落在噪声内，因此恢复 BHT 默认方向。现有 gshare metadata 与显式实验宏保持历史
结构，不定义 `MYCPU_USE_GSHARE_DIRECTION`，不再扫参。
