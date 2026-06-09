`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/02/01 13:59:23
// Design Name: 
// Module Name: cache_dirty_array
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


// Cache dirty bit array, not the CPU general-purpose register file.
module cache_dirty_array(
input  wire         clk,
input  wire         reset,
input  wire [ 7:0]  addr,
input  wire         din,
input  wire         we,
output wire         dout
);

reg [255:0] D;

// wr
always@(posedge clk) begin
    if(reset) begin
        D <= 256'b0;
    end
    else if(we) begin
        D[addr] <= din;
    end
end

// rd
assign dout = D[addr];

endmodule
