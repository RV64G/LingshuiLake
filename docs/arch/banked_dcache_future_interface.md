# Banked DCache 与未来双访存接口

日期：2026-07-20
阶段：M19
审计起点：`c532b8e 评估Cache流水化与路预测`

## 当前实现边界

当前 core 只有一个 LSU/AGU，`mycpu_core`、`core_Cache_wrap.v` 和 `cache.v` 之间只有一组
data SRAM 请求。每个已接受请求有 16-bit generation，但没有第二 request ID、LQ/SQ
index 或双响应端口。

当前 DCache 已把每路 16 B line 的 data array 拆成 4 个 32-bit 单端口 RAM：

```text
word bank = physical_address[3:2]
bank row  = physical_address[11:4]       // 256 sets
way       = physical tag compare result
byte mask = wstrb[3:0]
```

两路各有 4 个 data bank，但所有 bank 共用同一个 `crt_index`，tag/valid 和 dirty 也只有
一个阵列读地址。一次 lookup 并行读两路的全部四个 bank，再按 offset 和 hit way 选择。
这是一种按 line word 分块的单请求阵列，不等于可同时接受两个独立地址的 banked DCache。

`cache_bank_mapping_tb.sv` 用四个不同 refill word 安装同一 line，验证 offset
`0/4/8/c` 分别返回 bank `0/1/2/3`；随后分别执行 full-word、低两 byte、byte2、
byte0+byte3 写入并逐 bank 读回，确认 byte mask 和邻 bank 不串扰。默认配置以及定义
`MYCPU_DISABLE_DCACHE_HIT_UNDER_MISS` 的逐 beat 安装配置均通过，Verilator 输出：

```text
CACHE_BANK_MAPPING_PASS
```

## 未来双请求协议

未来第二 AGU/LSQ 不应把现有单口信号简单复制。每个 `request[i]` 至少包含：

```text
valid, ready/accepted
request_id, generation, rob_generation
lq_index, sq_index
load/store, size, unsigned, byte_mask, store_data
physical_address, cacheable, exception_checked
speculative, killed
llsc, uncached_mmio, cacop_barrier
```

每个响应必须返回：

```text
valid, ready
request_id, generation, rob_generation, lq_index/sq_index
data, hit, miss, replay, replay_reason, killed
```

`request0` 是同拍 older，`request1` 是 younger。ready 必须逐请求明确；若实现不支持
younger-only accept，则 pair 仲裁应保证 `accept1 -> accept0`。请求一旦 accepted，其
identity 和 payload 在响应、kill 或 replay 前保持稳定，不能依赖动态 PC、数据内容或
提交 trace 反推归属。

可在 accept 前确定的冲突用 backpressure，不创建半请求；只有 tag/miss/MSHR 等必须在
lookup 后才能确定的情况才返回带原 identity 的 replay。replay 不得重复外部 refill、
store side effect 或 response。

## bank 方案

| 方案 | bank 选择 | row | 均匀 word 地址的同 bank 概率 | 结论 |
| --- | --- | --- | ---: | --- |
| 2 bank | `PA[2]` | `{set, PA[3]}` | 50% | RAM 较少，但双访问冲突高且与当前结构不同 |
| 4 bank | `PA[3:2]` | `set` | 25% | 与当前 line-word 分块一致，优先候选 |

以上概率只是两个独立均匀 word 地址的理论上界，不代表正式程序收益。实际还会受同 set
tag 端口、store 顺序、miss/MSHR、refill/install 和热点 stride 影响。当前单 LSU 的
吞吐上限仍是一拍一个请求；未来 4-bank 在无冲突双 hit 下的理论上限才是两请求/拍。

建议未来保留每 way 四个单端口 data bank，并为 tag read 提供两份镜像：

- request0/request1 访问不同 set 时，各用一份 tag 镜像，data bank 按 bank 分流；
- 同 set 时 tag 结果可共享，但两个请求仍分别做 tag/offset/identity 检查；
- refill、replacement、CACOP、valid/dirty/LRU 写同时更新两份 tag metadata；
- 仿真断言两份 tag/valid 始终一致；
- 不以异步寄存器 tag 阵列替换 BRAM，除非资源和 routed timing 数据支持。

复制 tag read 而不是复制完整 data array，能补齐两个 set 的 tag 带宽，又不会把 data
容量翻倍。若综合器提供满足频率的 true-dual-port tag RAM，也可比较，但不能假定 FPGA
read-during-write 语义与仿真自动一致。

## 冲突与顺序矩阵

