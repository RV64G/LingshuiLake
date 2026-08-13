// 整数ALU：实现算术、逻辑、移位和比较运算。

`include "mycpu_bus_types.svh"

module alu(                                                                                         // 定义 alu 模块。
  input  alu_op_t    alu_op,                                                                        // 声明模块端口 alu_op_t、alu_op。
  input  wire [31:0] alu_src1,                                                                      // 声明模块端口 alu_src1。
  input  wire [31:0] alu_src2,                                                                      // 声明模块端口 alu_src2。
  output wire [31:0] alu_result                                                                     // 声明模块端口 alu_result。
);

wire [31:0] add_sub_result;                                                                         // 声明内部信号 add_sub_result。
wire [31:0] slt_result;                                                                             // 声明内部信号 slt_result。
wire [31:0] sltu_result;                                                                            // 声明内部信号 sltu_result。
wire [31:0] and_result;                                                                             // 声明内部信号 and_result。
wire [31:0] nor_result;                                                                             // 声明内部信号 nor_result。
wire [31:0] or_result;                                                                              // 声明内部信号 or_result。
wire [31:0] xor_result;                                                                             // 声明内部信号 xor_result。
wire [31:0] lui_result;                                                                             // 声明内部信号 lui_result。
wire [31:0] sll_result;                                                                             // 声明内部信号 sll_result。
wire [63:0] sr64_result;                                                                            // 声明内部信号 sr64_result。
wire [31:0] sr_result;                                                                              // 声明内部信号 sr_result。

// 32位加法器：ADD/SUB/SLT/SLTU共用这一条加减法路径。
wire [31:0] adder_a;                                                                                // 声明内部信号 adder_a。
wire [31:0] adder_b;                                                                                // 声明内部信号 adder_b。
wire        adder_cin;                                                                              // 声明内部信号 adder_cin。
wire [31:0] adder_result;                                                                           // 声明内部信号 adder_result。
wire        adder_cout;                                                                             // 声明内部信号 adder_cout。

assign adder_a   = alu_src1;                                                                        // 组合生成 adder_a。
assign adder_b   = (alu_op.sub | alu_op.slt | alu_op.sltu) ? ~alu_src2 : alu_src2;                  // 组合生成 adder_b。
assign adder_cin = (alu_op.sub | alu_op.slt | alu_op.sltu) ? 1'b1      : 1'b0;                      // 组合生成 adder_cin。
assign {adder_cout, adder_result} = adder_a + adder_b + adder_cin;                                  // 组合生成 {adder_cout, adder_result}。

assign add_sub_result = adder_result;                                                               // 组合生成 add_sub_result。

// signed less-than：异号看符号位，同号看减法结果符号位。
assign slt_result[31:1] = 31'b0;                                                                    // 组合生成 slt_result[31:1]。
assign slt_result[0]    = (alu_src1[31] & ~alu_src2[31])                                            // 组合生成 slt_result[0]。
                        | ((alu_src1[31] ~^ alu_src2[31]) & adder_result[31]);

assign sltu_result[31:1] = 31'b0;                                                                   // 组合生成 sltu_result[31:1]。
assign sltu_result[0]    = ~adder_cout;                                                             // 组合生成 sltu_result[0]。

assign and_result = alu_src1 & alu_src2;                                                            // 组合生成 and_result。
assign or_result  = alu_src1 | alu_src2;                                                            // 组合生成 or_result。
assign nor_result = ~or_result;                                                                     // 组合生成 nor_result。
assign xor_result = alu_src1 ^ alu_src2;                                                            // 组合生成 xor_result。
assign lui_result = alu_src2;                                                                       // 组合生成 lui_result。

assign sll_result = alu_src1 << alu_src2[4:0];                                                      // 组合生成 sll_result。

// SRA需要在高位补符号位；SRL时alu_op.sra为0，自然补0。
assign sr64_result = {{32{alu_op.sra & alu_src1[31]}}, alu_src1[31:0]} >> alu_src2[4:0];            // 组合生成 sr64_result。
assign sr_result   = sr64_result[31:0];                                                             // 组合生成 sr_result。

assign alu_result = ({32{alu_op.add | alu_op.sub}} & add_sub_result)                                // 组合生成 alu_result。
                  | ({32{alu_op.slt             }} & slt_result)
                  | ({32{alu_op.sltu            }} & sltu_result)
                  | ({32{alu_op.and_op          }} & and_result)
                  | ({32{alu_op.nor_op          }} & nor_result)
                  | ({32{alu_op.or_op           }} & or_result)
                  | ({32{alu_op.xor_op          }} & xor_result)
                  | ({32{alu_op.lui             }} & lui_result)
                  | ({32{alu_op.sll             }} & sll_result)
                  | ({32{alu_op.srl | alu_op.sra}} & sr_result);

endmodule
