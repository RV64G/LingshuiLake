// L1标签与有效位同步存储阵列。

// Simulation model for Xilinx Block RAM (TAGV_RAM)
// 256 x 21-bit, single-port, WRITE_FIRST, 1-cycle read latency
module TAGV_RAM(                                                                                    // 定义 TAGV_RAM 模块。
    input         clka,                                                                             // 声明模块端口 clka。
    input  [ 0:0] wea,                                                                              // 声明模块端口 wea。
    input  [ 7:0] addra,                                                                            // 声明模块端口 addra。
    input  [20:0] dina,                                                                             // 声明模块端口 dina。
    output [20:0] douta                                                                             // 声明模块端口 douta。
);

reg [20:0] mem [0:255];                                                                             // 声明内部信号 mem。
reg [20:0] douta_r;                                                                                 // 声明内部信号 douta_r。
integer i;                                                                                          // 声明内部信号 integer、i。

`ifndef SYNTHESIS
initial begin
    douta_r = 21'b0;                                                                                // 在当前组合过程设置 douta_r。
    for (i = 0; i < 256; i = i + 1) begin
        mem[i] = 21'b0;                                                                             // 在当前组合过程设置 mem[i]。
    end
end
`endif

always @(posedge clka) begin                                                                        // 在时钟沿更新本段流水状态。
    if (wea[0]) begin                                                                               // 条件成立时执行该分支。
        mem[addra] <= dina;                                                                         // 时钟沿更新 mem[addra]。
        douta_r <= dina; // WRITE_FIRST
    end else begin
        douta_r <= mem[addra];                                                                      // 时钟沿更新 douta_r。
    end
end

assign douta = douta_r;                                                                             // 组合生成 douta。

endmodule