| 组合 | 无 bank 冲突 | same-bank | same-line |
| --- | --- | --- | --- |
| load/load | 两个已确认 hit 可并行返回 | 同地址同 word 可广播一次读；其他情况 request0 优先、request1 replay/backpressure | 不同 word/bank 可共享 tag 后并行；未安装 line 或同行 MSHR 则 merge 或阻塞 |
| load/store | 仅当 store 已到可写阶段、不同 bank 且 LSQ 已排除别名时并行 | older store 对 younger load 需要 forwarding；无法完整覆盖则阻塞/replay younger | 必须按 byte overlap 做 forwarding/merge，不能让 load 读到旧数据 |
| store/load | older load 可读，younger store 只在 commit/取消边界完整时写 | request0 优先；younger store 保持在 SQ 或 replay | 不允许 younger store 在 older load 取数前改变可见数据 |
| store/store | 不同 bank 可在两个独立写口都具备且均已 commit 时并行 | 保持程序顺序；可在 SQ 合并，否则 request1 等待 | byte mask 按年龄合并，重叠 byte 以 younger 值为最终值；dirty 只更新一次 |

“不同 bank”不是充分条件。两个地址还必须完成物理地址确认、异常检查、LSQ 顺序检查，
并且不能是 uncached/MMIO、LL/SC、CACOP 或 barrier。当前顺序核没有 LSQ、第二 AGU 和
双 store commit 边界，因此这些双功能请求不能在本阶段接入。

## miss、refill 与维护仲裁

未来每个 lookup 结果分别返回 hit/miss/replay，并按 physical line address 查 MSHR：

- 同 line miss 必须 merge 或明确阻塞，禁止重复 fill；
- 两个不同 line miss 只有在 MSHR 和 AXI identity 都可用时才能各自分配；
- MSHR full 分别 backpressure/replay，不能覆盖已有项；
- waiter 保存 request ID、generation、LQ index、offset、size/sign、alive、response_sent；
- killed waiter 不响应，但无副作用 cached fill 可继续。

当前 refill 完成时会写目标 way 的全部四个 bank，因此 install 占用所有 bank。未来仲裁
固定为：可靠保存 dirty victim -> demand refill/install -> demand CPU access -> writeback
drain -> prefetch。install 与任一 CPU port 冲突时，CPU 请求在 accept 前 backpressure，
或对已接受 lookup 返回 replay；不能读取半安装 line。CACOP/invalidate 和 barrier 先 drain
需要序列化的请求、MSHR、store/writeback 状态，再独占 metadata/data bank。

同一 bank 的 refill beat 若改为逐 beat 写入，也不能在完整 valid 安装前被普通 hit 看见；
只有显式 MSHR same-line forwarding 可使用已返回 word。读失效优先不能覆盖未可靠保存的
dirty 数据。

## 不变量与 directed test 计划

未来双端口实现必须增加以下断言和测试：

1. 每拍两个不同 bank、不同 set load hit 均准确返回原 ID；
2. same-bank 仲裁只 accept 一次，request1 replay 后最终只响应一次；
3. 同 word 双 load 广播时两个 waiter 数据相同、identity 不混淆；
4. 同 line 不同 bank load 可共享 tag，不重复 LRU/fill side effect；
5. 所有 load/store 和 store/store byte overlap 组合遵守年龄与 forwarding；
6. request0 kill 不影响 request1，反之亦然；killed response 不写回或提交；
7. refill/install、store write、CACOP 与双 read 冲突时 priority/replay 唯一；
8. MSHR merge、多 MSHR 返回乱序和 AXI backpressure 下 response tag 正确；
9. macro 关闭后端口退化为当前单请求路径，hit latency、组合路径和状态更新不变；
10. 2-bank/4-bank mapping、跨 line、未对齐和 page 边界 directed test 全覆盖。

功能完成后才允许定义 `MYCPU_ENABLE_DUAL_DCACHE_ACCESS`，且默认关闭。开启版至少需要
双 AGU/LSQ 测试、10/10 direct Difftest、Dhrystone/CoreMark、58/58、Linux、一次
20/20、routed timing/resource；关闭版需证明综合回到单端口行为且不增加 hit path 延迟。

## M19 决策

本轮保留现有 4 个 line-word bank，并新增只用于仿真的映射测试；功能 RTL、默认宏、
固定 60 MHz 周期、资源和 Linux 行为均未改变。未来双访问依赖第二 AGU、LSQ、独立
request/response identity 和双 tag 带宽，属于 **C：只保留接口文档**；代码中不定义
`MYCPU_ENABLE_DUAL_DCACHE_ACCESS`，也不留下半完成双端口 RTL。

下一阶段完成 `cache_lsq_interface.md`，把本接口与未来 ROB、LQ/SQ、precise exception、
store commit、violation/retry 和 uncached serialization 对齐。
