`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/12/28 19:38:35
// Design Name: 
// Module Name: timer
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


module timer(
    input  wire          reset,
    input  wire          clk,
    output wire[31:0]    cntvh,
    output wire[31:0]    cntvl
    );
reg [63:0] cnt_value;

always @(posedge clk) begin
    if (reset) begin
        cnt_value <= 64'b0; //¸´Î»³õÊ¼»¯
    end
    else begin
        cnt_value <= cnt_value + 64'b1;
    end
end

assign cntvl = cnt_value[31: 0];
assign cntvh = cnt_value[63:32];

endmodule
