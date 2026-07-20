# 未来乱序 LSQ/Cache 接口

日期：2026-07-20
审计起点：`a85f65d 定义未来双访存Cache接口`

## 设计边界

未来四发乱序核由 LSU/LSQ 负责程序顺序、地址消歧、store commit、memory violation 和
precise exception；Cache 负责按物理地址完成 cached request、miss merge、refill、
replacement、writeback 和带 identity 的 response/replay。Cache 不读取 ROB 内部状态，
也不能用 PC、数据内容或提交 trace 猜测请求身份。

当前顺序核不实现完整 LSQ。本文件定义迁移契约，不增加半完成乱序 RTL。

## 当前状态映射

| 未来语义 | 当前接线或常量 | 当前能力 |
| --- | --- | --- |
| request ID | 16-bit `data_request_generation` | 每次 SRAM accept 递增，可唯一匹配当前在途请求 |
| load queue index | 常量 0 / 不存在 | 未启用 |
| store queue index | 常量 0 / 不存在 | 未启用 |
| ROB generation | 常量 0 / 不存在 | 不得与 Cache generation 混用 |
| speculative | cached 请求可在 redirect 后 kill response；没有独立 bit | 部分语义已有，接口未拆出 |
| killed/alive | generation-matched kill、`response_alive` | cached fill 可继续，架构响应抑制 |
| response tag | generation | 无 LQ/SQ/ROB tag |
| miss/replay | miss 内部进入 MSHR；`addr_ok` backpressure | 无功能性 replay response |
| MSHR full | 通过 `addr_ok` 隐式阻塞 | 无独立原因码 |
| bank conflict | `write_stall`/FSM 隐式阻塞 | 单请求，无双 port conflict |
| violation/retry | 不存在 | 顺序流水无需 speculative load violation |
| uncached serialization | wrapper 单 pending token，等待 Cache/writeback 状态 | 保守串行 |
| fence drain | DBAR/IBAR 沿顺序流水执行，IBAR 驱动 ICache flush | 无显式 LSQ drain 握手 |
| store commit | 不存在 | 当前 store 在顺序、异常检查后的隐含边界进入 Cache |
| store-to-load forwarding | 不存在多项 store queue | 同步 Cache 顺序避免年轻 load 越过 |
| precise exception | EX 完成 TLB/权限/对齐检查，redirect kill cached response | 适用于当前单在途顺序请求 |

generation 是 Cache request lifetime identity，不是 ROB wrap generation。未来应组合
`request_id + rob_index + rob_generation` 防止 ROB index 重用；LQ/SQ index 用于队列项
定位，不能互相替代。

## 请求与响应类型

建议 LSU 到 Cache 的每个请求 lane 使用以下语义包：

```text
cache_request:
  valid, ready
  request_id
  rob_index, rob_generation
  lq_valid, lq_index
  sq_valid, sq_index
  op(load/store/software_prefetch)
  paddr, line_offset, size, unsigned
  store_data, byte_mask, store_committed
  cacheable, speculative, killed
  llsc, acquire_release

cache_response:
  valid, ready
  request_id
  rob_index, rob_generation
  lq_valid, lq_index
  sq_valid, sq_index
  data
  hit, miss_completed
  replay, replay_reason
  exception_valid, exception_code
```

普通 Cache 请求只能在地址翻译、MAT、权限和对齐检查完成后发送，因此 cached response
通常不产生新架构异常；异常字段保留给协议错误或未来 page-walk/translation 合并接口，
不能让预取异常进入 ROB。软件/硬件 prefetch 不分配架构 response，资源不足时静默丢弃。

请求在 `valid && ready` 时 accept。accept 后 payload 和 identity 固定；response 在
`valid && ready` 时消费。Cache 可以在 accept 前以 ready backpressure，也可以对已经
accept、lookup 后发现资源冲突的请求返回 replay，但二者不能同时让同一请求形成两个
lifetime。每个 lifetime 最多 accept、外发、响应一次；replay 后由 LSU 分配新的
request ID，旧 lifetime 已结束。

建议 replay reason 至少区分：

```text
MSHR_FULL, BANK_CONFLICT, SAME_LINE_BUSY, SET_INSTALL_CONFLICT,
WRITEBACK_RAW, MAINTENANCE_DRAIN, ORDERING_RETRY
```

