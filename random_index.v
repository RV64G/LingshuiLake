// 伪随机替换索引发生器。

module random_index #(                                                                              // 定义 random_index 模块。
    parameter WIDTH = 4,  // 索引位宽
    parameter LFSR_WIDTH = 8    // LFSR宽度，比WIDTH�??
) (
    input  wire clk,                                                                                // 声明模块端口 clk。
    input  wire reset,                                                                              // 声明模块端口 reset。
    input  wire en,     // TLBFILL使能
    output wire [WIDTH-1:0] random_index                                                            // 声明模块端口 random_index。
);

reg [LFSR_WIDTH -1:0] lfsr;                                                                         // 声明内部信号 lfsr。
wire lfsr_feedback;                                                                                 // 声明内部信号 lfsr_feedback。

// 使用??大周期多项式，例如对??8位LFSR：x^8 + x^6 + x^5 + x^4 + 1
assign lfsr_feedback = lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3];                                       // 组合生成 lfsr_feedback。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        lfsr <= 8'hFF;  // 非零初始??
    end else if (en) begin
        // 每次TLBFILL时更新LFSR
        lfsr <= {lfsr[LFSR_WIDTH-2:0], lfsr_feedback};                                              // 时钟沿更新 lfsr。
    end
end

// 从LFSR中提取INDEX_WIDTH位作为随机索??
assign random_index = lfsr[WIDTH-1:0];                                                              // 组合生成 random_index。

endmodule
