# 高性能 Cache 完整路线审计

## 2026-07-30 性能口径修正

M0-M20 期间以及本路线更早保存的 `nscscc_perf` 板测，都发生在 `3401bea`
修复性能配置的数据 Cache 属性之前。当时普通 `0x1xxxxxxx` DDR 数据实际走
uncached，故这些测试可以保留为旧配置的正确性、时序、资源和重复运行证据，
但不能证明 DCache 高级结构的性能收益。下文 early restart、hit-under-miss、
writeback buffer 和 exact LRU 的“正式 A/B 为负”均应理解为历史结论；修复后的
O3 复评及触发数据见 `docs/perf/evidence/prelim_ooo/o3_cache_reevaluation.md`。
最终顺序 M0 的逐项 20 项 SoC count 复评见
`docs/perf/final_cache_reevaluation.md`，其结论覆盖下文历史默认决策。

## 最终配置

本路线从 `1a990fd` 后的实际工作区建立 M0，完成 M0-M19。当前默认硬件为分离式
8 KiB、2-way、16 B line 的 blocking L1I/L1D，random replacement，单 outstanding，
write-back/write-allocate DCache，以及 64 KiB unified blocking L2；不实现 L3。
M1 请求 generation/kill 和 M2 显式 one-MSHR 默认保留。最终默认开启：

- `MYCPU_ENABLE_DCACHE_EARLY_RESTART`
- `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS`
- `MYCPU_ENABLE_L2_CACHE`

以下实验宏默认关闭：

- `MYCPU_ENABLE_DCACHE_MISS_MERGE`
- `MYCPU_ENABLE_DCACHE_MULTI_MSHR`
- `MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER`
- `MYCPU_ENABLE_EXACT_LRU`

## 阶段矩阵

| 阶段 | 交付与证据 | 决策 |
| --- | --- | --- |
| M0 | 冻结 L1/AXI/CACOP/LLSC 基线，建立精确 trace 和离线参数模型 | 默认基线 |
| M1 | generation、kill、alive、response-once 贯穿 core/wrapper/MSHR | 默认保留 |
| M2 | 显式 one-MSHR blocking DCache 和 beat/install 断言 | 默认保留 |
| M3 | critical word 寄存响应、kill 抑制、整行后台完成 | A，修正后默认开启 |
| M4 | WRAP/bridge 无板级协议保证，禁止伪造多次单拍 refill | C，文档否定 |
| M5 | different-set load hit-under-one-miss | A，修正后默认开启 |
| M6 | 两个 same-line load waiter、独立 kill/response；direct 无收益 | B，默认关闭 |
| M7 | 2-entry 内部 MSHR 队列；bridge 无 AXI read ID，非真实并发 | B，默认关闭 |
| M8 | 1-entry dirty eviction buffer、read priority、CACOP 共用写回 | B，默认关闭 |
| M9 | 重新评估 ordered store buffer；当前顺序核无收益且缺 commit queue | C，文档保留 |
| M10 | 模型比较容量/way/line，实际实现 2-way exact LRU；正式 A/B 为负 | B，默认关闭 |
| M11 | conflict miss 仅占约 0.1%-0.2%，Victim Cache 成本不成立 | C，数据否定 |
| M12 | 64 KiB、4-way unified blocking L2，完整 MMIO/CACOP/Linux | A，修正后默认开启 |
| M13 | L2 Tree-PLRU/SRRIP/DRRIP 模型与 direct A/B；PLRU 最稳 | PLRU 基线 |
| M14 | I next-line 模型 accuracy 5.78%、流量 +87.46%，结构也会阻塞 demand | C，数据否定 |
| M15 | D next-line/stride/stream 有覆盖潜力，但缺独立 prefetch MSHR | C，文档保留 |
| M16 | PRELD 当前保持无异常 no-op；缺低优先级非阻塞预取路径 | C，文档保留 |
| M17 | 8 KiB/16 B 满足 VIPT 几何，但翻译路径不是 routed 瓶颈 | C，保持 PIPT |
| M18 | 2-way mux 非关键路径，流水化会增加 load-use latency | C，文档否定 |
| M19 | 双请求协议、bank conflict/replay/identity 已定义，缺第二 AGU/LSQ | C，接口完成 |

