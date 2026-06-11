`include "mycpu_bus_types.svh"

module alu(
  input  alu_op_t    alu_op,
  input  wire [31:0] alu_src1,
  input  wire [31:0] alu_src2,
  output wire [31:0] alu_result
);

wire [31:0] add_sub_result;
wire [31:0] slt_result;
wire [31:0] sltu_result;
wire [31:0] and_result;
wire [31:0] nor_result;
wire [31:0] or_result;
wire [31:0] xor_result;
wire [31:0] lui_result;
wire [31:0] sll_result;
wire [63:0] sr64_result;
wire [31:0] sr_result;

// 32位加法器：ADD/SUB/SLT/SLTU共用这一条加减法路径。
wire [31:0] adder_a;
wire [31:0] adder_b;
wire        adder_cin;
wire [31:0] adder_result;
wire        adder_cout;

assign adder_a   = alu_src1;
assign adder_b   = (alu_op.sub | alu_op.slt | alu_op.sltu) ? ~alu_src2 : alu_src2;
assign adder_cin = (alu_op.sub | alu_op.slt | alu_op.sltu) ? 1'b1      : 1'b0;
assign {adder_cout, adder_result} = adder_a + adder_b + adder_cin;

assign add_sub_result = adder_result;

// signed less-than：异号看符号位，同号看减法结果符号位。
assign slt_result[31:1] = 31'b0;
assign slt_result[0]    = (alu_src1[31] & ~alu_src2[31])
                        | ((alu_src1[31] ~^ alu_src2[31]) & adder_result[31]);

assign sltu_result[31:1] = 31'b0;
assign sltu_result[0]    = ~adder_cout;

assign and_result = alu_src1 & alu_src2;
assign or_result  = alu_src1 | alu_src2;
assign nor_result = ~or_result;
assign xor_result = alu_src1 ^ alu_src2;
assign lui_result = alu_src2;

assign sll_result = alu_src1 << alu_src2[4:0];

// SRA需要在高位补符号位；SRL时alu_op.sra为0，自然补0。
assign sr64_result = {{32{alu_op.sra & alu_src1[31]}}, alu_src1[31:0]} >> alu_src2[4:0];
assign sr_result   = sr64_result[31:0];

assign alu_result = ({32{alu_op.add | alu_op.sub}} & add_sub_result)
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
