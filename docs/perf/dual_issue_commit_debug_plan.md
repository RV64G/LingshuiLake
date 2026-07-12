# 顺序双发提交与 debug 计划

## 当前代码审计

| 模块 | 当前状态 | 结论 |
| --- | --- | --- |
| `if_stage.sv` | Fetch Queue 支持同拍 push0/push1，但 `fs_to_ds_bus = fetchq_mem[fetchq_head]`，`fetchq_pop` 只能 pop 1 条。 | 需要增加 two-peek 和 pop1/pop2，不能破坏现有同线 slot1 load/store 入队。 |
| `id_stage.sv` | 真实 ID 只有一条 `fs_to_ds_bus_r` 和一个主 `decode_unit`；已有 pair 统计逻辑用两份 `decode_unit` 观察相邻指令。 | 可复用 pair 统计里的类型/RAW/WAW 判断作为双发 legality 起点，但要改成真实发射逻辑。 |
| `regfile.v` | 2R1W，组合读，单写。 | 真双发需要至少 4R2W 或复制读副本加双写策略。 |
| `wb_stage.sv` | 单 `ws_valid`、单 `ws_to_rf_bus`、单 debug 输出；CSR/TLB/LLSC/IDLE 都在 WB 精确提交。 | slot1 v1 必须 side-effect-free；提交方案必须先保证 debug/Difftest 与架构态一致。 |
| `core_top.sv` | `debug0` 实接，`CPU_2CMT` 下 `debug1` 仍置零；Difftest `InstrCommit` 只上报 `index=0`，并延迟一拍采样。 | 当前外部仿真路径事实是单提交接口。不能直接每拍双写架构态而只上报一条。 |
| `mycpu_core_sram.sv` | regfile 实例只有单写口，redirect 由 WB/IDLE/refetch/EX branch 统一仲裁。 | 双发 v1 要保持 older event 优先，slot1 不能产生 redirect。 |

## 对四个问题的回答

1. 当前外部接口是否支持每周期两条提交？

   顶层端口在 `CPU_2CMT` 宏下有 `debug1_*`，但当前 `core_top.sv` 将 `debug1` 置零，Difftest 也只实例化一个 `DifftestInstrCommit`，`index=0`。因此当前工程路径不能视为已经支持两条提交。

2. 如果不支持，能否在 `IP/myCPU` 内部用 commit queue 序列化 debug，而不破坏 architectural state？

   可以，但前提是架构态也按同一序列提交。若 slot0/slot1 同周期都直接写 GPR，而 Difftest 只在后续两拍串行看到提交，Difftest 的 GPR 快照会与提交事件时序不一致。可行方案是让 slot1 进入内部 commit queue，在下一拍或后续空拍完成 GPR 写和 debug 上报。

3. 如果序列化 debug 会导致 Difftest 语义不一致，是否必须扩展外部 testbench？

   是。真正每周期两条架构提交要求同时扩展 debug1 和 Difftest `index=1` 路径，否则无法在同一拍表达第二条提交。当前约束下优先不改外部 testbench。

4. 在当前约束下，双提交的最小可行方案是什么？

   v1 采用顺序双发 bring-up：slot0 走原流水，slot1 只允许 simple ALU，结果进入 slot1 commit queue；WB 优先提交 older slot0，slot1 只在不破坏顺序和单提交 Difftest 的拍上写 GPR/上报 debug。这样第一版能验证 FQ two-peek、ID pair legality、slot1 ALU、forward metadata 的结构，但它不是最终性能版双提交。

## v1 默认方案

| 项目 | 决策 |
| --- | --- |
| 发射 | slot0 full，slot1 simple ALU only。 |
| 执行 | slot1 只做整数 ALU，不允许访存、branch、CSR/TLB、CACOP/IBAR/DBAR、mul/div、异常类、ERTN、IDLE。 |
| 提交 | 先用 slot1 commit queue 序列化到单写回/单 debug。 |
| debug/Difftest | 继续只用当前单提交路径；slot1 只有真正从 commit queue 写回时才上报。 |
| regfile | 第一实现优先保守：主 regfile 仍单写；slot1 queue 串行写回。后续如性能受限，再做 4R2W 或复制 regfile。 |
| forward | slot1 在进入 commit queue 后，需要对后续 ID/EX 提供 pending result metadata；若 pending result 不能完整旁路，则阻塞依赖它的年轻指令。 |
| flush | 任何 older redirect/exception/ERTN/refetch/IDLE 都清掉年轻 slot1 pending；slot1 自身不产生 redirect。 |

