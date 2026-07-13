# b40016c 之后工作、结果与结论

## 基线

上一条 myCPU 提交：

```text
b40016c 审计BTB与取指队列空泡
```

当前分支：

```text
perf/fetchq-after-bpu-v1
```

本轮约束：

- 只提交 `IP/myCPU` 内的改动；
- 不改外部 Difftest/debug 接口；
- 不改除法 IP；
- 不改 DMW/TLB MAT 语义；
- 不把 `0xbf...` 设备窗口改成 cached；
- 不做完整双发射、第二 ALU、4R regfile、双提交、ROB/rename/LSQ/MSHR/store buffer 等大结构。

## 代码改动

本轮实际实现集中在 `IP/myCPU/if_stage.sv`：

1. 扩大 Fetch Queue 同线 slot1 入队范围。
   - 之前只允许普通 ALU 类简单指令进入 slot1。
   - 现在默认允许普通 ALU、普通 load、普通 store 在同 8B line 的第二条指令位置进入 Fetch Queue。

2. 收窄访存指令白名单，避免粗粒度 `load/store` 分类误收 LL/SC。
   - 允许 load：`ld.b` / `ld.h` / `ld.w` / `ld.bu` / `ld.hu`
   - 允许 store：`st.b` / `st.h` / `st.w`
   - 继续禁止：branch/jump、CSR、TLB、CACOP、IBAR/DBAR、ERTN/IDLE、SYSCALL/BREAK、RDCNT、CPUCFG、LL/SC、PRELD、mul/div、取指异常、跨 cache line slot1。

3. 增加可选调试宏。
   - `MYCPU_DEBUG_SLOT1_FETCH` 打开后，每次 slot1 push 打印 slot1 PC/inst、slot0 PC/inst、load/store/ALU 类型、cancel/redirect/slot0 exception/stale、Fetch Queue head/tail/count。

4. 增加控制宏，便于 A/B。
   - `MYCPU_DISABLE_SLOT1_LOAD_FETCH`
   - `MYCPU_DISABLE_SLOT1_STORE_FETCH`

新增文档：

```text
IP/myCPU/docs/perf/slot1_load_store_fetch.md
```

当前 myCPU 子仓库还有两个已有脏文件：

```text
M sram_axi_bridge_2x1.v
M tlb.v
```

它们不是本轮实现内容，未纳入本轮结论。

## 小样本性能 A/B 结论

三组配置：

| 配置 | 含义 |
| --- | --- |
| A | ALU-only，等价于旧 slot1 普通 ALU 入队 |
| B | load-only，允许普通 load 也进入 slot1 |
| C | load+store，最终默认配置 |

macro-off Dhrystone/CoreMark：

| 配置 | Dhrystone | Dhrystone cycle | Dhrystone IPC | CoreMark/MHz | CoreMark cycle | CoreMark IPC |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A ALU-only | 45475 | 16029215 | 0.334766 | 1.892728 | 10170340 | 0.344245 |
| B load-only | 46339 | 16029055 | 0.334866 | 1.934775 | 10155755 | 0.344698 |
| C load+store | 47870 | 16028053 | 0.334929 | 1.993378 | 10138756 | 0.345313 |

CoreMark PMU window：

| 配置 | CoreMark/MHz | `win_cycle` | `win_ipc_x1000` | `win_fetchq_empty_cycle` | empty rate | `slot1_pushed` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A ALU-only | 1.915896 | 521948 | 527 | 235418 | 45.10% | 38901 |
| B load-only | 1.959340 | 510375 | 539 | 220973 | 43.30% | 44923 |
| C load+store | 2.019704 | 495121 | 556 | 185479 | 37.46% | 55372 |

结论：

- load-only 已经有收益；
- load+store 进一步降低 Fetch Queue empty；
- 分支误预测计数基本不变，说明本轮收益来自前端队列供给改善，不是分支预测改善；
- 最终保留 load+store 作为默认配置。

## 验证口径纠正

前面曾经把 Verilator `func_lab*` 和 standalone `dhrystone/coremark` 混作龙芯杯完整功能/性能测试，这是错误口径。

项目文档确认：

- 龙芯杯功能测试是 `software/examples/nscscc_func/`；
- 龙芯杯性能测试是 `software/examples/nscscc_perf/`，完整 20 项；
- `sims/verilator/run_prog/configure.sh` 不支持 `nscscc_perf/allbench`，所以 Verilator `run_prog` 的 standalone `dhrystone/coremark` 不能等价为龙芯杯完整性能测试；
- 正确龙芯杯功能/性能前仿入口是 Vivado `fpga/nscscc-team/run_vivado/` 下的脚本；
- 上板性能测试使用 `nscscc_perf/obj/allbench/inst_data.bin`，由右侧 5 个拨码或 VIO 选择 20 个测试项。

