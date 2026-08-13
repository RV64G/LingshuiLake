// Xilinx除法器包装：综合使用IP，仿真使用行为模型。

`timescale 1ns / 1ps

module div_signed_wrap(                                                                             // 定义 div_signed_wrap 模块。
    input         aclk,                                                                             // 声明模块端口 aclk。
    input         s_axis_divisor_tvalid,                                                            // 声明模块端口 s_axis_divisor_tvalid。
    output        s_axis_divisor_tready,                                                            // 声明模块端口 s_axis_divisor_tready。
    input  [31:0] s_axis_divisor_tdata,                                                             // 声明模块端口 s_axis_divisor_tdata。
    input         s_axis_dividend_tvalid,                                                           // 声明模块端口 s_axis_dividend_tvalid。
    output        s_axis_dividend_tready,                                                           // 声明模块端口 s_axis_dividend_tready。
    input  [31:0] s_axis_dividend_tdata,                                                            // 声明模块端口 s_axis_dividend_tdata。
    output        m_axis_dout_tvalid,                                                               // 声明模块端口 m_axis_dout_tvalid。
    output [63:0] m_axis_dout_tdata                                                                 // 声明模块端口 m_axis_dout_tdata。
);
`ifndef SYNTHESIS
wire handshake = s_axis_divisor_tvalid & s_axis_dividend_tvalid & s_axis_divisor_tready;            // 声明内部信号 s_axis_divisor_tvalid、s_axis_dividend_tvalid、s_axis_divisor_tready。
assign s_axis_divisor_tready  = ~busy;                                                              // 组合生成 s_axis_divisor_tready。
assign s_axis_dividend_tready = ~busy;                                                              // 组合生成 s_axis_dividend_tready。

reg busy;                                                                                           // 声明内部信号 busy。
reg [31:0] dividend_r, divisor_r;                                                                   // 声明内部信号 dividend_r、divisor_r。
reg        valid_pipe;                                                                              // 声明内部信号 valid_pipe。
reg [63:0] result_pipe;                                                                             // 声明内部信号 result_pipe。

initial begin
    busy = 1'b0;                                                                                    // 在当前组合过程设置 busy。
    dividend_r = 32'b0;                                                                             // 在当前组合过程设置 dividend_r。
    divisor_r = 32'b0;                                                                              // 在当前组合过程设置 divisor_r。
    valid_pipe = 1'b0;                                                                              // 在当前组合过程设置 valid_pipe。
    result_pipe = 64'b0;                                                                            // 在当前组合过程设置 result_pipe。
end

always @(posedge aclk) begin                                                                        // 在时钟沿更新本段流水状态。
    if (handshake) begin                                                                            // 条件成立时执行该分支。
        busy <= 1'b1;                                                                               // 时钟沿更新 busy。
        dividend_r <= s_axis_dividend_tdata;                                                        // 时钟沿更新 dividend_r。
        divisor_r  <= s_axis_divisor_tdata;                                                         // 时钟沿更新 divisor_r。
    end

    if (busy) begin                                                                                 // 条件成立时执行该分支。
        if (divisor_r != 0) begin                                                                   // 条件成立时执行该分支。
            result_pipe <= {$signed(dividend_r) / $signed(divisor_r),                               // 时钟沿更新 result_pipe。
                            $signed(dividend_r) % $signed(divisor_r)};
        end else begin
            result_pipe <= 64'b0;                                                                   // 时钟沿更新 result_pipe。
        end
        valid_pipe <= 1'b1;                                                                         // 时钟沿更新 valid_pipe。
        busy <= 1'b0;                                                                               // 时钟沿更新 busy。
    end else if (!handshake) begin
        valid_pipe <= 1'b0;                                                                         // 时钟沿更新 valid_pipe。
    end
end

assign m_axis_dout_tvalid = valid_pipe;                                                             // 组合生成 m_axis_dout_tvalid。
assign m_axis_dout_tdata  = result_pipe;                                                            // 组合生成 m_axis_dout_tdata。
`else
div_signed u_div_signed_ip (                                                                        // 实例化 div_signed 子模块。
    .aclk                  (aclk),
    .s_axis_divisor_tvalid (s_axis_divisor_tvalid),
    .s_axis_divisor_tready (s_axis_divisor_tready),
    .s_axis_divisor_tdata  (s_axis_divisor_tdata),
    .s_axis_dividend_tvalid(s_axis_dividend_tvalid),
    .s_axis_dividend_tready(s_axis_dividend_tready),
    .s_axis_dividend_tdata (s_axis_dividend_tdata),
    .m_axis_dout_tvalid    (m_axis_dout_tvalid),
    .m_axis_dout_tdata     (m_axis_dout_tdata)
);
`endif
endmodule

