// 统一指令译码器：从32位指令生成字段、类别和控制信息。

`include "mycpu_bus_types.svh"

// 纯组合译码单元：只依赖inst本身，不看流水线valid、前递、CSR/TLB当前状态。
// ID级负责在此基础上处理冒险、异常优先级和流水线控制。
module decode_unit(                                                                                 // 定义 decode_unit 模块。
    input  wire [31:0] inst,                                                                        // 声明模块端口 inst。

    output decode_fields_t fields,                                                                  // 声明模块端口 decode_fields_t、fields。
    output decode_inst_t   inst_dec,                                                                // 声明模块端口 decode_inst_t、inst_dec。
    output decode_ctrl_t   ctrl,                                                                    // 声明模块端口 decode_ctrl_t、ctrl。
    output decode_info_t   dec                                                                      // 声明模块端口 decode_info_t、dec。
);

wire [63:0] op_31_26_d;                                                                             // 声明内部信号 op_31_26_d。
wire [15:0] op_25_22_d;                                                                             // 声明内部信号 op_25_22_d。
wire [ 3:0] op_25_24_d;                                                                             // 声明内部信号 op_25_24_d。
wire [ 3:0] op_21_20_d;                                                                             // 声明内部信号 op_21_20_d。
wire [31:0] op_19_15_d;                                                                             // 声明内部信号 op_19_15_d。
wire [31:0] op_14_10_d;                                                                             // 声明内部信号 op_14_10_d。
wire [31:0] op_09_05_d;                                                                             // 声明内部信号 op_09_05_d。
wire [31:0] op_04_00_d;                                                                             // 声明内部信号 op_04_00_d。

wire [5:0] op_31_26 = inst[31:26];                                                                  // 声明内部信号 op_31_26、inst。
wire [3:0] op_25_22 = inst[25:22];                                                                  // 声明内部信号 op_25_22、inst。
wire [1:0] op_25_24 = inst[25:24];                                                                  // 声明内部信号 op_25_24、inst。
wire [1:0] op_21_20 = inst[21:20];                                                                  // 声明内部信号 op_21_20、inst。
wire [4:0] op_19_15 = inst[19:15];                                                                  // 声明内部信号 op_19_15、inst。
wire [4:0] op_14_10 = inst[14:10];                                                                  // 声明内部信号 op_14_10、inst。
wire [4:0] op_09_05 = inst[ 9: 5];                                                                  // 声明内部信号 op_09_05、inst。
wire [4:0] op_04_00 = inst[ 4: 0];                                                                  // 声明内部信号 op_04_00、inst。

assign fields.cacop_code = inst[ 4: 0];                                                             // 组合生成 fields.cacop_code。
assign fields.invtlb_op  = inst[ 4: 0];                                                             // 组合生成 fields.invtlb_op。
assign fields.rd         = inst[ 4: 0];                                                             // 组合生成 fields.rd。
assign fields.rj         = inst[ 9: 5];                                                             // 组合生成 fields.rj。
assign fields.rk         = inst[14:10];                                                             // 组合生成 fields.rk。

assign fields.i12     = inst[21:10];                                                                // 组合生成 fields.i12。
assign fields.i20     = inst[24: 5];                                                                // 组合生成 fields.i20。
assign fields.i16     = inst[25:10];                                                                // 组合生成 fields.i16。
assign fields.csr_num = fields.i16;                                                                 // 组合生成 fields.csr_num。
assign fields.i26     = {inst[ 9: 0], inst[25:10]};                                                 // 组合生成 fields.i26。

decoder_6_64 u_dec0(.in(op_31_26), .out(op_31_26_d));
decoder_4_16 u_dec1(.in(op_25_22), .out(op_25_22_d));
decoder_2_4  u_dec2(.in(op_21_20), .out(op_21_20_d));
decoder_5_32 u_dec3(.in(op_19_15), .out(op_19_15_d));
decoder_2_4  u_dec4(.in(op_25_24), .out(op_25_24_d));
decoder_5_32 u_dec5(.in(op_14_10), .out(op_14_10_d));
decoder_5_32 u_dec6(.in(op_09_05), .out(op_09_05_d));
decoder_5_32 u_dec7(.in(op_04_00), .out(op_04_00_d));

assign inst_dec.add_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h00]; // 组合生成 inst_dec.add_w。
assign inst_dec.sub_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h02]; // 组合生成 inst_dec.sub_w。
assign inst_dec.slt     = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h04]; // 组合生成 inst_dec.slt。
assign inst_dec.sltu    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h05]; // 组合生成 inst_dec.sltu。
assign inst_dec.nor_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h08]; // 组合生成 inst_dec.nor_op。
assign inst_dec.and_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h09]; // 组合生成 inst_dec.and_op。
assign inst_dec.or_op   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0a]; // 组合生成 inst_dec.or_op。
assign inst_dec.xor_op  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0b]; // 组合生成 inst_dec.xor_op。
assign inst_dec.sll_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0e]; // 组合生成 inst_dec.sll_w。
assign inst_dec.srl_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0f]; // 组合生成 inst_dec.srl_w。
assign inst_dec.sra_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h10]; // 组合生成 inst_dec.sra_w。
assign inst_dec.mul_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h18]; // 组合生成 inst_dec.mul_w。
assign inst_dec.mulh_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h19]; // 组合生成 inst_dec.mulh_w。
assign inst_dec.mulh_wu = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h1a]; // 组合生成 inst_dec.mulh_wu。
assign inst_dec.div_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h00]; // 组合生成 inst_dec.div_w。
assign inst_dec.mod_w   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h01]; // 组合生成 inst_dec.mod_w。
assign inst_dec.div_wu  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h02]; // 组合生成 inst_dec.div_wu。
assign inst_dec.mod_wu  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h03]; // 组合生成 inst_dec.mod_wu。
assign inst_dec.break_op= op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h14]; // 组合生成 inst_dec.break_op。
assign inst_dec.syscall = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h16]; // 组合生成 inst_dec.syscall。
assign inst_dec.slli_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h01]; // 组合生成 inst_dec.slli_w。
assign inst_dec.srli_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h09]; // 组合生成 inst_dec.srli_w。
assign inst_dec.srai_w  = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h11]; // 组合生成 inst_dec.srai_w。
assign inst_dec.slti    = op_31_26_d[6'h00] & op_25_22_d[4'h8];                                     // 组合生成 inst_dec.slti。
assign inst_dec.sltui   = op_31_26_d[6'h00] & op_25_22_d[4'h9];                                     // 组合生成 inst_dec.sltui。
assign inst_dec.addi_w  = op_31_26_d[6'h00] & op_25_22_d[4'ha];                                     // 组合生成 inst_dec.addi_w。
assign inst_dec.andi    = op_31_26_d[6'h00] & op_25_22_d[4'hd];                                     // 组合生成 inst_dec.andi。
assign inst_dec.ori     = op_31_26_d[6'h00] & op_25_22_d[4'he];                                     // 组合生成 inst_dec.ori。
assign inst_dec.xori    = op_31_26_d[6'h00] & op_25_22_d[4'hf];                                     // 组合生成 inst_dec.xori。
assign inst_dec.ld_b    = op_31_26_d[6'h0a] & op_25_22_d[4'h0];                                     // 组合生成 inst_dec.ld_b。
assign inst_dec.ld_h    = op_31_26_d[6'h0a] & op_25_22_d[4'h1];                                     // 组合生成 inst_dec.ld_h。
assign inst_dec.ld_w    = op_31_26_d[6'h0a] & op_25_22_d[4'h2];                                     // 组合生成 inst_dec.ld_w。
assign inst_dec.st_b    = op_31_26_d[6'h0a] & op_25_22_d[4'h4];                                     // 组合生成 inst_dec.st_b。
assign inst_dec.st_h    = op_31_26_d[6'h0a] & op_25_22_d[4'h5];                                     // 组合生成 inst_dec.st_h。
assign inst_dec.st_w    = op_31_26_d[6'h0a] & op_25_22_d[4'h6];                                     // 组合生成 inst_dec.st_w。
assign inst_dec.ld_bu   = op_31_26_d[6'h0a] & op_25_22_d[4'h8];                                     // 组合生成 inst_dec.ld_bu。
assign inst_dec.ld_hu   = op_31_26_d[6'h0a] & op_25_22_d[4'h9];                                     // 组合生成 inst_dec.ld_hu。
assign inst_dec.cacop   = op_31_26_d[6'h01] & op_25_22_d[4'h8];                                     // 组合生成 inst_dec.cacop。
assign inst_dec.csrrd   = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h0];                  // 组合生成 inst_dec.csrrd。
assign inst_dec.csrwr   = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h1];                  // 组合生成 inst_dec.csrwr。
assign inst_dec.csrxchg = op_31_26_d[6'h01] & op_25_24_d[2'h0] & ~op_09_05_d[5'h0] & ~op_09_05_d[5'h1]; // 组合生成 inst_dec.csrxchg。

assign inst_dec.tlbsrch = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0a]; // 组合生成 inst_dec.tlbsrch。
assign inst_dec.tlbrd   = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0b]; // 组合生成 inst_dec.tlbrd。
assign inst_dec.tlbwr   = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0c]; // 组合生成 inst_dec.tlbwr。
assign inst_dec.tlbfill = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0d]; // 组合生成 inst_dec.tlbfill。
assign inst_dec.ertn    = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0e]; // 组合生成 inst_dec.ertn。
assign inst_dec.invtlb  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h13]; // 组合生成 inst_dec.invtlb。
assign inst_dec.jirl    = op_31_26_d[6'h13];                                                        // 组合生成 inst_dec.jirl。
assign inst_dec.b       = op_31_26_d[6'h14];                                                        // 组合生成 inst_dec.b。
assign inst_dec.bl      = op_31_26_d[6'h15];                                                        // 组合生成 inst_dec.bl。
assign inst_dec.beq     = op_31_26_d[6'h16];                                                        // 组合生成 inst_dec.beq。
assign inst_dec.bne     = op_31_26_d[6'h17];                                                        // 组合生成 inst_dec.bne。
assign inst_dec.blt     = op_31_26_d[6'h18];                                                        // 组合生成 inst_dec.blt。
assign inst_dec.bge     = op_31_26_d[6'h19];                                                        // 组合生成 inst_dec.bge。
assign inst_dec.bltu    = op_31_26_d[6'h1a];                                                        // 组合生成 inst_dec.bltu。
assign inst_dec.bgeu    = op_31_26_d[6'h1b];                                                        // 组合生成 inst_dec.bgeu。
assign inst_dec.lu12i_w = op_31_26_d[6'h05] & ~inst[25];                                            // 组合生成 inst_dec.lu12i_w。
assign inst_dec.pcaddu12i = op_31_26_d[6'h07] & ~inst[25];                                          // 组合生成 inst_dec.pcaddu12i。

assign inst_dec.rdcntid   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_04_00_d[5'h0]; // 组合生成 inst_dec.rdcntid。
assign inst_dec.rdcntvl_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_09_05_d[5'h0]; // 组合生成 inst_dec.rdcntvl_w。
assign inst_dec.rdcntvh_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h19] & op_09_05_d[5'h0]; // 组合生成 inst_dec.rdcntvh_w。
assign inst_dec.cpucfg    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h1b]; // 组合生成 inst_dec.cpucfg。

// ll.w/sc.w的[23:10]是si14，不能用op_25_22_d完整译码。
assign inst_dec.ll_w = op_31_26_d[6'h08] & ~inst[25] & ~inst[24];                                   // 组合生成 inst_dec.ll_w。
assign inst_dec.sc_w = op_31_26_d[6'h08] & ~inst[25] &  inst[24];                                   // 组合生成 inst_dec.sc_w。

assign inst_dec.dbar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h04]; // 组合生成 inst_dec.dbar。
assign inst_dec.ibar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h05]; // 组合生成 inst_dec.ibar。
assign inst_dec.idle  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h11]; // 组合生成 inst_dec.idle。
assign inst_dec.preld = op_31_26_d[6'd10] & op_25_22_d[4'd11];                                      // 组合生成 inst_dec.preld。

assign ctrl.is_cnt_inst  = inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid;              // 组合生成 ctrl.is_cnt_inst。
assign ctrl.is_csr_rstat = (inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg) && (fields.csr_num == 16'h05); // 组合生成 ctrl.is_csr_rstat。

assign ctrl.md_alu_op[0] = inst_dec.mul_w;                                                          // 组合生成 ctrl.md_alu_op[0]。
assign ctrl.md_alu_op[1] = inst_dec.mulh_w;                                                         // 组合生成 ctrl.md_alu_op[1]。
assign ctrl.md_alu_op[2] = inst_dec.mulh_wu;                                                        // 组合生成 ctrl.md_alu_op[2]。
assign ctrl.md_alu_op[3] = inst_dec.div_w;                                                          // 组合生成 ctrl.md_alu_op[3]。
assign ctrl.md_alu_op[4] = inst_dec.mod_w;                                                          // 组合生成 ctrl.md_alu_op[4]。
assign ctrl.md_alu_op[5] = inst_dec.div_wu;                                                         // 组合生成 ctrl.md_alu_op[5]。
assign ctrl.md_alu_op[6] = inst_dec.mod_wu;                                                         // 组合生成 ctrl.md_alu_op[6]。

assign ctrl.alu_op.add = inst_dec.add_w | inst_dec.addi_w | inst_dec.ld_w | inst_dec.st_w | inst_dec.cacop | inst_dec.ll_w | inst_dec.sc_w // 组合生成 ctrl.alu_op.add。
                       | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu | inst_dec.st_b | inst_dec.st_h
                       | inst_dec.jirl | inst_dec.bl | inst_dec.pcaddu12i
                       | inst_dec.csrrd | inst_dec.csrwr | inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid
                       | inst_dec.cpucfg;
assign ctrl.alu_op.sub    = inst_dec.sub_w;                                                         // 组合生成 ctrl.alu_op.sub。
assign ctrl.alu_op.slt    = inst_dec.slt | inst_dec.slti;                                           // 组合生成 ctrl.alu_op.slt。
assign ctrl.alu_op.sltu   = inst_dec.sltu | inst_dec.sltui;                                         // 组合生成 ctrl.alu_op.sltu。
assign ctrl.alu_op.and_op = inst_dec.and_op | inst_dec.andi;                                        // 组合生成 ctrl.alu_op.and_op。
assign ctrl.alu_op.nor_op = inst_dec.nor_op;                                                        // 组合生成 ctrl.alu_op.nor_op。
assign ctrl.alu_op.or_op  = inst_dec.or_op | inst_dec.ori | inst_dec.csrxchg;                       // 组合生成 ctrl.alu_op.or_op。
assign ctrl.alu_op.xor_op = inst_dec.xor_op | inst_dec.xori;                                        // 组合生成 ctrl.alu_op.xor_op。
assign ctrl.alu_op.sll    = inst_dec.slli_w | inst_dec.sll_w;                                       // 组合生成 ctrl.alu_op.sll。
assign ctrl.alu_op.srl    = inst_dec.srli_w | inst_dec.srl_w;                                       // 组合生成 ctrl.alu_op.srl。
assign ctrl.alu_op.sra    = inst_dec.srai_w | inst_dec.sra_w;                                       // 组合生成 ctrl.alu_op.sra。
assign ctrl.alu_op.lui    = inst_dec.lu12i_w;                                                       // 组合生成 ctrl.alu_op.lui。

assign ctrl.need_ui5  = inst_dec.slli_w | inst_dec.srli_w | inst_dec.srai_w;                        // 组合生成 ctrl.need_ui5。
assign ctrl.need_si12 = inst_dec.addi_w | inst_dec.ld_w | inst_dec.st_w                             // 组合生成 ctrl.need_si12。
                      | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu | inst_dec.st_b | inst_dec.st_h
                      | inst_dec.slti | inst_dec.sltui | inst_dec.cacop; // CACOP按手册用rj + SignExtend(si12)生成操作VA
assign ctrl.need_si14 = inst_dec.ll_w | inst_dec.sc_w;                                              // 组合生成 ctrl.need_si14。
assign ctrl.need_ui12 = inst_dec.andi | inst_dec.ori | inst_dec.xori;                               // 组合生成 ctrl.need_ui12。
assign ctrl.need_si16 = inst_dec.jirl | inst_dec.beq | inst_dec.bne                                 // 组合生成 ctrl.need_si16。
                      | inst_dec.blt | inst_dec.bge | inst_dec.bltu | inst_dec.bgeu;
assign ctrl.need_si20 = inst_dec.lu12i_w | inst_dec.pcaddu12i;                                      // 组合生成 ctrl.need_si20。
assign ctrl.need_si26 = inst_dec.b | inst_dec.bl;                                                   // 组合生成 ctrl.need_si26。
assign ctrl.src2_is_4 = inst_dec.jirl | inst_dec.bl;                                                // 组合生成 ctrl.src2_is_4。

assign ctrl.src1_is_0  = inst_dec.csrwr | inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid | inst_dec.cpucfg; // 组合生成 ctrl.src1_is_0。
assign ctrl.src2_is_0  = inst_dec.csrrd;                                                            // 组合生成 ctrl.src2_is_0。
assign ctrl.csr_xchg   = inst_dec.csrxchg;                                                          // 组合生成 ctrl.csr_xchg。
assign ctrl.src1_is_pc = inst_dec.jirl | inst_dec.bl | inst_dec.pcaddu12i;                          // 组合生成 ctrl.src1_is_pc。
assign ctrl.src2_is_imm = ctrl.need_ui5 | ctrl.need_si12 | ctrl.need_si14 | ctrl.need_ui12 | ctrl.need_si20 | ctrl.src2_is_4; // 组合生成 ctrl.src2_is_imm。

assign dec.alu_reg = inst_dec.add_w | inst_dec.sub_w | inst_dec.slt | inst_dec.sltu                 // 组合生成 dec.alu_reg。
                   | inst_dec.nor_op | inst_dec.and_op | inst_dec.or_op | inst_dec.xor_op
                   | inst_dec.sll_w | inst_dec.srl_w | inst_dec.sra_w
                   | inst_dec.mul_w | inst_dec.mulh_w | inst_dec.mulh_wu
                   | inst_dec.div_w | inst_dec.mod_w | inst_dec.div_wu | inst_dec.mod_wu;
assign dec.alu_imm_rj = inst_dec.slti | inst_dec.sltui | inst_dec.andi | inst_dec.ori | inst_dec.xori // 组合生成 dec.alu_imm_rj。
                      | inst_dec.slli_w | inst_dec.srli_w | inst_dec.srai_w | inst_dec.addi_w
                      | inst_dec.cpucfg;
assign dec.alu_no_rj = inst_dec.lu12i_w | inst_dec.pcaddu12i;                                       // 组合生成 dec.alu_no_rj。
assign dec.alu = dec.alu_reg | dec.alu_imm_rj | dec.alu_no_rj;                                      // 组合生成 dec.alu。
assign dec.branch_cmp = inst_dec.beq | inst_dec.bne | inst_dec.blt | inst_dec.bge | inst_dec.bltu | inst_dec.bgeu; // 组合生成 dec.branch_cmp。
assign dec.branch = inst_dec.jirl | inst_dec.b | inst_dec.bl | dec.branch_cmp;                      // 组合生成 dec.branch。
assign dec.load = inst_dec.ld_w | inst_dec.ld_b | inst_dec.ld_h | inst_dec.ld_bu | inst_dec.ld_hu | inst_dec.ll_w; // 组合生成 dec.load。
assign dec.store_no_result = inst_dec.st_w | inst_dec.st_b | inst_dec.st_h;                         // 组合生成 dec.store_no_result。
assign dec.store = dec.store_no_result | inst_dec.sc_w;                                             // 组合生成 dec.store。
assign dec.mem = dec.load | dec.store;                                                              // 组合生成 dec.mem。
assign dec.csr = inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg;                                // 组合生成 dec.csr。
assign dec.csr_write = inst_dec.csrwr | inst_dec.csrxchg;                                           // 组合生成 dec.csr_write。
assign dec.counter = inst_dec.rdcntvl_w | inst_dec.rdcntvh_w | inst_dec.rdcntid;                    // 组合生成 dec.counter。
assign dec.tlb = inst_dec.tlbsrch | inst_dec.tlbrd | inst_dec.tlbwr | inst_dec.tlbfill | inst_dec.invtlb; // 组合生成 dec.tlb。
assign dec.exception = inst_dec.ertn | inst_dec.syscall | inst_dec.break_op;                        // 组合生成 dec.exception。
assign dec.cache = inst_dec.cacop;                                                                  // 组合生成 dec.cache。
assign dec.barrier = inst_dec.dbar | inst_dec.ibar;                                                 // 组合生成 dec.barrier。
assign dec.misc = dec.barrier | inst_dec.idle | inst_dec.preld;                                     // 组合生成 dec.misc。
assign dec.privileged = dec.csr | inst_dec.ertn | inst_dec.idle | dec.tlb | inst_dec.rdcntid;       // 组合生成 dec.privileged。
assign dec.rd_source = dec.branch_cmp | dec.store | dec.csr_write;                                  // 组合生成 dec.rd_source。
assign dec.valid_inst = dec.alu | dec.branch | dec.mem                                              // 组合生成 dec.valid_inst。
                      | dec.csr | dec.exception | dec.counter | dec.tlb | dec.cache | dec.misc;

endmodule