## 功能测试结果

### Verilator func_lab 回归

跑过以下 Verilator Difftest 功能用例：

```text
func_lab3/4/6/7/8/9/14/15/19/advance
```

结果：

```text
10/10 到达 test end PC
10 次 Difftest enabled
10 次 END by Syscall
无 mismatch
```

这只能证明 Verilator `func_lab*` 回归通过，不能替代龙芯杯 `nscscc_func`。

### 龙芯杯 nscscc_func Vivado 前仿

按正确入口运行：

```text
software/examples/nscscc_func/obj/main.bin
fpga/nscscc-team/run_vivado/project/loongson.xpr
```

第一次 batch 顺序写错：先 `launch_simulation`，后执行 `run_func_test.tcl`，导致 testbench 找不到 `../../../../../inst_data.bin`，PC 一直为 0。纠正为先复制 `main.bin` 到 `run_vivado/inst_data.bin`，再启动仿真。

最终结果：

```text
Number 8'd01 ... 8'd58 Functional Test Point PASS
Test end!
----PASS!!!
```

统计：

```text
58/58 通过
```

## 性能测试结果

### standalone Dhrystone/CoreMark

最终默认 load+store 配置：

| 测试 | 结果 |
| --- | ---: |
| Dhrystone | 47870 |
| Dhrystone cycle / IPC | 16028053 / 0.334929 |
| CoreMark/MHz | 1.993378 |
| CoreMark cycle / IPC | 10138756 / 0.345313 |

这组结果用于 A/B 对比，不等价于完整龙芯杯 `nscscc_perf`。

### 龙芯杯 nscscc_perf Vivado 前仿

运行官方 `run_allbench.tcl` 前仿。由于 Vivado 前仿远慢于上板，跑到第 7 项 `select_sort` 开始后中止，改用上板 VIO 验证。

中止前已通过：

| 项 | 测试 | SoC count | CPU count |
| ---: | --- | ---: | ---: |
| 1 | bitcount | `0x9ed3c` | `0x8f9e5` |
| 2 | bubble_sort | `0x8ced71` | `0x801069` |
| 3 | coremark | `0xda39dc` | `0xc65652` |
| 4 | crc32 | `0x807891` | `0x74bbeb` |
| 5 | dhrystone | `0x32919` | `0x2d360` |
| 6 | quick_sort | `0x41ca48` | `0x3bc1e4` |

第 7 项：

```text
select sort test begin.
用户中止，转上板验证。
```

### 上板 nscscc_perf VIO 自动验证

步骤：

1. 下载当前 `soc_top.bit`；
2. 通过 JTAG AXI 写入 `software/examples/nscscc_perf/obj/allbench/inst_data.bin`；
3. 写入字节数：`491224`；
4. 读回镜像开头：
   - `0x1c000000 = 0x0380400c`
   - `0x1c000004 = 0x00006d91`
5. 用 VIO 自动设置 `switch_vio`，依次选择 20 个性能测试；
6. 每项复位 CPU，等待双色 LED 标志，再读取 `num_data` 的 SoC count 和 CPU count。

结果：

```text
total=20 pass=20 fail=0
```

完整表：

| 项 | 测试 | correct | SoC count | CPU count |
| ---: | --- | ---: | ---: | ---: |
| 1 | bitcount | 1 | `00297159` | `0018da1f` |
| 2 | bubble_sort | 1 | `022c5aa4` | `014dccaf` |
| 3 | coremark | 1 | `03524a88` | `01fe2830` |
| 4 | crc32 | 1 | `01cf2bca` | `0115c3f3` |
| 5 | dhrystone | 1 | `000c1c3f` | `000740b4` |
| 6 | quick_sort | 1 | `0119caff` | `00a90fae` |
| 7 | select_sort | 1 | `00d5976d` | `00802460` |
| 8 | sha | 1 | `02335402` | `0151d6b1` |
| 9 | stream_copy | 1 | `0024aebc` | `0015ff26` |
| 10 | stringsearch | 1 | `003337dd` | `0017cac4` |
| 11 | fireye_A0 | 1 | `00cbe1c0` | `007a5135` |
| 12 | fireye_B2 | 1 | `00434c98` | `00285e10` |
| 13 | fireye_C0 | 1 | `00815bc8` | `004d9a81` |
| 14 | fireye_D1 | 1 | `01b38048` | `010549cd` |
| 15 | fireye_I2 | 1 | `03760164` | `0213978d` |
| 16 | inner_product | 1 | `072d0e2a` | `044e38a2` |
| 17 | lookup_table | 1 | `017bce71` | `00e3deaa` |
| 18 | loop_induction | 1 | `05365c7a` | `03209a98` |
| 19 | my_memcmp | 1 | `01cefa05` | `0115c5b9` |
| 20 | minmax_sequence | 1 | `027442ab` | `0178f142` |

