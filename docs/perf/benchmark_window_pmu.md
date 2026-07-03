# Benchmark 计时窗口 PMU

## 范围

本轮只在 `MYCPU_ENABLE_PERF_COUNTER` / `MYCPU_DUMP_PERF` 下增加观测逻辑：

- 保留原有 full-program counters；
- 增加 benchmark 计时窗口 counters；
- 单独细分 `0xbf...` 设备 I/O 访问。

默认不打开性能宏时，新增端口、寄存器和 `$display` 都被预处理移除，不改变功能路径。

基线提交：

```text
5e27227 诊断低访存命中率误判
```

当前分支：

```text
perf/fetchq-after-bpu-v1
```

## Start/stop 事件分析

当前 `sims/verilator/run_prog/config-software.mak` 选择：

```text
RUN_SOFTWARE=dhrystone,coremark
```

这两个 standalone benchmark 使用 `software/bsp/env/start.S` 启动。启动代码配置：

```text
DMW0 = 0x00000019  # 0x0.../0x1... cached
DMW1 = 0xa0000009  # 0xa.../0xb... uncached
UART_BASE = 0xbfe001e0
CONFREG_TIMER_BASE = 0xbfafe000
```

`get_confreg_clock_count()` 先从全局变量取出 `CONFREG_TIMER_BASE`，再对 `0xbfafe000` 做一次 MMIO load：

```text
ld.w $r25, CONFREG_TIMER_BASE
ld.w result, $r25, 0
```

对本轮运行的 standalone Dhrystone/CoreMark，CPU 能看到的严格边界是 timer MMIO load：

- Dhrystone：`Begin_Time = get_ns()`，benchmark loop，`End_Time = get_ns()`；
- CoreMark：`start_time()` 读 timer，`iterate()`，`stop_time()` 读 timer；
- 运行日志中 `io_timer_load_count=2`，说明两者都只有两次 `0xbfafe000` timer load。

因此本轮实现使用：

```text
第一次 timer load: 打开 perf_window_active，当前 timer load 不计入窗口；
第二次 timer load: 关闭 perf_window_active，当前 timer load 不计入窗口。
```

这个窗口严格覆盖当前 standalone Dhrystone/CoreMark 的计时区间。`software/examples/nscscc_perf/bench` 里的部分 benchmark 会额外调用 `get_count()` / `get_count_my()`，例如 nscscc_perf Dhrystone 在开始处有 `get_ns()` 后又读 `get_count()`；那类程序需要另一个更复杂的边界状态机，本轮不把这个 timer-pair 规则声明为通用 nscscc_perf 窗口。

没有发现可直接用于 standalone Dhrystone/CoreMark 的 confreg start/end marker。PC 范围可从 ELF 反推，但受链接和内联影响，不如 timer load 稳定。UART 固定地址只适合归类打印 I/O，不能作为计时窗口边界。

## I/O 地址分类

EX 阶段在数据请求被接受时按虚地址分类：

| 类别 | 地址判定 |
| --- | --- |
| timer | `0xbfafe000` 所在 4KB 页，即 `vaddr[31:12] == 20'hbfafe` |
| UART16550 | `0xbfe001e0` 所在 16B 区间 |
| CONFREG UART | `0xbfafff10` 所在 16B 区间 |
| confreg other | `0xbfaf....`，排除 timer/UART |
| io other | `0xbf......`，排除以上类别 |

MEM 阶段用同一组地址桶统计等待 `data_ok` 的周期。

当前 standalone Dhrystone/CoreMark 的 full-program `0xbf...` 等待几乎全部来自 UART 轮询，timer 只有 2 次读、4 个等待周期。

## 运行命令

窗口 PMU 数据命令：

```text
cd sims/verilator/run_prog
make -B testbench EXTRA_VFLAGS='-DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make run TRACE_COMP=n TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF' > /tmp/window_pmu_run.log 2>&1
```