## pair legality

slot1 发射必须同时满足：

1. slot0、slot1 都 valid，PC 连续，且 slot0 不 stall。
2. slot0、slot1 都没有取指异常或非法/特权/系统异常。
3. slot1 是普通 simple ALU，且不是 load/store、branch/jump、CSR/TLB、CACOP/IBAR/DBAR、mul/div、syscall/break/ertn/idle、rdcnt/cpucfg。
4. slot0 可以是 full 能力指令，但第一版为降低提交复杂度，若 slot0 是会 redirect/side effect/stall 的类型，可以先只发 slot0。
5. slot0 写、slot1 读同一非零寄存器时禁止同包发射。
6. slot0/slot1 写同一非零寄存器时禁止同包发射。
7. slot1 写 r0 允许被视为无副作用，但不产生实际写回。
8. slot1 commit queue 有空位，且后续旁路/阻塞规则可保证年轻指令读到正确值。

## 实施顺序

1. 扩展 FQ：提供 `slot0_candidate`、`slot1_candidate`、`slot1_valid`，支持 pop1/pop2；cancel 仍全清。
2. 扩展 FQ -> ID 边界：ID 能同时看到两条候选，但默认只发 slot0。
3. 把现有 pair 统计逻辑整理为可复用的 pair legality 组合逻辑。
4. 增加 slot1 simple ALU execute 路径和结果 metadata。
5. 增加 slot1 commit queue，串行接入现有 `ws_to_rf_bus`/debug/Difftest。
6. 增加 slot1 pending result 的 hazard/forward；保守起步可先阻塞依赖 pending slot1 的指令。
7. 通过 Verilator func_lab 后再跑 nscscc_func 58/58。
8. 功能通过后生成 bitstream，记录 WNS/WHS；若 WNS 为负，再按 `pipeline_cut_decisions.md` 定点切分。

## 后续完整双提交路线

如果 v1 correctness 稳定且 slot1 commit queue 成为明显瓶颈，再进入完整双提交设计：

1. regfile 改成 4R2W 或复制读副本加双写同步；
2. `wb_stage` 明确 slot0/slot1 两路提交包，slot0 older；
3. `debug1_*` 接真实 slot1；
4. Difftest 增加 `index=1` 提交事件；
5. 异常、ERTN、CSR/TLB/cache/barrier 仍只允许 older slot0，直到设计出精确双异常方案。

这一步会触及外部 debug/testbench 表达能力，不作为当前 `IP/myCPU` 内部第一版默认目标。

## 2026-07-08 drain 放开实验结论

尝试过一个只改 `IP/myCPU` 的中间方案：当 older slot0 到 WB 时让
`wb_stage` drain 一拍，下一拍提交 pending slot1，同时放开 ID，让不依赖
pending slot1 的年轻指令继续发射。该方案编译通过，但 standalone Dhrystone
两次在 240s 限时内没有到达 UART/结束点；撤回该实验后 Dhrystone/CoreMark
立即恢复到已知通过数据。

失败原因不是单纯 RAW，而是提交年龄语义不完整：年轻分支、异常、访存或其他
会 flush/refetch 的指令可能在 older pending slot1 提交前进入后端；若它们
先产生 redirect，现有统一 flush 会把更老的 pending slot1 也清掉，破坏精确
提交。即使只放行 simple ALU，也还缺少“年轻指令不得在 older slot1 前退休”
的明确 age/retire 管理，继续靠零散门控修补风险过高。

