module random_index #(
    parameter WIDTH = 4,  // 索引位宽
    parameter LFSR_WIDTH = 8    // LFSR宽度，比WIDTH�??
) (
    input  wire clk,
    input  wire reset,
    input  wire en,     // TLBFILL使能
    output wire [WIDTH-1:0] random_index
);

reg [LFSR_WIDTH -1:0] lfsr;
wire lfsr_feedback;

// 使用??大周期多项式，例如对??8位LFSR：x^8 + x^6 + x^5 + x^4 + 1
assign lfsr_feedback = lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3];

always @(posedge clk) begin
    if (reset) begin
        lfsr <= 8'hFF;  // 非零初始??
    end else if (en) begin
        // 每次TLBFILL时更新LFSR
        lfsr <= {lfsr[LFSR_WIDTH-2:0], lfsr_feedback};
    end
end

// 从LFSR中提取INDEX_WIDTH位作为随机索??
assign random_index = lfsr[WIDTH-1:0];

endmodule