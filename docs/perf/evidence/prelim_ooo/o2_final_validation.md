# O2 最终门禁证据

## 源码与位流身份

本记录对应 `feat/prelim-ooo` 上 O2 最终源码。所有框架构建均在 `/tmp` 隔离副本
完成，没有修改 `IP/myCPU` 之外的产品文件。

| 用途 | SHA-256 |
| --- | --- |
| 70 MHz 性能位流 | `53b2fa97aead488342136c71492c6801f4685be66b227cc7a1e53372b1f65287` |
| 70 MHz 功能位流 | `aafc8dc202f3f2601ed3d954dffe915fc7712094a9c6b8e39c615ffdd0b56659` |
| 40 MHz Linux 位流 | `e4b2d405de25f12ccdc7dccdbc16371c72907847d3c8aacb400d6613afb6a77d` |

性能位流 routed WNS/WHS 为 `+0.019/+0.050 ns`，setup/hold failing endpoint
均为 0。CPU 资源为 43,957 LUT、25,385 FF、8 DSP；`ooo_backend_adapter` 与
`ooo_window` 合计 22,834 LUT、12,110 FF。Linux 位流 routed WNS/WHS 为
`+0.781/+0.057 ns`，同样没有 setup/hold 违例。

## 功能与系统门禁

- `ooo_window_tb`：`OOO_WINDOW_TB PASS`。
- direct Difftest：10/10 均 `END by Syscall`，无 `Both Error`。
- 官方功能测试：返回 `3a00003a`，LED0/LED1 均为 1，即 58/58。
- Linux 5.14：完成 `/init` 和 `/etc/profile`，进入 `/ #`；日志中无 panic、
  Oops 或 BUG。

direct Difftest cycles 为：

| lab3 | lab4 | lab6 | lab7 | lab8 | lab9 | lab14 | lab15 | lab19 | advance |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,137,484 | 329,111 | 478,024 | 628,690 | 631,750 | 714,983 | 745,233 | 757,793 | 762,353 | 8,397 |

Linux 原始串口记录保存在 `o2_linux_uart.log`。

## 两遍性能测试

`o2_final_70mhz_run1.csv` 与 `o2_final_70mhz_run2.csv` 均为官方 allbench
20/20。两遍平均 CPU count 为 134,670,507，平均 SoC count 为 193,038,595。
相对 M0 两遍平均值，CPU count 回退 `16.433%`，SoC count 回退 `16.492%`。

20 个单项平均 CPU count 相对 M0 的变化如下，正值表示 O2 更慢：

| 测试 | 回退 | 测试 | 回退 |
| --- | ---: | --- | ---: |
| bitcount | +23.342% | bubble_sort | +49.640% |
| coremark | +22.138% | crc32 | +3.387% |
| dhrystone | +31.602% | quick_sort | +9.176% |
| select_sort | +31.566% | sha | +25.607% |
| stream_copy | +20.537% | stringsearch | +33.423% |
| fireye_A0 | +4.879% | fireye_B2 | +30.473% |
| fireye_C0 | +75.102% | fireye_D1 | +20.384% |
| fireye_I2 | +36.191% | inner_product | +8.282% |
| lookup_table | +17.579% | loop_induction | +16.328% |
| my_memcmp | +14.087% | minmax_sequence | +20.456% |

M0 和 O2 都以 70 MHz 通过最终性能时序门禁。O2 没有频率优势可抵消周期回退，
因此不作为初赛提交点。

## O3 决策

Cache 四项历史独立双遍 A/B 的几何收益全部为负，范围为 `-0.028507%` 到
`-0.068782%`。O2 的单 LSU 和 blocking MEM 返回路径没有为 hit-under-miss 或
同线 merge 增加触发机会。按路线约束不生成无效 O3 位流，最终回退
`baseline/prelim-m0`。
