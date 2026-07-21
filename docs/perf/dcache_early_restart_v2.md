# DCache early restart v2

## 行为边界

实验性的 DCache early restart 只作用于普通 cached load miss。MSHR 收到请求 word 对应的 critical beat 后，先将 32-bit 原始 word 锁存到寄存器，下一周期才产生 CPU data_ok；AXI ret_data 不组合穿透到寄存器堆。byte/half/word 选择和 signed/unsigned 扩展仍由 MEM 级使用原 load 元数据完成。

store miss、ICache、uncached/MMIO、CACOP 和既有 LL/SC 路径不使用 early restart。原 load 被 generation kill 后不响应，但无副作用 fill 继续；tag/valid/dirty 仍只在四个 beat 和 RLAST 完整后一次性安装。

该结构归为 B 类，默认关闭；定义 `MYCPU_ENABLE_DCACHE_EARLY_RESTART` 后启用。关闭时恢复 M2 的整行完成后响应行为，并由综合裁剪 critical response 控制路径。开启和关闭不改变 refill 地址、beat 顺序、替换 way、writeback 或 metadata 安装时机。

## 身份与协议

- MSHR 保存 critical offset、load size/sign、原 byte offset、generation、alive 和 response_sent。
- critical word 只捕获一次，response 必须依赖已锁存的 critical_data_valid。
- response_sent 屏蔽 fill complete 的第二次响应；store miss 仍在 fill complete 响应。
- killed request 不产生 CPU data_ok，fill 可继续安装。
- 仿真统计增加 critical_to_response_sum，并保留 accept_to_critical、accept_to_response、critical_to_complete、memory wait 和 load-use wait 归因。

## 验证与性能

定向测试在开启版验证：critical offset 0 的 way1 refill 在首 beat 锁存后响应，后续三个 beat 继续，fill complete 不重复响应；killed fill 不响应但安装后可命中。关闭版验证同一请求直到整行完成才响应。两种配置均通过。

最终开启版和关闭版各自强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出。两版周期逐项相同：

| 测试 | M2/关闭 | M3/开启 |
| --- | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 |
| func_lab4 | 328,794 | 328,794 |
| func_lab6 | 478,443 | 478,443 |
| func_lab7 | 631,808 | 631,808 |
| func_lab8 | 633,420 | 633,420 |
| func_lab9 | 705,765 | 705,765 |
| func_lab14 | 722,342 | 722,342 |
| func_lab15 | 735,460 | 735,460 |
| func_lab19 | 735,382 | 735,382 |
| func_advance | 6,774 | 6,774 |

现有 standalone Dhrystone、CoreMark、inner_product 和 lookup_table 运行在开关两版也得到相同周期，但该入口不是正式团体赛 20 项，不能用于宣称正式收益。

在 `7eb1489` 源码上生成开启默认版和独立关闭版，两版各上板两遍且均为 20/20。开启版 CPU count 几何平均相对关闭版为 `-0.039554%`，最差单项 fireye_D1 回退 `0.509084%`；关闭版自身两遍总和波动为 `0.0907%`。开启版没有超过噪声的正式收益，不满足 A 类条件。关闭版还减少 48 LUT、34 FF，routed WNS/WHS 为 `+0.174/+0.053 ns`。原始 CSV、bitstream 哈希和计算边界见 `evidence/cache_ab/README.md`。

因此当前顺序双发默认关闭 early restart，但保留完整 RTL、身份语义和开关定向测试，供未来乱序或更高 miss 压力重新评估。

## 默认关闭版本门禁

2026-07-21 将开关改为 `MYCPU_ENABLE_DCACHE_EARLY_RESTART` 后，从当前源码重新
执行默认关闭门禁。默认关闭和显式开启的 directed identity test 均通过；两种配置
的 Verilator lint 都为 0 error，`CPU_2CMT=y` 构建通过。默认关闭版 10 项 direct
Difftest 全部正常 syscall 结束；Dhrystone 校验值正确，CoreMark 10 iterations 的
CRC 为 `e714/1fd7/8e3a/fcaf` 且 validated；stream_copy、inner_product、
lookup_table、fireye_D1 均到达各自 PASS/结束条件。

| 门禁 | 默认关闭结果 |
| --- | --- |
| `nscscc_func` | 当前源码独立 bitstream 返回 `3a00003a`，58/58；routed WNS/WHS `+0.174/+0.053 ns` |
| `nscscc_perf` | 当前源码、不定义特性宏的独立 bitstream，20/20 `correct_flag=1`；CPU count 总和 `999,055,269` |
| 性能对比 | 相对上一提交默认开启版两遍均值，当前单遍逐项几何改善 `+0.047420%`；小于开启版自身 `0.1582%` 波动，不宣称收益 |
| 关闭行为复现 | 相对旧独立关闭版两遍均值仅差 `+0.007847%`；LUT/FF 与旧关闭版同为 `32,338/27,915`，证明默认关闭恢复同一综合行为 |
| 性能工程时序资源 | WNS/WHS `+0.174/+0.053 ns`，32,338 LUT、27,915 FF、4.5 BRAM、8 DSP |
| Linux | 当前源码独立 `system_run` bitstream，WNS/WHS `+0.978/+0.055 ns`；PMON 从 NAND 启动 Linux 5.14，经 `/init`、`/etc/profile` 到 `/ #`，无 panic |

当前性能 bitstream SHA-256 为
`e139bb5c35e1172910525fa98a5f83ee89ea15a0a8b706d26ac15f0a6054aa5c`，Linux
bitstream 为
`bac700c83b28bd8520e7bd06e5ae17afa422ea578541a6db58e6753071b60b5c`。本轮原始
性能 CSV 见 `evidence/cache_ab/early_restart_default_off_run1.csv`。第 12 行的
SoC count 探针读回 0，但该项 `correct_flag=1` 且 CPU count 有效；因此该行不用于
SoC count 比较，正式固定 60 MHz 结论只使用完整有效的 CPU count。独立 A/B 两遍
CSV 的 SoC/CPU count 均完整，不受此探针采样异常影响。
