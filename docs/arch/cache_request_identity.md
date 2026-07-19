# Cache 请求身份

数据请求在 core 的 req && addr_ok 握手时取得 16-bit generation。generation 经过 wrapper 原样进入 DCache，并随 EX-MEM、MEM-WB 总线保留，禁止用 PC、层次引用或性能调试总线替代。

DCache 对当前请求保存：

- rq_request_valid：存在已接受、尚未内部完成的普通 CPU 请求；
- rq_generation：接受时固定的 generation；
- rq_request_killed：匹配 generation 的 kill 已到达；
- rq_response_alive：仍允许向流水线发架构响应；
- rq_response_sent：架构响应已经发送。

older exception、ERTN、interrupt 和 IDLE 提交统一通过 core 的精确 redirect/flush 产生 kill。cached miss 被 kill 后不取消已经发出的 AXI fill，四拍仍可写入 Cache，但 cpu_data_ok 被抑制；wrapper 使用 Cache 内部完成信号释放 cached pending token。uncached/MMIO 不接这条取消路径，继续保持原串行等待语义。

cache_request_identity_tb.sv 覆盖地址回压、任意 beat 延迟、miss 中途 kill、被杀响应抑制、fill 继续安装及随后命中。Cache 内还有 generation 匹配、重复响应和 killed response 断言。
