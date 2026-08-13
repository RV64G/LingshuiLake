// 乘除法执行单元：管理乘法流水和多周期除法握手。

`timescale 1ns / 1ps

//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/12/24 17:09:58
// Design Name: 
// Module Name: md_alu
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


module md_alu(                                                                                      // 定义 md_alu 模块。
  input  wire        clk           ,                                                                // 声明模块端口 clk。
  input  wire        reset         ,                                                                // 声明模块端口 reset。
  input  wire [6:0]  md_alu_op     ,                                                                // 声明模块端口 md_alu_op。
  input  wire [31:0] alu_src1      ,                                                                // 声明模块端口 alu_src1。
  input  wire [31:0] alu_src2      ,                                                                // 声明模块端口 alu_src2。
  input  wire        es_allowin   ,                                                                 // 声明模块端口 es_allowin。
  input  wire        es_valid      ,                                                                // 声明模块端口 es_valid。
  input  wire        ds_to_es_valid,                                                                // 声明模块端口 ds_to_es_valid。
  output wire        md_alu_valid  ,                                                                // 声明模块端口 md_alu_valid。
  output wire [31:0] md_alu_result                                                                  // 声明模块端口 md_alu_result。
    );

wire mul_op;                                                                                        // 声明内部信号 mul_op。
wire mulh_op;                                                                                       // 声明内部信号 mulh_op。
wire mulh_u_op;                                                                                     // 声明内部信号 mulh_u_op。
wire div_op;                                                                                        // 声明内部信号 div_op。
wire mod_op;                                                                                        // 声明内部信号 mod_op。
wire divu_op;                                                                                       // 声明内部信号 divu_op。
wire modu_op;                                                                                       // 声明内部信号 modu_op。

wire        mul_any_op;        // 任意乘法类操作
wire [31:0] mul_result_comb;   // DSP组合乘法结果
reg         mul_done;          // 乘法结果已经寄存
reg  [31:0] mul_result_r;      // 寄存后的乘法结果

wire [63:0] mul_result_signed;                                                                      // 声明内部信号 mul_result_signed。
wire [63:0] mul_result_unsigned;                                                                    // 声明内部信号 mul_result_unsigned。
wire [63:0] div_result_signed;                                                                      // 声明内部信号 div_result_signed。
wire [63:0] div_result_unsigned;                                                                    // 声明内部信号 div_result_unsigned。
reg  [63:0] div_result_signed_r;                                                                    // 声明内部信号 div_result_signed_r。
reg  [63:0] div_result_unsigned_r;                                                                  // 声明内部信号 div_result_unsigned_r。
reg         div_done_r;                                                                             // 声明内部信号 div_done_r。
reg         divu_done_r;                                                                            // 声明内部信号 divu_done_r。

reg  div_dsent; // 有符号除法请求已经送入divider，正在等待结果返回
reg  div_valid;                                                                                     // 声明内部信号 div_valid。
wire div_ready;                                                                                     // 声明内部信号 div_ready。
wire div_dividend_ready;                                                                            // 声明内部信号 div_dividend_ready。
wire div_out_valid;                                                                                 // 声明内部信号 div_out_valid。
reg  divu_dsent; // 无符号除法请求已经送入divider，正在等待结果返回
reg  divu_valid;                                                                                    // 声明内部信号 divu_valid。
wire divu_ready;                                                                                    // 声明内部信号 divu_ready。
wire divu_dividend_ready;                                                                           // 声明内部信号 divu_dividend_ready。
wire divu_out_valid;                                                                                // 声明内部信号 divu_out_valid。

assign mul_op    = md_alu_op[0];                                                                    // 组合生成 mul_op。
assign mulh_op   = md_alu_op[1];                                                                    // 组合生成 mulh_op。
assign mulh_u_op = md_alu_op[2];                                                                    // 组合生成 mulh_u_op。
assign div_op    = md_alu_op[3];                                                                    // 组合生成 div_op。
assign mod_op    = md_alu_op[4];                                                                    // 组合生成 mod_op。
assign divu_op   = md_alu_op[5];                                                                    // 组合生成 divu_op。
assign modu_op   = md_alu_op[6];                                                                    // 组合生成 modu_op。

assign mul_any_op = mul_op | mulh_op | mulh_u_op;                                                   // 组合生成 mul_any_op。

// 乘法组合结果：mul取低32位，mulh取有符号高32位，mulh.wu取无符号高32位。
assign mul_result_comb = mul_op    ? mul_result_signed  [31: 0] :                                   // 组合生成 mul_result_comb。
                         mulh_op   ? mul_result_signed  [63:32] :
                      /* mulh_u_op */ mul_result_unsigned[63:32];

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        div_valid <= 1'b0;                                                                          // 时钟沿更新 div_valid。
        div_dsent <= 1'b0;                                                                          // 时钟沿更新 div_dsent。
        div_done_r <= 1'b0;                                                                         // 时钟沿更新 div_done_r。
        div_result_signed_r <= 64'b0;                                                               // 时钟沿更新 div_result_signed_r。
    end
    else begin
        if(~div_valid & (div_op | mod_op) & ~div_dsent & ~div_done_r & es_valid) begin              // 条件成立时执行该分支。
            div_valid <= 1'b1;                                                                      // 时钟沿更新 div_valid。
            div_done_r <= 1'b0;                                                                     // 时钟沿更新 div_done_r。
        end
        else if(div_valid & div_ready & div_dividend_ready) begin                                   // 条件成立时执行该分支。
            div_valid <= 1'b0;                                                                      // 时钟沿更新 div_valid。
            div_dsent <= 1'b1;                                                                      // 时钟沿更新 div_dsent。
        end

        if(div_out_valid) begin                                                                     // 条件成立时执行该分支。
            div_dsent <= 1'b0;                                                                      // 时钟沿更新 div_dsent。
            div_done_r <= 1'b1;                                                                     // 时钟沿更新 div_done_r。
            div_result_signed_r <= div_result_signed;                                               // 时钟沿更新 div_result_signed_r。
        end
        else if(div_done_r & es_allowin & (div_op | mod_op)) begin                                  // 条件成立时执行该分支。
            div_done_r <= 1'b0;                                                                     // 时钟沿更新 div_done_r。
        end
    end
end

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        divu_valid <= 1'b0;                                                                         // 时钟沿更新 divu_valid。
        divu_dsent <= 1'b0;                                                                         // 时钟沿更新 divu_dsent。
        divu_done_r <= 1'b0;                                                                        // 时钟沿更新 divu_done_r。
        div_result_unsigned_r <= 64'b0;                                                             // 时钟沿更新 div_result_unsigned_r。
    end
    else begin
        if(~divu_valid & (divu_op | modu_op) & ~divu_dsent & ~divu_done_r & es_valid) begin         // 条件成立时执行该分支。
            divu_valid <= 1'b1;                                                                     // 时钟沿更新 divu_valid。
            divu_done_r <= 1'b0;                                                                    // 时钟沿更新 divu_done_r。
        end
        else if(divu_valid & divu_ready & divu_dividend_ready) begin                                // 条件成立时执行该分支。
            divu_valid <= 1'b0;                                                                     // 时钟沿更新 divu_valid。
            divu_dsent <= 1'b1;                                                                     // 时钟沿更新 divu_dsent。
        end

        if(divu_out_valid) begin                                                                    // 条件成立时执行该分支。
            divu_dsent <= 1'b0;                                                                     // 时钟沿更新 divu_dsent。
            divu_done_r <= 1'b1;                                                                    // 时钟沿更新 divu_done_r。
            div_result_unsigned_r <= div_result_unsigned;                                           // 时钟沿更新 div_result_unsigned_r。
        end
        else if(divu_done_r & es_allowin & (divu_op | modu_op)) begin                               // 条件成立时执行该分支。
            divu_done_r <= 1'b0;                                                                    // 时钟沿更新 divu_done_r。
        end
    end
end

// 乘法结果打一拍：第一拍锁存DSP结果，第二拍让EX继续前进。
//在87.5m的频率下会导致时序违例-1.401ns,如果以后会降低频率的话可以考虑用组合结果提速
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        mul_done     <= 1'b0;                                                                       // 时钟沿更新 mul_done。
        mul_result_r <= 32'b0;                                                                      // 时钟沿更新 mul_result_r。
    end
    else if (mul_any_op & es_valid & ~mul_done) begin                                               // 条件成立时执行该分支。
        mul_result_r <= mul_result_comb;                                                            // 时钟沿更新 mul_result_r。
        mul_done     <= 1'b1;                                                                       // 时钟沿更新 mul_done。
    end
    else if (mul_done & es_allowin) begin                                                           // 条件成立时执行该分支。
        mul_done <= 1'b0;                                                                           // 时钟沿更新 mul_done。
    end
end

assign md_alu_valid = ~(mul_any_op & ~mul_done)                                                     // 组合生成 md_alu_valid。
                   && ~((div_op | mod_op) & ~div_done_r)
                   && ~((divu_op | modu_op) & ~divu_done_r);

assign mul_result_signed = $signed(alu_src1) * $signed(alu_src2);                                   // 组合生成 mul_result_signed。
assign mul_result_unsigned = alu_src1 * alu_src2;                                                   // 组合生成 mul_result_unsigned。

div_signed_wrap dive_signed(                                                                        // 实例化 div_signed_wrap 子模块。
    .aclk                  (clk),
    .s_axis_divisor_tdata  (alu_src2),
    .s_axis_divisor_tready (div_ready),
    .s_axis_divisor_tvalid (div_valid),
    .s_axis_dividend_tdata (alu_src1),
    .s_axis_dividend_tready(div_dividend_ready),
    .s_axis_dividend_tvalid(div_valid),
    .m_axis_dout_tdata     (div_result_signed),
    .m_axis_dout_tvalid    (div_out_valid)
);

div_unsigned_wrap dive_unsigned(                                                                    // 实例化 div_unsigned_wrap 子模块。
    .aclk                  (clk),
    .s_axis_divisor_tdata  (alu_src2),
    .s_axis_divisor_tready (divu_ready),
    .s_axis_divisor_tvalid (divu_valid),
    .s_axis_dividend_tdata (alu_src1),
    .s_axis_dividend_tready(divu_dividend_ready),
    .s_axis_dividend_tvalid(divu_valid),
    .m_axis_dout_tdata     (div_result_unsigned),
    .m_axis_dout_tvalid    (divu_out_valid)
);

assign md_alu_result = mul_any_op ? mul_result_r              :                                     // 组合生成 md_alu_result。
                       div_op    ? div_result_signed_r   [63:32] :
                       mod_op    ? div_result_signed_r   [31: 0] :
                       divu_op   ? div_result_unsigned_r [63:32] :
                       modu_op   ? div_result_unsigned_r [31: 0] :
                                   32'b0;
endmodule