因此本轮不保留 drain 放开 RTL，只保留已通过的保守 pending-queue 模型。下一步
若要减少 `slot1_commit_busy` 对 ID 的阻塞，应先做结构化 retire/commit queue：
给 slot0/slot1/年轻指令明确 age，统一决定 redirect 是否能清 pending slot1，
并保证所有年轻提交都排在 pending slot1 之后；否则就需要扩展真正双提交
debug/Difftest 表达能力。

同日又尝试过一个更严格的变体：pending 期间 ID 只放行无副作用 simple ALU，
依赖 pending 目的寄存器的指令继续阻塞，并在 older slot0 WB 命中时阻止年轻
指令进入 WB，给 slot1 留一个串行提交空拍。该变体仍然在 standalone Dhrystone
240s 限时内没有到达 UART/结束点，撤回后 Dhrystone 立即恢复到
`16035149` cycles。结论是：当前单提交流水中仅靠 `ds_allowin` 和 `ws_allowin`
局部栅栏仍可能形成未覆盖的前进性/背压问题，不能作为默认 RTL。

2026-07-09 再次验证了一个收窄 flush 的变体：pending slot1 只接受同包
slot0 的 WB redirect、EX branch flush 或 EX refetch 清除；年轻指令如果 RAW
依赖 pending slot1 目的寄存器则在 ID 等待；older slot0 到 WB 时仍用 drain
空拍给 slot1 串行提交。该变体 Verilator 编译通过，但 standalone Dhrystone
180s 未到达 UART/结束点，撤回 RTL 后继续沿用已知稳定的全局
`slot1_commit_busy` 阻塞模型。

结论不变：只在现有单提交 WB 旁边补 drain/flush/RAW 局部门控，已经三次证明
不适合作为默认实现。下一步要么做显式 retire queue，统一保存 pending slot1、
年轻指令 age、redirect 来源和提交许可；要么扩展真实双提交 debug/Difftest。
继续微调局部门控的收益/风险比很差。

同日继续补齐了上一条路线缺失的类型栅栏：pending slot1 期间 ID 可以先接收
一条年轻指令，但只有无副作用 simple ALU、且不读 pending slot1 目的寄存器时
才允许进入 EX；young branch/load/store/CSR/TLB/barrier/exception-like 指令
停在 ID，older slot0 到 WB 后仍通过 drain 空拍串行提交 slot1。该版本编译通过，
但 standalone Dhrystone 180s 未到 UART/结束点，日志没有 Difftest mismatch，
表现仍是早期前进性/背压卡死。

这说明问题已经不是简单地漏挡年轻 redirect 或 RAW；在当前 valid/ready 链中，
用零散 `ds_allowin`/`ws_allowin` 门控无法可靠表达“older slot1 pending 必须
先退休、年轻流水可推进但不可越过”的完整关系。后续应停止继续修补该局部方案，
直接设计显式 retire queue，至少包含：

1. older slot0 正常/异常/redirect 的完成状态；
2. pending slot1 的 valid、目的寄存器、结果、所属 slot0 PC；
3. 年轻指令是否允许进入 EX/MEM/WB 的 age token；
4. commit arbiter 每拍只向现有 debug/Difftest 暴露一条退休事件；
5. redirect/flush 根据 age 判断能否清 pending slot1。

## 2026-07-09 commit queue 边界重构

本轮不再继续微调 drain/flush 局部门控，而是先把已验证稳定的 slot1 pending
提交逻辑从 `mycpu_core_sram.sv` 提取到独立 `slot1_commit_queue.sv`。重构后的
默认行为保持不变：

1. slot1 结果仍先进入 1-entry pending queue；
2. queue busy 时仍全局阻塞 ID，保持原有保守提交顺序；
3. older slot0 WB 命中后等待一个空拍串行提交 slot1；
4. 外部 debug/Difftest 仍只暴露单提交事件；
5. older redirect/IDLE/refetch/EX branch flush 仍清掉 pending slot1。

该重构的目的不是提升性能，而是给下一步显式 retire queue/commit arbiter 划清
边界。后续若要减少 `slot1_commit_busy` 对 ID 的阻塞，应优先扩展这个模块：
增加 age token、older slot0 完成状态、young instruction retire 许可和
redirect/flush age 判断，而不是继续把提交规则散落在顶层流水控制里。

