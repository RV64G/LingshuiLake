# 统一 L2 v1 结果

## 实现状态

M12 实现 64 KiB、4-way、16 B line、Tree-PLRU 的统一 blocking L2。宏为 `MYCPU_ENABLE_L2_CACHE`，默认关闭。虽然路线初稿给出 `MYCPU_DISABLE_L2_CACHE`，但实测性能明显回退，按特性保留政策必须归入 B 类，不能默认开启。

定向测试覆盖 cold miss/hit、I/D 统一命中、L1D full-line writeback、dirty L2 replacement、CACOP、uncached read/write、dirty alias drain，以及 read/write backpressure。Verilator 定向仿真通过，Cache 模型 6 项单测通过。

## Direct Difftest

L2 开启和默认关闭均强制重建仿真器，10 项测试全部到达结束 PC，无 Difftest mismatch 或 dead clock。

| 测试 | 默认关闭 | L2 开启 | 差值 | 回退 |
| --- | ---: | ---: | ---: | ---: |
| func_lab3 | 1,113,486 | 1,443,933 | +330,447 | 29.68% |
| func_lab4 | 328,794 | 428,158 | +99,364 | 30.22% |
| func_lab6 | 478,396 | 620,207 | +141,811 | 29.64% |
| func_lab7 | 631,808 | 850,613 | +218,805 | 34.63% |
| func_lab8 | 633,315 | 852,546 | +219,231 | 34.61% |
| func_lab9 | 705,051 | 926,145 | +221,094 | 31.36% |
| func_lab14 | 721,004 | 943,739 | +222,735 | 30.89% |
| func_lab15 | 732,148 | 958,294 | +226,146 | 30.89% |
| func_lab19 | 735,512 | 962,602 | +227,090 | 30.87% |
| func_advance | 6,774 | 9,195 | +2,421 | 35.74% |
| **合计** | **6,086,288** | **7,995,432** | **+1,909,144** | **31.37%** |

默认关闭版逐项 cycles 与 M10 exact-LRU 基线完全一致，证明关闭宏恢复原行为。

## 结论

当前 direct workload 的 L2 local miss rate 约 99.8%，而 blocking L2 为几乎每个 L1 miss 增加 lookup、仲裁和状态机延迟，因此 31.37% 回退符合模型结果。该版本的价值是建立可独立验证的统一层级、维护和别名一致性边界，为后续 non-blocking L2 与未来更高访存并行度保留接口，不是当前默认性能优化。

M12 保留为默认关闭 B 类原型。进入默认开启候选至少需要真实性能 trace 显示可利用的 L2 reuse，并通过 non-blocking 改造消除串行 lookup 成本。

## 当前源码仿真门禁

2026-07-22 在修复外设非缓存访问后重新强制构建整核 Verilator。编译日志没有 `%Error` 或 `UNOPTFLAT`。上述 10 项 direct Difftest 全部到达结束 PC；其中此前暴露回归的 `func_lab14`、`func_lab15` 和 CACOP 密集项均恢复通过。

L2 开启版 C 测试也通过 Difftest 并到达结束 PC：

| 测试 | cycles | instructions | IPC | 结果 |
| --- | ---: | ---: | ---: | --- |
| Dhrystone | 16,038,975 | 4,423,847 | 0.275819 | 所有校验字段正确，37,893 Dhrystones/s |
| CoreMark 10 | 11,624,005 | 4,679,430 | 0.402566 | `Correct operation validated`，四项 CRC 正确，1.997847 CoreMark/MHz |

CoreMark 输出为 10 iterations，CRC 为 `crclist=e714`、`crcmatrix=1fd7`、`crcstate=8e3a`、`crcfinal=fcaf`。

## 外设访问与维护一致性修复

Linux 上板暴露了两类只在真实外设和 DMA 路径出现的问题。

