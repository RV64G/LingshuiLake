// myCPU构建 profile 开关。
// 本文件故意不做普通include guard：它根据工程提供的soc_config.vh派生myCPU内部宏。
// nscscc工程应让这里include到真实soc_config.vh；systemrun/Linux工程如果没有该文件，
// 可以把IP/myCPU/compat_include加入include path，使用其中的空白fallback配置。
`ifndef MYCPU_SOC_CONFIG_INCLUDED
`define MYCPU_SOC_CONFIG_INCLUDED
`include "soc_config.vh"
`endif

`ifndef MYCPU_DISABLE_TLB_MMU
`ifdef RUN_FUNC_TEST
`define MYCPU_DISABLE_TLB_MMU
`elsif RUN_PERF_TEST
`define MYCPU_DISABLE_TLB_MMU
`endif
`endif

// 16-entry ROB + 8-entry IQ轻量乱序后端。O1已经接入原EX/MEM/WB语义路径，
// 系统指令串行，访存仅允许在ROB头发射。
`ifndef MYCPU_ENABLE_OOO_BACKEND
`define MYCPU_ENABLE_OOO_BACKEND
`endif

// 流水线性能计数器开关。
// 打开后会在core内部生成一组32位计数器，并汇总成perf_debug_bus，方便后续接ILA观察。
// 需要测“无调试逻辑”的纯净频率上限时，可以在工程里预定义MYCPU_DISABLE_PERF_COUNTER，
// 或者把下面的enable注释掉。
`ifndef MYCPU_DISABLE_PERF_COUNTER
`ifndef MYCPU_ENABLE_PERF_COUNTER
//`define MYCPU_ENABLE_PERF_COUNTER
`endif
`endif

// O3缓存复评保留项：critical word返回后允许CPU提前继续，并在refill尾段
// 接受其他set的命中请求。同线miss merge因时序负收益保持关闭。
`define MYCPU_ENABLE_DCACHE_EARLY_RESTART
`define MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS

// perf_debug_bus字段宽度：80个32位计数器。
`ifndef MYCPU_PERF_COUNTER_BUS_WD
`define MYCPU_PERF_COUNTER_BUS_WD 2560
`endif