module div_unsigned_wrap(                                                                           // 定义 div_unsigned_wrap 模块。
    input         aclk,                                                                             // 声明模块端口 aclk。
    input         s_axis_divisor_tvalid,                                                            // 声明模块端口 s_axis_divisor_tvalid。
    output        s_axis_divisor_tready,                                                            // 声明模块端口 s_axis_divisor_tready。
    input  [31:0] s_axis_divisor_tdata,                                                             // 声明模块端口 s_axis_divisor_tdata。
    input         s_axis_dividend_tvalid,                                                           // 声明模块端口 s_axis_dividend_tvalid。
    output        s_axis_dividend_tready,                                                           // 声明模块端口 s_axis_dividend_tready。
    input  [31:0] s_axis_dividend_tdata,                                                            // 声明模块端口 s_axis_dividend_tdata。
    output        m_axis_dout_tvalid,                                                               // 声明模块端口 m_axis_dout_tvalid。
    output [63:0] m_axis_dout_tdata                                                                 // 声明模块端口 m_axis_dout_tdata。
);
`ifndef SYNTHESIS
wire handshake = s_axis_divisor_tvalid & s_axis_dividend_tvalid & s_axis_divisor_tready;            // 声明内部信号 s_axis_divisor_tvalid、s_axis_dividend_tvalid、s_axis_divisor_tready。
assign s_axis_divisor_tready  = ~busy;                                                              // 组合生成 s_axis_divisor_tready。
assign s_axis_dividend_tready = ~busy;                                                              // 组合生成 s_axis_dividend_tready。

reg busy;                                                                                           // 声明内部信号 busy。
reg [31:0] dividend_r, divisor_r;                                                                   // 声明内部信号 dividend_r、divisor_r。
reg        valid_pipe;                                                                              // 声明内部信号 valid_pipe。
reg [63:0] result_pipe;                                                                             // 声明内部信号 result_pipe。

initial begin
    busy = 1'b0;                                                                                    // 在当前组合过程设置 busy。
    dividend_r = 32'b0;                                                                             // 在当前组合过程设置 dividend_r。
    divisor_r = 32'b0;                                                                              // 在当前组合过程设置 divisor_r。
    valid_pipe = 1'b0;                                                                              // 在当前组合过程设置 valid_pipe。
    result_pipe = 64'b0;                                                                            // 在当前组合过程设置 result_pipe。
end

always @(posedge aclk) begin                                                                        // 在时钟沿更新本段流水状态。
    if (handshake) begin                                                                            // 条件成立时执行该分支。
        busy <= 1'b1;                                                                               // 时钟沿更新 busy。
        dividend_r <= s_axis_dividend_tdata;                                                        // 时钟沿更新 dividend_r。
        divisor_r  <= s_axis_divisor_tdata;                                                         // 时钟沿更新 divisor_r。
    end

    if (busy) begin                                                                                 // 条件成立时执行该分支。
        if (divisor_r != 0) begin                                                                   // 条件成立时执行该分支。
            result_pipe <= {dividend_r / divisor_r,                                                 // 时钟沿更新 result_pipe。
                            dividend_r % divisor_r};
        end else begin
            result_pipe <= 64'b0;                                                                   // 时钟沿更新 result_pipe。
        end
        valid_pipe <= 1'b1;                                                                         // 时钟沿更新 valid_pipe。
        busy <= 1'b0;                                                                               // 时钟沿更新 busy。
    end else if (!handshake) begin
        valid_pipe <= 1'b0;                                                                         // 时钟沿更新 valid_pipe。
    end
end

assign m_axis_dout_tvalid = valid_pipe;                                                             // 组合生成 m_axis_dout_tvalid。
assign m_axis_dout_tdata  = result_pipe;                                                            // 组合生成 m_axis_dout_tdata。
`else
div_unsigned u_div_unsigned_ip (                                                                    // 实例化 div_unsigned 子模块。
    .aclk                  (aclk),
    .s_axis_divisor_tvalid (s_axis_divisor_tvalid),
    .s_axis_divisor_tready (s_axis_divisor_tready),
    .s_axis_divisor_tdata  (s_axis_divisor_tdata),
    .s_axis_dividend_tvalid(s_axis_dividend_tvalid),
    .s_axis_dividend_tready(s_axis_dividend_tready),
    .s_axis_dividend_tdata (s_axis_dividend_tdata),
    .m_axis_dout_tvalid    (m_axis_dout_tvalid),
    .m_axis_dout_tdata     (m_axis_dout_tdata)
);
`endif
endmodule
