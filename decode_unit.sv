`include "mycpu.h"
`include "mycpu_bus_types.svh"

// 纯组合译码单元：只依赖inst本身，不看流水线valid、前递、CSR/TLB当前状态。
// ID级负责在此基础上处理冒险、异常优先级和流水线控制。
module decode_unit(
    input  wire [31:0] inst,

    output decode_fields_t fields,
    output decode_inst_t   inst_dec,
    output decode_ctrl_t   ctrl,
    output decode_info_t   dec
);

wire [63:0] op_31_26_d;
wire [15:0] op_25_22_d;
wire [ 3:0] op_25_24_d;
wire [ 3:0] op_21_20_d;
wire [31:0] op_19_15_d;
wire [31:0] op_14_10_d;
wire [31:0] op_09_05_d;
wire [31:0] op_04_00_d;

wire [5:0] op_31_26 = inst[31:26];
wire [3:0] op_25_22 = inst[25:22];
wire [1:0] op_25_24 = inst[25:24];
wire [1:0] op_21_20 = inst[21:20];
wire [4:0] op_19_15 = inst[19:15];
wire [4:0] op_14_10 = inst[14:10];
wire [4:0] op_09_05 = inst[ 9: 5];
wire [4:0] op_04_00 = inst[ 4: 0];

assign fields.cacop_code = inst[ 4: 0];
assign fields.invtlb_op  = inst[ 4: 0];
assign fields.rd         = inst[ 4: 0];
assign fields.rj         = inst[ 9: 5];
assign fields.rk         = inst[14:10];

assign fields.i12     = inst[21:10];
assign fields.i20     = inst[24: 5];
assign fields.i16     = inst[25:10];
assign fields.csr_num = fields.i16;
assign fields.i26     = {inst[ 9: 0], inst[25:10]};

decoder_6_64 u_dec0(.in(op_31_26), .out(op_31_26_d));
decoder_4_16 u_dec1(.in(op_25_22), .out(op_25_22_d));
decoder_2_4  u_dec2(.in(op_21_20), .out(op_21_20_d));
decoder_5_32 u_dec3(.in(op_19_15), .out(op_19_15_d));
decoder_2_4  u_dec4(.in(op_25_24), .out(op_25_24_d));
decoder_5_32 u_dec5(.in(op_14_10), .out(op_14_10_d));
decoder_5_32 u_dec6(.in(op_09_05), .out(op_09_05_d));
decoder_5_32 u_dec7(.in(op_04_00), .out(op_04_00_d));

assign inst_dec.add_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h00];
assign inst_dec.sub_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h02];
assign inst_dec.slt     = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h04];
assign inst_dec.sltu    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h05];
assign inst_dec.nor_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h08];
assign inst_dec.and_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h09];
assign inst_dec.or_op   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0a];
assign inst_dec.xor_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0b];
assign inst_dec.sll_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0e];
assign inst_dec.srl_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0f];
assign inst_dec.sra_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h10];
assign inst_dec.mul_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h18];
assign inst_dec.mulh_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h19];
assign inst_dec.mulh_wu = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h1a];
assign inst_dec.div_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h00];
assign inst_dec.mod_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h01];
assign inst_dec.div_wu  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h02];
assign inst_dec.mod_wu  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h03];
assign inst_dec.break_op= op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h14];
assign inst_dec.syscall = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h16];
assign inst_dec.slli_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h01];
assign inst_dec.srli_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h09];
assign inst_dec.srai_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h11];
assign inst_dec.slti    = op_31_26_d[6'h00] & op_25_22_d[4'h8];
assign inst_dec.sltui   = op_31_26_d[6'h00] & op_25_22_d[4'h9];
assign inst_dec.addi_w  = op_31_26_d[6'h00] & op_25_22_d[4'ha];
assign inst_dec.andi    = op_31_26_d[6'h00] & op_25_22_d[4'hd];
assign inst_dec.ori     = op_31_26_d[6'h00] & op_25_22_d[4'he];
assign inst_dec.xori    = op_31_26_d[6'h00] & op_25_22_d[4'hf];
assign inst_dec.ld_b    = op_31_26_d[6'h0a] & op_25_22_d[4'h0];
assign inst_dec.ld_h    = op_31_26_d[6'h0a] & op_25_22_d[4'h1];
assign inst_dec.ld_w    = op_31_26_d[6'h0a] & op_25_22_d[4'h2];
assign inst_dec.st_b    = op_31_26_d[6'h0a] & op_25_22_d[4'h4];
assign inst_dec.st_h    = op_31_26_d[6'h0a] & op_25_22_d[4'h5];
assign inst_dec.st_w    = op_31_26_d[6'h0a] & op_25_22_d[4'h6];
assign inst_dec.ld_bu   = op_31_26_d[6'h0a] & op_25_22_d[4'h8];
assign inst_dec.ld_hu   = op_31_26_d[6'h0a] & op_25_22_d[4'h9];
assign inst_dec.ldl_w   = op_31_26_d[6'h0b] & op_25_22_d[4'h8];
assign inst_dec.ldr_w   = op_31_26_d[6'h0b] & op_25_22_d[4'h9];
assign inst_dec.stl_w   = op_31_26_d[6'h0b] & op_25_22_d[4'ha];
assign inst_dec.str_w   = op_31_26_d[6'h0b] & op_25_22_d[4'hb];
assign inst_dec.cacop   = op_31_26_d[6'h01] & op_25_22_d[4'h8];
assign inst_dec.csrrd   = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h0];
assign inst_dec.csrwr   = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h1];
assign inst_dec.csrxchg = op_31_26_d[6'h01] & op_25_24_d[2'h0] & ~op_09_05_d[5'h0] & ~op_09_05_d[5'h1];

