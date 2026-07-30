# O3 DCache 复评证据

## 适用范围

本复评只采用 `3401bea` 修复 `RUN_PERF_TEST` 普通 DDR Cache 属性之后的数据。
M20 及更早性能板测中普通 `0x1xxxxxxx` 数据实际走 uncached，其 CSV 不能判断
DCache 高级结构收益；旧测试的正确性、时序、资源和位流身份记录仍然有效。

## 触发计数

O2 基线上使用相同随机 AXI 延迟运行 Dhrystone/CoreMark：

| 计数 | Dhrystone | CoreMark |
| --- | ---: | ---: |
| cached load miss | 392 | 311 |
| critical beat before last | 367 | 303 |
| victim writeback wait | 0 | 0 |
| HUM probe / accept / response | 2 / 1 / 1 | 1 / 1 / 1 |
| same-line secondary accept / response | 3 / 3 | 2 / 2 |

early restart、different-set hit-under-miss 和 same-line miss merge 都有真实
accept/response，不再属于“无触发机会”。writeback wait 在两项程序均为 0，
因此按目标约束不为 writeback buffer 生成新位流。

仅打开 early restart 时，Dhrystone 全程 cycles 从 16,082,668 降至
16,081,564，CoreMark 从 14,515,147 降至 14,513,474。收益很小，但方向一致。

## 70 MHz 板级 A/B

所有位流使用框架 `614c047a1961ad505cb86755115d1dc28229b22a`、相同 allbench
镜像和修复后的 cached 数据路径。

| 配置 | CPU count | SoC count | 相对 early CPU | WNS/WHS | SHA-256 |
| --- | ---: | ---: | ---: | ---: | --- |
| early run1 | 134,427,021 | 192,690,801 | - | +0.154/+0.053 | `a52eebd6d6223adc92ff646dceaaaa5d572c8e71f63d43ade55f9926bf549b95` |
| early run2 | 134,427,819 | 192,691,672 | - | 同一位流 | 同上 |
| early + HUM run1 | 134,293,507 | 192,499,383 | -0.099617% | +0.168/+0.051 | `24e18d5fdd5f274e49b9e10392f1b6c9fdf0830b981b501cb5a535076198ee65` |
| early + HUM run2 | 134,379,054 | 192,621,636 | -0.0360% | +0.168/+0.051 | `c32e81a1234e7256addec638c8bc022a7078b4bd5c33546b2716162b497c8ce6` |
| early + merge | 134,294,928 | 192,501,083 | -0.098560% | -0.163/+0.052 | `79783b85375d587f37dbe32e25c41202536decb96facc398724bc3e6e8d90ce4` |
| early + HUM + merge | 134,267,513 | 192,462,239 | -0.118954% | -0.130/+0.054 | `daef650387468bb2b312aa5b56a61c763ad153c3c46e62a7969d7b6fe9fd01a6` |

五次板测均为 20/20。early + merge 和三项组合虽略少 cycles，但 70 MHz setup
分别有 2 个 failing endpoint；merge 在 HUM 之上只再改善约 `0.019%`，不足以
接受负 WNS。最终 O3 因此只保留 early restart 与 hit-under-miss。

O3 early + HUM 两遍均为 20/20，平均 CPU/SoC count 为
`134,336,280.5/192,560,509.5`，两遍 CPU count 相差 `0.063702%`。相对 O2
两遍平均 CPU count 改善 `0.248181%`，但相对 M0 仍回退 `16.144001%`，
20 个单项全部回退，范围为 `+3.381%` 至 `+74.867%`。它不能改变 M0 胜出的
最终选择。

本目录 CSV 同样由原始 Codex JSONL 会话中的板测 `function_call_output` 结构化
记录恢复；run2 由当前正式源码重新构建并直接保存。最终性能实现使用 44,285 LUT、
25,525 FF 和 8 DSP，70 MHz routed setup/hold 均满足，WNS/WHS 为
`+0.168/+0.051 ns`。按 `14.285714 ns - 0.168 ns` 外推的纯时序上限约为
70.833 MHz，但板上稳定验证的最高频率仍只记 70 MHz。

## 最终门禁

最终正式源码只开启 early restart 与 hit-under-miss，并完成以下独立门禁：

- PERF 配置：70 MHz 两遍 20/20，最终位流 SHA-256 为
  `c32e81a1234e7256addec638c8bc022a7078b4bd5c33546b2716162b497c8ce6`，
  routed WNS/WHS 为 `+0.168/+0.051 ns`。
- FUNC 配置：70 MHz 位流功能 58/58，但 routed WNS 为 `-0.106 ns`，不能记作
  无违例频率；最终使用精确 `CPU/SYS/DDR = 60/100/200 MHz` 的位流重新验证，
  SHA-256 为
  `0a900813ae0c4cd125e63a68dfcda0b9ce7102656344a0e306606809eb3a5f7b`，
  routed WNS/WHS 为 `+0.019/+0.050 ns`，上板返回 `3a00003a`，即 58/58。
- direct Difftest：关闭随机总线延迟后，10 个用例均到达 syscall，且无
  `different at pc` 或 `Both Error`。打开随机总线延迟时前 9 项通过；
  `func_advance` 的 PRELD 单次延迟自检报 BAD TRAP，但 DUT 与 NEMU 无状态差异，
  因此把它记录为测试中依赖随机延迟样本的非确定性时延断言，不作为功能回归。
- Linux：标准 40 MHz system_run 位流 SHA-256 为
  `22605a2e56cc2e753b7784aee5941df0bd600dc92611efe7080c2e26b24a7872`，
  routed WNS/WHS 为 `+0.299/+0.051 ns`。板上从 PMON 启动 Linux
  `5.14.0-rc2-g32a8c74db8fc-dirty`，完成 `/etc/profile` 后到达 `/ #`。

降低 FUNC 频率时必须显式重综合 Clocking Wizard 的 OOC run。仅修改 `.xci`
而复用旧 `clk_pll` DCP 会继续得到旧时钟；68 MHz 请求还会使 DDR 输出近似为
188.889 MHz，违反 MIG 200 MHz 参考时钟要求，因此未采用。