第一类是单拍非缓存外设访问的请求保持与响应归属。`1fe7xxxx`（APB/NAND）和
`1fe8xxxx`（SPI）现使用寄存的单请求队列，地址、size、写 strobe 和数据保持到握手
完成；`1fe0xxxx` UART 等其他非缓存访问继续走原状态机。不能把所有高地址都切到新
队列，否则 direct Difftest 会在 `func_lab14/15` 出现提交错位。定向测试覆盖连续读取
`1fe8_0000`、`1fe8_0001`、同拍响应和陈旧响应隔离。

第二类是 L1D 与统一 L2 的 CACOP 维护边界。Linux NAND 驱动把 DMA 描述符写入 cached
内存后执行 DCache CACOP；此前只维护 L1D，脏描述符仍可能留在 L2，DMA 从 DDR 读到
旧值，内核会停在 `Scanning device for bad blocks`。当前实现锁存被接受的 CACOP
op/address，DCache type1 在 L1 完成后串行级联到 L2，CPU 完成信号等待两级都结束；
显式 type2 仍直接维护 L2。ICache type0 保持 L1-only，避免在当前 blocking 前端中
引入取指维护死锁。每次维护只入队一次。

## 最终仿真门禁

最终源码重新强制构建整核 L2-enabled Verilator，编译无 `%Error` 或
`UNOPTFLAT`。L2 定向测试通过，10/10 direct Difftest 全部到达结束 PC：

| 测试 | cycles |
| --- | ---: |
| func_lab3 | 1,443,933 |
| func_lab4 | 428,158 |
| func_lab6 | 620,207 |
| func_lab7 | 850,613 |
| func_lab8 | 852,546 |
| func_lab9 | 926,145 |
| func_lab14 | 943,739 |
| func_lab15 | 958,294 |
| func_lab19 | 962,602 |
| func_advance | 9,195 |

Dhrystone 为 16,038,975 cycles、4,423,847 instructions、IPC 0.275819，全部校验
字段正确，37,893 Dhrystones/s。CoreMark 10 iterations 为 11,624,005 cycles、
4,679,430 instructions、IPC 0.402566，四项 CRC 为
`e714/1fd7/8e3a/fcaf`，输出 `Correct operation validated`。

## 最终板级门禁

最终性能 bitstream SHA-256 为
`b59840b99003db9fe38a0b921a329d1cd128689e0fe6d72b35956a95d295159a`。
同一 bitstream 两遍均为 20/20：

| 运行 | CPU cycles 合计 | SoC cycles 合计 |
| --- | ---: | ---: |
| run1 | 1,015,846,340 | 1,694,685,760 |
| run2 | 1,015,725,044 | 1,694,953,120 |
| 均值 | 1,015,785,692 | 1,694,819,440 |

CPU 合计自身波动为 0.011941%。相对默认关闭 L2 的两遍均值
999,805,781.5 增加 1.598301%。正式口径固定 60 MHz，因此判定为性能回退；WNS
为正只表示时序余量，本阶段不据此推算或验证更高频率。该实现 WNS/WHS 为
`+0.113/+0.050 ns`，资源为 59,179 LUT、39,610 FF、22.5 BRAM、8 DSP。

功能 bitstream 上板返回 `3a00003a`，即 58/58。

最终 Linux bitstream SHA-256 为
`4be172c2ba0161a68d8855995e995980881a498e6926bab1173f999577bc3f4b`，
WNS/WHS 为 `+0.369/+0.050 ns`，资源为 65,962 LUT、46,847 FF、23.5 BRAM、
8 DSP。PMON 识别 Samsung `ec/f1` NAND 并完成坏块扫描；Linux 5.14 再次完成 NAND
扫描、建立 MTD 分区、执行 `/init` 和 `/etc/profile`，最终进入 `/ #`，无 panic。

## 最终决策

统一 blocking L2 的功能、维护语义、板级正确性和时序门禁全部通过，但固定 60 MHz
正式性能稳定回退 1.598301%，因此作为 B 类 `MYCPU_ENABLE_L2_CACHE` 默认关闭保留。
当前主要问题不是替换策略，而是约 99.8% local miss 下的串行 lookup 和单 memory port；
未来只有引入 non-blocking L2、独立 demand identity/MSHR 和更真实的 reuse 后才重评
默认开启。
