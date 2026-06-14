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


module md_alu(
  input  wire        clk           ,
  input  wire        reset         ,
  input  wire [6:0]  md_alu_op     ,
  input  wire [31:0] alu_src1      ,
  input  wire [31:0] alu_src2      ,
  input  wire        es_allowin   ,
  input  wire        es_valid      ,
  input  wire        ds_to_es_valid,
  output wire        md_alu_valid  ,
  output wire [31:0] md_alu_result
    );

wire mul_op;
wire mulh_op;
wire mulh_u_op;
wire div_op;
wire mod_op;
wire divu_op;
wire modu_op;

wire        mul_any_op;        // 任意乘法类操作
wire [31:0] mul_result_comb;   // DSP组合乘法结果
reg         mul_done;          // 乘法结果已经寄存
reg  [31:0] mul_result_r;      // 寄存后的乘法结果

wire [63:0] mul_result_signed;
wire [63:0] mul_result_unsigned;
wire [63:0] div_result_signed;
wire [63:0] div_result_unsigned;
reg  [63:0] div_result_signed_r;
reg  [63:0] div_result_unsigned_r;
reg         div_done_r;
reg         divu_done_r;

reg  div_dsent; // 有符号除法请求已经送入divider，正在等待结果返回
reg  div_valid;
wire div_ready;
wire div_dividend_ready;
wire div_out_valid;
reg  divu_dsent; // 无符号除法请求已经送入divider，正在等待结果返回
reg  divu_valid;
wire divu_ready;
wire divu_dividend_ready;
wire divu_out_valid;

assign mul_op    = md_alu_op[0];
assign mulh_op   = md_alu_op[1];
assign mulh_u_op = md_alu_op[2];
assign div_op    = md_alu_op[3];
assign mod_op    = md_alu_op[4];
assign divu_op   = md_alu_op[5];
assign modu_op   = md_alu_op[6];

assign mul_any_op = mul_op | mulh_op | mulh_u_op;

// 乘法组合结果：mul取低32位，mulh取有符号高32位，mulh.wu取无符号高32位。
assign mul_result_comb = mul_op    ? mul_result_signed  [31: 0] :
                         mulh_op   ? mul_result_signed  [63:32] :
                      /* mulh_u_op */ mul_result_unsigned[63:32];

always @(posedge clk) begin
    if(reset) begin
        div_valid <= 1'b0; 
        div_dsent <= 1'b0;
        div_done_r <= 1'b0;
        div_result_signed_r <= 64'b0;
    end
    else begin
        if(~div_valid & (div_op | mod_op) & ~div_dsent & ~div_done_r & es_valid) begin   
            div_valid <= 1'b1;
            div_done_r <= 1'b0;
        end
        else if(div_valid & div_ready & div_dividend_ready) begin
            div_valid <= 1'b0;
            div_dsent <= 1'b1;
        end

        if(div_out_valid) begin
            div_dsent <= 1'b0;
            div_done_r <= 1'b1;
            div_result_signed_r <= div_result_signed;
        end
        else if(div_done_r & es_allowin & (div_op | mod_op)) begin
            div_done_r <= 1'b0;
        end
    end
end

always @(posedge clk) begin
    if(reset) begin
        divu_valid <= 1'b0; 
        divu_dsent <= 1'b0;
        divu_done_r <= 1'b0;
        div_result_unsigned_r <= 64'b0;
    end
    else begin
        if(~divu_valid & (divu_op | modu_op) & ~divu_dsent & ~divu_done_r & es_valid) begin   
            divu_valid <= 1'b1;
            divu_done_r <= 1'b0;
        end
        else if(divu_valid & divu_ready & divu_dividend_ready) begin
            divu_valid <= 1'b0;
            divu_dsent <= 1'b1;
        end

        if(divu_out_valid) begin
            divu_dsent <= 1'b0;
            divu_done_r <= 1'b1;
            div_result_unsigned_r <= div_result_unsigned;
        end
        else if(divu_done_r & es_allowin & (divu_op | modu_op)) begin
            divu_done_r <= 1'b0;
        end
    end
end

// 乘法结果打一拍：第一拍锁存DSP结果，第二拍让EX继续前进。
//在87.5m的频率下会导致时序违例-1.401ns,如果以后会降低频率的话可以考虑用组合结果提速
always @(posedge clk) begin
    if (reset) begin
        mul_done     <= 1'b0;
        mul_result_r <= 32'b0;
    end
    else if (mul_any_op & es_valid & ~mul_done) begin
        mul_result_r <= mul_result_comb;
        mul_done     <= 1'b1;
    end
    else if (mul_done & es_allowin) begin
        mul_done <= 1'b0;
    end
end

assign md_alu_valid = ~(mul_any_op & ~mul_done)
                   && ~((div_op | mod_op) & ~div_done_r)
                   && ~((divu_op | modu_op) & ~divu_done_r);

assign mul_result_signed = $signed(alu_src1) * $signed(alu_src2);
assign mul_result_unsigned = alu_src1 * alu_src2;

div_signed_wrap dive_signed(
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

div_unsigned_wrap dive_unsigned(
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

assign md_alu_result = mul_any_op ? mul_result_r              :
                       div_op    ? div_result_signed_r   [63:32] :
                       mod_op    ? div_result_signed_r   [31: 0] :
                       divu_op   ? div_result_unsigned_r [63:32] :
                       modu_op   ? div_result_unsigned_r [31: 0] :
                                   32'b0;
endmodule
