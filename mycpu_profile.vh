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

// 流水线性能计数器开关。
// 打开后会在core内部生成一组32位计数器，并汇总成perf_debug_bus，方便后续接ILA观察。
// 需要测“无调试逻辑”的纯净频率上限时，可以在工程里预定义MYCPU_DISABLE_PERF_COUNTER，
// 或者把下面的enable注释掉。
`ifndef MYCPU_DISABLE_PERF_COUNTER
`ifndef MYCPU_ENABLE_PERF_COUNTER
//`define MYCPU_ENABLE_PERF_COUNTER
`endif
`endif

// DCache实验特性。每项只在修正后的cached性能路径完成独立A/B后进入默认配置。
`define MYCPU_ENABLE_DCACHE_EARLY_RESTART
`define MYCPU_ENABLE_ICACHE_EARLY_RESTART
`define MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS
`ifdef RUN_PERF_TEST
`define MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER
`endif
`define MYCPU_ENABLE_DCACHE_STORE_PIPELINE
`define MYCPU_ENABLE_L2_CACHE
`define MYCPU_ENABLE_L2_32B_LINE
`ifndef MYCPU_DISABLE_L2_EARLY_RESPONSE
`define MYCPU_ENABLE_L2_EARLY_RESPONSE
`endif

// BTB扩为128项，降低直接映射表的容量冲突。
`define MYCPU_ENABLE_BTB_128
`define MYCPU_ENABLE_BHT_128
`define MYCPU_ENABLE_LATE_STATIC_BTB_MISS
// Agree-BHT把2-bit表训练成“同意/反对静态方向偏置”。需要与传统taken
// BHT做A/B时，在Vivado工程宏中定义MYCPU_DISABLE_AGREE_BHT即可关闭。
`define MYCPU_DISABLE_AGREE_BHT
`ifndef MYCPU_DISABLE_AGREE_BHT
`ifndef MYCPU_ENABLE_AGREE_BHT
`define MYCPU_ENABLE_AGREE_BHT
`endif
`endif

// perf_debug_bus字段宽度：80个32位计数器。
`ifndef MYCPU_PERF_COUNTER_BUS_WD
`define MYCPU_PERF_COUNTER_BUS_WD 2560
`endif
