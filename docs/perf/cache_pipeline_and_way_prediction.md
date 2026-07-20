# Cache 流水化与路预测审计

日期：2026-07-20  
阶段：M18  
审计起点：`61d8430 评估L1 VIPT进入条件`

## 当前结构与原始瓶颈

当前 L1I/L1D 均为 8 KiB、2-way、256 set、16 B line，tag/data RAM 为同步读，
每路包含 1 份 tag/valid、1 份 dirty 和 4 个 32-bit data bank。命中流水实际是：

| 周期 | 动作 | 已保存身份 |
| --- | --- | --- |
| N | core/wrapper 完成物理地址与属性判断；Cache 以 `addr_ok` 接受请求并把 `index` 送入同步 RAM | op、tag、index、offset、wstrb/wdata、size/sign、LL/SC、generation、alive/killed、trace PC/VA/flush generation |
| N+1 | `LOOKUP` 等待 `crt_index_r == rq_index`；两路 tag 并行比较，从两路和四个 word bank 输出中选择数据 | `rq_*` 请求寄存器；miss 时转存到 MSHR |
| N+1 | 普通 load/fetch hit 当拍产生 `cpu_data_ok`；store hit 转入写缓冲；miss 分配 MSHR | generation/alive/response_sent 保证响应唯一性 |

因此当前已经存在“request/index -> tag/data read + compare/select/response”两段时序边界，
并非整段组合 Cache。连续读命中时 LOOKUP 可同时接受下一请求，hit path 可以维持
每拍一请求；write hazard、miss、CACOP、refill/install 等结构冲突按现有规则阻塞或重试。

现有性能计数给出的原始瓶颈也不在额外的 hit response 等待：

- Dhrystone、CoreMark、stream_copy、inner_product、lookup_table、fireye_D1 的
  `load_hit_early_return_savable` 均为 0；
- Dhrystone/CoreMark 的 cached load 平均延迟分别为 1.08/1.02 cycle；
- 六项的 response 后压均为 0；
- 长尾来自 miss/refill、store 占用和 fireye_D1 的高 miss rate，而不是命中后缺少一级旁路。

## routed timing 证据

最新可读取的 routed report 为
`fpga/nscscc-team/run_vivado/project/loongson.runs/impl_1/soc_top_timing_summary_routed.rpt`，
生成于 2026-07-18。固定 60 MHz 下：

- 全设计 WNS `+0.134 ns`、WHS `+0.050 ns`；
- CPU 时钟域 WNS `+0.134 ns`、WHS `+0.064 ns`；
- CPU 最差 10 条 setup path 都是高扇出 reset 到 BTB 寄存器，最差 15.943 ns
  data delay 中 reset route 占 15.564 ns；
- 列出的最差路径不含 L1 tag compare、data bank、way mux 或 Cache response。

按该报告的 16.667 ns 约束和 WNS 机械换算，最差路径仅对应约 60.49 MHz；这是
reset 路由给出的上限，不是 Cache datapath 的 Fmax。报告早于 M10 exact-LRU 及后续
Cache 修改，不能代替当前 HEAD 的最终时序门禁，也不能据此声称当前设计只能运行在
该频率。现有证据只能证明：在这份已路由实现中，切分 Cache 不能改善全设计关键路径。

固定 60 MHz 性能与可提频结果必须分开判断。本轮不增加架构周期，所以固定 60 MHz
行为和周期数保持不变；由于没有当前 HEAD 的定点 Cache path 路由报告，不虚构可提频
收益。

## 流水化候选

| 候选切分 | 可能收益 | 当前代价与结论 |
| --- | --- | --- |
| request/index | 已由请求寄存器和同步 RAM 边界实现 | 保持现状 |
| tag/data read -> compare/select | 可缩短较高相联度下的比较和 mux 路径 | 当前 2-way 且 routed top path 不在 Cache；新增一级会使普通 load-use 至少多等 1 cycle，否定 |
| compare/select -> response | 可隔离大扇出响应网络 | 当前命中当拍返回且 response 后压为 0；新增一级没有固定 60 MHz 收益，否定 |
| VA probe -> PA confirm | 可与 TLB 并行 | 属于 M17 的 VIPT probe/confirm 方案；当前 timing 未证明翻译路径关键，保持 PIPT |

如果未来加入任何一级，不能只延迟 `valid`。每一级至少携带：

- request ID/generation、valid、killed/alive、response_sent；
- PA tag/index/offset、VA/PC trace identity、cached/uncached 与异常确认；
- load/store、size/sign、wstrb/wdata、LL/SC、CACOP/barrier 分类；
- MSHR/waiter identity、predicted way、actual way、replay reason；
- refill/install generation、bank conflict 与 response destination。

flush、exception、ERTN、interrupt 或分支 redirect 只 kill 匹配 generation 的架构响应；
已发出的无副作用 cached fill 可继续安装。被 kill 的 stage 不更新 LRU/dirty、不产生
`data_ok`，也不提交。流水 backpressure 时各级 identity 必须保持稳定，同一请求最多
accept、发送、响应一次，同一 fill 最多安装一次。

## way prediction

当前不满足 M18 规定的三个进入条件：

1. L1 是 2-way，不是 4-way 或更高；
2. 两路 tag/data 并行读取，命中后只有 2:1 way 选择；已路由 top path 没有该 mux；
3. 没有需要用 prediction 消除的独立 Cache 响应级，预测也不能减少同步 RAM 读周期。

在当前阵列上增加 predictor 仍需读取两路数据才能保证单拍确认，不能节省 BRAM 访问；
若只读预测路，则 mispredict 必须再读另一 way，增加 replay、metadata、错误路径状态和
load-use 尾延迟。当前没有准确率或关键路径收益来抵消这些代价。

未来 L1 扩为 4-way 及以上且 way mux 成为 routed critical path 后，候选预测器可按
`set index -> last-hit way + confidence` 起步。预测命中只有在 physical tag 确认后才能
响应；预测错误返回 `replay`，保留原 request identity，禁止错误数据、重复外部请求、
重复响应和次序越过。至少记录 prediction/confirmed/mispredict、accuracy、replay cycle、
load-use 增量、各 benchmark 固定频率周期、WNS/WHS 和资源，再决定是否保留。

## 验证与决策

本阶段没有修改 RTL，未新增功能行为，默认宏集合、仿真结果、资源和性能均继承
`61d8430`；不需要伪造一次无行为差异的 A/B。代码中不存在
`MYCPU_ENABLE_CACHE_WAY_PRED`，也没有注释保存的半完成 predictor。

M18 决策为 **C：只保留文档**。理论上的上界是去掉一个已经不存在的额外 hit wait，
当前测得为 0 cycle；强制增加 response stage 反而会扩大 load-use 回退。重新进入必须
同时满足：

1. 用当前 HEAD 生成 routed report，并定点报告 ICache/DCache RAM output -> tag compare
   -> bank/way select -> core response 路径；
2. Cache 路径成为目标频率的真实限制，而非 reset、前端或其他路径；
3. 流水级能维持每拍一请求，且固定 60 MHz 的 load-use/20 项回退可接受；
4. way prediction 还需 L1 至少 4-way、测得足够准确率，并通过 kill/mispredict/replay
   directed test。

下一阶段进入 M19，定义 banked DCache 和未来双 AGU/LSQ 的双请求边界；当前单 LSU
不强行构造第二个功能请求。
