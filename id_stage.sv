`include "mycpu.h"
`include "mycpu_bus_types.svh"

module id_stage #
(
    parameter TLBNUM = 32
)(
    input  wire                        clk           ,
    input  wire                        reset         ,
    //allowin
    input  wire                        es_allowin    ,
    output wire                        ds_allowin    ,
    //from fs
    input  wire                        fs_to_ds_valid,
    input  wire fs_to_ds_bus_t         fs_to_ds_bus  ,
    //to es
    output wire                        ds_to_es_valid,
    output wire ds_to_es_bus_t         ds_to_es_bus  ,
    //to rf: for write back
    input  wire ws_to_rf_bus_t         ws_to_rf_bus  ,
    //冲突
    input  wire[4 :0]                   es_to_ds_dest ,
    input  wire[4 :0]                   ms_to_ds_dest ,
    input  wire[4 :0]                   ws_to_ds_dest ,
    input  wire[31:0]                   es_to_ds_value,
    input  wire[31:0]                   ms_to_ds_value,
    input  wire[31:0]                   ws_to_ds_value,
	input  wire                         mem_data      , // EX级指令结果来自load，数据要到MEM/cache后才可前递
    input  wire                         ms_ld_valid   ,
    //ex
    input  wire                         wb_redirect_req         ,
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
    // CSR寄存器堆在core顶层统一实例化；ID负责给出读地址并接收读数据。
    // 下面几组写回信息只用于ID做CSR RAW冒险判断，避免读到前面流水级尚未提交的旧CSR值。
    input  wire                         es_csr_we     ,
    input  wire[15:0]                   es_csr_wnum   ,
    input  wire                         ms_csr_we     ,
    input  wire[15:0]                   ms_csr_wnum   ,
    input  wire                         ws_csr_we     ,
    input  wire[15:0]                   ws_csr_wnum   ,
    // TLB管理指令会直接使用这些TLB相关CSR的当前值。
    // csr_asid来自CSR.ASID，低10位是TLB查询/写表项使用的ASID。
    input  wire[31:0]                   csr_asid      ,
    input  wire[31:0]                   csr_tlbehi    ,
    input  wire[31:0]                   csr_tlbelo0   ,
    input  wire[31:0]                   csr_tlbelo1   ,
    input  wire[31:0]                   csr_tlbidx    ,
    input  wire[31:0]                   csr_estate    , // CSR.ESTAT(Exception Status)，estate是历史命名
    input  wire                         wb_we_tlbidx  ,
    input  wire                         wb_we_tlbehi  ,
    input  wire                         wb_we_tlbelo0 ,
    input  wire                         wb_we_tlbelo1 ,
    input  wire                         wb_we_asid    ,
    // TLB search port 1：ID用于TLBSRCH查询，也为INVTLB准备ASID/VPPN参数。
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
    // TLB read port：TLBRD按r_index读取整项，ID整理后带到WB写回TLB相关CSR。
    input  wire         tlbrd_entry_valid,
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
    // WB提交侧的TLB副作用和写索引，用于ID判断后续TLB管理指令是否需要等待。
    input  wire         wb_tlb_side_effect,
    input  wire[$clog2(TLBNUM) -1:0] w_index,
    // EX/MEM中尚未提交的TLB管理指令，用于ID阶段串行化TLB副作用。
    input  wire         es_has_tlb_op,
    input  wire         ms_has_tlb_op,
    // 数据地址翻译需要的CSR/DMW状态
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
    // 地址翻译状态改变引发的前端refetch，也需要清掉ID级年轻指令
    input  wire         addr_trans_refetch_req    ,
    // EX-stage deferred branch
    input  wire         es_br_flush  ,
    output wire [ 7:0]  ds_es_br_op  ,
    output wire [31:0]  ds_es_br_offs,
    output wire [`DIFFTEST_GPR_BUS_WD -1:0] difftest_gpr_bus
);

reg         ds_valid   ;
wire        ds_ready_go;
wire        ds_flush_req;       // 更老流水级/前端要求冲刷ID：本拍不能再向EX发出年轻指令

fs_to_ds_bus_t fs_to_ds_bus_r;

wire [31:0] ds_inst;
wire [31:0] ds_pc  ;
wire        ds_fetch_adef;          // IF带来的取指地址错误ADEF：PC非对齐或用户态取高地址
wire        ds_fetch_trans_ex;      // IF带来的取指地址翻译异常：TLBR/PIF/PPI
wire [ 6:0] ds_fetch_trans_ecode;   // IF带来的取指翻译异常ecode
wire [31:0] ds_fetch_badv;          // IF带来的异常虚地址，发生取指异常时写入CSR.BADV
wire        ds_fetch_addr_ex;       // ID入口这条指令是否带取指地址类异常

/*
ADEF = Address Error for Fetch        取指地址错
ADEM = Address Error for Memory       访存地址错
ALE  = Address alignment Error        地址不对齐

TLBR = TLB Refill                     TLB 没命中，需要 refill

PIF  = Page Invalid for Fetch         取指页无效
PIL  = Page Invalid for Load          load 页无效
PIS  = Page Invalid for Store         store 页无效
PME  = Page Modify Exception          store 写不可修改页
PPI  = Page Privilege Illegal         页权限等级不允许

INE  = Instruction Non-Existent       指令不存在
IPE  = Instruction Privilege Error    特权指令/权限错误
SYS  = syscall                        系统调用
BRK  = break                          断点
INT  = interrupt                      中断
*/

assign ds_fetch_trans_ex    = fs_to_ds_bus_r.vaddr_ex;
assign ds_fetch_trans_ecode = fs_to_ds_bus_r.ecode;
assign ds_fetch_badv        = fs_to_ds_bus_r.badv;
assign ds_fetch_adef        = fs_to_ds_bus_r.error_faddr;
assign ds_inst     = fs_to_ds_bus_r.inst;
assign ds_pc       = fs_to_ds_bus_r.pc;
// 数据访存ADEM/地址错误放到EX级处理，避免ID里形成
// rj_value -> 地址翻译 -> 异常 -> 阻塞/前递判断 -> rj_value 的组合环。
assign ds_fetch_addr_ex  = ds_fetch_adef | ds_fetch_trans_ex;
//前递用的
wire        rf_we   ;
wire [ 4:0] rf_waddr;
wire [31:0] rf_wdata;
assign rf_we    = ws_to_rf_bus.rf_we;
assign rf_waddr = ws_to_rf_bus.rf_waddr;
assign rf_wdata = ws_to_rf_bus.rf_wdata;

wire [ 6:0] md_alu_op;
wire [11:0] alu_op;
wire        ds_src1_is_pc;
wire        ds_src2_is_imm;
wire        res_from_mem;
wire        dst_is_r1;
wire        dst_is_rj;
wire        ds_rf_we;
wire        mem_we;               // store/sc.w指令属性载荷；真正写SRAM在EX级再用es_valid/异常/LLbit门控
wire        src_reg_is_rd;
wire        ds_src1_is_0;
wire        es_src1_is_csr;
wire        ds_csr_xchg;          // CSRXCHG：EX用rj作写掩码，合成新的CSR写数据
wire        ds_is_ex;
wire        ds_no_flush_or_ex;    // 当前ID指令及更老流水级都没有异常/冲刷，允许产生副作用

// 异常/ERTN控制：ID在这里决定本指令是否触发同步异常，或是否执行ERTN返回。
wire        error_inst;
wire        inst_priv_err;
wire        ds_ex;
wire        ds_ertn_flush;
wire [6:0]  ds_ecode;

// CSR控制和CSR结果选择。
wire        ds_csr_we;            // 当前ID指令会写CSR，且没有更老异常/冲刷时置位
wire [31:0] ds_csr_value;         // CSR读口返回的旧值；CSR读写类指令需要把旧值写回GPR
wire        ds_result_from_csr;   // CSRRD/CSRWR/CSRXCHG的GPR写回结果来自CSR旧值

// 送往EX的两个源操作数。rj/rkd_value已经处理过前递；这里再处理“强制为0/特殊结果”等选择。
wire [31:0] ds_src1_value;
wire [31:0] ds_src2_value;
wire        ds_src2_is_0;

// 访存宽度/符号属性，供EX发起数据SRAM请求、MEM做load结果扩展。
wire ds_mem_is_b; // 字节访存
wire ds_mem_is_h; // 半字访存
wire ds_mem_is_u; // load结果零扩展，而不是符号扩展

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
// 已有的非对齐访存译码结果：ID只识别类型，EX/MEM再处理实际字节拼接/写使能。
wire        inst_ldl_w;
wire        inst_ldr_w;
wire        inst_stl_w;
wire        inst_str_w;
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

	// 计数器相关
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

// TLB相关阻塞和非法指令判断。
wire        tlb_stall;
wire        csr_read_after_write_stall;
wire        csr_tlb_stall;
wire        csr_stall;
wire        error_inv_op;   // INVTLB的op编码非法；这里的inv是invalid，不是取反invert

// TLB管理指令对TLB相关CSR的写回使能。we = write enable，idx = index。
// TLBSRCH/TLBRD会在WB提交时更新这些CSR；普通CSRRD/CSRWR不走这组专用通道。
wire        ds_we_tlbidx ; // 写CSR.TLBIDX：TLBSRCH写命中索引/NE，TLBRD写读出项的PS/NE
wire        ds_we_tlbehi ; // 写CSR.TLBEHI：TLBRD把TLB项的VPPN读回CSR
wire        ds_we_tlbelo0; // 写CSR.TLBELO0：TLBRD把偶页属性读回CSR
wire        ds_we_tlbelo1; // 写CSR.TLBELO1：TLBRD把奇页属性读回CSR
wire        ds_we_asid   ; // 写CSR.ASID：TLBRD把TLB项ASID读回CSR

wire [`TLB_IDX_W -1:0] ds_r_index;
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
wire        ds_invtlb;
wire [ 4:0] ds_invtlb_op;
wire [ 9:0] ds_invtlb_asid;
wire [18:0] ds_invtlb_vppn;

wire [`TLB_IDX_W -1:0] ds_index;
wire        ds_ne;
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
// TLB相关CSR冒险检测：
//   re_*    = 当前ID指令需要读取/依赖这个CSR或TLB副作用结果。
//   stall_* = 前面流水级正在改这个CSR或TLB状态，当前ID指令必须等待。
wire        stall_asid;    // 等待CSR.ASID更新；TLBSRCH/访存翻译会用ASID
wire        stall_tlbehi;  // 等待CSR.TLBEHI更新；TLBSRCH需要VPPN
wire        stall_tlbidx;  // 等待CSR.TLBIDX更新；TLBRD需要index
wire        re_asid;       // 当前指令需要读取/依赖CSR.ASID
wire        re_tlbehi;     // 当前指令需要读取/依赖CSR.TLBEHI
wire        re_tlbidx;     // 当前指令需要读取/依赖CSR.TLBIDX

wire        stall_csr_va;  // 等待CRMD/DMW更新；访存虚地址翻译不能使用旧地址翻译状态
wire        re_csr_va;     // 当前指令会做数据地址翻译，需要CRMD/DMW状态稳定

wire        inst_valid;
assign inst_valid = ds_valid & ds_no_flush_or_ex;

// 更老的指令存在尚未精确提交的TLB状态更新：
//   es/ms_has_tlb_op：EX/MEM中有TLB管理指令，尚未到WB提交。
//   wb_tlb_side_effect/wb_we_tlbidx：WB本拍正在提交TLB表项/INVTLB或TLB相关CSR写回。
// 当前ID若也是TLB管理指令，需要等旧副作用先提交，避免查/读/写到旧TLB状态。
wire older_tlb_side_effect_pending = wb_tlb_side_effect | wb_we_tlbidx | es_has_tlb_op | ms_has_tlb_op;

// 这里的stall不是等待TLB查询延迟：当前TLB search/read端口是组合返回。
// 它只是在串行化TLB管理指令，保证后来的TLBSRCH/TLBRD/TLBWR等看到更老指令提交后的TLB/CSR状态。
assign tlb_stall = inst_valid 
                && older_tlb_side_effect_pending
                && (inst_tlbsrch | inst_invtlb | inst_tlbrd | inst_tlbwr | inst_tlbfill);
                            
// 任意前级正在通过普通CSR写指令修改TLB相关CSR；ID读这些CSR时需要等待最新值。
wire any_csr_we_asid    = es_csr_we & (es_csr_wnum == 16'h18)
                        | ms_csr_we & (ms_csr_wnum == 16'h18)
                        | ws_csr_we & (ws_csr_wnum == 16'h18);
wire any_csr_we_tlbehi  = es_csr_we & (es_csr_wnum == 16'h11)
                        | ms_csr_we & (ms_csr_wnum == 16'h11)
                        | ws_csr_we & (ws_csr_wnum == 16'h11);
wire any_csr_we_tlbidx  = es_csr_we & (es_csr_wnum == 16'h10)
                        | ms_csr_we & (ms_csr_wnum == 16'h10)
                        | ws_csr_we & (ws_csr_wnum == 16'h10);

wire csr_same_num_write_pending = ((ds_csr_num == es_csr_wnum) & es_csr_we)
                                | ((ds_csr_num == ms_csr_wnum) & ms_csr_we)
                                | ((ds_csr_num == ws_csr_wnum) & ws_csr_we);
wire ds_access_tlb_csr = (ds_csr_num == 16'h10)   // TLBIDX
                       | (ds_csr_num == 16'h11)   // TLBEHI
                       | (ds_csr_num == 16'h12)   // TLBELO0
                       | (ds_csr_num == 16'h13)   // TLBELO1
                       | (ds_csr_num == 16'h18);  // ASID
wire csr_tlb_side_effect_pending = (inst_csrrd | inst_csrwr | inst_csrxchg)
                                 & older_tlb_side_effect_pending
                                 & ds_access_tlb_csr;
wire csr_pgd_dependency_pending = (ds_csr_num == 16'h1b)
                                & (((es_csr_wnum == 16'h07 | es_csr_wnum == 16'h19 | es_csr_wnum == 16'h1a) & es_csr_we)
                                 | ((ms_csr_wnum == 16'h07 | ms_csr_wnum == 16'h19 | ms_csr_wnum == 16'h1a) & ms_csr_we)
                                 | ((ws_csr_wnum == 16'h07 | ws_csr_wnum == 16'h19 | ws_csr_wnum == 16'h1a) & ws_csr_we));
// 普通CSR读/写/交换都在ID读CSR旧值；如果前面流水级还没提交相关CSR更新，就必须停住。
// TLB管理指令还会通过专用通道写TLB相关CSR，访问TLBIDX/TLBEHI/TLBELO/ASID时也要等待。
// CSR.PGD不是独立寄存器，而是由BADV[31]在PGDL/PGDH间选择；前面写BADV/PGDL/PGDH时读PGD也要等待。
assign csr_read_after_write_stall = inst_valid && (csr_same_num_write_pending
                                                 | csr_tlb_side_effect_pending
                                                 | csr_pgd_dependency_pending);
assign csr_tlb_stall = stall_asid | stall_tlbehi | stall_tlbidx;
assign csr_stall     = csr_read_after_write_stall || csr_tlb_stall || stall_csr_va;

// 当前ID指令需要读取/依赖哪些TLB相关CSR；重复的小表达式交给综合器复用，优先保持直观。
assign re_asid    = inst_valid && (inst_tlbsrch | res_from_mem | mem_we | cacop_pa);
assign re_tlbehi  = inst_valid && inst_tlbsrch;
assign re_tlbidx  = inst_valid && inst_tlbrd;
assign re_csr_va  = inst_valid && (res_from_mem | mem_we | cacop_pa);

assign stall_asid    = (wb_we_asid || any_csr_we_asid || es_has_tlb_op || ms_has_tlb_op) && re_asid;
assign stall_tlbehi  = (wb_we_tlbehi  || any_csr_we_tlbehi  || es_has_tlb_op || ms_has_tlb_op) && re_tlbehi;
assign stall_tlbidx  = (wb_we_tlbidx  || any_csr_we_tlbidx  || es_has_tlb_op || ms_has_tlb_op) && re_tlbidx;
assign stall_csr_va  = (es_csr_we & ((es_csr_wnum == 16'h00 )
                                   | (es_csr_wnum == 16'h180)
                                   | (es_csr_wnum == 16'h181))
                      | ms_csr_we & ((ms_csr_wnum == 16'h00 )
                                   | (ms_csr_wnum == 16'h180)
                                   | (ms_csr_wnum == 16'h181))
                      | ws_csr_we & ((ws_csr_wnum == 16'h00 )
                                   | (ws_csr_wnum == 16'h180)
                                   | (ws_csr_wnum == 16'h181))) && re_csr_va;

// TLBSRCH/INVTLB共用TLB search port 1：
//   TLBSRCH查CSR.TLBEHI/ASID指定的页，结果写回CSR.TLBIDX。
//   INVTLB需要把rj/rk给出的ASID/VPPN随指令带到WB，提交时按op选择失效范围。
assign s1_asid = inst_tlbsrch ? csr_asid[ 9:0]
               : inst_invtlb  ? rj_value[ 9:0]
                              : 10'b0;
assign s1_vppn = inst_tlbsrch ? csr_tlbehi[31:13]
               : inst_invtlb  ? rkd_value[31:13]
                              : 19'b0;
assign s1_va_bit12 = inst_invtlb ? rkd_value[12] : 1'b0;

assign ds_s1_found = inst_tlbsrch & s1_found;
assign error_inv_op = (inv_op[4] || inv_op[3] || inv_op[0] & inv_op[1] & inv_op[2]) && (inst_invtlb & ds_valid);
// INVTLB会修改TLB，属于架构副作用；ID只把op/asid/vppn沿流水线带到WB，提交时才真正失效TLB项。
assign ds_invtlb      = inst_invtlb;
assign ds_invtlb_op   = inv_op;
assign ds_invtlb_asid = rj_value[ 9:0];
assign ds_invtlb_vppn = rkd_value[31:13];

// TLBWR/TLBFILL：ID只携带指令类型；真正写TLB的index/E/表项内容在WB提交时由tlb_commit从CSR生成。
// TLBFILL的随机写入索引在WB提交时才分配；ID只携带“这是TLBFILL”的事实。
// 如果ID提前分配，被阻塞/冲刷的TLBFILL也会消耗随机索引，导致difftest/NEMU不同步。
// TLBRD：按CSR.TLBIDX指定的index读TLB表项，准备回写到TLB相关CSR。
assign ds_r_index = csr_tlbidx[`TLB_IDX_W -1:0];
assign r_index   = ds_r_index;
// TLBRD读口返回的TLB表项E位；E=0时按不存在项回写空值。
assign ds_r_e    = tlbrd_entry_valid;
assign ds_r_vppn = tlbrd_entry_valid ? r_vppn : 19'b0;
assign ds_r_ps   = tlbrd_entry_valid ? r_ps   :  6'b0;
assign ds_r_asid = tlbrd_entry_valid ? r_asid : 10'b0;
assign ds_r_g    = tlbrd_entry_valid ? r_g    :  1'b0;
assign ds_r_ppn0 = tlbrd_entry_valid ? r_ppn0 : 20'b0;
assign ds_r_plv0 = tlbrd_entry_valid ? r_plv0 :  2'b0;
assign ds_r_mat0 = tlbrd_entry_valid ? r_mat0 :  2'b0;
assign ds_r_d0   = tlbrd_entry_valid ? r_d0   :  1'b0;
assign ds_r_v0   = tlbrd_entry_valid ? r_v0   :  1'b0;
assign ds_r_ppn1 = tlbrd_entry_valid ? r_ppn1 : 20'b0;
assign ds_r_plv1 = tlbrd_entry_valid ? r_plv1 :  2'b0;
assign ds_r_mat1 = tlbrd_entry_valid ? r_mat1 :  2'b0;
assign ds_r_d1   = tlbrd_entry_valid ? r_d1   :  1'b0;
assign ds_r_v1   = tlbrd_entry_valid ? r_v1   :  1'b0;

// TLB相关CSR回写选择：
//   TLBSRCH只更新TLBIDX；TLBRD会把整项内容回写到TLBIDX/TLBEHI/TLBELO0/1/ASID。
assign ds_we_tlbidx  = inst_tlbsrch | inst_tlbrd;
assign ds_we_tlbehi  = inst_tlbrd;
assign ds_we_tlbelo0 = inst_tlbrd;
assign ds_we_tlbelo1 = inst_tlbrd;
assign ds_we_asid    = inst_tlbrd;
assign ds_index = ({`TLB_IDX_W{ds_s1_found}} & s1_index)
                | ({`TLB_IDX_W{inst_tlbrd }} & ds_r_index);
assign ds_ne    = (inst_tlbsrch & ~s1_found)
                | (inst_tlbrd   & ~tlbrd_entry_valid);
assign ds_vppn  = {19{inst_tlbrd}} & ds_r_vppn;
assign ds_ps    = ({6{inst_tlbsrch}} & 6'h00)
                | ({6{inst_tlbrd  }} & ds_r_ps);
assign ds_asid  = {10{inst_tlbrd}} & ds_r_asid;
assign ds_g     = inst_tlbrd & ds_r_g;
assign ds_ppn0  = {20{inst_tlbrd}} & ds_r_ppn0;
assign ds_plv0  = {2{inst_tlbrd}} & ds_r_plv0;
assign ds_mat0  = {2{inst_tlbrd}} & ds_r_mat0;
assign ds_d0    = inst_tlbrd & ds_r_d0;
assign ds_v0    = inst_tlbrd & ds_r_v0;
assign ds_ppn1  = {20{inst_tlbrd}} & ds_r_ppn1;
assign ds_plv1  = {2{inst_tlbrd}} & ds_r_plv1;
assign ds_mat1  = {2{inst_tlbrd}} & ds_r_mat1;
assign ds_d1    = inst_tlbrd & ds_r_d1;
assign ds_v1    = inst_tlbrd & ds_r_v1;

// 译码分类：这些wire只做组合归类，便于INE、源寄存器使用、访存/写回控制复用。
wire decoded_alu_reg_inst = inst_add_w | inst_sub_w | inst_slt | inst_sltu
                          | inst_nor | inst_and | inst_or | inst_xor
                          | inst_sll_w | inst_srl_w | inst_sra_w
                          | inst_mul_w | inst_mulh_w | inst_mulh_wu
                          | inst_div_w | inst_mod_w | inst_div_wu | inst_mod_wu;
wire decoded_alu_imm_rj_inst = inst_slti | inst_sltui | inst_andi | inst_ori | inst_xori
                             | inst_slli_w | inst_srli_w | inst_srai_w | inst_addi_w
                             | inst_cpucfg;
wire decoded_alu_no_rj_inst = inst_lu12i_w | inst_pcaddu12i;
wire decoded_alu_inst = decoded_alu_reg_inst | decoded_alu_imm_rj_inst | decoded_alu_no_rj_inst;
wire decoded_branch_cmp_inst = inst_beq | inst_bne | inst_blt | inst_bge | inst_bltu | inst_bgeu;
wire decoded_branch_inst = inst_jirl | inst_b | inst_bl | decoded_branch_cmp_inst;
wire decoded_load_inst = inst_ld_w | inst_ld_b | inst_ld_h | inst_ld_bu | inst_ld_hu
                       | inst_ll_w | inst_ldl_w | inst_ldr_w;
wire decoded_store_inst = decoded_store_no_result_inst| inst_sc_w ;
wire decoded_store_no_result_inst = inst_st_w | inst_st_b | inst_st_h | inst_stl_w | inst_str_w;
wire decoded_left_right_load_inst = inst_ldl_w | inst_ldr_w;
wire decoded_mem_inst = decoded_load_inst | decoded_store_inst;
wire decoded_csr_inst = inst_csrrd | inst_csrwr | inst_csrxchg;
wire decoded_csr_write_inst = inst_csrwr | inst_csrxchg;
wire decoded_counter_inst = inst_rdcntvl_w | inst_rdcntvh_w | inst_rdcntid;
wire decoded_tlb_inst = inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill | inst_invtlb;
wire decoded_tlb_no_invtlb_inst = inst_tlbsrch | inst_tlbrd | inst_tlbwr | inst_tlbfill;
wire decoded_exception_inst = inst_ertn | inst_syscall | inst_break;
wire decoded_cache_inst = inst_cacop;
wire decoded_barrier_inst = inst_dbar | inst_ibar;
wire decoded_misc_inst = decoded_barrier_inst | inst_idle | inst_preld;
wire decoded_privileged_inst = decoded_csr_inst | inst_ertn | inst_idle
                             | decoded_tlb_inst | inst_rdcntid;
wire decoded_rd_source_inst = decoded_branch_cmp_inst | decoded_store_inst
                            | decoded_csr_write_inst | decoded_left_right_load_inst;
wire decoded_sys_inst = decoded_csr_inst | decoded_exception_inst
                      | decoded_counter_inst | decoded_tlb_inst
                      | decoded_cache_inst | decoded_misc_inst;
wire decoded_valid_inst = decoded_alu_inst | decoded_branch_inst | decoded_mem_inst | decoded_sys_inst;

// INE只在取指地址无异常时判断；如果取指已经ADEF/TLB异常，应优先上报取指异常。
// INVTLB主opcode合法但op字段非法时，也按INE上报。
assign error_inst = ~ds_fetch_addr_ex && (~decoded_valid_inst | error_inv_op);

// 数据相关判断。
// 旧版曾把load/store/CACOP的数据地址翻译和异常放在ID级检测，不是IF取指地址。
// 这样会形成组合环：先要前递出rj_value算数据虚地址，又用该异常结果反过来影响源寄存器前递判断。
//   rj_value -> 数据虚地址 -> 地址翻译/异常 -> error_inst/源寄存器使用判断
//   -> src_reads_rj -> rj_match_pipeline_dest -> rj_forward_from_es -> rj_value
// 当error_inst=1时，本条指令只会触发INE异常，不会写回；是否前递源寄存器不影响架构结果。
// src_reads_*由“会读取对应字段的合法作用类别”OR出来。
// 不能反过来只用src_reads_*组成decoded_valid_inst：syscall/ertn/idle等合法指令不读源寄存器。
wire source_read_suppressed = has_int | ds_fetch_adef | ds_fetch_trans_ex;
wire src_reads_rj = ~source_read_suppressed
                  && (decoded_alu_reg_inst | decoded_alu_imm_rj_inst
                    | decoded_mem_inst | decoded_cache_inst
                    | decoded_branch_cmp_inst | inst_jirl
                    | inst_csrxchg | inst_invtlb);
wire src_reads_rk = ~source_read_suppressed
                  && (decoded_alu_reg_inst | inst_invtlb);
wire src_reads_rd = ~source_read_suppressed && decoded_rd_source_inst;

wire rj_match_pipeline_dest = (rj != 5'd0) & src_reads_rj
                            & ((rj == es_to_ds_dest) | (rj == ms_to_ds_dest) | (rj == ws_to_ds_dest));
wire rk_match_pipeline_dest = (rk != 5'd0) & src_reads_rk
                            & ((rk == es_to_ds_dest) | (rk == ms_to_ds_dest) | (rk == ws_to_ds_dest));
wire rd_match_pipeline_dest = (rd != 5'd0) & src_reads_rd
                            & ((rd == es_to_ds_dest) | (rd == ms_to_ds_dest) | (rd == ws_to_ds_dest));

// 前递命中条件：优先级是ES > MS > WS。
wire rj_forward_from_es = rj_match_pipeline_dest & (rj == es_to_ds_dest);
wire rj_forward_from_ms = rj_match_pipeline_dest & (rj == ms_to_ds_dest);
wire rj_forward_from_ws = rj_match_pipeline_dest & (rj == ws_to_ds_dest);
wire rk_forward_from_es = rk_match_pipeline_dest & (rk == es_to_ds_dest);
wire rk_forward_from_ms = rk_match_pipeline_dest & (rk == ms_to_ds_dest);
wire rk_forward_from_ws = rk_match_pipeline_dest & (rk == ws_to_ds_dest);
wire rd_forward_from_es = rd_match_pipeline_dest & (rd == es_to_ds_dest);
wire rd_forward_from_ms = rd_match_pipeline_dest & (rd == ms_to_ds_dest);
wire rd_forward_from_ws = rd_match_pipeline_dest & (rd == ws_to_ds_dest);
wire id_depends_on_es = rj_forward_from_es | rk_forward_from_es | rd_forward_from_es;
wire id_depends_on_ms = rj_forward_from_ms | rk_forward_from_ms | rd_forward_from_ms;

// rj的值选择：ES > MS > WS > 寄存器堆。
	assign rj_value = rj_forward_from_es ? es_to_ds_value :
	                  rj_forward_from_ms ? ms_to_ds_value :
	                  rj_forward_from_ws ? ws_to_ds_value :
	                  rf_rdata1;
	
// rk/rd的值选择；两者都来自寄存器堆读口2，只是按指令格式解释成rk或rd。
wire [31:0] rk_raw_value = rk_forward_from_es ? es_to_ds_value :
                           rk_forward_from_ms ? ms_to_ds_value :
                           rk_forward_from_ws ? ws_to_ds_value :
                           rf_rdata2;
wire [31:0] rd_raw_value = rd_forward_from_es ? es_to_ds_value :
                           rd_forward_from_ms ? ms_to_ds_value :
                           rd_forward_from_ws ? ws_to_ds_value :
                           rf_rdata2;
	
assign rkd_value = src_reg_is_rd ? rd_raw_value : rk_raw_value;

// load-use阻塞：这是正确性要求，不是单纯时序优化。
//   1. EX级是load，ID源寄存器命中EX目的寄存器时，load数据还没从MEM/cache回来，不能前递。
//   2. ID命中MEM级目的寄存器，但MEM级load数据还没有效，也必须继续等。
// 已经发生异常/重取/IDLE锁定时，当前ID指令会被冲掉或停住，不再额外制造普通数据冒险stall。
wire load_use_data_wait = ~(wb_redirect_req | addr_trans_refetch_req | ws_idle_op | idle_lock)
                        && (mem_data & id_depends_on_es || id_depends_on_ms & ~ms_ld_valid);

// 访存/Cache操作的EX前递时序保护：这是板级时序加固。
// load/store/CACOP会用rj作为地址基址；若rj来自EX同拍前递，会形成
//   EX结果 -> ID前递mux -> rj_value -> 地址相关控制
// 的长组合路径。这里主动等一拍，让结果先进入MS级寄存后再前递。
// store类还可能用rd字段作为写入数据；如果store data来自EX，也同样等一拍。
wire mem_addr_or_store_data_wait_ex_forward = ~(wb_redirect_req | addr_trans_refetch_req | ws_idle_op | idle_lock)
                                           && (((res_from_mem | mem_we | decoded_cache_inst) && rj_forward_from_es)
                                            || (mem_we && src_reg_is_rd && rd_forward_from_es));
assign ds_ready_go = ~load_use_data_wait & ~mem_addr_or_store_data_wait_ex_forward & ~tlb_stall & ~csr_stall;
// Branch redirects are generated in EX, not directly from ID.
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

// IPE：特权指令只能在PLV0执行。CACOP中code[4:3]==2'b10的Hit Invalidate允许PLV3执行，
// 其余CACOP按特权操作处理。|crmd_plv 等价于 crmd_plv != 2'b00。
wire inst_cacop_priv = inst_cacop && (ds_inst[4:3] != 2'b10);
assign inst_priv_err = (decoded_privileged_inst | inst_cacop_priv) && |crmd_plv;

// ds_fetch_addr_ex已经合并了取指ADEF和取指TLB/页权限异常，不需要再单独或ds_fetch_trans_ex。
assign ds_ex = (inst_syscall | inst_break | error_inst | inst_priv_err | has_int | ds_fetch_addr_ex)
            && ~ds_flush_req
            && ds_valid;
assign ds_ertn_flush = inst_ertn && !inst_priv_err;
assign ds_is_ex = ds_ex | ds_ertn_flush;
assign ds_no_flush_or_ex = ~ds_is_ex & ~ms_is_ex & ~es_is_ex
                         & ~ds_flush_req;

// ecode只是异常编号载荷；是否真的作为异常提交，由ds_ex和后续流水级valid共同决定。
// has_int对应INT，ecode为0，因此没有单独出现在下面的选择链里。
assign ds_ecode = inst_syscall  ? 7'h0b //SYS    0x0B
                : inst_break    ? 7'h0c //BREAK  0x0C
                : inst_priv_err ? 7'h0e //IPE    0x0E
                : ds_fetch_adef ? 7'h08 //ADEF   0x08
                : error_inst    ? 7'h0d //INE    0x0D
                : ds_fetch_trans_ex ? ds_fetch_trans_ecode
                                : 7'h00;//INT    0x00


wire ds_is_unaligned     = inst_ldl_w | inst_ldr_w | inst_stl_w | inst_str_w;
wire ds_unalign_is_left  = inst_ldl_w | inst_stl_w; // 非对齐扩展访存方向：ldl/stl=left，ldr/str=right

// ID -> EX流水线总线。用struct字段赋值替代旧的手写拼包，避免再靠bit位号维护字段顺序。
// 字段含义和打包顺序统一放在mycpu_bus_types.svh。
assign ds_to_es_bus.invtlb        = ds_invtlb;
assign ds_to_es_bus.invtlb_op     = ds_invtlb_op;
assign ds_to_es_bus.invtlb_asid   = ds_invtlb_asid;
assign ds_to_es_bus.invtlb_vppn   = ds_invtlb_vppn;
assign ds_to_es_bus.idle          = inst_idle;
assign ds_to_es_bus.tlbfill_index = {`TLB_IDX_W{1'b0}};
assign ds_to_es_bus.is_tlbfill    = inst_tlbfill;
assign ds_to_es_bus.is_csr_rstat  = is_csr_rstat;
assign ds_to_es_bus.is_cnt_inst   = is_cnt_inst;
assign ds_to_es_bus.inst_ibar     = inst_ibar;
assign ds_to_es_bus.is_unaligned  = ds_is_unaligned;
assign ds_to_es_bus.unalign_is_left = ds_unalign_is_left;
assign ds_to_es_bus.inst_sc_w     = inst_sc_w;
assign ds_to_es_bus.inst_ll_w     = inst_ll_w;
assign ds_to_es_bus.inst_cacop    = inst_cacop;
assign ds_to_es_bus.cacop_code    = cacop_code;
assign ds_to_es_bus.vaddr_ex      = ds_fetch_trans_ex;

assign ds_to_es_bus.we_asid       = ds_we_asid;
assign ds_to_es_bus.is_tlbwr      = inst_tlbwr;
assign ds_to_es_bus.tlb_vppn      = ds_vppn;
assign ds_to_es_bus.tlb_asid      = ds_asid;
assign ds_to_es_bus.tlb_g         = ds_g;
assign ds_to_es_bus.tlb_ppn0      = ds_ppn0;
assign ds_to_es_bus.tlb_plv0      = ds_plv0;
assign ds_to_es_bus.tlb_mat0      = ds_mat0;
assign ds_to_es_bus.tlb_d0        = ds_d0;
assign ds_to_es_bus.tlb_v0        = ds_v0;
assign ds_to_es_bus.tlb_ppn1      = ds_ppn1;
assign ds_to_es_bus.tlb_plv1      = ds_plv1;
assign ds_to_es_bus.tlb_mat1      = ds_mat1;
assign ds_to_es_bus.tlb_d1        = ds_d1;
assign ds_to_es_bus.tlb_v1        = ds_v1;
assign ds_to_es_bus.tlb_index     = ds_index;
assign ds_to_es_bus.tlb_ps        = ds_ps;
assign ds_to_es_bus.tlb_ne        = ds_ne;
assign ds_to_es_bus.we_tlbidx     = ds_we_tlbidx;
assign ds_to_es_bus.we_tlbehi     = ds_we_tlbehi;
assign ds_to_es_bus.we_tlbelo0    = ds_we_tlbelo0;
assign ds_to_es_bus.we_tlbelo1    = ds_we_tlbelo1;

// badv只有在error_addr有效时才会被后级/CSR使用；无异常时不额外清零，避免多一个32位mux。
assign ds_to_es_bus.badv          = ds_fetch_badv;
assign ds_to_es_bus.error_addr    = ds_fetch_addr_ex;
// ID级只产生取指异常、INE、IPE、SYS/BREAK/INT；访存ADEM的esubcode在EX级生成。
assign ds_to_es_bus.esubcode      = 9'b0;
assign ds_to_es_bus.ecode         = ds_ecode;
assign ds_to_es_bus.ex            = ds_ex;
assign ds_to_es_bus.ertn_flush    = ds_ertn_flush;
assign ds_to_es_bus.csr_xchg      = ds_csr_xchg;
assign ds_to_es_bus.csr_value     = ds_csr_value;
// CSR读写类指令写回GPR的是CSR旧值；CSR新值只用于写CSR本身。
assign ds_to_es_bus.result_from_csr = ds_result_from_csr;
assign ds_to_es_bus.csr_num       = ds_csr_num;
assign ds_to_es_bus.csr_we        = ds_csr_we;

assign ds_to_es_bus.mem_is_b      = ds_mem_is_b;
assign ds_to_es_bus.mem_is_h      = ds_mem_is_h;
assign ds_to_es_bus.mem_is_u      = ds_mem_is_u;
assign ds_to_es_bus.md_alu_op     = md_alu_op;
assign ds_to_es_bus.alu_op        = alu_op;
assign ds_to_es_bus.res_from_mem  = res_from_mem;
assign ds_to_es_bus.src1_is_pc    = ds_src1_is_pc;
assign ds_to_es_bus.src2_is_imm   = ds_src2_is_imm;
assign ds_to_es_bus.gr_we         = ds_rf_we;
assign ds_to_es_bus.mem_we        = mem_we;
assign ds_to_es_bus.dest          = dest;
assign ds_to_es_bus.imm           = ds_imm;
assign ds_to_es_bus.src1_value    = ds_src1_value;
assign ds_to_es_bus.src2_value    = ds_src2_value;
assign ds_to_es_bus.pc            = ds_pc;

//阻塞控制信号
assign ds_flush_req   = wb_redirect_req | addr_trans_refetch_req | ws_idle_op | idle_lock | es_br_flush;
assign ds_allowin     = !ds_valid || ds_ready_go && es_allowin;
// 冲刷信号组合门控ID->EX valid；ds_valid寄存器到时钟沿才清零，但本拍不会漏发年轻指令。
assign ds_to_es_valid = ds_valid && ds_ready_go && ~ds_flush_req;
always @(posedge clk) begin
	    if (reset) begin
	        ds_valid <= 1'b0;
	        fs_to_ds_bus_r <= '{default: '0};
	    end
    else if (ds_flush_req) begin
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
assign inst_csrrd  = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h0];
assign inst_csrwr  = op_31_26_d[6'h01] & op_25_24_d[2'h0] & op_09_05_d[5'h1];
assign inst_csrxchg= op_31_26_d[6'h01] & op_25_24_d[2'h0] & ~op_09_05_d[5'h0] & ~op_09_05_d[5'h1];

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

assign inst_rdcntid   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_04_00_d[5'h0];
assign inst_rdcntvl_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h18] & op_09_05_d[5'h0];
assign inst_rdcntvh_w = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h0] & op_19_15_d[5'h00] & op_14_10_d[5'h19] & op_09_05_d[5'h0];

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
                  | inst_slti | inst_sltui | inst_cacop; // CACOP按手册用rj + SignExtend(si12)生成操作VA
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
assign ds_csr_xchg = inst_csrxchg;

// 立即数生成：
//   ui5用于移位立即数，实际字段是inst[14:10]；ALU只看src2[4:0]，这里仍显式零扩展，避免依赖“低5位碰巧正确”。
//   si12也覆盖sltui：指令名里的u表示无符号比较，不表示立即数零扩展。
assign ds_imm = ds_src2_is_4 ? 32'h4                              :
                need_si20     ? {i20[19:0], 12'b0}                 :
                need_si14     ? {{16{ds_inst[23]}}, ds_inst[23:10], 2'b0} :
                need_ui12     ? {20'b0, i12[11:0]}                 :
                need_ui5      ? {27'b0, i12[4:0]}                  :
              /*need_si12*/     {{20{i12[11]}}, i12[11:0]} ;

assign br_offs = need_si26 ? {{ 4{i26[25]}}, i26[25:0], 2'b0} :
                             {{14{i16[15]}}, i16[15:0], 2'b0} ;

assign jirl_offs = {{14{i16[15]}}, i16[15:0], 2'b0};

assign src_reg_is_rd = decoded_rd_source_inst;

assign ds_src1_is_pc    = inst_jirl | inst_bl | inst_pcaddu12i;

// ALU第二操作数来自立即数的指令，直接复用上面的立即数类型分类，避免和ds_imm选择重复维护。
// 分支比较类虽然有si16偏移，但不走ALU第二操作数；JIRL/BL这里只用PC+4，所以单独由ds_src2_is_4覆盖。
assign ds_src2_is_imm = need_ui5 | need_si12 | need_si14 | need_ui12 | need_si20 | ds_src2_is_4;

assign res_from_mem  = decoded_load_inst;
assign cacop_pa      = inst_cacop && (cacop_code[4:3] == 2'b10);
assign dst_is_r1     = inst_bl;
assign dst_is_rj     = inst_rdcntid;
assign ds_rf_we      = ~decoded_store_no_result_inst
                     & ~(inst_b | decoded_branch_cmp_inst)
                     & ~(inst_syscall | inst_break | error_inst | inst_priv_err | has_int | ds_fetch_addr_ex)
                     & ~(decoded_tlb_inst | inst_cacop | decoded_barrier_inst | inst_idle | inst_preld);
assign mem_we        = decoded_store_inst;
assign dest          = dst_is_r1 ? 5'd1
                     : ds_rf_we  ? (dst_is_rj ? rj
                                              : rd)
                                 : 5'b0;
assign ds_csr_we    = decoded_csr_write_inst && ds_no_flush_or_ex;
assign ds_result_from_csr = decoded_csr_inst;
assign ds_mem_is_b = inst_ld_b | inst_ld_bu | inst_st_b;
assign ds_mem_is_h = inst_ld_h | inst_ld_hu | inst_st_h;
assign ds_mem_is_u = inst_ld_bu | inst_ld_hu;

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
    .wdata  (rf_wdata ),
    .difftest_gpr_bus(difftest_gpr_bus)
    );

endmodule