未来乱序接口另在 `docs/arch/cache_lsq_interface.md` 定义 request ID、LQ/SQ/ROB
generation、kill、replay、MSHR full、bank conflict、store commit 和 fence drain。
当前接常量的字段与需要由 LSQ 替换的边界已明确，不留下半完成双端口功能 RTL。

## 历史性能结论

路线中曾默认开启的 early restart、hit-under-miss、writeback buffer 和 exact LRU 均完成
独立 bitstream 双遍 20/20 A/B，但普通 DDR 数据实际绕过 DCache。旧配置下四项
逐项几何收益分别为
`-0.039554%`、`-0.032736%`、`-0.028507%`、`-0.068782%`，因此全部改为默认关闭。
最终默认关闭配置两遍 CPU cycles 合计为 998,934,471 和 1,000,677,092，均值
999,805,781.5，自身波动 0.063254%。路线中默认行为相对 M0 的已记录差值只有噪声
量级，故当时累计收益记为 0。该结论不再用于修复后的 DCache 特性排序。

L2 开启最终版两遍为 1,015,846,340 和 1,015,725,044，均值 1,015,785,692，
自身波动 0.011941%；相对默认关闭增加 1.598301%，固定 60 MHz 下明确回退。性能版
仍满足 WNS/WHS `+0.113/+0.050 ns`，但本路线不把未实际提频的余量折算为性能。

上述 L2 回退也是旧配置历史结果。修正后在顺序 M0 early + HUM 基线上，70 MHz
两遍完整 20 项 SoC count 为 `86,252,509` 和 `86,245,439`，均值
`86,248,974`；相对不含 L2 的均值 `165,331,233.5` 改善 `47.832619%`，
两遍差异仅 `0.008197%`。因此最终决策改为默认开启 L2。

## 最终门禁

最终默认配置完成 L2 directed test、10/10 direct Difftest、58/58、两遍 20/20、
时序资源和 Linux `/ #`。所有保留的 B 类结构均有 directed test，宏关闭时不更新
实验状态并可被综合裁剪；最终独立 A/B 记录见
`docs/perf/evidence/final_cache_reevaluation/`。

作为最终采纳的最复杂 Cache 结构，L2 开启源码再次完成：

- standalone L2 directed test；
- 10/10 direct Difftest；
- Dhrystone 全校验和 CoreMark 10 iterations 四项 CRC；
- 同一 70 MHz bitstream 两遍 20/20，SoC count 均值 `86,248,974`；
- nscscc_func 58/58，返回 `3a00003a`；
- 性能实现 WNS/WHS `+0.071/+0.051 ns`；
- 60 MHz 功能实现 WNS/WHS `+0.255/+0.052 ns`；
- 40 MHz Linux 实现 WNS/WHS `+0.502/+0.056 ns`；
- PMON 和 Linux 两次 NAND 扫描、MTD 初始化及 Linux 5.14 `/ #`。

## 退出条件审计

退出条件 1-7 已由 M1-M10/M12 的实现和正式 A/B 满足；8 由 conflict-miss 数据明确
否定；9 由 PLRU/SRRIP/DRRIP 比较满足；10-11 由预取模型数据和 blocking 单端口限制
明确否定当前 RTL；12 已实现 merge 实验；13 已实现内部双 MSHR 接口并明确受无 AXI
ID bridge 限制；14-16 已完成 store、VIPT/pipeline/way prediction 和 dual-access
审计；17-18 由默认配置全门禁及各实验宏定向/A/B 证据满足；19 的剩余瓶颈如下；
20 明确不含 L3。因此本长期路线可以结束。

## 剩余瓶颈与迁移

当前主瓶颈仍包括单 outstanding、blocking refill 和单 memory port。旧 trace 的
L2 local miss 约 99.8% 来自性能 DDR 数据误走 uncached 的配置，不能再用于否定
L2；修正后的完整板测已经证明 L2 有大幅净收益。当前顺序核仍缺少足够独立访存来
利用 multi-MSHR、merge 和预取。

未来乱序四发应先接入 ROB/LQ/SQ generation 与 response tag，再升级带 AXI ID 的
多 outstanding bridge；随后启用多 MSHR、same-line merge、writeback buffer 和
hit-under-miss，最后重评 L2 容量与 DCache stream/stride prefetch。现有 one-MSHR、
kill/response-once、eviction buffer、L2 仲裁/CACOP 和 directed test 可复用；当前
内部双 MSHR 队列与未来双访存接口需要由真实 LSQ/双 AGU 驱动后再完成。
