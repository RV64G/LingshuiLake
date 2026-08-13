// 通用寄存器堆：32个32位寄存器，四读口、双写口。

`include "mycpu.h"

module regfile(                                                                                     // 定义 regfile 模块。
    input  wire        clk,                                                                         // 声明模块端口 clk。
    // READ PORT 1
    input  wire [ 4:0] raddr1,                                                                      // 声明模块端口 raddr1。
    output wire [31:0] rdata1,                                                                      // 声明模块端口 rdata1。
    // READ PORT 2
    input  wire [ 4:0] raddr2,                                                                      // 声明模块端口 raddr2。
    output wire [31:0] rdata2,                                                                      // 声明模块端口 rdata2。
    // READ PORT 3
    input  wire [ 4:0] raddr3,                                                                      // 声明模块端口 raddr3。
    output wire [31:0] rdata3,                                                                      // 声明模块端口 rdata3。
    // READ PORT 4
    input  wire [ 4:0] raddr4,                                                                      // 声明模块端口 raddr4。
    output wire [31:0] rdata4,                                                                      // 声明模块端口 rdata4。
    // WRITE PORT 0: older slot0
    input  wire        we0,                                                                         // 声明模块端口 we0。
    input  wire [ 4:0] waddr0,                                                                      // 声明模块端口 waddr0。
    input  wire [31:0] wdata0,                                                                      // 声明模块端口 wdata0。
    // WRITE PORT 1: younger slot1
    input  wire        we1,                                                                         // 声明模块端口 we1。
    input  wire [ 4:0] waddr1,                                                                      // 声明模块端口 waddr1。
    input  wire [31:0] wdata1,                                                                      // 声明模块端口 wdata1。
    output wire [`DIFFTEST_GPR_BUS_WD -1:0] difftest_gpr_bus                                        // 声明模块端口 difftest_gpr_bus。
);
reg [31:0] rf[31:0];                                                                                // 声明内部信号 rf。

//WRITE
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (we0 && (waddr0 != 5'd0)) rf[waddr0] <= wdata0;                                              // 条件成立时执行该分支。
    if (we1 && (waddr1 != 5'd0)) rf[waddr1] <= wdata1;                                              // 条件成立时执行该分支。
end

//READ OUT 1
assign rdata1 = (raddr1==5'b0) ? 32'b0 : rf[raddr1];                                                // 组合生成 rdata1。

//READ OUT 2
assign rdata2 = (raddr2==5'b0) ? 32'b0 : rf[raddr2];                                                // 组合生成 rdata2。

//READ OUT 3
assign rdata3 = (raddr3==5'b0) ? 32'b0 : rf[raddr3];                                                // 组合生成 rdata3。

//READ OUT 4
assign rdata4 = (raddr4==5'b0) ? 32'b0 : rf[raddr4];                                                // 组合生成 rdata4。

assign difftest_gpr_bus = {                                                                         // 组合生成 difftest_gpr_bus。
    rf[31], rf[30], rf[29], rf[28], rf[27], rf[26], rf[25], rf[24],
    rf[23], rf[22], rf[21], rf[20], rf[19], rf[18], rf[17], rf[16],
    rf[15], rf[14], rf[13], rf[12], rf[11], rf[10], rf[ 9], rf[ 8],
    rf[ 7], rf[ 6], rf[ 5], rf[ 4], rf[ 3], rf[ 2], rf[ 1], 32'd0
};

endmodule
