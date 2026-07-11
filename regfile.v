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
    // WRITE PORT
    input  wire        we,       //write enable, HIGH valid
    input  wire [ 4:0] waddr,
    input  wire [31:0] wdata,
    output wire [`DIFFTEST_GPR_BUS_WD -1:0] difftest_gpr_bus
);
reg [31:0] rf[31:0];

//WRITE
always @(posedge clk) begin
    if (we) rf[waddr] <= wdata;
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
