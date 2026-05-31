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
