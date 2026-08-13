// 兼容 include 入口：统一引入 profile 与公共定义。

// Compatibility include for existing Verilog sources.
`ifndef MYCPU_H                                                                                     // 条件编译边界：下方 RTL 是否存在由当前 profile/工程宏决定。
`define MYCPU_H                                                                                     // 定义构建宏 `MYCPU_H`；综合前预处理据此保留对应硬件。

`include "mycpu_profile.vh"                                                                         // 预处理时引入 mycpu_profile.vh，取得共享宏、类型和配置。
`include "mycpu_defs.vh"                                                                            // 预处理时引入 mycpu_defs.vh，取得共享宏、类型和配置。

`endif                                                                                              // 结束或切换上一层条件编译分支。