Cache 返回的是结构性 retry，不负责报告 load/store memory violation。后者由 LSQ 在
older store 地址解析后检测，并以 ROB generation 精确 squash/reissue younger load。

## Load Queue

LQ 每项至少保存 PC、ROB identity、VA/PA、size/sign、executed、forwarded byte mask、
Cache request ID、response valid/data、exception、speculative、killed 和 replay count。

- load 只有在所有 older store 地址已知，或预测性放行策略允许时才向 Cache 发请求；
- 发请求前查询所有 older SQ entry，逐 byte 选择最近的 older producer；
- full coverage 直接由 SQ forwarding 完成，不访问 Cache；
- partial coverage 可同时读 Cache，再按 byte 合并；实现前可保守等待；
- older unknown-address store 后来与已执行 load 重叠时，LSQ 产生 violation，按 ROB
  generation squash load 及 younger 指令；
- Cache miss waiter 保存 LQ identity，kill 只移除 waiter 的响应资格，不强制取消 fill；
- response 到达已重用的 LQ/ROB index 时，generation 不匹配，必须丢弃。

load 可乱序完成，但只能由 ROB 按序提交。MMIO/uncached load 不进入普通 speculative
路径，只在到达 ROB head、older store 和 fence 条件满足后发出。

## Store Queue

SQ 每项至少保存 ROB identity、VA/PA valid、data valid、size、byte mask、exception、
committed、issued、completed、cache request ID 和 uncached/LLSC 属性。

- store 在地址/数据就绪后可参与消歧和 forwarding，但在 ROB commit 前不得产生不可撤销
  Cache/MMIO side effect；
- ROB 通过明确 `store_commit(sq_index, rob_generation)` 标记，不能把 Cache `addr_ok`
  当作 commit；
- committed stores 按程序顺序 drain，普通 cached store 可在 SQ 尾端做 same-line/byte
  merge，重叠 byte 由 younger committed store 覆盖；
- store miss/write-allocate 只有对应 store committed 后才能分配产生 side effect 的请求；
- exception/branch recovery 清除未 committed entry，已 committed entry 必须继续完成；
- Cache eviction buffer 保存被替换的 dirty line，不替代 SQ；SQ 保存架构 store，不替代
  writeback buffer。

store-to-load forwarding 由 LSQ 完成，因为只有 LSQ 同时知道年龄、未提交状态和全部
older store。现有 Cache byte-mask merge、line data 和定向测试可复用，但当前单项
write hit buffer 不能直接扩成乱序 SQ。

## MSHR 与响应归属

每个 MSHR 应保存 line identity、received mask、refill data、victim/writeback/install
状态和 waiter 数组。每个 waiter 独立保存：

```text
request_id, rob_generation, lq_index/sq_index,
offset, size, unsigned, alive, response_sent
```

- 同 line request merge 到已有 MSHR，禁止重复 fill；
- different-line request 在 MSHR 可用且 bridge 可区分返回时独立分配；
- MSHR full 返回 backpressure 或 `MSHR_FULL` replay；
- AXI response 必须用 ID 或严格 request FIFO 归属到唯一 MSHR；
- critical word 可提前响应多个 alive waiter，line 完整后只安装一次；
- killed waiter 不响应，其他 waiter 和 fill 不受影响；
- install、dirty victim、writeback buffer 和 bank arbitration 均不依赖 ROB 是否仍 alive。

当前 one-MSHR、两个 secondary waiter、默认关闭的第二 MSHR 排队项可复用字段和断言；
当前 bridge 没有 read ID，只能有一个外部 refill，必须在真正多 MSHR 前替换。

## 双 AGU、bank 与 replay

双请求沿用 `banked_dcache_future_interface.md`：4-bank 首选，bank=`PA[3:2]`。request0
older、request1 younger；same-bank 或 refill/install 冲突优先 request0，request1 在
accept 前 backpressure，或 accepted 后带原 tag replay。不同 bank 也必须有两份 tag
read 带宽并通过 LSQ ordering check，不能只凭 bank 不同就并行。

两个 response 可以同拍返回时，必须各有独立 valid/ready 和 tag；若只保留单 response
bus，则仲裁只影响完成带宽，不得丢失 loser，且不能让 younger response 覆盖 older
异常恢复信息。

## uncached、LL/SC、维护与 fence

uncached/MMIO 请求必须在 ROB head 串行执行：

