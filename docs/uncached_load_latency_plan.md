# Uncached Load 延迟优化计划

## 背景

访存属性诊断显示，Dhrystone/CoreMark 全程序统计中的 uncached load 主要来自 `0xbf...` confreg/UART/timer 设备窗口，而不是 `0x1c...` benchmark 数据区。设备窗口保持 uncached 是正确行为。

因此下一步优化目标不是修改 DMW/TLB 属性，而是降低 uncached 访问对流水线的阻塞，或把性能统计窗口收窄到 benchmark 热点区间。

## 可做项

1. 增加计时窗口统计

   在性能宏下增加可选的窗口开关，只统计 benchmark start/stop 之间的 load/store/cache 等事件。这样可以把 `printf`/UART 输出从性能瓶颈判断里剥离。

2. 细分 uncached 设备地址

   继续按地址高位之外的子区间统计 `0xbfaf8000` confreg、`0xbfafe000` timer、`0xbfafff10` UART 等访问，确认主要延迟来自轮询、打印还是计时器读取。

3. 检查 uncached load 请求路径

   当前 uncached load 绕过 DCache 后等待 AXI 返回，EX/MEM 阶段会长时间阻塞。可审计 `core_Cache_wrap` 和桥接逻辑中 uncached 单拍请求的 `addr_ok/data_ok` 时序，确认是否存在可提前释放地址握手或减少空拍的空间。

4. 保守旁路优化

   如果确认某些 confreg 读固定延迟且无乱序风险，可以考虑只针对只读计数器路径做保守快返回或专门计数路径。但这会触碰 SoC/外设语义，当前约束下不作为本轮修改。

## 不建议做

不要把 `0xbf...` 设备窗口改为 cached。这样可能破坏 UART、计时器、confreg 的可见性和顺序语义，也会和启动代码中 DMW1 MAT=0 的意图冲突。

不要为这类设备访问引入复杂乱序队列、store buffer、MSHR 或 LSQ。本阶段收益不确定，风险和验证成本都超过当前目标。

## 下一版建议

下一版可以先做“性能统计窗口化”：只在 benchmark 计时区间内统计核心瓶颈，并保留全程序统计作为对照。这样能直接回答缓存命中率和 load-use 代价是否来自真实热点循环，避免被打印和设备 I/O 混淆。