性能上板测试耗时明显低于 Vivado 前仿，但脚本每项仍有固定 `after` 等待开销。性能测试的拨码/VIO 是选择测试项，不是功能测试那种调显示速度。缩短 VIO 脚本等待可以减少自动验证时间，但不能改变正式性能计时口径。

### b40016c 官方 20 项 A/B 状态

为补齐“上一条提交 `b40016c` vs 当前版本”的正式 20 项性能 A/B，已经开始搭建临时 baseline 工程：

```text
/tmp/chiplab_b40016c_3bFMxG
```

处理方式：

- 从当前工程复制公共 SoC、FPGA、软件和 IP 目录；
- 用 `git archive b40016c` 还原临时工程里的 `IP/myCPU`；
- 临时把 `soc_config.vh` 切到 `RUN_PERF_TEST`；
- 重新执行 `create_project.tcl`；
- 启动 `bit.tcl` 生成 baseline bitstream。

停止点：

```text
synth_1 完成
impl_1 placement / phys_opt 完成
phys_opt 后估计 WNS = 0.464 ns, TNS = 0.000 ns
route_design Phase 2.2 后按最新要求中断
baseline bitstream 尚未生成
baseline 上板 20 项尚未采集
```

因此当前还没有 `b40016c` 官方 20 项 baseline 数据，不能给出正式的 20 项 A/B 提升率表。已确认的是当前版本 `nscscc_perf` 上板 20/20 通过；正式性能对比仍需后续继续生成 baseline bitstream 并上板采集。

## Linux 与时序

Linux no-Difftest 启动进度：

```text
进入 Linux 5.14 banner、内存初始化、PF_INET/PF_UNIX、workingset、IPMI driver probing。
无 Difftest enabled。
无 kernel panic / mismatch。
```

Vivado 实现结果：

```text
write_bitstream completed successfully
WNS = 0.088 ns
WHS = 0.041 ns
All user specified timing constraints are met.
```

## 当前状态

myCPU 子仓库当前未提交状态：

```text
M  if_stage.sv
M  sram_axi_bridge_2x1.v
M  tlb.v
?? docs/perf/slot1_load_store_fetch.md
?? docs/perf/post_b40016c_summary.md
```

其中：

- `if_stage.sv` 是本轮实现；
- `docs/perf/slot1_load_store_fetch.md` 和本文档是本轮文档；
- `sram_axi_bridge_2x1.v`、`tlb.v` 是已有脏改，不属于本轮实现；
- 外层 `chip/soc_demo/nscscc-team/soc_config.vh` 曾为跑性能前仿临时切到 `RUN_PERF_TEST`，结束后恢复到本轮开始时内容；不属于 myCPU 提交范围。
- `/tmp/chiplab_b40016c_3bFMxG` 是临时 baseline 构建目录，不属于仓库内容；Vivado 已中断退出。

## 总结

本轮从 `b40016c` 之后完成了保守的同线 slot1 访存入队扩展。它没有改变提交宽度，也没有改变外部调试/Difftest 接口。A/B 结果显示 load+store 默认配置比 ALU-only 和 load-only 都更好，主要收益来自减少 Fetch Queue empty。

正确龙芯杯口径下：

- `nscscc_func` Vivado 前仿 58/58 通过；
- `nscscc_perf` 上板 VIO 20/20 通过；
- Vivado 前仿性能测试因速度太慢未跑完整，但中止前已过前 6 项；
- bitstream 已生成且时序为正；
- Linux no-Difftest 有启动进展且无 panic/mismatch。

当前结论：这版功能正确性和当前版本上板性能测试结果可以接受；但 `b40016c` 官方 20 项 baseline 尚未生成，不能声称已经完成正式 20 项 A/B。后续提交时只应 stage 本轮 `IP/myCPU` 内相关文件，避开已有的 `sram_axi_bridge_2x1.v`、`tlb.v` 脏改。

## 后续补完状态

本文前面的 baseline 未完成描述只记录当时的停止点，现已被后续结果取代。
`b40016c` 与 slot1 fetch / dual-issue v1 路线的官方 `nscscc_perf` 20 项上板
A/B 已完成，两版均为 20/20 正确，完整 count、逐项提升率、几何平均和算术平均见：

```text
docs/perf/nscscc_perf_ab_slot1_fetch.md
```

该正式结果显示当时版本相对 `b40016c` 的 CPU geometric speedup 为
`0.979444x`，不能把它确认为更快的新 baseline。后续 attached WB replay 已回收
约 `1.46%`，但当前路线相对 `b40016c` 仍约慢 `0.58%`；因此后续性能判断继续以
`b40016c` 和当前默认 BHT 两个稳定点为参照。
