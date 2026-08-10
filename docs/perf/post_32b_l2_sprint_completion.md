# 32B L2 后性能冲刺完成报告

## 1. 范围与结论

本轮从 `0f8c107 完成初赛最终性能冲刺` 开始，只修改 `IP/myCPU`。基线为顺序
五级非对称双发、BHT + 64 项 BTB + RAS、DCache early restart +
hit-under-miss、64KiB 4-way 32B line unified blocking L2，CPU/SoC/DDR 为
70/100/200MHz。

最终只保留将 BTB 从 64 项扩为 128 项的轻量修改。正式板测两遍全部 20 项平均
SoC count 从 `84,845,574.5` 降到 `84,573,411`，实际时间从
`0.848455745s` 降到 `0.845734110s`，改善 `0.320775%`。两遍极差仅
`3,092` count，即 `0.003656%`，收益明显超过波动并达到 0.3% 保留线。

最终版本通过 58/58、两遍 20/20 和 70MHz routed timing；Linux 验证结果见第
8 节。除法仍使用工程中已经配置的 Xilinx IP，没有增加 CPU 对外调试接口。

## 2. FQ empty 排他归因

仿真完整 20 项的窗口周期为 `29,622,675`，FQ empty 共 `11,468,075`。新增计数
只存在于 `!SYNTHESIS` 且性能计数配置中，并由 `MYCPU_POST32_ATTR` plusarg 控制
打印，不进入最终综合硬件。固定优先级分类逐项满足总和守恒：

| 原因 | 周期 | FQ empty 占比 |
| --- | ---: | ---: |
| ICache/L2 等待 | 7,146,175 | 62.313640% |
| branch redirect 恢复 | 848,555 | 7.399280% |
| 同拍双消费后补充不足 | 1,404,384 | 12.246031% |
| 跨取指边界 | 1,875,749 | 16.356267% |
| request 未及时重发 | 0 | 0% |
| 后端反压 | 193,212 | 1.684781% |
| DCache/全局控制剩余项 | 0 | 0% |

因此前端空队列的首要来源是 ICache/L2 等待，其次是跨边界和双消费后的补充速度；
没有发现 request 丢失或无法解释的全局停顿。原始逐项结果在
`evidence/post_32b_l2_sprint/fq_branch_attribution.csv`。

## 3. 32B 到 64B L2 模型

访问流重放观察到 `7,067` 次 demand miss，其中 `3,420` 次可与相邻 32B line
合并。64B 区域内四个 16B 子块有效利用率为 `94.084737%`。乐观模型将 miss
估为 `3,625` 次，但 DDR beat 从 `56,536` 增至 `58,000`；按当前 blocking
refill 等待估算，完整 20 项最多只节省 `37,874.98` cycle，即 `0.127858%`。

该上限没有达到 0.3% 的实现门槛，而且尚未计入更宽阵列、dirty victim 四次 16B
写回和时序风险，因此没有实现 64B L2 line。模型和逐项数据分别保存在
`l2_32b_64b_model_summary.txt` 与 `l2_32b_64b_model.csv`。

## 4. 分支错误归因

| 类别 | 次数 | FQ flush 损失周期 | 平均损失 |
| --- | ---: | ---: | ---: |
| BTB miss | 99,064 | 225,557 | 2.277 cycle |
| BHT 方向错误 | 292,625 | 590,863 | 2.019 cycle |
| JIRL 目标错误 | 691 | 1,463 | 2.117 cycle |
| RAS 错误 | 156 | 312 | 2.000 cycle |
| 其他 | 0 | 0 | 0 |

64 项 BHT 观察到 `191,117` 次不同 PC 的同索引切换，其中 `80,908` 次方向相反；
BTB 索引冲突计数为 `227,094`。热点主要集中在条件分支，例如
`0x1c000b00`、`0x1c000aec`、`0x1c000ac4`，聚合错误分别为 9,428、9,258、
9,088 次。BHT 扩到 128 项仅改善 `0.046353%`，不足以保留；BTB 容量冲突更适合
本轮的低风险扩表。完整热点位于 `branch_hot_pc.csv`。

## 5. DCache 到 Fetch Queue 关键路径

基线最差路径已经是 DCache 到前端队列的跨模块控制路径。本轮最终 routed path：

- 起点：`dcache/main_state_reg[1]`；
- 终点：`if_stage/fetchq_mem_reg[0][badv][2]/R`；
- 经过 DCache way/tag 状态、victim dirty、MEM/EX CACOP pending、
  `es_allowin`、`ds_pop_two`、FQ count 和预测字段复位控制；
