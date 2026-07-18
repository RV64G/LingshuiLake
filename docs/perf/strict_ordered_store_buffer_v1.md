# 严格有序存储缓冲实验

日期：2026-07-18

## 方向与边界

M3 在 `inner_product`、`lookup_table` 和 `fireye_D1` 中分别测得
`1,000,471`、`224,870` 和 `290,766` 个 `store_wait_actionable` 周期，因此 M4
只实验一个一项严格有序 store buffer。关闭宏为
`MYCPU_DISABLE_STORE_BUFFER`。

实验实现只接收已完成 TLB、MAT、权限和对齐检查的普通 cached store。uncached/MMIO、
SC、CACOP 和异常请求仍走原同步路径；buffer 未排空时阻止任何年轻 load/store/CACOP，
DBAR/IBAR 也等待旧 store 完成。entry 捕获当拍若 DCache ready 则同步发出，请求只接受
一次、响应只消费一次；flush 不杀死已经提交给 buffer 的旧 store。没有修改外部 Cache、
AXI、TLB、MAT、设备窗口、除法 IP、双提交或 Difftest 接口。

## 仿真正确性

| 项目 | 结果 |
| --- | --- |
| `git diff --check`、Verilator lint、`CPU_2CMT=y` 开关构建 | 通过；无 Error、UNOPTFLAT、MULTIDRIVEN、LATCH |
| 10 项 direct NEMU Difftest | 10/10，均到 test end，无 mismatch |
| Dhrystone | 所有 should-be 正确 |
| CoreMark 10 | CRC `e714/1fd7/8e3a/fcaf` 正确，validated |
| 代表项 | stream_copy、inner_product、lookup_table、fireye_D1 均 PASS |
| 请求生命周期 | 六项 capture 与 complete 相等，preaccept response 均为 0 |

固定随机总线延迟下的 `rdtimel.w` 窗口 A/B：

| 程序 | 关闭周期 | 开启周期 | 改善 |
| --- | ---: | ---: | ---: |
| Dhrystone | 58,928 | 58,810 | +0.2006% |
| CoreMark | 5,011,599 | 5,010,387 | +0.0242% |
| stream_copy | 134,767 | 134,746 | +0.0156% |
| inner_product | 3,044,019 | 2,978,801 | +2.1894% |
| lookup_table | 1,226,383 | 1,207,282 | +1.5821% |
| fireye_D1 | 3,875,731 | 3,805,953 | +1.8334% |
| 六项几何平均 |  |  | **+0.9701%** |

开启后六项 `store_wait` 都降为 0；对应 `memory_wait_cycle` 从
`6499/171478/28117/1001267/236029/924740` 降为
`5838/169854/28072/935110/222489/852371`。等待转移到严格排序下的年轻请求
`addr_ok` 阻塞，不能把 `store_wait=0` 本身当成全部收益。

## 官方上板 A/B

开启、关闭版本均由同一源码生成 60 MHz bitstream，各上板两遍。四轮均为
`nscscc_perf 20/20`，所有 `correct_flag=1`。

| 指标 | CPU count | SoC count |
| --- | ---: | ---: |
| 20 项两遍均值几何平均改善 | **+0.0091%** | **+0.0091%** |
| 最大改善 | fireye_D1 `+0.5118%` | fireye_D1 `+0.5117%` |
| 最大回退 | fireye_A0 `-0.5970%` | fireye_A0 `-0.5967%` |
| 关闭版最大两遍波动 | `1.0268%` | 同量级 |
| 开启版最大两遍波动 | `0.2217%` | 同量级 |

正式 20 项几何平均远小于两遍自身波动，不能宣称性能提升。定点仿真的明显改善说明
结构确实隐藏了部分 store 等待，但没有转化为稳定的比赛总分收益。

## 时序、资源与系统

| 60 MHz nscscc-team | WNS/WHS | CPU WNS/WHS | u_cpu LUT/FF | BRAM18/DSP |
| --- | --- | --- | --- | --- |
| 关闭 | +0.177/+0.054 ns | +0.177/+0.055 ns | 18,227/12,651 | 4/8 |
| 开启 | +0.298/+0.036 ns | +0.298/+0.058 ns | 18,346/12,725 | 4/8 |

开启增加 119 LUT、74 FF，仍满足时序。开启版上板功能测试返回 `3a00003a`，即
58/58。Linux `system_run` 40 MHz 当前 RTL bitstream 的 WNS/WHS 为
`+0.912/+0.052 ns`；PMON 从 NAND 加载 Linux 5.14，执行 `/init` 和
`/etc/profile` 后到达 `/ #`，无 panic。

## 决策

该结构正确且定点测试有效，但官方收益落在噪声内，也不是 slot1 load 或后续统计的
必要基础。按长期目标的保留规则撤回 store buffer RTL，默认版本继续保持 M3 行为。
M4 结论记录在本文件，不保留不产生正式收益的资源开销。下一步进入 M5 审计：先用
最新默认版本确认 `slot1_load_actionable` 是否足以覆盖精确异常、请求生命周期和时序成本；
数据不足时以 prototype 证伪后转 M6，不直接默认启用。