`TRACE_COMP=n` 只用于绕开 Makefile 的 golden trace 文件复制路径；testbench 本身是在 `config-software.mak` 的 `TRACE_COMP=y` 下编译的，运行日志显示 Dhrystone/CoreMark 都使用 NEMU direct Difftest 并到达 test end。

当前外部 `make golden_trace` 脚本存在两个问题：

- `qemu_system_run.sh` 没有执行权限；
- golden trace 规则复制 `obj/.../obj/test.s`，但当前 standalone 软件对象生成的是 `dhrystone.s` / `coremark.s`。

以上问题不在 `IP/myCPU` 范围内，本轮没有修改外部脚本。

## Dhrystone 数据

Score：

```text
Dhrystones per Second: 53591
total clock: 16016741
```

| Metric | full_program | benchmark_window |
| --- | ---: | ---: |
| cycle | 16016741 | 1865 |
| commit | 6019786 | 503 |
| IPC | 0.376 | 0.270 |
| branch_mispredict_rate | 0.470% | 47.541% |
| fetchq_empty_rate | 0.866% | 69.330% |
| fetchq_full_rate | 36.790% | 1.180% |
| icache_miss | 2366 | 71 |
| dcache_load_miss | 394 | 2 |
| dcache_store_miss | 1086 | 7 |
| mem_wait_data_ok | 3955983 | 120 |
| mem_wait_data_ok_rate | 24.699% | 6.434% |
| cached_load_req | 21863 | 112 |
| uncached_load_req | 1965070 | 0 |
| load_use_total | 9834064 | 21 |
| pair_total | 6013083 | 469 |
| pair_dual_eligible | 11313 | 54 |
| pair_dual_eligible_rate | 0.188% | 11.514% |

| I/O counter | Count |
| --- | ---: |
| io_confreg_load_count | 0 |
| io_confreg_store_count | 0 |
| io_timer_load_count | 2 |
| io_timer_store_count | 0 |
| io_uart_load_count | 1965068 |
| io_uart_store_count | 1856 |
| io_other_load_count | 0 |
| io_other_store_count | 0 |
| io_confreg_wait_cycle | 0 |
| io_timer_wait_cycle | 4 |
| io_uart_wait_cycle | 3937560 |
| io_other_wait_cycle | 0 |

Dhrystone 当前配置只跑 1 次循环，窗口非常短，branch/fetch 比例容易被冷启动、少量 miss 和函数边界放大。它足以证明 full-program 的 uncached 访问来自窗口外 I/O，但不适合作为下一步微结构优化的唯一依据。

## CoreMark 数据

Score：

```text
CoreMark/MHz: 1.915896
total clock: 10148031
```

| Metric | full_program | benchmark_window |
| --- | ---: | ---: |
| cycle | 10148031 | 521948 |
| commit | 3891560 | 275329 |
| IPC | 0.383 | 0.528 |
| branch_mispredict_rate | 1.224% | 16.072% |
| fetchq_empty_rate | 3.516% | 45.104% |
| fetchq_full_rate | 34.687% | 0.027% |
| icache_miss | 4981 | 1424 |
| dcache_load_miss | 340 | 2 |
| dcache_store_miss | 562 | 33 |
| mem_wait_data_ok | 2363279 | 1015 |
| mem_wait_data_ok_rate | 23.288% | 0.194% |
| cached_load_req | 80155 | 64344 |
| uncached_load_req | 1173348 | 0 |
| load_use_total | 5876898 | 2175 |
| pair_total | 3878358 | 266875 |
| pair_dual_eligible | 64169 | 49609 |
| pair_dual_eligible_rate | 1.655% | 18.589% |

| I/O counter | Count |
| --- | ---: |
| io_confreg_load_count | 0 |
| io_confreg_store_count | 0 |
| io_timer_load_count | 2 |
| io_timer_store_count | 0 |
| io_uart_load_count | 1173346 |
| io_uart_store_count | 1113 |
| io_other_load_count | 0 |
| io_other_store_count | 0 |
| io_confreg_wait_cycle | 0 |
| io_timer_wait_cycle | 4 |
| io_uart_wait_cycle | 2351144 |
| io_other_wait_cycle | 0 |