1. 地址翻译、权限、对齐和属性已确认；
2. 所有 older store 已完成，相关 writeback/eviction RAW 已排除；
3. 没有 older uncached transaction；
4. younger memory request 不越过；
5. response identity 仍匹配 ROB generation 后才提交。

MMIO store 必须 committed 后发送，flush 后不能撤销已接受 side effect。普通 cached fill
可在后台继续，但同地址访问必须查询 MSHR/eviction buffer 或 drain，不能绕过未落内存的
dirty 数据。

LL/SC 保持专用 reservation identity。LL response 被 kill 不建立 reservation；SC 只在
ROB head/commit 边界检查并清除 reservation，不进入普通 store merge。任何 matching
store、CACOP 或架构要求的事件按现有 ISA 规则清除 reservation。

DBAR 的保守第一版 drain 条件为：older LQ 全完成、committed SQ 全 drain、uncached 队列
为空、需要序列化的 MSHR/writeback 状态完成。IBAR 在此基础上阻止新 fetch，完成 D-side
顺序后执行 ICache invalidate，再允许 younger fetch。CACOP 只在 ROB head 执行，独占
相关 Cache 层次并与 fill/install/writeback 明确仲裁。

## precise exception 与恢复

- TLB miss、页权限、ALE 等在 Cache accept 前写入 ROB/LQ/SQ，不发送普通 Cache 请求；
- branch mispredict、exception、ERTN、interrupt 以 ROB generation 广播 kill；
- 未 committed SQ entry 取消，已 committed store 不取消；
- alive 清零只抑制架构 response，允许无副作用 cached fill 安装；
- uncached/MMIO 一旦 accepted 必须序列化到完成，不能按普通 killed fill 丢弃；
- response、replay、violation 都先比对 ROB/LQ/SQ generation，旧 epoch 不能唤醒新 entry；
- ROB 仍按年龄提交，Cache response 乱序不改变 precise exception 点。

## 复用与替换矩阵

| 当前结构 | 乱序路线处理 |
| --- | --- |
| generation/kill/alive/response_sent | 直接复用语义，扩展为 request + ROB/LQ/SQ identity |
| one-MSHR received mask/refill/install | 直接复用并数组化 |
| secondary waiter | 直接复用概念，扩展 waiter 数和 response tag |
| eviction/writeback buffer | 直接复用，增加多项和同地址查询 |
| 4 个 line-word data bank | 直接复用布局，增加双 tag/read 仲裁 |
| L2 I/D 仲裁和替换模型 | 复用层次边界，升级 MSHR/bridge 并发 |
| 单 `data_sram_*` pending token | 替换为 1～2 lane decoupled request/response |
| 全局 16-bit generation | 保留为 request ID 来源之一，不替代 ROB generation |
| 单口 bridge、无 AXI read ID | 真多 MSHR 前必须替换 |
| 当前 store hit write buffer | 不作为 SQ；仅复用 byte write datapath |
| 顺序流水隐含 store commit | 必须替换为显式 ROB->SQ commit |
| wrapper 保守 uncached 仲裁 | 可作为第一版策略，接口改为显式 drain/empty |

## 验证门禁

未来接入按以下顺序推进：单 lane 带完整 tag -> 多 LQ waiter -> 显式 store commit/SQ ->
forwarding/violation -> 双 lane/banking -> 多 MSHR/AXI ID。每步至少验证：

- index wrap 与 generation mismatch；
- request/response backpressure 和任意返回延迟；
- branch/exception/interrupt 在 accept 前、同拍、response 前后注入；
- killed load miss fill 继续且不唤醒；
- committed/uncommitted store recovery；
- full/partial/无 overlap forwarding；
- unknown-address store violation 和精确 replay；
- MSHR full、same-line merge、bank conflict、response arbitration；
- MMIO、LL/SC、DBAR、IBAR、CACOP drain；
- 每请求/response/waiter/fill/store side effect 的 once-only 断言；
- Difftest、58/58、20/20、Linux、routed timing/resource。

## 决策

本阶段为 **C：接口文档保留**。当前没有 rename/ROB、LSQ、第二 AGU、多端口 PRF 或
AXI ID，不能留下半完成 RTL。默认硬件、宏、性能和时序均不改变。下一步进入全路线
收尾：以 M0 为基准整理特性矩阵、正式性能证据、默认/实验配置、剩余瓶颈和乱序迁移
说明，再按退出条件补齐缺失门禁。
