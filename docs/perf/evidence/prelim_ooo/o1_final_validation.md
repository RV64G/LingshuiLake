# O1 最终板级验证证据

## 测试身份

本记录对应 `feat/prelim-ooo` 的 O1 整数/分支乱序检查点。框架为
`614c047a1961ad505cb86755115d1dc28229b22a`，性能配置使用修复后的 cached
普通 DDR 数据路径，CPU 频率为 70 MHz。

原始板测输出在 2026-07-28 会话中生成；电脑重启后，从原 Codex JSONL 会话的
`function_call_output` 结构化记录逐行恢复为本目录两份 CSV，没有人工补写
benchmark 数值。

## 门禁

- 整核 Verilator lint 通过。
- `ooo_window_tb` 输出 `OOO_WINDOW_TB PASS`。
- direct Difftest 10/10 均以 syscall 正常结束。
- 官方功能测试返回 `3a00003a`，即 58/58。
- Linux 5.14 启动到 `/ #`，无 panic、Oops 或 BUG。
- 70 MHz 性能实现 routed WNS/WHS 为 `+0.117/+0.051 ns`，setup/hold
  failing endpoint 均为 0。
- CPU 资源为 42,600 LUT、25,235 FF、8 DSP。

Linux 位流 SHA-256 为
`ea466acf1e53301f61e0965b6f34f2282617b23c227c665eb1fc3ef0398be3a0`。

## 两遍 20 项性能测试

| 指标 | 第 1 遍 | 第 2 遍 | 平均 |
| --- | ---: | ---: | ---: |
| 通过项 | 20/20 | 20/20 | 20/20 |
| CPU count 总和 | 151,084,170 | 151,165,275 | 151,124,722.5 |
| SoC count 总和 | 216,508,954 | 216,625,296 | 216,567,125 |
| CPU count / 70 MHz | 2.15834529 s | 2.15950393 s | 2.15892461 s |
| SoC count / 100 MHz | 2.16508954 s | 2.16625296 s | 2.16567125 s |

相对 M0 两遍平均值，O1 的 CPU count 增加 `30.658895%`，SoC count 增加
`30.691166%`；20 个单项 CPU count 全部回退，范围为 `+9.860%` 至
`+105.086%`。O1 没有频率优势抵消周期增加，故只保留为功能检查点。

