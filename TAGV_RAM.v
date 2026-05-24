// Simulation model for Xilinx Block RAM (TAGV_RAM)
// 256 x 21-bit, single-port, WRITE_FIRST, 1-cycle read latency
module TAGV_RAM(
    input         clka,
    input  [ 0:0] wea,
    input  [ 7:0] addra,
    input  [20:0] dina,
    output [20:0] douta
);

reg [20:0] mem [0:255];
reg [20:0] douta_r;
integer i;

`ifndef SYNTHESIS
initial begin
    douta_r = 21'b0;
    for (i = 0; i < 256; i = i + 1) begin
        mem[i] = 21'b0;
    end
end
`endif

always @(posedge clka) begin
    if (wea[0]) begin
        mem[addra] <= dina;
        douta_r <= dina; // WRITE_FIRST
    end else begin
        douta_r <= mem[addra];
    end
end

assign douta = douta_r;

endmodule