等价性 smoke 已完成：

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273` |
| CoreMark standalone | PASS，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477` |

随后继续做了一步边界收敛：新增 `slot1_commit_entry_t`，让 ID 产生一个完整的
slot1 serialized commit entry，`slot1_commit_queue.sv` 保存并退休这个 entry。
这样 `wait_pc`、slot1 PC、GPR 写回信息不再以散线形式穿过顶层，后续扩展
retire queue 时可以直接在 entry 中增加 age token、完成状态或 flush age 信息。

这一步仍然不改变默认行为：slot1 类型限制、queue busy 阻塞、单提交
debug/Difftest、flush 规则都保持不变。补跑结果仍与稳定值一致：

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS，`compile.log` 无 `%Error` |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273` |
| CoreMark standalone | PASS，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477` |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，`Number 8'd58 Functional Test Point PASS!!!` 后 `Test end!` / `----PASS!!!`，Vivado 结束时间 `2026-07-09 15:01:17` |

该官方 xsim 第一次启动失败是因为 Vivado 工程未自动纳入新增的
`slot1_commit_queue.sv`，elaboration 报 `Module <slot1_commit_queue> not found`；
在仿真 TCL 中显式 `add_files` 后 58 点通过。因此结论是工程文件覆盖问题，
不是 `slot1_commit_entry_t` 或 queue 行为失败。

继续推进了一步默认等价的 retire/commit 边界重构：新增
`slot1_commit_status_t`，由 `slot1_commit_queue.sv` 向 ID 暴露 pending 状态，
包含 pending valid、older slot0 是否已被 WB 观察到、`wait_pc`、slot1 PC 和
GPR 写回信息。当前 ID 仍只使用 `status.valid` 作为原来的
`slot1_commit_busy`，所以默认行为保持“pending 期间全局阻塞 ID”不变；但后续
可以基于同一个 status 做更精确的 pending RAW、age token 和 young-retire
许可，而不再让 ID 直接依赖 queue 内部实现。

这一步的验证结果：

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS，`compile.log` 无 `%Error`、`Cannot find include` 或 syntax error |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273` |
| CoreMark standalone | PASS，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477` |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，`Number 8'd58 Functional Test Point PASS!!!` 后 `Test end!` / `----PASS!!!`，Vivado 结束时间 `2026-07-09 21:49:37` |
| `nscscc-team` `RUN_PERF_TEST` bit/timing | PASS，强制 `reset_run synth_1` 后重新生成当前 RTL bitstream；Post Routing Timing Summary WNS `0.057 ns`、WHS `0.055 ns`，`cpu_clk = 60.000 MHz`，所有 timing constraints met。 |

结果与 `slot1_commit_entry_t` 封装后的稳定值一致，说明该 status 提取是行为等价
的结构重构。

随后又做了一步默认等价的策略边界提取：ID 不再在 pair legality、`ds_allowin`
和 drain 清空路径里直接依赖 `slot1_commit_status.valid`，而是先生成
`slot1_retire_policy_block_id`、`slot1_retire_policy_block_pair` 和
`slot1_retire_policy_block_drain`。当前三个信号仍全部等价于 pending valid，
所以默认行为仍然是“pending slot1 期间全局阻塞 ID、禁止继续发 pair、必要时清空
ID valid”，没有放开任何年轻指令，也没有改变 slot1 commit queue 行为。

这一步的目的，是把后续 age-aware retire queue 需要替换的策略点集中到 ID 内部
一处，而不是继续让 queue 内部状态散落在 pair legality 与流水握手控制中。

验证结果：

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS。`run_prog` 工程需要临时给 `mycpu_profile.vh` 加 `IP/myCPU/compat_include` include path；使用 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include` 后，`compile.log` 无 `%Error`、`Cannot find include` 或 `Exiting due to`。 |
| CoreMark standalone | PASS，`Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |
| Dhrystone standalone | 本轮临时尝试过一次，已打印 benchmark 变量正确性段，但会话切换后没有保留 `test end`/cycle 证据；不作为正式 PASS 记录。 |

