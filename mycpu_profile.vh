// 构建配置入口：派生测试用TLB-MMU裁剪模式，并仅为性能构建启用DCache写回缓冲。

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
`ifdef RUN_PERF_TEST
`define MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER
`endif
