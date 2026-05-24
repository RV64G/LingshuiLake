// Simulation model for Xilinx Block RAM (DATA_BANK_RAM)
// 256 x 32-bit, single-port, byte-write, WRITE_FIRST, 1-cycle read latency
module DATA_BANK_RAM(
    input         clka,
    input  [ 3:0] wea,
    input  [ 7:0] addra,
    input  [31:0] dina,
    output [31:0] douta
);

reg [31:0] mem [0:255];
reg [31:0] douta_r;

always @(posedge clka) begin
    if (|wea) begin
        if (wea[0]) mem[addra][ 7: 0] <= dina[ 7: 0];
        if (wea[1]) mem[addra][15: 8] <= dina[15: 8];
        if (wea[2]) mem[addra][23:16] <= dina[23:16];
        if (wea[3]) mem[addra][31:24] <= dina[31:24];
        // WRITE_FIRST: read-during-write returns new value
        douta_r <= {wea[3] ? dina[31:24] : mem[addra][31:24],
                    wea[2] ? dina[23:16] : mem[addra][23:16],
                    wea[1] ? dina[15: 8] : mem[addra][15: 8],
                    wea[0] ? dina[ 7: 0] : mem[addra][ 7: 0]};
    end else begin
        douta_r <= mem[addra];
    end
end

assign douta = douta_r;

endmodule