在此基础上继续把 retire policy 收敛成同文件内的独立 `slot1_retire_policy`
模块。它仍放在 `id_stage.sv` 中，而不是新增单独 `.sv` 文件，原因是当前 Vivado
工程不一定会自动纳入新增源文件；同文件模块可以避免再次遇到
`Module <...> not found` 的工程覆盖问题。

当前 `slot1_retire_policy` 只读取 `slot1_commit_status.valid`，并输出：

1. `block_id_accept`；
2. `block_pair_issue`；
3. `block_id_drain`。

这三个输出仍全部等价于 pending valid，因此默认行为保持不变。后续若要放开
pending slot1 期间的年轻 simple ALU，应该先在这个模块里加入 age token、
pending RAW 判断、young-retire 许可和 redirect age 判断，再改变输出策略。

验证结果：

| 项目 | 结果 |
| --- | --- |
| Verilator build | PASS。使用临时 `EXTRA_VFLAGS=-I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include`，`compile.log` 无 `%Error`、`Cannot find include` 或 `Exiting due to`。 |
| Dhrystone standalone | PASS，`Dhrystone/s = 46104`，`cycles = 16035149`，`instructions = 5360124`，`IPC = 0.334273`。 |
| CoreMark standalone | PASS，`Correct operation validated`，`Iterations/Sec = 154.898031`，`CoreMark/MHz = 1.548980`，`cycles = 10304048`，`instructions = 3497989`，`IPC = 0.339477`。 |

随后补齐同一版本的官方验证和上板结果：

| 项目 | 结果 |
| --- | --- |
| 官方 `nscscc_func` xsim | PASS，58/58 functional test points，`Number 8'd58 Functional Test Point PASS!!!` 后 `Test end!` / `----PASS!!!`，Vivado 结束时间 `2026-07-10 14:00:48` |
| `nscscc-team` `RUN_PERF_TEST` bit/timing | PASS，强制 `reset_run synth_1` 后重新生成当前 RTL bitstream；Post Routing Timing Summary WNS `0.529 ns`、WHS `0.052 ns`，`cpu_clk = 60.000 MHz`，所有 timing constraints met。 |
| `nscscc_perf` VIO | PASS，当前 bit 上板 20/20 `correct_flag=1`，Vivado 结束时间 `2026-07-10 14:43:28`。 |
| 性能判断 | 相对上一份 `perf_vio_current_latch.csv`，SoC/CPU geometric mean speedup 均约 `0.999964x`；相对 `b40016c` baseline，SoC `0.980030x`、CPU `0.979892x`。固定频率下没有性能提升。 |

2026-07-11 又用最终 IF redirect cut RTL 重编译 `RUN_FUNC + TRACE_COMP`
testbench，并以 `TRACE_COMP=n` 运行 10 项 direct Difftest：
`func_lab3/4/6/7/8/9/14/15/19/advance` 全部到达 test end，10 次
`Difftest enabled`、10 次 `END by Syscall`，无 mismatch。最终 Linux
`system_run` bit 也重新下载上板，串口进入 Linux 5.14 并走过内存、网络、
8250 串口和 NAND 初始化，无早期 panic。

## 验证口径

v1 通过标准：

1. 默认启用 slot1 simple ALU 发射框架；
2. Verilator func_lab 通过；
3. nscscc_func 58/58 通过；
4. standalone Dhrystone/CoreMark 可运行；
5. nscscc_perf 上板 20 项正确性已完成，20/20 `correct_flag=1`；`b40016c` baseline A/B 也已完成，当前双发 v1 的 SoC/CPU geometric mean speedup 分别为 `0.979576x`/`0.979444x`，固定频率约回退 2%；
6. Linux no-Difftest 有启动进展；
7. Vivado synth/impl/write_bitstream 通过，并记录 WNS/WHS。

## 年龄感知策略的否定实验

