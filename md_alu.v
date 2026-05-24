`timescale 1ns / 1ps

module div_signed_wrap(
    input         aclk,
    input         s_axis_divisor_tvalid,
    output        s_axis_divisor_tready,
    input  [31:0] s_axis_divisor_tdata,
    input         s_axis_dividend_tvalid,
    output        s_axis_dividend_tready,
    input  [31:0] s_axis_dividend_tdata,
    output        m_axis_dout_tvalid,
    output [63:0] m_axis_dout_tdata
);
`ifndef SYNTHESIS
wire handshake = s_axis_divisor_tvalid & s_axis_dividend_tvalid & s_axis_divisor_tready;
assign s_axis_divisor_tready  = ~busy;
assign s_axis_dividend_tready = ~busy;

reg busy;
reg [31:0] dividend_r, divisor_r;
reg        valid_pipe;
reg [63:0] result_pipe;

initial begin
    busy = 1'b0;
    dividend_r = 32'b0;
    divisor_r = 32'b0;
    valid_pipe = 1'b0;
    result_pipe = 64'b0;
end

always @(posedge aclk) begin
    if (handshake) begin
        busy <= 1'b1;
        dividend_r <= s_axis_dividend_tdata;
        divisor_r  <= s_axis_divisor_tdata;
    end

    if (busy) begin
        if (divisor_r != 0) begin
            result_pipe <= {$signed(dividend_r) / $signed(divisor_r),
                            $signed(dividend_r) % $signed(divisor_r)};
        end else begin
            result_pipe <= 64'b0;
        end
        valid_pipe <= 1'b1;
        busy <= 1'b0;
    end else if (!handshake) begin
        valid_pipe <= 1'b0;
    end
end

assign m_axis_dout_tvalid = valid_pipe;
assign m_axis_dout_tdata  = result_pipe;
`else
div_signed u_div_signed_ip (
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

module div_unsigned_wrap(
    input         aclk,
    input         s_axis_divisor_tvalid,
    output        s_axis_divisor_tready,
    input  [31:0] s_axis_divisor_tdata,
    input         s_axis_dividend_tvalid,
    output        s_axis_dividend_tready,
    input  [31:0] s_axis_dividend_tdata,
    output        m_axis_dout_tvalid,
    output [63:0] m_axis_dout_tdata
);
`ifndef SYNTHESIS
wire handshake = s_axis_divisor_tvalid & s_axis_dividend_tvalid & s_axis_divisor_tready;
assign s_axis_divisor_tready  = ~busy;
assign s_axis_dividend_tready = ~busy;

reg busy;
reg [31:0] dividend_r, divisor_r;
reg        valid_pipe;
reg [63:0] result_pipe;

initial begin
    busy = 1'b0;
    dividend_r = 32'b0;
    divisor_r = 32'b0;
    valid_pipe = 1'b0;
    result_pipe = 64'b0;
end

always @(posedge aclk) begin
    if (handshake) begin
        busy <= 1'b1;
        dividend_r <= s_axis_dividend_tdata;
        divisor_r  <= s_axis_divisor_tdata;
    end

    if (busy) begin
        if (divisor_r != 0) begin
            result_pipe <= {dividend_r / divisor_r,
                            dividend_r % divisor_r};
        end else begin
            result_pipe <= 64'b0;
        end
        valid_pipe <= 1'b1;
        busy <= 1'b0;
    end else if (!handshake) begin
        valid_pipe <= 1'b0;
    end
end

assign m_axis_dout_tvalid = valid_pipe;
assign m_axis_dout_tdata  = result_pipe;
`else
div_unsigned u_div_unsigned_ip (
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

wire        mul_any_op;        // any multiply operation
wire [31:0] mul_result_comb;   // combinational multiply result (before register)
reg         mul_done;          // multiply result has been registered
reg  [31:0] mul_result_r;      // registered multiply result

wire [63:0] mul_result_signed;
wire [63:0] mul_result_unsigned;
wire [63:0] div_result_signed;
wire [63:0] div_result_unsigned;
reg  [63:0] div_result_signed_r;
reg  [63:0] div_result_unsigned_r;
reg         div_done_r;
reg         divu_done_r;

reg  div_dsent; //���������������
reg  div_valid;
wire div_ready;
wire div_dividend_ready;
wire div_out_valid;
reg  divu_dsent;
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

// Combinational multiply result (DSP48 output)
assign mul_result_comb = mul_op    ? mul_result_signed  [31: 0] :
                         mulh_op   ? mul_result_signed  [63:32] :
                      /* mulh_u_op */ mul_result_unsigned[63:32];

always @(posedge clk) begin
    if(reset) begin
        // ���������������ʼ��Ϊ0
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
        // ��ʼ��Ϊ0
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

// FIX: Multiply pipelining to break critical timing path.
// Problem: DSP48 output was forwarded combinationally to ID-stage branch
// comparison, creating ~28ns path: DSP48 → es_to_ds_value → rj_eq_rd → br_taken → IF nextpc.
// Solution: Register multiply result for one cycle. First cycle captures DSP48
// output, second cycle md_alu_valid goes high with registered (non-combinational) result.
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

// Multiply also waits for pipelining (like div waits for IP core)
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

// Multiply result from register (pipelined); division from IP output
assign md_alu_result = mul_any_op ? mul_result_r              :
                       div_op    ? div_result_signed_r   [63:32] :
                       mod_op    ? div_result_signed_r   [31: 0] :
                       divu_op   ? div_result_unsigned_r [63:32] :
                       modu_op   ? div_result_unsigned_r [31: 0] :
                                   32'b0;
endmodule