- 22 级逻辑，data path `13.683ns`，其中逻辑 `3.319ns`、布线 `10.364ns`
  （`75.743%`）；显著扇出包括 CPU clock 29,053、预测状态节点 334、DCache
  TAGV 节点 74。

候选“去掉 slot1 inflight forward”试图缩短 allowin 依赖，但完整 20 项仿真回退
约 `0.04460%`，50MHz 综合时序也明显恶化，因此完全回退，没有为了时序破坏现有
旁路。标准 Explore route 一致得到 WNS `-0.002ns`；在同一已布线设计上执行
`phys_opt_design -directive AggressiveExplore` 后达到 WNS/WHS
`+0.012/+0.054ns`，所有网络完成布线且无 routing error。最终没有保留未经性能
证明的通用流水级或跨模块 RTL 重构。

## 6. 候选 A/B

仿真完整 20 项用于独立筛选：

| 候选 | 基线 cycle | 候选 cycle | 变化 | 决策 |
| --- | ---: | ---: | ---: | --- |
| 去掉 inflight forward | 29,622,675 | 约 29,635,887 | +0.04460% | 性能、时序均回退 |
| BHT 64 -> 128 | 29,622,675 | 29,608,944 | -0.046353% | 未达门槛 |
| BTB 64 -> 128 | 29,622,675 | 29,499,841 | -0.414662% | 进入正式验证 |
| L2 32B -> 64B | 模型 | 模型 | -0.127858% | 未达到实现门槛 |

BTB128 仿真逐项 A/B 在 `btb128_full20_ab.csv`。正式板测逐项均值在
`btb128_70mhz_hw_ab.csv`；少量程序有微小回退，最大为 `fireye_I2 +0.094107%`，
但总成绩稳定改善，没有明显单项风险。

| 轮次 | 通过 | SoC count 总和 | 实际时间 |
| --- | ---: | ---: | ---: |
| baseline mean | 20/20 | 84,845,574.5 | 0.848455745s |
| BTB128 run1 | 20/20 | 84,571,865 | 0.845718650s |
| BTB128 run2 | 20/20 | 84,574,957 | 0.845749570s |
| BTB128 mean | 20/20 | 84,573,411 | 0.845734110s |

## 7. 时序、资源与频率

最终 70MHz post-route physical optimization 结果：

| 项目 | 结果 |
| --- | ---: |
| WNS / TNS | +0.012ns / 0 |
| WHS / THS | +0.054ns / 0 |
| LUT / FF | 51,985 / 38,053 |
| RAMB36 / RAMB18 | 18 / 3 |
| BRAM tile / DSP | 19.5 / 8 |
| fully routed nets / routing errors | 75,808 / 0 |

按 `14.286ns - 0.012ns` 粗略估计时序上限约 `70.059MHz`，没有足够余量提高到
71MHz。资源报告采用 hierarchical utilization 口径；基线文档中的
50,533 LUT、34,362 register、20.5 BRAM tile、8 DSP 来自不同报表口径，不能将
差值全部归因于 BTB。

## 8. 验证门槛

- `git diff --check`：通过；
- 当前 profile 整核 Verilator lint：无 error；保留既有宽度、未使用信号等告警；
- L2 directed test：`PASS: l2_cache directed tests`；
- 正式功能测试：70MHz 性能 bitstream 加载 `nscscc_func`，返回 `3a00003a`，
  LED0/LED1 均为 1，即 58/58；
- 正式性能测试：同一 bitstream 连续两遍均为 20/20；
- Linux：本轮当前 RTL 的 Verilator 模型启动 Linux 5.14，执行 `/init`，交互后
  到达 `/ #`；日志中无 `Kernel panic`、`Oops` 或 `BUG:`；
- direct Difftest：10/10。此前把 testbench 与运行阶段都设为
  `TRACE_COMP=n`，实际没有编译进直接 Difftest，形成的 8/10 观察不能作为验证
  结论。按正确口径以 `TRACE_COMP=y` 编译 testbench、以 `TRACE_COMP=n` 运行，
  从而绕过 golden trace 文件比较但保留 NEMU 逐提交比对；固定总线随机种子
  `5570815` 下，补跑 `func_lab15`、`func_lab19` 均出现 `Difftest enabled`、
  `Reached test end PC` 和 `END by Syscall`，分别在 `891,176`、`894,993`
  cycles 正常结束，未出现寄存器、CSR、访存或 PC 差异。与此前同一正式候选已通过
  的其余 8 项合计为 10/10。

