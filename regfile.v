`include "mycpu.h"

module regfile(
    input  wire        clk,
    // READ PORT 1
    input  wire [ 4:0] raddr1,
    output wire [31:0] rdata1,
    // READ PORT 2
    input  wire [ 4:0] raddr2,
    output wire [31:0] rdata2,
    // READ PORT 3
    input  wire [ 4:0] raddr3,
    output wire [31:0] rdata3,
    // READ PORT 4
    input  wire [ 4:0] raddr4,
    output wire [31:0] rdata4,
    // WRITE PORT 0: older slot0
    input  wire        we0,
    input  wire [ 4:0] waddr0,
    input  wire [31:0] wdata0,
    // WRITE PORT 1: younger slot1
    input  wire        we1,
    input  wire [ 4:0] waddr1,
    input  wire [31:0] wdata1,
    output wire [`DIFFTEST_GPR_BUS_WD -1:0] difftest_gpr_bus
);
reg [31:0] rf[31:0];

//WRITE
always @(posedge clk) begin
    if (we0 && (waddr0 != 5'd0)) rf[waddr0] <= wdata0;
    if (we1 && (waddr1 != 5'd0)) rf[waddr1] <= wdata1;
end

//READ OUT 1
assign rdata1 = (raddr1==5'b0) ? 32'b0 : rf[raddr1];

//READ OUT 2
assign rdata2 = (raddr2==5'b0) ? 32'b0 : rf[raddr2];

//READ OUT 3
assign rdata3 = (raddr3==5'b0) ? 32'b0 : rf[raddr3];

//READ OUT 4
assign rdata4 = (raddr4==5'b0) ? 32'b0 : rf[raddr4];

assign difftest_gpr_bus = {
    rf[31], rf[30], rf[29], rf[28], rf[27], rf[26], rf[25], rf[24],
    rf[23], rf[22], rf[21], rf[20], rf[19], rf[18], rf[17], rf[16],
    rf[15], rf[14], rf[13], rf[12], rf[11], rf[10], rf[ 9], rf[ 8],
    rf[ 7], rf[ 6], rf[ 5], rf[ 4], rf[ 3], rf[ 2], rf[ 1], 32'd0
};

endmodule