2026-07-11 验证了一个更激进的 age-aware 策略：older slot0 发射后允许年轻
simple ALU 继续进入后端，并尝试在 WB 为 slot1 序列化提交预留空拍。该版本虽
通过 10 项 Verilator 功能样例和 Dhrystone，但 CoreMark 的 list/state CRC
错误；增加 `slot0_issued` 门控只能消除一次 PC 动态实例误命中的寄存器
Difftest 报错，不能修复 CoreMark 自校验。实验代码已撤回，保守串行提交版本
重新通过 CoreMark。

结论是 PC 只能用于 debug 展示，不能作为 retire age token。下一版提交优化至少
需要：唯一年龄标识贯穿 ID/EX/MEM/WB、所有年轻 GPR/访存副作用在 older slot1
之前不可架构可见，以及 architectural state 与单提交 Difftest 视图使用同一顺序
retire 边界。在这些条件完成前，不再放宽 pending 期间的 ID 接收策略。

## 当前不做

1. 不开放 slot1 load/store 真双发；
2. 不开放 slot1 branch；
3. 不开放 slot1 CSR/TLB/CACOP/IBAR/DBAR/ERTN/IDLE；
4. 不改 DMW/TLB/MAT，不改设备窗口 cache 属性；
5. 不改外部 Difftest/testbench 作为 v1 前置条件；
6. 不为了追求 IPC 长期停在不可验证的“执行双发、提交语义不一致”状态。

## 2026-07-12 WB attached replay

用 attached slot1 metadata 替换 PC 匹配：slot1 的
`valid/pc/rf_we/waddr/wdata` 随 slot0 经 DS->ES->MS->WS bus 传递；slot0 提交后
WB 锁住一次 WS/MEM 交接，下一拍仅回放 slot1。回放拍关闭 slot0 的 CSR/TLB/LLSC、
异常和普通写回副作用，只复用原有单写口和单条 debug 提交路径。

ID 仅在 slot0 已发射后放行一条年轻 simple ALU；pending forward 优先于
ES/MS/WS，且年轻 WAW 到 pending 目的寄存器会等待。由此形成可靠的顺序 retire
边界，无需改调试接口。Verilator direct Difftest 10/10、CoreMark、Dhrystone、
官方 `nscscc_func` 58/58 和当前 RTL `nscscc_perf` VIO 20/20 均通过。

## 两项 slot1 队列否定实验

2026-07-12 尝试把 slot1 queue 从一项扩到 head/tail 两项，目的是让相邻合法 pair
在第一个 slot1 回放前连续入队。实验同时补了队首/队尾已发射旁路、队尾 RAW 检查和
队满 pair 门控；Verilator 编译通过，但 standalone Dhrystone 在 90 秒内始终没有
进入 UART 输出，随后停止。该现象说明仅增加 FIFO 深度并不足以表达 ID 接收、slot0
等待、旁路年龄和 replay 对应关系，局部 allowin 门控会形成死锁。

实验 RTL 已全部撤回，当前实现仍为一项 attached replay queue。后续若重启连续 pair
路线，必须先定义显式 retire/issue age token 和完整队列状态机，再扩展队列容量；不能
把 head/tail 状态直接拼到现有 `ds_allowin` 策略上。

随后按这一结论做了第二次更严格的尝试：slot1 metadata 直接随 slot0 流水，queue
按 FIFO 标记最早未发射项，不再用 `wait_pc` 匹配动态 PC；ID 也改成“能接收则保留
新项，否则发射后清空”的标准状态转移。该版本 Verilator 编译通过，standalone
Dhrystone 到达 test end，`15804385 cycles`，相对单项 replay 的 `16029093`
少 `224708`（约 `1.40%`）。但 CoreMark 在 120 秒内没有产生 UART 输出，因而仍
不满足 progress/correctness 门槛并已撤回。

结论不变但边界更精确：FIFO 顺序和附着 age tag 足以覆盖简单控制流，不能覆盖
CoreMark 的复杂 flush、未决 slot1 和年轻流水项组合。下一次实现必须把每项的
retire permit、flush generation 和 WB replay association 统一成显式状态机；仅用
head/tail valid、issued bit 和 ID allowin 无法证明精确顺序。