最终 bitstream SHA-256 为
`aa19ef3f5279b2627c6c5a87ea2392ceb7ee1bdf77e9050a2abe60aca9bb4689`。

直接 Difftest 的精简证据见
`evidence/post_32b_l2_sprint/btb128_direct_difftest_results.txt`。

## 9. 最终配置与回退点

最终 profile 保留：BHT、128 项 BTB、RAS、DCache early restart、
hit-under-miss、64KiB 4-way 32B line unified blocking L2，CPU/SoC/DDR 继续为
70/100/200MHz。回退点为起始提交 `0f8c107` 的 64 项 BTB 配置；本轮只形成一个
中文提交，不包含 OOO、完整顺序双发、gshare/TAGE、L3、多 MSHR 或 64B L2。

## 10. 后续 Direct/DMW 修正

### 10.1 根因与实现

`RUN_FUNC_TEST`/`RUN_PERF_TEST` 会裁掉全相联 TLB，但旧实现同时把 EX 数据地址
固定为 VA=PA，并在性能 profile 中把全部 `0x1xxxxxxx` 访问硬编码为 cached。
这与 `nscscc_perf/start.S` 的启动协议不一致：软件先写 `DMW0=0x9`，以 uncached
窗口搬运 `.data`、清零 BSS，随后再写 `DMW0=0x19` 切到 cached。旧硬编码会在
初始化阶段建立 DCache 行，增加后续访问和一致性开销。

修正后只裁掉 TLB 查询和分页异常，Direct/DMW 仍按 `CRMD.DA/PG/DATM` 以及
`DMW0/DMW1.VSEG/PSEG/PLV/MAT` 选择物理地址和缓存属性。Linux profile 不定义
`MYCPU_DISABLE_TLB_MMU`，其完整 TLB/DMW 路径在预处理后没有变化。

### 10.2 完整性能 A/B

修正前当前基线两遍 SoC count 为 `84,743,120` 和 `84,744,115`，均值
`84,743,617.5`。修正后三遍均为 20/20：

| 轮次 | SoC count | CPU count | 结果 |
| --- | ---: | ---: | --- |
| DMW run1 | 83,725,741 | 57,874,703 | 20/20 |
| DMW run2 | 83,725,072 | 57,874,276 | 20/20 |
| 正时序 bitstream run3 | 83,724,092 | 57,873,580 | 20/20 |
| 三遍均值 | 83,724,968.3 | 57,874,186.3 | 20/20 |

SoC count 减少 `1,018,649.2`，改善 `1.202036%`，同频加速比
`1.012166612x`；100MHz SoC 时钟下实际时间由 `0.847436175s` 降为
`0.837249683s`。三遍极差仅 `1,649` count，即 `0.001970%`，收益显著超过波动和
0.3% 保留门槛，因此保留。

### 10.3 时序、资源与验证

标准 `Performance_Explore` 的首次 route 为 WNS `-0.495ns`，最差路径仍是 DCache
TAGV 到 MSHR 控制，并不经过新增 DMW 译码。对同一 routed checkpoint 执行
post-route `phys_opt_design -directive AggressiveExplore` 后，最终 WNS/TNS 为
`+0.013ns/0`，WHS/THS 为 `+0.050ns/0`；`77,227` 条可布线网络全部完成，路由
错误为 0。不要在 post-route physopt 后再次调用 `route_design`，否则会扰动已经
优化完成的合法布线。

当前层次资源口径为：全 SoC `53,737 LUT / 38,461 FF / 18 RAMB36 /
5 RAMB18 / 8 DSP`；CPU 层次为 `41,397 LUT / 24,345 FF / 16 RAMB36 /
4 RAMB18 / 8 DSP`。正时序 bitstream SHA-256 为
`2bb0f8d0b13f3ace092df69c9b0c47e55fdd18cde2512afab5271275bd5a4665`。

- 正时序 bitstream 再跑完整性能测试：20/20；
- 同一 bitstream 加载 `nscscc_func`：`3a00003a`，LED0/LED1 均为 1，即 58/58；
- Linux profile 的两处有效 RTL 均与修正前相同：顶层继续传真实 CRMD，EX 继续
  选择完整 TLB 分支；沿用当前提交已验证到 `/ #` 的 Linux 路径；
- `git diff --check`：通过。

证据位于 `evidence/post_32b_l2_sprint/` 下的 `dmw_69mhz_*.csv`、
`dmw_69mhz_postphys_timing_summary.rpt.gz`、route status 和 utilization 报告。
