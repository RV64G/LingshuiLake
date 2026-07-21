# Cache/LSU 下一阶段：one-MSHR DCache

日期：2026-07-19

## 选择

下一阶段只选择 **one-MSHR non-blocking DCache**。不同时加入 store queue、LSQ、L2、
第二个 miss、乱序返回或更深 LSU 流水。

选择依据：M1 六项共有 152,885 次 cached load miss，`early_restart_savable` 为
555,311 cycles，critical 后仍因 refill 阻塞的 other-set 请求尝试为 120,644 cycles。
这同时支持 early response 和 hit-under-one-miss；M5 CoreMark 的前端单 outstanding
上界只有 1.68%，且需要当前不可修改 bridge 的第二请求身份，优先级低于 DCache MSHR。

## 必须先形成的接口基点

当前不能直接实现，原因不是状态机规模，而是两个必需接口都位于已有用户工作文件：

1. `mycpu_core_sram.sv`：需要导出 data request generation/kill，使 Cache 区分 fill
   继续与架构 response 抑制；
2. `sram_axi_bridge_2x1.v`：需要先冻结当前 pending/ID/duplicate-request 修复的干净
   行为，确保 one-MSHR 仍只发送一次 refill AR、只消费四个 beat。

本路线不读取这些文件的工作区差异、不覆盖、不提交，也不以层次引用、PC 或 debug bus
绕过接口。因此当前退出不是一次失败 RTL 实验，而是精确异常/请求身份约束阻止安全扩展。

## 最小状态

MSHR 只允许一项：

| 字段 | 用途 |
| --- | --- |
| `valid` | 当前有一个 miss/fill |
| `line_addr` | `{tag,index}`，排除 offset |
| `victim_way` | refill 最终安装位置 |
| `victim_dirty/wb_done` | 保证脏 victim 未写回前不覆盖 |
| `received_mask[3:0]` | 每个 bank 是否已返回 |
| `refill_data[3:0]` | 返回数据与 CPU store merge 后内容 |
| `critical_offset` | 原 load requested word |
| `request_generation` | 原架构请求身份 |
| `response_alive` | older flush 后清零 |
| `response_sent` | `cpu_data_ok` 至多一次 |
| `beat_count/rlast_seen` | 协议一致性 |
| `install_pending` | 四 beat 完整后一次性安装 metadata |

fill identity 与 response identity 必须分开：generation 被 kill 后 refill 可继续安装，但
不得产生 CPU response、GPR 写回或提交。

## 第一版允许与阻塞

允许：

- 同时一个 miss；
- critical word 到达后对 alive 原 load early response；
- refill tail 期间访问不同 set 的确定 hit；
- 后续 hit 按当前顺序流水提交，不引入 memory reordering。

阻塞：

- 所有新 miss；
- same-set 访问，第一版不做 way 精细旁路；
- same-line 访问，即使对应 word 已到也先阻塞；
- 所有 uncached/MMIO、LL/SC、CACOP、barrier；
- refill 未完成时的 store；
- reset/maintenance 冲突，采用 drain 后执行，不取消已发 AXI burst。

这个边界牺牲部分 same-line 机会，但避免半完成 line 可见、store merge 和 replacement
冲突同时进入第一版。

## 仲裁

1. dirty victim writeback 完成后才发唯一 refill AR；
2. AXI beat 写 MSHR data/mask，不直接让 tag valid；
3. critical beat 可经寄存器化 response path 返回，不能形成 AXI 到 GPR 的长组合路径；
4. CPU hit 与 MSHR install 若争同一 bank/set，install 优先并阻塞该拍 CPU；
5. mask 全 1 且 `RLAST` 正确后，一次性写 data/tag/valid/dirty；
6. MSHR 清空前不选择该 way 为新 victim。

## 顺序与异常

- EX 的对齐/TLB/权限检查仍在 request accept 前完成；异常请求不分配 MSHR。
- older flush 只 kill response generation，不撤销无副作用 cached fill。
- younger load/store 不越过未完成 older load；只有原 load 数据真实返回并进入现有 MEM/WB
  顺序链后，流水线才继续。
- uncached/MMIO 保持全局串行，必须等 MSHR drain。
- LL/SC 第一版不分配 MSHR；保持原同步路径和 WB LLbit 提交边界。
- CACOP/invalidate 等 MSHR drain，防止 invalidate 与后台安装交叉。

## Directed tests

实现前先建立可注入 backpressure 和 flush generation 的 cache-level testbench，至少覆盖：

- requested offset 0/1/2/3；
- clean/dirty victim；
- byte/half/word signed/unsigned load；
- critical 前/同拍/后 flush 与 interrupt；
- fill continued、response suppressed；
- different-set hit-under-miss；
- same-set/same-line/new miss 正确阻塞；
- refill 与 hit bank 冲突；
- CACOP、uncached/MMIO、LL/SC drain；
- reset、连续 miss、AXI backpressure；
- beat mask/RLAST 错误断言；
- 每请求一次 addr accept、一次或零次被 kill response、一次 fill install。

## 里程碑建议

1. 先合并并冻结两个已有用户工作文件，建立可修改的干净接口基点；
2. 只加 request generation/kill 和 directed test，不改 Cache 行为；
3. 加 one-MSHR blocking fill，证明与现有 Cache bit-exact；
4. 加 early response，完成开关 A/B；
5. 加 different-set hit-under-miss，作为第二个独立开关 A/B；
6. 每步完成 10/10、58/58、20/20 双遍、双 bitstream、timing/resource、Linux `/ #`。

early restart 使用默认关闭的 `MYCPU_ENABLE_DCACHE_EARLY_RESTART`；hit-under-miss
暂仍使用 `MYCPU_DISABLE_DCACHE_HIT_UNDER_MISS`。两项行为保持独立开关，避免绑定为
不可归因配置。

## 时序门禁

M0 全设计 WNS 仅 +0.134 ns，属于谨慎推进区。重点观察 AXI response -> MSHR data、
critical compare -> response register、CPU address -> tag hit -> MSHR conflict 和 install
仲裁。任何 WNS < 0 必须先修复；不能让 AXI response 组合穿透到 GPR writeback。
