// 基础译码器工具模块集合。

module decoder_2_4(                                                                                 // 定义 decoder_2_4 模块。
    input  wire[ 1:0] in,                                                                           // 声明模块端口 in。
    output wire[ 3:0] out                                                                           // 声明模块端口 out。
);

genvar i;                                                                                           // 声明内部信号 genvar、i。
generate for (i=0; i<4; i=i+1) begin : gen_for_dec_2_4
    assign out[i] = (in == i);                                                                      // 组合生成 out[i]。
end endgenerate

endmodule


module decoder_4_16(                                                                                // 定义 decoder_4_16 模块。
    input  wire[ 3:0] in,                                                                           // 声明模块端口 in。
    output wire[15:0] out                                                                           // 声明模块端口 out。
);

genvar i;                                                                                           // 声明内部信号 genvar、i。
generate for (i=0; i<16; i=i+1) begin : gen_for_dec_4_16
    assign out[i] = (in == i);                                                                      // 组合生成 out[i]。
end endgenerate

endmodule


module decoder_5_32(                                                                                // 定义 decoder_5_32 模块。
    input  wire[ 4:0] in,                                                                           // 声明模块端口 in。
    output wire[31:0] out                                                                           // 声明模块端口 out。
);

genvar i;                                                                                           // 声明内部信号 genvar、i。
generate for (i=0; i<32; i=i+1) begin : gen_for_dec_5_32
    assign out[i] = (in == i);                                                                      // 组合生成 out[i]。
end endgenerate

endmodule


module decoder_6_64(                                                                                // 定义 decoder_6_64 模块。
    input  wire[ 5:0] in,                                                                           // 声明模块端口 in。
    output wire[63:0] out                                                                           // 声明模块端口 out。
);

genvar i;                                                                                           // 声明内部信号 genvar、i。
generate for (i=0; i<64; i=i+1) begin : gen_for_dec_6_64
    assign out[i] = (in == i);                                                                      // 组合生成 out[i]。
end endgenerate

endmodule
