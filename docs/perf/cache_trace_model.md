# Cache Trace 与离线模型

`cache_trace_model.py` 读取 JSONL。每条访问至少包含 `kind` 和 `paddr`：

```json
{"event":"access","cycle":42,"kind":"load","pc":"0x1c001000","vaddr":"0x80001004","paddr":"0x00001004","cached":true,"committed":true,"killed":false,"generation":7,"refill_latency":23,"prefetch":false}
```

`kind` 可为 `fetch/load/store`。地址可写十进制或 `0x` 字符串。模型忽略 uncached 的 Cache 统计；killed cached fill 不计架构访问，但保留其安装 Cache 的效果。RTL 后续可在同一文件写 request/outcome/retire 记录，非访问事件会被忽略。

RTL 使用 +MYCPU_ICACHE_TRACE=icache.jsonl 和 +MYCPU_DCACHE_TRACE=dcache.jsonl 分别开启 ICache/DCache trace；不传 plusarg 时不打开文件。每条完成记录还包含 hit/miss、set/way、replacement way、dirty eviction、refill latency、line offset、request/flush generation、committed/killed、demand/prefetch 以及相邻访问的 line/set 关系。

```bash
python3 cache_trace_model.py trace.jsonl
python3 cache_trace_model.py --scan trace.jsonl > scan.json
python3 cache_trace_model.py --capacity-kib 16 --ways 4 --line-size 32 \
  --policy drrip --victim-entries 8 --l2-kib 128 \
  --prefetcher dcache-pc-stride-l2 --dcache-prefetch-entries 32 \
  --dcache-prefetch-distance 4 --l2-prefetch-latency 40 \
  --prefetch-insertion distant trace.jsonl
python3 -m unittest -v test_cache_trace_model.py
```

替换策略统计还包括 hit way、eviction reuse age、dead eviction、连续 dead-line scan pollution、prefetch eviction，以及相对同几何 exact-LRU 的 regret miss/advantage hit。DRRIP 使用整个 Cache 共享的 10-bit PSEL；SRRIP/DRRIP 新行保持其插入 RRPV，不会被误当成 hit 立即提升到 RRPV 0。

标准扫描覆盖 8/16/32/64 KiB、2/4/8-way、16/32/64 B line，以及 random、exact LRU、Tree-PLRU、SRRIP、DRRIP。单配置模式可叠加 4/8-entry victim、64/128/256 KiB unified L2、旧 L1 stream/stride 上界模型，或 L2-only 的 `icache-next-line-l2`、`dcache-next-line-l2`、`dcache-pc-stride-l2` 和 `dcache-stream-l2`。数据 PC-stride 支持 16/32/64 项和 distance 1/2/4/8。

输出包含 compulsory/capacity/conflict 分类、prefetch pollution 上界、writeback、line 内使用字数、reuse distance、stride、并发 miss 潜力、MLP、victim 理论命中、prefetch coverage/accuracy/timeliness、L2 local/global miss rate 和理论 AMAT。L2-only 预取统计 1-entry pending 下的 issued、useful、late、redundant、busy throttle、page block、demand eviction、unused resident 和 useless eviction；数据预取还统计训练、置信命中、表冲突、store 过滤和 memory coverage。预取 fill 使用独立的 `--l2-prefetch-latency`，默认 40 cycles，不能复用触发 demand hit 的 1-cycle latency。模型令 demand 零阻塞，表示存在独立 prefetch entry 时的上界，不是当前 blocking L2 的周期预测。AMAT 暂用 L1 hit 1 cycle、L2 hit 8 cycles、memory 40 cycles，候选排序时必须用真实平台延迟复核。
