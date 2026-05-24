`include "mycpu.h"

// ============================================================================
// id_stage.v — Modified from exp23-old for the following fixes:
//
// A. TIMING FIX: Resolve branch redirects in EX stage
//    ID passes branch type/offset to EX via ds_es_br_op[7:0] and
//    ds_es_br_offs. EX resolves the branch one cycle later and flushes IF/ID.
//    This removes the critical feedback path:
//      ID decode/compare → br_taken/br_target → IF nextpc → IF TLB/exception
//
// B. LOOP FIX: _for_br versions of rj/rkd values
//    rj_value_for_br and rkd_value_for_br SKIP es_to_ds_value entirely,
//    using only ms/ws forwarding or register file. This physically removes
//    the EX ALU from the branch comparison fan-in (~28ns path reduction).
//
// C. LOOP FIX: br_cancel timing
//    Old: br_cancel = br_taken && ds_ready_go
//    New: br_cancel = br_taken && (~load_stall & ~csr_stall)
//    Removes tlb_stall from br_cancel, breaking the path:
//      EX ALU → forward → ds_mem_vaddr → TLB → tlb_stall → br_cancel → IF
//
// D. LOOP FIX: Remove error_inst from no_rj
//    Breaks combinational loop: rj_value → ds_mem_vaddr → vaddr_trans →
//    tlb_adem_error → error_addr → error_inst → no_rj → rj_value.
//    Correctness: when error_inst=1, instruction is INE exception and
//    never writes back, so forwarding result is irrelevant.
//
// E. ADEM detection moved to EX stage
//    tlb_adem_error removed from id_stage error_addr. Detection uses
//    registered data_sram_addr in EX (no combinational TLB feedback).
//
// F. Enhanced CSR/TLB hazard detection
//    CSR stall now checks ALL pipeline stages (ES, MS, WS) for pending
//    CSR writes (was ES-only). TLB stall covers es_has_tlb_op and
//    ms_has_tlb_op. CSR-TLB interaction: CSR writes to TLB-related
//    registers stall if TLB operation is pending.
//
// G. New ISA instructions
//    ll.w, sc.w, dbar, ibar, idle, preld, cpucfg, need_si14 format.
//
// H. ds_to_es_valid gates on es_br_flush
//    Prevents stale instruction from entering EX when deferred branch
//    redirects the pipeline.
// ============================================================================

module id_stage #
(
    parameter TLBNUM = 16
)(
    input  wire                        clk           ,
    input  wire                        reset         ,
    //allowin
    input  wire                        es_allowin    ,
    output wire                        ds_allowin    ,
    //from fs
    input  wire                        fs_to_ds_valid,
    input  wire[`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus  ,
    //to es
    output wire                        ds_to_es_valid,
    output wire[`DS_TO_ES_BUS_WD -1:0] ds_to_es_bus  ,
    //to fs
    output wire[`BR_BUS_WD       -1:0] br_bus        ,
    //to rf: for write back
    input  wire[`WS_TO_RF_BUS_WD -1:0] ws_to_rf_bus  ,
    //冲突
    input  wire[4 :0]                   es_to_ds_dest ,
    input  wire[4 :0]                   ms_to_ds_dest ,
    input  wire[4 :0]                   ws_to_ds_dest ,
    input  wire[31:0]                   es_to_ds_value,
    input  wire[31:0]                   ms_to_ds_value,
    input  wire[31:0]                   ws_to_ds_value,
    input  wire                         mem_data      , //当前es段指令的数据是否产生于ms�??
    input  wire                         ms_ld_valid   ,
    //ex
    input  wire                         is_ex         ,
    input  wire                         ws_idle_op    ,
    input  wire                         idle_lock     ,
    input  wire                         es_is_ex      ,
    input  wire                         ms_is_ex      ,
    input  wire                         has_int       ,
    //cnt
    input  wire[31:0]                   cntid         ,
    input  wire[31:0]                   cntvl         ,
    input  wire[31:0]                   cntvh         ,
    // csr读取接口
    output wire[15:0]                   ds_csr_num   ,
    input  wire[31:0]                   ds_csr_out_rdata,
    /* 原有嵌入ds段csr移为与各段平行，故其写接口从ds改为cup_top
       但为前�?�解决数据冒险需要，仍需保留es段写回的信息 */
    input  wire                         es_csr_we     ,
    input  wire[15:0]                   es_csr_wnum   ,
    input  wire                         ms_csr_we     ,
    input  wire[15:0]                   ms_csr_wnum   ,
    input  wire                         ws_csr_we     ,
    input  wire[15:0]                   ws_csr_wnum   ,
        //tlb inst
    input  wire[31:0]                   csr_asid      ,
    input  wire[31:0]                   csr_tlbehi    ,
    input  wire[31:0]                   csr_tlbelo0   ,
    input  wire[31:0]                   csr_tlbelo1   ,
    input  wire[31:0]                   csr_tlbidx    ,
    input  wire[31:0]                   csr_estate    ,
    input  wire                         we_tlbidx     ,
    input  wire                         we_tlbehi     ,
    input  wire                         we_tlbelo0    ,
    input  wire                         we_tlbelo1    ,
    input  wire                         we_asid       ,
    // tlb读取接口
        //search port 1 & Vaddr tlb
    output wire[  18:0] s1_vppn         ,
    output wire         s1_va_bit12     ,
    output wire[   9:0] s1_asid         ,
    input  wire         s1_found        ,
    input  wire[  19:0] s1_ppn          ,
    input  wire[   5:0] s1_ps           ,
    input  wire[   1:0] s1_plv          ,
    input  wire[   1:0] s1_mat          ,
    input  wire         s1_d            ,
    input  wire         s1_v            ,
    input  wire[$clog2(TLBNUM) -1:0] s1_index,
        //invtlb
    output wire         invtlb_valid    ,
    output wire[   4:0] invtlb_op       ,
        //read port
    input  wire         r_e     ,
    input  wire[  18:0] r_vppn  ,
    input  wire[   5:0] r_ps    ,
    input  wire[   9:0] r_asid  ,
    input  wire         r_g     ,
    input  wire[  19:0] r_ppn0  ,
    input  wire[   1:0] r_plv0  ,
    input  wire[   1:0] r_mat0  ,
    input  wire         r_d0    ,
    input  wire         r_v0    ,
    input  wire[  19:0] r_ppn1  ,
    input  wire[   1:0] r_plv1  ,
    input  wire[   1:0] r_mat1  ,
    input  wire         r_d1    ,
    input  wire         r_v1    ,
    output wire[$clog2(TLBNUM) -1:0] r_index,
    // form es, tlb stall
    input  wire         tlb_we  ,
    input  wire[$clog2(TLBNUM) -1:0] w_index,
    // TLB operation flags from EXE/MEM for pipeline stall detection
    input  wire         es_has_tlb_op,
    input  wire         ms_has_tlb_op,
    //Vaddr
    input  wire         crmd_da ,
    input  wire         crmd_pg ,
    input  wire [ 1:0]  crmd_plv,
    input  wire [ 1:0]  crmd_datm,
    // dmw
    input  wire         dmw0_plv0,
    input  wire         dmw0_plv3,
    input  wire [ 1:0]  dmw0_mat ,
    input  wire         dmw1_plv0,
    input  wire         dmw1_plv3,
    input  wire [ 1:0]  dmw1_mat ,
    input  wire [ 2:0]  dmw0_vseg,
    input  wire [ 2:0]  dmw0_pseg,
    input  wire [ 2:0]  dmw1_vseg,
    input  wire [ 2:0]  dmw1_pseg,
    // vaddr cancel
    input  wire         va_cancel    ,
    // EX-stage deferred branch
    input  wire         es_br_flush  ,
    output wire [ 7:0]  ds_es_br_op  ,
    output wire [31:0]  ds_es_br_offs
);

reg         ds_valid   ;
wire        ds_ready_go;

reg  [`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus_r;

wire [31:0] ds_inst;
wire [31:0] ds_pc  ;
wire        error_faddr;//取指地址错ADEF
wire        tlb_adem_error;
wire [31:0] ds_badv_f;
wire [31:0] ds_badv;
wire        vaddr_ex;
wire        error_addr;
wire [ 6:0] va_ecode;

//vaddr
wire [31:0] ds_mem_vaddr; // mem & CACOP
wire [31:0] ds_mem_paddr; // mem
wire [31:0] ds_mem_c_addr; // mem & CACOP
wire [18:0] s1_vppn_va;
wire [ 9:0] s1_asid_va;
wire [ 9:0] vaddr_asid;
wire        ds_ex_plv;
wire        ds_ex_d;
wire        ds_ex_v;
wire        ds_tlb_miss;
wire        ds_ex_plv_f;
wire        ds_ex_d_f;
wire        ds_ex_v_f;
wire        ds_tlb_miss_f;
wire        ds_mem_type; // 1:CC or 0:SUC
wire        ds_mem_type_f;

assign {vaddr_ex   ,//104:104
        va_ecode   ,//103:97
        ds_badv_f  ,//96:65
        error_faddr,//64:64
        ds_inst    ,//63:32
        ds_pc       //31:0
        } = fs_to_ds_bus_r;
// hazard: tlb_adem_error removed — detection moved to EX stage (data_sram_addr is
// registered there, so no combinational path through TLB back to ds_allowin CE).
assign error_addr = error_faddr | vaddr_ex;
assign ds_badv = error_addr ? ds_badv_f
                             : 32'b0;

wire        rf_we   ;
wire [ 4:0] rf_waddr;
wire [31:0] rf_wdata;
assign {rf_we   ,  //37:37
        rf_waddr,  //36:32 即dest
        rf_wdata   //31:0
       } = ws_to_rf_bus;

wire        br_taken;
wire [31:0] br_target;

wire [ 6:0] md_alu_op;
wire [11:0] alu_op;
wire        ds_src1_is_pc;
wire        ds_src2_is_imm;
wire        res_from_mem;
wire        dst_is_r1;
wire        dst_is_rj;
wire        gr_we;
wire        mem_we;
wire        src_reg_is_rd;
wire        ds_src1_is_0;
wire        es_src1_is_csr;
wire        es_src1_is_andn; //csr_value & ~rj_value
wire        ds_is_ex;
(* KEEP = "TRUE" *) wire        pre_no_ex;

//异常相关走线
wire        error_inst;
wire        inst_priv_err;
wire        ds_csr_we;
wire [31:0] ds_src1_value;
wire [31:0] ds_src2_value;
wire [31:0] ds_csr_value;
wire        ds_src2_is_0;
wire        wb_is_src; //exe段不经过alu直接取csr_value送入ms
wire        ds_ex;
wire        ds_ertn_flush;
wire        esubcode_is_1; //仅ADEM 访存指令地址错例�??
wire [6:0]  ds_ecode;
wire [8:0]  ds_esubcode;

// 内存操作
wire ds_mem_is_b; // 操作�??个字�??
wire ds_mem_is_h; // 操作半个字节
wire ds_mem_is_u; // 取出后是0拓展而非符号拓展

wire [4: 0] dest;
wire [31:0] rj_value;
wire [31:0] rkd_value;
wire [31:0] ds_imm;
wire [31:0] br_offs;
wire [31:0] jirl_offs;

wire [ 5:0] op_31_26;
wire [ 3:0] op_25_22;
wire [ 1:0] op_25_24;
wire [ 1:0] op_21_20;
wire [ 4:0] op_19_15;
wire [ 4:0] op_14_10;
wire [ 4:0] op_09_05;
wire [ 4:0] op_04_00;
wire [ 4:0] cacop_code;
wire [ 4:0] inv_op;
wire [ 4:0] rd;
wire [ 4:0] rj;
wire [ 4:0] rk;
wire [11:0] i12;
wire [19:0] i20;
wire [15:0] i16;
wire [25:0] i26;

wire [63:0] op_31_26_d;
wire [15:0] op_25_22_d;
wire [ 3:0] op_25_24_d;
wire [ 3:0] op_21_20_d;
wire [31:0] op_19_15_d;
wire [31:0] op_14_10_d;
wire [31:0] op_09_05_d;
wire [31:0] op_04_00_d;

//基础运算
wire        inst_add_w;
wire        inst_sub_w;
wire        inst_slt;
wire        inst_sltu;
wire        inst_slti;   //6.1
wire        inst_sltui;  //6.1
wire        inst_nor;
wire        inst_and;
wire        inst_andi;   //6.1
wire        inst_or;
wire        inst_ori;    //6.1
wire        inst_xor;
wire        inst_xori;   //6.1
wire        inst_sll_w;  //6.1
wire        inst_slli_w;
wire        inst_srl_w;  //6.1
wire        inst_srli_w;
wire        inst_sra_w;  //6.1
wire        inst_srai_w;
wire        inst_addi_w;
wire        inst_lu12i_w;
wire        inst_pcaddu12i;//6.1
//乘除6.2
wire        inst_mul_w;
wire        inst_mulh_w;
wire        inst_mulh_wu;
wire        inst_div_w;
wire        inst_mod_w;
wire        inst_div_wu;
wire        inst_mod_wu;
//转移6.3
wire        inst_jirl;//old
wire        inst_b;   //old
wire        inst_bl;  //old
wire        inst_beq; //old
wire        inst_bne; //old
wire        inst_blt;
wire        inst_bge;
wire        inst_bltu;
wire        inst_bgeu;
//访存6.4
wire        inst_ld_w;//old
wire        inst_st_w;//old
wire        inst_ld_b;
wire        inst_ld_h;
wire        inst_ld_bu;
wire        inst_ld_hu;
wire        inst_st_b;
wire        inst_st_h;
//系统调用异常
wire        inst_csrrd;
wire        inst_csrwr;
wire        inst_csrxchg;
wire        inst_ertn;
wire        inst_syscall;
wire        inst_break;
//TLB
wire        inst_tlbsrch;
wire        inst_tlbrd;
wire        inst_tlbwr;
wire        inst_tlbfill;
wire        inst_invtlb;

//计数器相�??
wire        inst_rdcntvl_w;
wire        inst_rdcntvh_w;
wire        inst_rdcntid;

//原子/屏障/特权
wire        inst_ll_w;
wire        inst_sc_w;
wire        inst_dbar;
wire        inst_ibar;
wire        inst_idle;
wire        inst_preld;

//CPUCFG
wire        inst_cpucfg;

wire        need_ui5;
wire        need_si12;
wire        need_si14;
wire        need_ui12;
wire        need_si16;
wire        need_si20;
wire        need_si26;
wire        ds_src2_is_4;

wire        inst_cacop;
wire        cacop_pa;

wire [ 4:0] rf_raddr1;
wire [31:0] rf_rdata1;
wire [ 4:0] rf_raddr2;
wire [31:0] rf_rdata2;

wire        rj_eq_rd;

//tlb_inst
wire        tlb_stall;
wire        csr_wr_stall;
wire        csr_tlb_stall;
wire        csr_stall;
wire        error_inv_op;

wire        ds_we_tlbidx ;
wire        ds_we_tlbehi ;
wire        ds_we_tlbelo0;
wire        ds_we_tlbelo1;
wire        ds_we_asid   ;

wire        tlbfill_en;
wire [3 :0] tlbfill_index;
wire [3 :0] tlbwr_index;
wire        ds_tlb_we;
wire [3 :0] ds_w_index;
wire        ds_w_e;
wire [18:0] ds_w_vppn;
wire [5 :0] ds_w_ps;
wire [9 :0] ds_w_asid;
wire        ds_w_g;
wire [19:0] ds_w_ppn0;
wire [1 :0] ds_w_plv0;
wire [1 :0] ds_w_mat0;
wire        ds_w_d0;
wire        ds_w_v0;
wire [19:0] ds_w_ppn1;
wire [1 :0] ds_w_plv1;
wire [1 :0] ds_w_mat1;
wire        ds_w_d1;
wire        ds_w_v1;

wire [3 :0] ds_r_index;
wire        ds_r_e;
wire [18:0] ds_r_vppn;
wire [5 :0] ds_r_ps;
wire [9 :0] ds_r_asid;
wire        ds_r_g;
wire [19:0] ds_r_ppn0;
wire [1 :0] ds_r_plv0;
wire [1 :0] ds_r_mat0;
wire        ds_r_d0;
wire        ds_r_v0;
wire [19:0] ds_r_ppn1;
wire [1 :0] ds_r_plv1;
wire [1 :0] ds_r_mat1;
wire        ds_r_d1;
wire        ds_r_v1;

wire        ds_s1_found;

wire [3 :0] ds_index;
wire        ds_ne;
wire        ds_e;
wire [18:0] ds_vppn;
wire [5 :0] ds_ps;
wire [9 :0] ds_asid;
wire        ds_g;
wire [19:0] ds_ppn0;
wire [1 :0] ds_plv0;
wire [1 :0] ds_mat0;
wire        ds_d0;
wire        ds_v0;
wire [19:0] ds_ppn1;
wire [1 :0] ds_plv1;
wire [1 :0] ds_mat1;
wire        ds_d1;
wire        ds_v1;
    //data prepare
wire        stall_asid;
wire        stall_tlbehi;
wire        stall_tlbelo0;
wire        stall_tlbelo1;
wire        stall_tlbidx;
wire        stall_estate;
wire        re_asid;
wire        re_tlbehi;
wire        re_tlbelo0;
wire        re_tlbelo1;
wire        re_tlbidx;
wire        re_estate;

wire        stall_csr_va; //csr stall because of data_vaddr
wire        re_csr_va;

wire [31:0] ds_csr_asid;
wire [31:0] ds_csr_tlbehi;
wire [31:0] ds_csr_tlbelo0;
wire [31:0] ds_csr_tlbelo1;
wire [31:0] ds_csr_tlbidx;
wire [31:0] ds_csr_estate;

wire        inst_valid;
assign inst_valid = ds_valid & pre_no_ex;

// Any TLB operation pending in pipeline (EXE, MEM, or WB stage)
wire any_pipeline_tlb_op = tlb_we | we_tlbidx | es_has_tlb_op | ms_has_tlb_op;

assign tlb_stall = inst_valid 
                && any_pipeline_tlb_op
                && (inst_tlbsrch | inst_invtlb | inst_tlbrd | inst_tlbwr | inst_tlbfill);
                            
// Helper wires for CSR write in any pipeline stage
wire any_csr_we_asid    = es_csr_we & (es_csr_wnum == 16'h18)
                        | ms_csr_we & (ms_csr_wnum == 16'h18)
                        | ws_csr_we & (ws_csr_wnum == 16'h18);
wire any_csr_we_tlbehi  = es_csr_we & (es_csr_wnum == 16'h11)
                        | ms_csr_we & (ms_csr_wnum == 16'h11)
                        | ws_csr_we & (ws_csr_wnum == 16'h11);
wire any_csr_we_tlbelo0 = es_csr_we & (es_csr_wnum == 16'h12)
                        | ms_csr_we & (ms_csr_wnum == 16'h12)
                        | ws_csr_we & (ws_csr_wnum == 16'h12);
wire any_csr_we_tlbelo1 = es_csr_we & (es_csr_wnum == 16'h13)
                        | ms_csr_we & (ms_csr_wnum == 16'h13)
                        | ws_csr_we & (ws_csr_wnum == 16'h13);
wire any_csr_we_tlbidx  = es_csr_we & (es_csr_wnum == 16'h10)
                        | ms_csr_we & (ms_csr_wnum == 16'h10)
                        | ws_csr_we & (ws_csr_wnum == 16'h10);
wire any_csr_we_estate  = es_csr_we & (es_csr_wnum == 16'h05)
                        | ms_csr_we & (ms_csr_wnum == 16'h05)
                        | ws_csr_we & (ws_csr_wnum == 16'h05);

assign csr_wr_stall  = inst_valid && ((ds_csr_num == es_csr_wnum) & es_csr_we
                                    | (ds_csr_num == ms_csr_wnum) & ms_csr_we
                                    | (ds_csr_num == ws_csr_wnum) & ws_csr_we
                                    // TLB instructions write CSRs via separate path (we_tlb*);
                                    // stall CSRRD/CSRWR to TLB-related CSRs while TLB op in pipeline
                                    | (inst_csrrd | inst_csrwr | inst_csrxchg)
                                      & any_pipeline_tlb_op
                                      & (ds_csr_num == 16'h10   // TLBIDX
                                       | ds_csr_num == 16'h11   // TLBEHI
                                       | ds_csr_num == 16'h12   // TLBELO0
                                       | ds_csr_num == 16'h13   // TLBELO1
                                       | ds_csr_num == 16'h18)  // ASID
                                    // PGD (0x1b) is computed from BADV[31], PGDL, PGDH
                                    | (ds_csr_num == 16'h1b)
                                      & ((es_csr_wnum == 16'h07 | es_csr_wnum == 16'h19 | es_csr_wnum == 16'h1a) & es_csr_we
                                       | (ms_csr_wnum == 16'h07 | ms_csr_wnum == 16'h19 | ms_csr_wnum == 16'h1a) & ms_csr_we
                                       | (ws_csr_wnum == 16'h07 | ws_csr_wnum == 16'h19 | ws_csr_wnum == 16'h1a) & ws_csr_we)
                                    );
assign csr_tlb_stall = stall_asid | stall_tlbehi | stall_tlbelo0 | stall_tlbelo1 | stall_tlbidx | stall_estate;
assign csr_stall     = csr_wr_stall || csr_tlb_stall || stall_csr_va;

assign re_asid    = inst_valid && (inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill | res_from_mem | mem_we | cacop_pa);
assign re_tlbehi  = inst_valid && (inst_tlbsrch | inst_tlbfill | inst_tlbwr);
assign re_tlbelo0 = inst_valid && (inst_tlbfill | inst_tlbwr);
assign re_tlbelo1 = inst_valid && (inst_tlbfill | inst_tlbwr);
assign re_tlbidx  = inst_valid && (inst_tlbfill | inst_tlbwr | inst_tlbrd);
assign re_estate  = inst_valid && (inst_tlbfill | inst_tlbwr);
assign re_csr_va  = inst_valid && (res_from_mem | mem_we | cacop_pa);

assign stall_asid    = (we_asid    || any_csr_we_asid    || es_has_tlb_op || ms_has_tlb_op) && re_asid;
assign stall_tlbehi  = (we_tlbehi  || any_csr_we_tlbehi  || es_has_tlb_op || ms_has_tlb_op) && re_tlbehi;
assign stall_tlbelo0 = (we_tlbelo0 || any_csr_we_tlbelo0 || es_has_tlb_op || ms_has_tlb_op) && re_tlbelo0;
assign stall_tlbelo1 = (we_tlbelo1 || any_csr_we_tlbelo1 || es_has_tlb_op || ms_has_tlb_op) && re_tlbelo1;
assign stall_tlbidx  = (we_tlbidx  || any_csr_we_tlbidx  || es_has_tlb_op || ms_has_tlb_op) && re_tlbidx;
assign stall_estate  = any_csr_we_estate && re_estate;
assign stall_csr_va  = (es_csr_we & ((es_csr_wnum == 16'h00 )
                                   | (es_csr_wnum == 16'h180)
                                   | (es_csr_wnum == 16'h181))
                      | ms_csr_we & ((ms_csr_wnum == 16'h00 )
                                   | (ms_csr_wnum == 16'h180)
                                   | (ms_csr_wnum == 16'h181))
                      | ws_csr_we & ((ws_csr_wnum == 16'h00 )
                                   | (ws_csr_wnum == 16'h180)
                                   | (ws_csr_wnum == 16'h181))) && re_csr_va;

assign ds_csr_asid    = csr_asid;
assign ds_csr_tlbehi  = csr_tlbehi;
assign ds_csr_tlbelo0 = csr_tlbelo0;
assign ds_csr_tlbelo1 = csr_tlbelo1;
assign ds_csr_tlbidx  = csr_tlbidx;
assign ds_csr_estate  = csr_estate;
    // tlbsrch & invtlb
assign s1_asid = inst_tlbsrch ? ds_csr_asid[ 9:0]
               : inst_invtlb  ? rj_value[ 9:0]
                              : s1_asid_va;
assign s1_vppn = inst_tlbsrch ? ds_csr_tlbehi[31:13]
               : inst_invtlb  ? rkd_value[31:13]
                              : s1_vppn_va;

assign ds_s1_found = inst_tlbsrch & s1_found;
assign invtlb_valid = inst_invtlb & inst_valid;
assign error_inv_op = (inv_op[4] || inv_op[3] || inv_op[0] & inv_op[1] & inv_op[2]) && (inst_invtlb & ds_valid);
assign invtlb_op    = inv_op;

    // tlbwr & tlbfill
assign tlbwr_index = csr_tlbidx[3:0];
assign tlbfill_en = inst_tlbfill & inst_valid;
random_index #(.WIDTH(4),
               .LFSR_WIDTH(8)
) tlbfill_index_gen(
    .clk            (clk            ),
    .reset          (reset          ),
    .en             (tlbfill_en     ),
    .random_index   (tlbfill_index  )
);
assign ds_w_index = ({4{inst_tlbfill}} & tlbfill_index)
                  | ({4{inst_tlbwr  }} & tlbwr_index  );
// TLBFILL is used after TLBSRCH misses in Linux __update_tlb as well as in
// refill handlers.  In both cases it creates a valid random TLB entry; TLBWR
// is the operation that honors CSR.TLBIDX.NE to write an invalid indexed entry.
assign ds_w_e    = inst_tlbfill || (inst_tlbwr && ~csr_tlbidx[31]);
assign ds_w_vppn = csr_tlbehi[31:13];
assign ds_w_ps   = csr_tlbidx[29:24];
assign ds_w_asid = csr_asid[9:0];
assign ds_w_g    = csr_tlbelo0[6] & csr_tlbelo1[6];
assign ds_w_ppn0 = csr_tlbelo0[27:8];
assign ds_w_plv0 = csr_tlbelo0[ 3:2];
assign ds_w_mat0 = csr_tlbelo0[ 5:4];
assign ds_w_d0   = csr_tlbelo0[1];
assign ds_w_v0   = csr_tlbelo0[0];
assign ds_w_ppn1 = csr_tlbelo1[27:8];
assign ds_w_plv1 = csr_tlbelo1[ 3:2];
assign ds_w_mat1 = csr_tlbelo1[ 5:4];
assign ds_w_d1   = csr_tlbelo1[1];
assign ds_w_v1   = csr_tlbelo1[0];
    //tlbrd
assign ds_r_index = csr_tlbidx[3:0];
assign r_index   = ds_r_index;
// When TLBIDX[4] is set, the 5-bit index >= 16 exceeds our 16-entry TLB;
// treat as empty entry (NE=1) to match NEMU's 32-entry TLB behavior
wire tlbrd_oob = csr_tlbidx[4];
wire r_e_eff   = r_e & ~tlbrd_oob;
assign ds_r_e    = r_e_eff;
assign ds_r_vppn = r_e_eff ? r_vppn : 19'b0;
assign ds_r_ps   = r_e_eff ? r_ps   :  6'b0;
assign ds_r_asid = r_e_eff ? r_asid : 10'b0;
assign ds_r_g    = r_e_eff ? r_g    :  1'b0;
assign ds_r_ppn0 = r_e_eff ? r_ppn0 : 20'b0;
assign ds_r_plv0 = r_e_eff ? r_plv0 :  2'b0;
assign ds_r_mat0 = r_e_eff ? r_mat0 :  2'b0;
assign ds_r_d0   = r_e_eff ? r_d0   :  1'b0;
assign ds_r_v0   = r_e_eff ? r_v0   :  1'b0;
assign ds_r_ppn1 = r_e_eff ? r_ppn1 : 20'b0;
assign ds_r_plv1 = r_e_eff ? r_plv1 :  2'b0;
assign ds_r_mat1 = r_e_eff ? r_mat1 :  2'b0;
assign ds_r_d1   = r_e_eff ? r_d1   :  1'b0;
assign ds_r_v1   = r_e_eff ? r_v1   :  1'b0;

    // tlb wb
assign ds_we_tlbidx  = inst_tlbsrch | inst_tlbrd;
assign ds_we_tlbehi  = inst_tlbrd;
assign ds_we_tlbelo0 = inst_tlbrd;
assign ds_we_tlbelo1 = inst_tlbrd;
assign ds_we_asid    = inst_tlbrd;
assign ds_tlb_we     = inst_tlbwr |inst_tlbfill;

assign ds_index = ({4{ds_s1_found}} & s1_index)
                | ({4{ds_tlb_we  }} & ds_w_index)
                | ({4{inst_tlbrd }} & ds_r_index);
assign ds_ne    = (inst_tlbsrch & ~s1_found)
                | (inst_tlbrd   & ~r_e_eff);
assign ds_e     = ds_tlb_we & ds_w_e;
assign ds_vppn  = ({19{inst_tlbrd}} & ds_r_vppn)
                | ({19{ds_tlb_we }} & ds_w_vppn);
assign ds_ps    = ({6{inst_tlbsrch}} & 6'h00)
                | ({6{inst_tlbrd  }} & ds_r_ps)
                | ({6{ds_tlb_we   }} & ds_w_ps);
assign ds_asid  = ({10{inst_tlbrd}} & ds_r_asid)
                | ({10{ds_tlb_we }} & ds_w_asid);
assign ds_g     = (inst_tlbrd & ds_r_g)
                | (ds_tlb_we  & ds_w_g);
assign ds_ppn0  = ({20{inst_tlbrd}} & ds_r_ppn0)
                | ({20{ds_tlb_we }} & ds_w_ppn0);
assign ds_plv0  = ({2{inst_tlbrd}} & ds_r_plv0)
                | ({2{ds_tlb_we }} & ds_w_plv0);
assign ds_mat0  = ({2{inst_tlbrd}} & ds_r_mat0)
                | ({2{ds_tlb_we }} & ds_w_mat0);
assign ds_d0    = (inst_tlbrd & ds_r_d0)
                | (ds_tlb_we  & ds_w_d0);
assign ds_v0    = (inst_tlbrd & ds_r_v0)
                | (ds_tlb_we  & ds_w_v0);
assign ds_ppn1  = ({20{inst_tlbrd}} & ds_r_ppn1)
                | ({20{ds_tlb_we }} & ds_w_ppn1);
assign ds_plv1  = ({2{inst_tlbrd}} & ds_r_plv1)
                | ({2{ds_tlb_we }} & ds_w_plv1);
assign ds_mat1  = ({2{inst_tlbrd}} & ds_r_mat1)
                | ({2{ds_tlb_we }} & ds_w_mat1);
assign ds_d1    = (inst_tlbrd & ds_r_d1)
                | (ds_tlb_we  & ds_w_d1);
assign ds_v1    = (inst_tlbrd & ds_r_v1)
                | (ds_tlb_we  & ds_w_v1);

// INE异常判断，在取指地址无错基础�??
assign error_inst = ~error_addr && (~(inst_add_w | inst_sub_w | inst_slt | inst_sltu | inst_slti | inst_sltui
                     | inst_nor | inst_and | inst_andi | inst_or | inst_ori | inst_xor | inst_xori
                     | inst_sll_w | inst_slli_w | inst_srl_w | inst_srli_w | inst_sra_w | inst_srai_w | inst_addi_w | inst_lu12i_w | inst_pcaddu12i
                     | inst_mul_w | inst_mulh_w | inst_mulh_wu | inst_div_w | inst_mod_w | inst_div_wu | inst_mod_wu 
                     | inst_jirl | inst_b | inst_bl | inst_beq | inst_bne | inst_blt | inst_bge | inst_bltu | inst_bgeu 
                     | inst_ld_w | inst_st_w | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu | inst_st_b | inst_st_h 
                     | inst_csrrd | inst_csrwr | inst_csrxchg | inst_ertn | inst_syscall | inst_break | inst_rdcntvl_w | inst_rdcntvh_w | inst_rdcntid
                     | inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill | inst_invtlb | inst_cacop
                     | inst_ll_w | inst_sc_w | inst_dbar | inst_ibar | inst_idle | inst_preld
                     | inst_cpucfg
                     | inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w) | error_inv_op);

//数据冲突判断�??
wire no_rj;
wire no_rk;
wire no_rd;
wire rj_equal;
wire rk_equal;
wire rd_equal;

//前�?�条件与结果�??
wire rj_need_es;
wire rj_need_ms;
wire rj_need_ws;
wire rk_need_es;
wire rk_need_ms;
wire rk_need_ws;
wire rd_need_es;
wire rd_need_ms;
wire rd_need_ws;
wire es_equal;
wire ms_equal;

wire [31:0] rk_raw_value;
wire [31:0] rd_raw_value;

wire load_stall;
wire br_defer;   // kept as a constant compatibility hook; all branches resolve in EX

//bubble
// hazard: error_inst was removed from no_rj to break combinational loop:
//   rj_value -> ds_mem_vaddr -> vaddr_trans -> tlb_adem_error -> error_addr
//   -> error_inst = ~error_addr & (...) -> no_rj -> rj_equal -> rj_need_es -> rj_value
// Correctness: when error_inst=1 the instruction triggers INE exception and
// never writes back, so forwarding rj (or not) has no effect on the result.
assign no_rj = inst_b | inst_bl | inst_lu12i_w | inst_pcaddu12i
             | inst_csrrd | inst_csrwr | inst_rdcntid | inst_rdcntvl_w | inst_rdcntvh_w
             | inst_syscall | inst_break | has_int | error_faddr | vaddr_ex
             | inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill
             | inst_dbar | inst_ibar | inst_idle | inst_preld;
assign no_rk = inst_slli_w | inst_srli_w | inst_srai_w | inst_addi_w | inst_ld_w | inst_st_w | inst_jirl | inst_b | inst_bl | inst_beq | inst_bne | inst_blt | inst_bge | inst_bltu | inst_bgeu | inst_lu12i_w
             | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu | inst_st_b | inst_st_h
             | inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w
             | inst_pcaddu12i | inst_slti | inst_sltui | inst_andi | inst_ori | inst_xori
             | inst_csrrd | inst_csrwr | inst_csrxchg | inst_rdcntid | inst_rdcntvl_w | inst_rdcntvh_w
             | inst_syscall | inst_break | has_int | error_faddr | vaddr_ex
             | inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill | inst_cacop
             | inst_ll_w | inst_sc_w | inst_dbar | inst_ibar | inst_idle | inst_preld
             | inst_cpucfg;
assign no_rd = inst_add_w | inst_addi_w | inst_sub_w | inst_ld_w | inst_b | inst_bl | inst_jirl | inst_slt | inst_sltu | inst_slli_w | inst_srli_w | inst_srai_w | inst_lu12i_w | inst_and | inst_or
             | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu
             | inst_nor | inst_xor | inst_pcaddu12i | inst_slti | inst_sltui | inst_andi | inst_ori | inst_xori | inst_sll_w | inst_srl_w | inst_sra_w
             | inst_mul_w | inst_mulh_w | inst_mulh_wu | inst_div_w | inst_mod_w | inst_div_wu | inst_mod_wu
             | inst_csrrd | inst_rdcntid | inst_rdcntvl_w | inst_rdcntvh_w
             | inst_syscall | inst_break | has_int | error_faddr | vaddr_ex
             | inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill | inst_invtlb | inst_cacop
             | inst_ll_w | inst_dbar | inst_ibar | inst_idle | inst_preld
             | inst_cpucfg;
assign rj_equal=(rj!=5'd0) & (~no_rj) & ((rj==es_to_ds_dest) | (rj==ms_to_ds_dest) | (rj==ws_to_ds_dest));
assign rk_equal=(rk!=5'd0) & (~no_rk) & ((rk==es_to_ds_dest) | (rk==ms_to_ds_dest) | (rk==ws_to_ds_dest)); 
assign rd_equal=(rd!=5'd0) & (~no_rd) & ((rd==es_to_ds_dest) | (rd==ms_to_ds_dest) | (rd==ws_to_ds_dest));

//前�??
assign rj_need_es = rj_equal & (rj==es_to_ds_dest);
assign rj_need_ms = rj_equal & (rj==ms_to_ds_dest);
assign rj_need_ws = rj_equal & (rj==ws_to_ds_dest);
assign rk_need_es = rk_equal & (rk==es_to_ds_dest);
assign rk_need_ms = rk_equal & (rk==ms_to_ds_dest);
assign rk_need_ws = rk_equal & (rk==ws_to_ds_dest);
assign rd_need_es = rd_equal & (rd==es_to_ds_dest);
assign rd_need_ms = rd_equal & (rd==ms_to_ds_dest);
assign rd_need_ws = rd_equal & (rd==ws_to_ds_dest);
assign es_equal = rj_need_es | rk_need_es | rd_need_es;
assign ms_equal = rj_need_ms | rk_need_ms | rd_need_ms;

// rj的�?��?�择：ES > MS > WS > 寄存器文�??
assign rj_value = rj_need_es ? es_to_ds_value :
                  rj_need_ms ? ms_to_ds_value :
                  rj_need_ws ? ws_to_ds_value :
                  rf_rdata1;

// rk rd的�?��?�择
assign rk_raw_value = rk_need_es ? es_to_ds_value :
                           rk_need_ms ? ms_to_ds_value :
                           rk_need_ws ? ws_to_ds_value :
                           rf_rdata2;

assign rd_raw_value = rd_need_es ? es_to_ds_value :
                           rd_need_ms ? ms_to_ds_value :
                           rd_need_ws ? ws_to_ds_value :
                           rf_rdata2;

assign rkd_value = src_reg_is_rd ? rd_raw_value : rk_raw_value;
/*阻塞逻辑�??
前提：当前非异常
1. es段发现数据冲突且数据于ms段产�??
2. ms段发现数据冲突且sram_data_ok未响�??
*/
assign load_stall  = ~(is_ex | va_cancel | ws_idle_op | idle_lock) && (mem_data & es_equal || ms_equal & ~ms_ld_valid);
assign br_defer    = 1'b0;
assign ds_ready_go = ~load_stall & ~tlb_stall & ~csr_stall;
// Branch redirects are generated in EX, not directly from ID.  This makes the
// ID->IF br_bus static and cuts the long branch-to-fetch timing path.
wire [31:0] rj_value_for_br  = 32'b0;
wire [31:0] rkd_value_for_br = 32'b0;
assign ds_es_br_op   = {inst_b | inst_bl, inst_beq, inst_bne, inst_blt,
                        inst_bge, inst_bltu, inst_bgeu, inst_jirl};
assign ds_es_br_offs = inst_jirl ? jirl_offs : br_offs;

// csr_data
assign ds_csr_value  = ds_csr_out_rdata;
assign ds_src1_value = ds_src1_is_0   ? 32'b0 : rj_value;

// CPUCFG lookup: rj_value selects which configuration word to return
wire [31:0] cpucfg_result;
assign cpucfg_result = (rj_value == 32'd1) ? 32'h00020203 :  // PABITS=32, VABITS=32, PAGING=1, GPR32=1
                       (rj_value == 32'd2) ? 32'h00000000 :  // No FP/vector
                       (rj_value == 32'd3) ? 32'h00000000 :
                       (rj_value == 32'd4) ? 32'h01F78A40 :  // CC_FREQ = 33MHz
                       (rj_value == 32'd5) ? 32'h00010001 :  // CC_MUL=1, CC_DIV=1
                       (rj_value == 32'h10) ? 32'h00000005 : // L1 I-cache + L1 D-cache, no L2/L3
                       (rj_value == 32'h11) ? 32'h04080001 : // L1 I$: 2 ways, 256 sets, 16-byte lines
                       (rj_value == 32'h12) ? 32'h04080001 : // L1 D$: 2 ways, 256 sets, 16-byte lines
                       32'h00000000;

assign ds_src2_value = inst_cpucfg    ? cpucfg_result
                     : inst_rdcntid   ? cntid
                     : inst_rdcntvl_w ? cntvl
                     : inst_rdcntvh_w ? cntvh
                     : ds_src2_is_0   ? 32'b0 
                                      : rkd_value;

assign esubcode_is_1 = 1'b0; // ADEM esubcode now detected in EX stage

// IPE: privileged instructions executed at PLV != 0
// CACOP with code[4:3]==2'b10 (Hit Invalidate) is legal at PLV=3
wire inst_cacop_priv = inst_cacop && (ds_inst[4:3] != 2'b10);
assign inst_priv_err = (inst_csrrd | inst_csrwr | inst_csrxchg | inst_ertn
                      | inst_idle | inst_tlbsrch | inst_tlbrd | inst_tlbwr
                      | inst_tlbfill | inst_invtlb | inst_rdcntid | inst_cacop_priv)
                     && (crmd_plv != 2'b00);

assign ds_ex = (inst_syscall | inst_break | error_inst | inst_priv_err | has_int | error_faddr | vaddr_ex)
            && ~(is_ex | va_cancel | ws_idle_op | idle_lock | es_br_flush)
            && ds_valid;
assign ds_ertn_flush = inst_ertn && !inst_priv_err;
assign ds_is_ex = ds_ex | ds_ertn_flush;
assign pre_no_ex = ~ds_is_ex & ~ms_is_ex & ~es_is_ex & ~(is_ex | va_cancel | ws_idle_op | idle_lock);

assign ds_ecode = inst_syscall  ? 7'h0b //SYS    0x0B
                : inst_break    ? 7'h0c //BREAK  0x0C
                : inst_priv_err ? 7'h0e //IPE    0x0E
                : error_faddr   ? 7'h08 //ADEF   0x08
                : error_inst    ? 7'h0d //INE    0x0D
                : vaddr_ex      ? va_ecode
                                : 7'h00;//INT    0x00
assign ds_esubcode = esubcode_is_1 ? 9'b1 : 9'b0;


//ds_data_out
assign br_bus       = {br_cancel, br_target};

wire ds_is_unaligned = inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w;
wire ds_is_left      = inst_ldl_w | inst_stl_w;

assign ds_to_es_bus = {inst_idle      ,  //418:418
                       tlbfill_index  ,  //417:414
                       inst_tlbfill   ,  //413:413
                       is_csr_rstat   ,  //412:412
                       is_cnt_inst    ,  //411:411
                       inst_ibar       ,  //410:410
                       ds_is_unaligned,  //409:409
                       ds_is_left     ,  //408:408
                       inst_sc_w      ,  //407:407
                       inst_ll_w      ,  //406:406
                       inst_cacop     ,  //405:405
                       cacop_code     ,  //404:400
                       ds_mem_type    ,  //399:399
                       vaddr_ex       ,  //398:398
                       ds_tlb_miss    ,  //397:397
                       ds_ex_plv      ,  //396:396
                       ds_ex_d        ,  //395:395
                       ds_ex_v        ,  //394:394
                       ds_mem_c_addr  ,  //393:362
                       ds_we_asid     ,  //361:361
                       ds_tlb_we      ,  //360:360
                       ds_e           ,  //359:359
                       ds_vppn        ,  //358:340
                       ds_asid        ,  //339:330
                       ds_g           ,  //329:329
                       ds_ppn0        ,  //328:309
                       ds_plv0        ,  //308:307
                       ds_mat0        ,  //306:305
                       ds_d0          ,  //304:304
                       ds_v0          ,  //303:303
                       ds_ppn1        ,  //302:283
                       ds_plv1        ,  //282:281
                       ds_mat1        ,  //280:279
                       ds_d1          ,  //278:278
                       ds_v1          ,  //277:277
                       ds_index       ,  //276:273
                       ds_ps          ,  //272:267
                       ds_ne          ,  //266:266
                       ds_we_tlbidx   ,  //265:265
                       ds_we_tlbehi   ,  //264:264
                       ds_we_tlbelo0  ,  //263:263
                       ds_we_tlbelo1  ,  //262:262
                       ds_badv        ,  //261:230
                       error_addr     ,  //229:229
                       ds_esubcode    ,  //228:220
                       ds_ecode       ,  //219:213
                       ds_ex          ,  //212:212
                       ds_ertn_flush  ,  //211:211
                       es_src1_is_andn,  //210:210
                       ds_csr_value   ,  //209:178
                       wb_is_src      ,  //177:177
                       ds_csr_num     ,  //176:161
                       ds_csr_we      ,  //160:160
                       ds_mem_is_b    ,  //159:159
                       ds_mem_is_h    ,  //158:158
                       ds_mem_is_u    ,  //157:157
                       md_alu_op      ,  //156:150
                       alu_op         ,  //149:138
                       res_from_mem   ,  //137:137
                       ds_src1_is_pc  ,  //136:136
                       ds_src2_is_imm ,  //135:135
                       gr_we          ,  //134:134
                       mem_we         ,  //133:133
                       dest           ,  //132:128
                       ds_imm         ,  //127:96
                       ds_src1_value  ,  //95 :64
                       ds_src2_value  ,  //63 :32
                       ds_pc             //31 :0
                      };

//引入类SRAM的br信号
wire br_cancel;
reg  br_cancel_r;
reg  br_cancel_r_valid;
wire br_taken_cancel;

// When br_taken=1, the instruction is a branch (not a TLB instruction),
// so tlb_stall is guaranteed to be 0. Removing tlb_stall from br_cancel
// breaks the critical timing chain:
//   EXE ALU → forwarding → ds_mem_vaddr → TLB → s1_index
//   → tlb_stall → ds_ready_go → br_cancel → IF nextpc → IF TLB
assign br_cancel = br_taken && (~load_stall & ~csr_stall);
assign br_taken_cancel = br_cancel_r_valid ? br_cancel_r
                                           : br_cancel;
always @(posedge clk) begin
    if(reset || (is_ex | va_cancel | ws_idle_op | idle_lock | es_br_flush)) begin
        br_cancel_r_valid <= 1'b0;
    end
    else if(br_cancel && ~fs_to_ds_valid && ds_ready_go) begin//�??要跳转，但传来的指令不可�??
        br_cancel_r_valid <= 1'b1;
        br_cancel_r <= br_cancel;
    end
    else if(br_cancel_r_valid && fs_to_ds_valid) begin
        br_cancel_r_valid <= 1'b0;
    end
end

//阻塞控制信号
assign ds_allowin     = !ds_valid || ds_ready_go && es_allowin;
assign ds_to_es_valid = ds_valid && ds_ready_go && ~es_br_flush && ~va_cancel;
always @(posedge clk) begin
    if (reset) begin
        ds_valid <= 1'b0;
        fs_to_ds_bus_r <= 0;
    end
    else if (is_ex | va_cancel | ws_idle_op | idle_lock | es_br_flush) begin
        ds_valid <= 1'b0;
    end
    else if (br_taken_cancel && ds_allowin) begin
        ds_valid <= 1'b0;
    end
    else if (ds_allowin) begin
        ds_valid <= fs_to_ds_valid;
    end
    if (fs_to_ds_valid && ds_allowin) begin
        fs_to_ds_bus_r <= fs_to_ds_bus;
    end
end

assign op_31_26  = ds_inst[31:26];
assign op_25_22  = ds_inst[25:22];
assign op_25_24  = ds_inst[25:24];
assign op_21_20  = ds_inst[21:20];
assign op_19_15  = ds_inst[19:15];
assign op_14_10  = ds_inst[14:10];
assign op_09_05  = ds_inst[ 9: 5];
assign op_04_00  = ds_inst[ 4: 0];

assign cacop_code = ds_inst[ 4: 0];
assign inv_op = ds_inst[ 4: 0];
assign rd   = ds_inst[ 4: 0];
assign rj   = ds_inst[ 9: 5];
assign rk   = ds_inst[14:10];

assign i12  = ds_inst[21:10];
assign i20  = ds_inst[24: 5];
assign i16  = ds_inst[25:10];
assign ds_csr_num = i16; //csr读写时为csr_num
assign i26  = {ds_inst[ 9: 0], ds_inst[25:10]};

decoder_6_64 u_dec0(.in(op_31_26 ), .out(op_31_26_d ));
decoder_4_16 u_dec1(.in(op_25_22 ), .out(op_25_22_d ));
decoder_2_4  u_dec2(.in(op_21_20 ), .out(op_21_20_d ));
decoder_5_32 u_dec3(.in(op_19_15 ), .out(op_19_15_d ));
decoder_2_4  u_dec4(.in(op_25_24 ), .out(op_25_24_d ));
decoder_5_32 u_dec5(.in(op_14_10 ), .out(op_14_10_d ));
decoder_5_32 u_dec6(.in(op_09_05 ), .out(op_09_05_d ));
decoder_5_32 u_dec7(.in(op_04_00 ), .out(op_04_00_d ));

assign inst_add_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h00];
assign inst_sub_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h02];
assign inst_slt    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h04];
assign inst_sltu   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h05];
assign inst_nor    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h08];
assign inst_and    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h09];
assign inst_or     = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0a];
assign inst_xor    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0b];
assign inst_sll_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0e];
assign inst_srl_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0f];
assign inst_sra_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h10];
assign inst_mul_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h18];
assign inst_mulh_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h19];
assign inst_mulh_wu= op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h1a];
assign inst_div_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h00];
assign inst_mod_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h01];
assign inst_div_wu = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h02];
assign inst_mod_wu = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h03];
assign inst_break  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h14];
assign inst_syscall= op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h2] & op_19_15_d[5'h16];
assign inst_slli_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h01];
assign inst_srli_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h09];
assign inst_srai_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h11];
assign inst_slti   = op_31_26_d[6'h00] & op_25_22_d[4'h8];
assign inst_sltui  = op_31_26_d[6'h00] & op_25_22_d[4'h9];
assign inst_addi_w = op_31_26_d[6'h00] & op_25_22_d[4'ha];
assign inst_andi   = op_31_26_d[6'h00] & op_25_22_d[4'hd];
assign inst_ori    = op_31_26_d[6'h00] & op_25_22_d[4'he];
assign inst_xori   = op_31_26_d[6'h00] & op_25_22_d[4'hf];
assign inst_ld_b   = op_31_26_d[6'h0a] & op_25_22_d[4'h0];
assign inst_ld_h   = op_31_26_d[6'h0a] & op_25_22_d[4'h1];
assign inst_ld_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h2];
assign inst_st_b   = op_31_26_d[6'h0a] & op_25_22_d[4'h4];
assign inst_st_h   = op_31_26_d[6'h0a] & op_25_22_d[4'h5];
assign inst_st_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h6];
assign inst_ld_bu  = op_31_26_d[6'h0a] & op_25_22_d[4'h8];
assign inst_ld_hu  = op_31_26_d[6'h0a] & op_25_22_d[4'h9];
// Unaligned load/store: ldl.w/ldr.w/stl.w/str.w (op_31_26 = 0x0b)
assign inst_ldl_w  = op_31_26_d[6'h0b] & op_25_22_d[4'h8];
assign inst_ldr_w  = op_31_26_d[6'h0b] & op_25_22_d[4'h9];
assign inst_stl_w  = op_31_26_d[6'h0b] & op_25_22_d[4'ha];
assign inst_str_w  = op_31_26_d[6'h0b] & op_25_22_d[4'hb];
assign inst_cacop  = op_31_26_d[6'h01] & op_25_22_d[4'h8];
assign inst_csrrd  = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[6'h0];
assign inst_csrwr  = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[6'h1];
assign inst_csrxchg= op_31_26_d[6'h01] & op_25_24_d[2'h0] & ~op_09_05_d[6'h0] & ~op_09_05_d[6'h1];

assign inst_tlbsrch= op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0a];
assign inst_tlbrd  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0b];
assign inst_tlbwr  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0c];
assign inst_tlbfill= op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0d];
assign inst_ertn   = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h10] & op_14_10_d[5'h0e];
assign inst_invtlb = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h13];
assign inst_jirl   = op_31_26_d[6'h13];
assign inst_b      = op_31_26_d[6'h14];
assign inst_bl     = op_31_26_d[6'h15];
assign inst_beq    = op_31_26_d[6'h16];
assign inst_bne    = op_31_26_d[6'h17];
assign inst_blt    = op_31_26_d[6'h18];
assign inst_bge    = op_31_26_d[6'h19];
assign inst_bltu   = op_31_26_d[6'h1a];
assign inst_bgeu   = op_31_26_d[6'h1b];
assign inst_lu12i_w= op_31_26_d[6'h05] & ~ds_inst[25];
assign inst_pcaddu12i   = op_31_26_d[6'h07] & ~ds_inst[25];

assign inst_rdcntid   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_04_00_d[6'h0];
assign inst_rdcntvl_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_09_05_d[6'h0];
assign inst_rdcntvh_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h19] & op_09_05_d[6'h0];

// cpucfg rd, rj: opcode[31:10] = 0000000000000000011011
assign inst_cpucfg    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h1B];

// Difftest helper: detect RDCNT* and ESTAT-reading CSR instructions
wire is_cnt_inst  = inst_rdcntvl_w | inst_rdcntvh_w | inst_rdcntid;
wire is_csr_rstat = (inst_csrrd | inst_csrwr | inst_csrxchg) && (ds_csr_num == 16'h05);

// ll.w/sc.w: bits[31:24] are the opcode, bits[23:10] are si14 (variable)
// ll.w: opcode[31:24]=0x20, so op_31_26=6'h08, bits[25:24]=00
// sc.w: opcode[31:24]=0x21, so op_31_26=6'h08, bits[25:24]=01
// Cannot use op_25_22_d because bits[23:22] are part of si14
assign inst_ll_w  = op_31_26_d[6'h08] & ~ds_inst[25] & ~ds_inst[24];
assign inst_sc_w  = op_31_26_d[6'h08] & ~ds_inst[25] &  ds_inst[24];

// dbar: encoding 0x38720000+hint, bits[19:15]=00100=4
assign inst_dbar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h04];
// ibar: encoding 0x38728000+hint, bits[19:15]=00101=5
assign inst_ibar  = op_31_26_d[6'h0e] & op_25_22_d[4'h1] & op_21_20_d[2'h3] & op_19_15_d[5'h05];
// idle: opcode = 0x06488800 → bits[31:15] = 0x06488
assign inst_idle  = op_31_26_d[6'h01] & op_25_22_d[4'h9] & op_21_20_d[2'h0] & op_19_15_d[5'h11];
// preld: opcode bits[31:22] = 0010101011, op_31_26=10, op_25_22=11
assign inst_preld = op_31_26_d[6'd10] & op_25_22_d[4'd11];

// Specific inst configurations
assign md_alu_op[0] = inst_mul_w;
assign md_alu_op[1] = inst_mulh_w;
assign md_alu_op[2] = inst_mulh_wu;
assign md_alu_op[3] = inst_div_w;
assign md_alu_op[4] = inst_mod_w;
assign md_alu_op[5] = inst_div_wu;
assign md_alu_op[6] = inst_mod_wu;

assign alu_op[ 0] = inst_add_w | inst_addi_w | inst_ld_w | inst_st_w | inst_cacop | inst_ll_w | inst_sc_w
                    | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu | inst_st_b | inst_st_h
                    | inst_jirl | inst_bl | inst_pcaddu12i
                    | inst_csrrd | inst_csrwr | inst_rdcntvl_w | inst_rdcntvh_w | inst_rdcntid
                    | inst_cpucfg;
assign alu_op[ 1] = inst_sub_w;
assign alu_op[ 2] = inst_slt | inst_slti;
assign alu_op[ 3] = inst_sltu |inst_sltui;
assign alu_op[ 4] = inst_and | inst_andi;
assign alu_op[ 5] = inst_nor;
assign alu_op[ 6] = inst_or | inst_ori | inst_csrxchg;
assign alu_op[ 7] = inst_xor | inst_xori;
assign alu_op[ 8] = inst_slli_w | inst_sll_w;
assign alu_op[ 9] = inst_srli_w | inst_srl_w;
assign alu_op[10] = inst_srai_w | inst_sra_w;
assign alu_op[11] = inst_lu12i_w;

assign need_ui5   =  inst_slli_w | inst_srli_w | inst_srai_w;
assign need_si12  =  inst_addi_w | inst_ld_w | inst_st_w
                     | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu | inst_st_b | inst_st_h
                     | inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w
                     | inst_slti | inst_sltui | inst_cacop;
assign need_si14  =  inst_ll_w | inst_sc_w;
assign need_ui12  =  inst_andi | inst_ori | inst_xori;
assign need_si16  =  inst_jirl | inst_beq | inst_bne
                     | inst_blt | inst_bge | inst_bltu | inst_bgeu;
assign need_si20  =  inst_lu12i_w | inst_pcaddu12i;
assign need_si26  =  inst_b | inst_bl;
assign ds_src2_is_4  =  inst_jirl | inst_bl;

assign ds_src1_is_0    = inst_csrwr | inst_rdcntvl_w | inst_rdcntvh_w | inst_rdcntid | inst_cpucfg;
assign ds_src2_is_0    = inst_csrrd;
assign es_src1_is_csr  = inst_csrrd;
assign es_src1_is_andn = inst_csrxchg; //csr_value & ~rj_value

assign ds_imm = ds_src2_is_4 ? 32'h4                      :
                need_si20 ? {i20[19:0], 12'b0}         :
                need_si14 ? {{16{ds_inst[23]}}, ds_inst[23:10], 2'b0} :
                need_ui12 ? {20'b0, i12[11:0]}         :
  /*need_ui5 || need_si12*/ {{20{i12[11]}}, i12[11:0]} ;

assign br_offs = need_si26 ? {{ 4{i26[25]}}, i26[25:0], 2'b0} :
                             {{14{i16[15]}}, i16[15:0], 2'b0} ;

assign jirl_offs = {{14{i16[15]}}, i16[15:0], 2'b0};

assign src_reg_is_rd = inst_beq | inst_bne | inst_st_w | inst_sc_w
                     | inst_blt | inst_bge | inst_bltu | inst_bgeu | inst_st_b | inst_st_h
                     | inst_csrwr | inst_csrxchg
                     | inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w;

assign ds_src1_is_pc    = inst_jirl | inst_bl | inst_pcaddu12i;

assign ds_src2_is_imm   = inst_slli_w   |
                       inst_srli_w   |
                       inst_srai_w   |
                       inst_addi_w   |
                       inst_ld_w     |
                       inst_st_w     |
                       inst_st_b     |
                       inst_st_h     |
                       inst_ld_b     |
                       inst_ld_h     |
                       inst_ld_bu    |
                       inst_ld_hu    |
                       inst_lu12i_w  |
                       inst_jirl     |
                       inst_bl       |
                       inst_slti     |
                       inst_sltui    |
                       inst_andi     |
                       inst_ori      |
                       inst_xori     |
                       inst_pcaddu12i|
                       inst_ll_w     |
                       inst_sc_w     |
                       inst_ldl_w    |
                       inst_ldr_w    |
                       inst_stl_w    |
                       inst_str_w    ;

assign res_from_mem  = inst_ld_w | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu | inst_ll_w
                     | inst_ldl_w | inst_ldr_w;
assign cacop_pa      = inst_cacop && (cacop_code[4:3] == 2'b10);
assign dst_is_r1     = inst_bl;
assign dst_is_rj     = inst_rdcntid;
assign gr_we         = ~inst_st_w & ~inst_st_b & ~inst_st_h & ~inst_stl_w & ~inst_str_w
                     & ~inst_beq & ~inst_bne  & ~inst_b
                     & ~inst_blt  & ~inst_bge & ~inst_bltu & ~inst_bgeu
                     & ~inst_syscall & ~inst_break & ~error_inst & ~inst_priv_err & ~has_int & ~error_faddr & ~vaddr_ex
                     & ~inst_tlbsrch & ~inst_tlbrd & ~inst_tlbwr & ~inst_tlbfill & ~inst_invtlb &~inst_cacop
                     & ~inst_dbar & ~inst_ibar & ~inst_idle & ~inst_preld;
assign mem_we        = inst_st_w | inst_st_b | inst_st_h | inst_sc_w
                     | inst_stl_w | inst_str_w;
assign dest          = dst_is_r1 ? 5'd1
                     : gr_we     ? (dst_is_rj ? rj
                                              : rd)
                                 : 5'b0;
assign ds_csr_we    = (inst_csrwr | inst_csrxchg) && pre_no_ex; //**************************************TLBWR
assign wb_is_src    = inst_csrrd | inst_csrwr | inst_csrxchg;
assign ds_mem_is_b = inst_ld_b | inst_ld_bu | inst_st_b;
assign ds_mem_is_h = inst_ld_h | inst_ld_hu | inst_st_h;
assign ds_mem_is_u = inst_ld_bu | inst_ld_hu;
wire [31:0] mem_offset;
assign mem_offset   = need_si14 ? {{16{ds_inst[23]}}, ds_inst[23:10], 2'b0}
                                : {{20{i12[11]}}, i12[11:0]};
assign ds_mem_vaddr = rj_value + mem_offset;
assign vaddr_asid = csr_asid[9:0];

vaddr_trans data_vaddr(
    .crmd_da      (crmd_da   ),
    .crmd_pg      (crmd_pg   ),
    .crmd_plv     (crmd_plv  ),
    .crmd_datm    (crmd_datm ),
    .asid         (vaddr_asid),
    //dmw
    .dmw0_plv0    (dmw0_plv0 ),
    .dmw0_plv3    (dmw0_plv3 ),
    .dmw0_mat     (dmw0_mat  ),
    .dmw1_plv0    (dmw1_plv0 ),
    .dmw1_plv3    (dmw1_plv3 ),
    .dmw1_mat     (dmw1_mat  ),
    .dmw0_vseg    (dmw0_vseg ),
    .dmw0_pseg    (dmw0_pseg ),
    .dmw1_vseg    (dmw1_vseg ),
    .dmw1_pseg    (dmw1_pseg ),
    //tlb
    .s_vppn       (s1_vppn_va ),
    .s_va_bit12   (s1_va_bit12),
    .s_asid       (s1_asid_va ),
    .s_found      (s1_found   ),
    .s_ppn        (s1_ppn     ),
    .s_plv        (s1_plv     ),
    .s_mat        (s1_mat     ),
    .s_d          (s1_d       ),
    .s_v          (s1_v       ),
    //addr
    .vaddr        (ds_mem_vaddr ),
    .paddr        (ds_mem_paddr ),
    .mem_type     (ds_mem_type_f),
    .ex_plv       (ds_ex_plv_f  ),
    .ex_v         (ds_ex_v_f    ),
    .ex_d         (ds_ex_d_f    ),
    .miss         (ds_tlb_miss_f)
);
assign ds_mem_type   = inst_cacop ? 1'b1
                                  : ds_mem_type_f;
assign ds_mem_c_addr = (inst_cacop & ~cacop_pa) ? ds_mem_vaddr
                                                 : ds_mem_paddr;

assign tlb_adem_error = ~(ds_ex_plv_f | ds_ex_v_f | ds_tlb_miss_f)
                     && ~(mem_we & ds_ex_d_f)
                     && (mem_we | res_from_mem | cacop_pa) && ds_valid
                     && (ds_mem_paddr[31:8] == 32'h00f000);

assign ds_ex_plv   = (mem_we |res_from_mem | cacop_pa) && ds_valid && ds_ex_plv_f;
assign ds_ex_d     = (mem_we |res_from_mem | cacop_pa) && ds_valid && ds_ex_d_f;
assign ds_ex_v     = (mem_we |res_from_mem | cacop_pa) && ds_valid && ds_ex_v_f;
assign ds_tlb_miss = (mem_we |res_from_mem | cacop_pa) && ds_valid && ds_tlb_miss_f;

assign rf_raddr1 = rj;
assign rf_raddr2 = src_reg_is_rd ? rd :rk;
regfile u_regfile(
    .clk    (clk      ),
    .raddr1 (rf_raddr1),
    .rdata1 (rf_rdata1),
    .raddr2 (rf_raddr2),
    .rdata2 (rf_rdata2),
    .we     (rf_we    ),
    .waddr  (rf_waddr ),
    .wdata  (rf_wdata )
    );

wire [31:0] rd_neg;     //rd的取反（补码），实现 rj-rd
wire        sub_cout;   //减法借位
wire [31:0] sub_result; //减法结果（仅取其符号，第31位）
wire        rj_lt_rd;
wire        rj_lt_rd_u;

// _for_br values are no longer used for redirect generation; constants keep
// the old compare cone from reaching IF while leaving nearby debug names stable.
assign rd_neg = ~rkd_value_for_br + 1'b1;
assign {sub_cout, sub_result} = rj_value_for_br + rd_neg;

assign rj_eq_rd   = (rj_value_for_br == rkd_value_for_br);
assign rj_lt_rd   = (rj_value_for_br[31] & ~rkd_value_for_br[31]) || (~(rj_value_for_br[31]^rkd_value_for_br[31]) && sub_result[31]);
assign rj_lt_rd_u = (rkd_value_for_br != 32'b0) ? ~sub_cout
                                                  : 1'b0;

assign br_taken = 1'b0;
assign br_target = 32'b0;

`ifdef VERILATOR
`endif

endmodule