## 结论

1. 计时窗口内不再是 memory/backend stall 最大。CoreMark window 的 `mem_wait_data_ok_rate` 只有 `0.194%`，full-program 的 `23.288%` 主要来自窗口外 UART 轮询。
2. 计时窗口内 load 全部是 cached：Dhrystone/CoreMark 的 `win_lsu_uncached_load_req` 都是 0。
3. 计时窗口内 DCache load miss 很低：两者都是 2 次。CoreMark 的 DCache store miss 也只有 33 次。
4. 计时窗口内 load-use 不再是 full-program 看到的巨大数字。CoreMark window 的 `load_use_total=2175`，约占窗口周期 `0.417%`。
5. conservative dual issue 机会在窗口内明显高于 full-program：CoreMark 从 `1.655%` 升到 `18.589%`。但窗口内同时存在很高的 `fetchq_empty_rate=45.104%` 和 `branch_mispredict_rate=16.072%`，说明直接做完整 dual issue 仍然不稳。
6. full-program 的 `0xbf...` 等待几乎全部来自 UART：Dhrystone `3937560/3955983`，CoreMark `2351144/2363279`。这不是普通 benchmark 数据 cache 属性错误，也不应该把设备窗口改成 cached。

下一步建议优先看前端/分支方向，而不是 DCache miss 或 uncached 设备属性：

- 先分析窗口内 `fetchq_empty_cycle` 和 `icache_miss` 是否由分支 flush、取指请求间隙或 ICache refill 造成；
- 分支预测还有明显空间，CoreMark window 的 mispredict rate 偏高；
- full dual issue 继续暂停，除非先把前端供给和分支误判压下来，否则 slot1 机会会被前端空泡吞掉；
- load-use / DCache hit path 可以作为次级优化，但这组窗口数据不支持把它列为首要瓶颈。

## 验证状态

已完成：

- `git diff --check -- exe_stage.sv mem_stage.sv mycpu_core_sram.sv docs/perf/benchmark_window_pmu.md` 通过；
- macro-on Verilator build 通过；
- Dhrystone/CoreMark macro-on + `+MYCPU_DUMP_PERF` 跑到 test end，日志显示 NEMU direct Difftest enabled；
- macro-off Verilator build 通过；
- Dhrystone/CoreMark macro-off 跑到 test end，日志显示 NEMU direct Difftest enabled，且没有打印 `MYCPU_PERF`；
- 功能测试列表 `func_lab3,func_lab4,func_lab6,func_lab7,func_lab8,func_lab9,func_lab14,func_lab15,func_lab19,func_advance` 全量 direct Difftest 通过，10 个用例均到达 test end；
- Linux no-Difftest 跑到 `TIME_LIMIT=200000000`，日志进入 Linux banner、内存初始化和 8250 串口初始化；
- Vivado synth/impl/write_bitstream 完成，生成 `soc_top.bit`，timing summary 显示 WNS `0.221ns`、WHS `0.051ns`，0 failing endpoints。

功能测试说明：

- 最初全量功能回归里 `func_lab15` / `func_lab19` 曾出现 `t3(r15)` mismatch；
- 复查发现 `TRACE_COMP=n` 编译出的 `RUN_FUNC` testbench 不会启动 direct Difftest，不能作为验证依据；
- 使用 `TRACE_COMP=y` 编译 `RUN_FUNC` testbench、运行时 `TRACE_COMP=n` 避开 golden trace 文件路径后，`func_lab15` 和 `func_lab19` 单项均通过；
- 随后用同一 testbench 重跑全量功能列表，日志中有 10 次 `Reached test end PC`、10 次 `Difftest enabled`、10 次 `END by Syscall`，没有 `different at pc` 或 `Both Error`。

本轮代码达到验证要求。提交前只需要确认 commit message。
