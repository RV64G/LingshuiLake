# DCache miss/refill 精确归因

日期：2026-07-19

## 版本与测量边界

M1 起点为 `c8e18f0 冻结缓存并发优化基线`。本阶段只在
`MYCPU_ENABLE_PERF_COUNTER` 且非综合时增加 `cache.v` 统计；默认综合硬件行为不变。
统计由 `+MYCPU_DUMP_CACHE_REFILL` 打印，逐 miss 明细可另用
`+MYCPU_DUMP_CACHE_REFILL_DETAIL` 打开。

已有 `CSR_regfile.v`、`mycpu_core_sram.sv`、`sram_axi_bridge_2x1.v`、`tlb.v`
工作区修改不属于本路线，未查看其差异、未覆盖、未暂存。桥接审计使用 HEAD 版本和
公开端口行为，不把工作区差异归入本路线。

## 当前 RTL

| 项目 | 实际行为 |
| --- | --- |
| 容量组织 | 2 路，256 组，4 个 32-bit bank/line，line 为 16 B |
| cached refill | `{tag,index,4'b0}`，4 个 word beat，`ARLEN=3` |
| burst | bridge 固定 `ARBURST=INCR`；当前不是 WRAP |
| 返回顺序 | bridge 按 AXI ID 区分 I/D，DCache 内按 beat0/1/2/3 顺序消费 |
| load miss FSM | `LOOKUP -> MISS -> REPLACE -> REFILL -> IDLE` |
| dirty victim | 先等待写通道空闲并写回完整 128-bit line，再发 refill AR |
| requested word | `rq_offset[3:2]`；beat 编号直接对应 bank0/1/2/3 |
| metadata | victim way 在 MISS 锁存；REFILL 写 tag/valid/data/dirty |
| CPU response | baseline 在第四 beat 到达后由 `data_ok_f` 产生一次 `cpu_data_ok` |
| refill 并发 | REFILL 中 `addr_ok=0`，其他 set、same line 和新 miss 全部阻塞 |

普通 cached 与 uncached/MMIO 在 `core_Cache_wrap.v` 共用 data bridge 通道且严格串行。
CACOP 使用独立维护完成语义，dirty invalidate 会等待写回应答。LL/SC 的请求与提交门控
仍在 EX/WB，Cache 不识别 LL/SC 类型。对齐、TLB、权限异常在 EX 发请求前完成；异常
请求不进入 Cache。WB redirect 会清除流水级 valid，因而迟到数据不会写 GPR，但当前
Cache 端口没有 flush、kill generation 或 request ID，不能在 Cache 内观察并抑制
“已 kill 请求的 CPU response”。

## 统计定义

一次 load miss 从该请求的 `addr_ok` 到第四 beat 安装完成。phase wait 中 victim、AR、
first beat、critical beat、after-critical 和 install 互斥；total/response latency 与它们
是分析总量，不要求互斥。

- `early_restart_savable`：critical beat 已到而 baseline 尚未响应的周期。
- `critical_word_first_savable`：first beat 到当前 requested beat 的真实间隔。
- `refill_tail_block_savable`：critical beat 已到但整行尚未到最后 beat的周期上界。
- `request_blocked_by_refill`：CPU 在 REFILL 中维持请求但 Cache 不给 `addr_ok` 的周期。
- `killed_request_*`：接口不可观测，当前固定为 0；不能解释为“系统不存在 kill”。

`ret_valid` 在 wrapper 中也承载 uncached 返回，因此不能把 REFILL 外的共享返回直接判为
DCache 协议错。协议检查只在 DCache REFILL 内核对 beat 编号与 `RLAST`。

## 六项结果

Dhrystone 和 CoreMark 使用 NEMU direct Difftest，分别正确结束和 CRC validated。四个
官方 nscscc_perf ELF 的启动代码包含当前 NEMU 不支持的 `CPUCFG`，因此以相同 RTL 的
no-Difftest testbench运行并用程序自校验；inner_product、lookup_table、fireye_D1
均打印 PASS，stream_copy 到达测试结束 PC。

| 程序 | load miss | offset 0/1/2/3 | accept->critical sum | accept->response sum | protocol error |
| --- | ---: | --- | ---: | ---: | ---: |
| Dhrystone | 392 | 343/9/17/23 | 3,292 | 4,748 | 0 |
| CoreMark | 313 | 282/7/15/9 | 2,598 | 3,786 | 0 |
| stream_copy | 263 | 254/3/3/3 | 2,130 | 3,164 | 0 |
| inner_product | 110,181 | 110,006/47/102/26 | 881,804 | 1,322,199 | 0 |
| lookup_table | 2,703 | 844/1,151/306/402 | 25,319 | 33,162 | 0 |
| fireye_D1 | 39,033 | 15,261/6,308/5,963/11,501 | 368,697 | 472,092 | 0 |

每项的四个 offset 之和、`cached_load_miss` 和 `refill_complete` 严格相等。六项合计
152,885 次 load miss，没有缺失完成或 `RLAST`/beat 错误。

| 程序 | early restart | critical first | refill tail | blocked request | same line / other set |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dhrystone | 1,456 | 112 | 1,064 | 51 | 30/21 |
| CoreMark | 1,188 | 64 | 875 | 88 | 35/53 |
| stream_copy | 1,034 | 18 | 771 | 269 | 6/263 |
| inner_product | 440,395 | 329 | 330,214 | 148,179 | 37,718/110,461 |
| lookup_table | 7,843 | 2,969 | 5,140 | 14,162 | 12,812/1,345 |
| fireye_D1 | 103,395 | 52,737 | 64,362 | 8,567 | 66/8,501 |
| 合计 | **555,311** | **56,229** | **402,426** | **171,316** | 50,667/120,644 |

average critical-to-response 分别为 3.71、3.80、3.93、4.00、2.90、2.65 cycles。
baseline response 与 refill complete 同拍，证明当前确实等待整行；early restart 空间不是
接近零。critical-first 的独立空间主要来自 fireye_D1，其他四个长样本中有三个几乎
全部请求 offset0，不能优先改 burst。

## M1 决策

数据选择 M2 early restart，而不是直接做 critical-word-first。M2 进入实现前必须先
解决 request generation/kill 可见性；不能仅凭“MEM valid 会被清除”把一个无法抑制的
Cache `cpu_data_ok` 宣称为满足协议。若在不修改已有用户工作区文件的约束下无法把该
身份送到 Cache，则形成明确否定结论并进入 M3/M5，不保留半完整 early-response RTL。

## M1 验证

| 项目 | 结果 |
| --- | --- |
| `git diff --check` | PASS；仅提示已有 CRLF 文件未来转换，不是 whitespace error |
| Verilator lint/elaboration | PASS，Verilator 5.046；只有项目既有 warning |
| `CPU_2CMT=y` build | PASS |
| direct Difftest | func_lab3/4/6/7/8/9/14/15/19/advance，10/10 test end，10/10 syscall end，无 mismatch |
| Dhrystone | 56,275 Dhrystones/s，Difftest 到 test end |
| CoreMark 10 | `Correct operation validated`，Difftest 到 test end |
| 代表项 | stream_copy 结束；inner_product、lookup_table、fireye_D1 PASS |

M1 只增加非综合统计，没有生成新 bitstream，也不重复声称新的 58/58、20/20、timing
或 Linux 结果。默认硬件的这些门禁沿用 M0；首个行为变化必须重新完成全套验证。
