# 双发利用率与存储系统连续优化基线

日期：2026-07-17

## 版本边界

| 项目 | 内容 |
| --- | --- |
| 分支 | `feat/frontend-memory-roadmap-v1` |
| 基线提交 | `8d7eb4b 增加slot1在途结果前递` |
| 默认预测器 | BTB + 2-bit BHT + RAS |
| 发射能力 | slot0 完整单发，slot1 保守 simple ALU |
| 提交结构 | 4R2W、双写回、双提交、双 Difftest commit |
| 固定频率 | nscscc-team 60 MHz |

本路线只修改 `IP/myCPU`。不修改 DMW/TLB/MAT、设备窗口 cache 属性、除法 IP、
外部 SoC 接口和稳定的 debug/Difftest 结构。仓库中原有的 `sram_axi_bridge_2x1.v`
与 `tlb.v` 工作区修改不属于本路线，不读取其差异、不覆盖、不提交。

## 已验证基线

上一提交已经完成完整验证：10 个 Verilator 功能 Difftest、CoreMark CRC、
nscscc_func 58/58、nscscc_perf 20/20 的关闭/开启 bitstream 各两遍、时序资源和
Linux shell。正式 nscscc_perf 两遍均值的 CPU/SoC 几何平均收益为
`+0.1934%/+0.1772%`。默认版本全设计 WNS/WHS 为 `+0.134/+0.050 ns`，CPU 时钟域
为 `+0.134/+0.064 ns`；当前属于谨慎推进区间。

## 本轮复跑

构建使用 `CPU_2CMT=y`、完整 TLB/MMU 配置、NEMU direct Difftest，并只通过
`MYCPU_ENABLE_PERF_COUNTER` 打开仿真统计：

```sh
cd /home/raychane/Desktop/chiplab/sims/verilator/run_prog
make -B testbench CPU_2CMT=y TRACE_COMP=y RUN_C=y RUN_FUNC=n \
  EXTRA_VFLAGS='-DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make simulation_run_prog RUN_SOFTWARE=coremark TRACE_COMP=n \
  TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
make simulation_run_prog RUN_SOFTWARE=dhrystone TRACE_COMP=n \
  TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
```

| 测试 | 结果 |
| --- | --- |
| CoreMark 10 | `5,021,690 ticks`，`1.991361 CoreMark/MHz`，CRC `e714/1fd7/8e3a/fcaf` 正确，Difftest 到 test end |
| Dhrystone | `56,275 Dhrystones/s`，所有 should-be 正确，`16,015,554` total clocks，Difftest 到 test end |

Dhrystone 的计时窗口只有 1,776 cycles，冷启动占比过高；后续方向以 CoreMark 10
窗口和正式 nscscc_perf 为主要判断依据。

## CoreMark 10 窗口快照

| 指标 | 数值 |
| --- | ---: |
| window cycles / commits / IPC | 5,021,689 / 2,469,457 / 0.491 |
| FQ empty cycles | 2,263,514（45.074%） |
| FQ empty after pop | 1,937,076 |
| FQ empty single-outstanding gap | 84,415 |
| FQ empty redirect gap | 82,223 |
| ICache miss / refill wait cycles | 12,943 / 116,505 |
| 同行第二字有效 / 入队 | 1,818,831 / 580,121 |
| 因类型/控制限制未入队 | 1,090,498 |
| 因预测 taken 未入队 | 148,148 |
| 跨 8B 边界 | 574,974 |
| pair issued / slot1 committed | 382,138 / 377,729 |
| memory wait data_ok | 14,497（0.289%） |
| load-use total | 49,024（0.976%） |

## 基线结论

1. 当前窗口第一瓶颈仍是前端供给：FQ 空周期约 45.1%，远高于 memory data-ok
   等待的 0.289%。
2. 同行第二字已经由 ICache 返回，却有 109.0 万次因“能否立即作为 slot1 执行”
   的类型门控而未进入 FQ。入队策略与执行能力耦合，是可直接验证的优先候选。
3. 不能仅用现有 `same_line_slot1_blocked_by_not_simple` 推导收益。M1 必须按真实
   slot0 发射脉冲做排他归因，并统计这些丢弃是否随后造成重新取指。
4. 在完成前端归因和首个行为 A/B 后，再用同一计时窗口重做 memory wait
   分解；不从全程序 UART 轮询数据推断普通 cache 性能。

## M4 后默认基线

M3 后按 `store_wait_actionable` 实验了一项严格有序 store buffer，完整结果见
`strict_ordered_store_buffer_v1.md`。六项定点仿真几何平均改善 `+0.9701%`，但官方
20 项关闭/开启各两遍的 CPU/SoC count 几何平均仅改善 `+0.0091%/+0.0091%`，小于
自身波动，并出现 fireye_A0 `-0.5970%` 回退。因此实验 RTL 已撤回，默认硬件行为仍为
M3 基线；新默认不定义 `MYCPU_DISABLE_STORE_BUFFER`，因为 store buffer 本身不再保留。

M4 的 10 项 Difftest、Dhrystone、CoreMark CRC、58/58、四轮 20/20、开关时序资源和
Linux `/ #` 均已完成。下一里程碑从无 store buffer 的最新默认状态审计 slot1 load，
不把定点程序收益冒充正式比赛收益。

M5 审计结果见 `slot1_load_v1.md`。严格 `slot1_load_actionable` 只有 stream_copy
达到 2.76%，其余五项均低于 1%，不满足实现完整 slot1 load 的前置条件。默认 RTL
未增加 slot1 load 请求、异常或提交状态，路线转入 M6 普通乘法与剩余依赖机会统计。

M6 严格 slot1 普通乘法机会仅 fireye_D1 有 1,765 次，占周期 0.046%，其余五项为
0；branch/store 严格机会也接近 0。结果见 `slot1_mul_opportunity.md`。这些方向均未
进入默认 RTL，路线继续到 M7 的现有 slot0 分支方向错误和 redirect 损失审计。

M7 按方向错误数据复测固定参数 gshare。六项仿真几何平均改善 `+0.3291%`，正式
20 项两遍 CPU/SoC 几何平均仅 `+0.0318%/+0.0036%`，低于波动，且全设计 WNS
只有 `+0.048 ns`。因此默认恢复 BHT，结果见 `branch_redirect_reevaluation_m7.md`；
当前默认 RTL 与 M3 提交保持一致，M4～M7 都没有遗留未证明收益的行为变化。