assign inst_dec.tlbsrch = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0a];
assign inst_dec.tlbrd   = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0b];
assign inst_dec.tlbwr   = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0c];
assign inst_dec.tlbfill = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0d];
assign inst_dec.ertn    = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0e];
assign inst_dec.invtlb  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h13];
assign inst_dec.jirl    = op_31_26_d[6'h13];
assign inst_dec.b       = op_31_26_d[6'h14];
assign inst_dec.bl      = op_31_26_d[6'h15];
assign inst_dec.beq     = op_31_26_d[6'h16];
assign inst_dec.bne     = op_31_26_d[6'h17];
assign inst_dec.blt     = op_31_26_d[6'h18];
assign inst_dec.bge     = op_31_26_d[6'h19];
assign inst_dec.bltu    = op_31_26_d[6'h1a];
assign inst_dec.bgeu    = op_31_26_d[6'h1b];
assign inst_dec.lu12i_w = op_31_26_d[6'h05] & ~inst[25];
assign inst_dec.pcaddu12i = op_31_26_d[6'h07] & ~inst[25];

assign inst_dec.rdcntid   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_04_00_d[5'h0];
assign inst_dec.rdcntvl_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_09_05_d[5'h0];
assign inst_dec.rdcntvh_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h19] & op_09_05_d[5'h0];
assign inst_dec.cpucfg    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h1b];

// ll.w/sc.w的[23:10]是si14，不能用op_25_22_d完整译码。
assign inst_dec.ll_w = op_31_26_d[6'h08] & ~inst[25] & ~inst[24];
assign inst_dec.sc_w = op_31_26_d[6'h08] & ~inst[25] &  inst[24];

assign inst_dec.dbar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h04];
assign inst_dec.ibar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h05];
assign inst_dec.idle  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h11];
assign inst_dec.preld = op_31_26_d[6'd10] & op_25_22_d[4'd11];

assign ctrl.is_cnt_inst  = inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid;
assign ctrl.is_csr_rstat = (inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg) && (fields.csr_num == 16'h05);

assign ctrl.md_alu_op[0] = inst_dec.mul_w;
assign ctrl.md_alu_op[1] = inst_dec.mulh_w;
assign ctrl.md_alu_op[2] = inst_dec.mulh_wu;
assign ctrl.md_alu_op[3] = inst_dec.div_w;
assign ctrl.md_alu_op[4] = inst_dec.mod_w;
assign ctrl.md_alu_op[5] = inst_dec.div_wu;
assign ctrl.md_alu_op[6] = inst_dec.mod_wu;

assign ctrl.alu_op[ 0] = inst_dec.add_w | inst_dec.addi_w | inst_dec.ld_w | inst_dec.st_w | inst_dec.cacop | inst_dec.ll_w | inst_dec.sc_w
                       | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu | inst_dec.st_b | inst_dec.st_h
                       | inst_dec.jirl | inst_dec.bl | inst_dec.pcaddu12i
                       | inst_dec.csrrd | inst_dec.csrwr | inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid
                       | inst_dec.cpucfg;
assign ctrl.alu_op[ 1] = inst_dec.sub_w;
assign ctrl.alu_op[ 2] = inst_dec.slt | inst_dec.slti;
assign ctrl.alu_op[ 3] = inst_dec.sltu | inst_dec.sltui;
assign ctrl.alu_op[ 4] = inst_dec.and_op | inst_dec.andi;
assign ctrl.alu_op[ 5] = inst_dec.nor_op;
assign ctrl.alu_op[ 6] = inst_dec.or_op | inst_dec.ori | inst_dec.csrxchg;
assign ctrl.alu_op[ 7] = inst_dec.xor_op | inst_dec.xori;
assign ctrl.alu_op[ 8] = inst_dec.slli_w | inst_dec.sll_w;
assign ctrl.alu_op[ 9] = inst_dec.srli_w | inst_dec.srl_w;
assign ctrl.alu_op[10] = inst_dec.srai_w | inst_dec.sra_w;
assign ctrl.alu_op[11] = inst_dec.lu12i_w;

assign ctrl.need_ui5  = inst_dec.slli_w | inst_dec.srli_w | inst_dec.srai_w;
assign ctrl.need_si12 = inst_dec.addi_w | inst_dec.ld_w | inst_dec.st_w
                      | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu | inst_dec.st_b | inst_dec.st_h
                      | inst_dec.ldl_w | inst_dec.ldr_w | inst_dec.stl_w | inst_dec.str_w
                      | inst_dec.slti | inst_dec.sltui | inst_dec.cacop; // CACOP按手册用rj + SignExtend(si12)生成操作VA
assign ctrl.need_si14 = inst_dec.ll_w | inst_dec.sc_w;
assign ctrl.need_ui12 = inst_dec.andi | inst_dec.ori | inst_dec.xori;
assign ctrl.need_si16 = inst_dec.jirl | inst_dec.beq | inst_dec.bne
                      | inst_dec.blt | inst_dec.bge | inst_dec.bltu | inst_dec.bgeu;
assign ctrl.need_si20 = inst_dec.lu12i_w | inst_dec.pcaddu12i;
assign ctrl.need_si26 = inst_dec.b | inst_dec.bl;
assign ctrl.src2_is_4 = inst_dec.jirl | inst_dec.bl;

assign ctrl.src1_is_0  = inst_dec.csrwr | inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid | inst_dec.cpucfg;
assign ctrl.src2_is_0  = inst_dec.csrrd;
assign ctrl.csr_xchg   = inst_dec.csrxchg;
assign ctrl.src1_is_pc = inst_dec.jirl | inst_dec.bl | inst_dec.pcaddu12i;
assign ctrl.src2_is_imm = ctrl.need_ui5 | ctrl.need_si12 | ctrl.need_si14 | ctrl.need_ui12 | ctrl.need_si20 | ctrl.src2_is_4;

assign dec.alu_reg = inst_dec.add_w | inst_dec.sub_w | inst_dec.slt | inst_dec.sltu
                   | inst_dec.nor_op | inst_dec.and_op | inst_dec.or_op | inst_dec.xor_op
                   | inst_dec.sll_w | inst_dec.srl_w | inst_dec.sra_w
                   | inst_dec.mul_w | inst_dec.mulh_w | inst_dec.mulh_wu
                   | inst_dec.div_w | inst_dec.mod_w | inst_dec.div_wu | inst_dec.mod_wu;
assign dec.alu_imm_rj = inst_dec.slti | inst_dec.sltui | inst_dec.andi | inst_dec.ori | inst_dec.xori
                      | inst_dec.slli_w | inst_dec.srli_w | inst_dec.srai_w | inst_dec.addi_w
                      | inst_dec.cpucfg;
assign dec.alu_no_rj = inst_dec.lu12i_w | inst_dec.pcaddu12i;
assign dec.alu = dec.alu_reg | dec.alu_imm_rj | dec.alu_no_rj;
assign dec.branch_cmp = inst_dec.beq | inst_dec.bne | inst_dec.blt | inst_dec.bge | inst_dec.bltu | inst_dec.bgeu;
assign dec.branch = inst_dec.jirl | inst_dec.b | inst_dec.bl | dec.branch_cmp;
assign dec.load = inst_dec.ld_w | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu
                | inst_dec.ll_w | inst_dec.ldl_w | inst_dec.ldr_w;
assign dec.store_no_result = inst_dec.st_w | inst_dec.st_b | inst_dec.st_h | inst_dec.stl_w | inst_dec.str_w;
assign dec.store = dec.store_no_result | inst_dec.sc_w;
assign dec.mem = dec.load | dec.store;
assign dec.csr = inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg;
assign dec.csr_write = inst_dec.csrwr | inst_dec.csrxchg;
assign dec.counter = inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid;
assign dec.tlb = inst_dec.tlbsrch | inst_dec.tlbrd | inst_dec.tlbwr | inst_dec.tlbfill | inst_dec.invtlb;
assign dec.exception = inst_dec.ertn | inst_dec.syscall | inst_dec.break_op;
assign dec.cache = inst_dec.cacop;
assign dec.barrier = inst_dec.dbar | inst_dec.ibar;
assign dec.misc = dec.barrier | inst_dec.idle | inst_dec.preld;
assign dec.privileged = dec.csr | inst_dec.ertn | inst_dec.idle | dec.tlb | inst_dec.rdcntid;
assign dec.rd_source = dec.branch_cmp | dec.store | dec.csr_write | inst_dec.ldl_w | inst_dec.ldr_w;
assign dec.valid_inst = dec.alu | dec.branch | dec.mem
                      | dec.csr | dec.exception | dec.counter | dec.tlb | dec.cache | dec.misc;

endmodule
