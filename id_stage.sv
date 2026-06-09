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
    // GPR读口：寄存器堆在core顶层例化，ID只给读地址并接收读数据。
    output wire[4 :0]                   rf_raddr1     ,
    input  wire[31:0]                   rf_rdata1     ,
    output wire[4 :0]                   rf_raddr2     ,
    input  wire[31:0]                   rf_rdata2     ,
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
    output wire [31:0]  ds_es_br_offs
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
decode_fields_t dec_fields; // 指令字段切片：rd/rj/rk/立即数/CSR号/CACOP码等
decode_inst_t   inst_dec;   // 当前指令是哪一种：one-hot译码结果
decode_ctrl_t   dec_ctrl;   // 译码直接给出的控制位：ALU op、立即数选择、CSR交换等
decode_info_t   dec;        // 按作用归类后的译码结果：ALU/访存/CSR/TLB/异常等

wire        res_from_mem;
wire        dst_is_r1;
wire        dst_is_rj;
wire        ds_rf_we;
wire        mem_we;               // store/sc.w指令属性载荷；真正写SRAM在EX级再用es_valid/异常/LLbit门控
wire        src_reg_is_rd;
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
wire        ds_result_from_csr;   // CSRRD/CSRWR/CSRXCHG的GPR写回结果来自CSR旧值

// 送往EX的两个源操作数。rj/rkd_value已经处理过前递；这里再处理“强制为0/特殊结果”等选择。
wire [31:0] ds_src1_value;
wire [31:0] ds_src2_value;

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

wire        cacop_pa;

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

decode_unit u_decode(
    .inst     (ds_inst   ),
    .fields   (dec_fields),
    .inst_dec (inst_dec  ),
    .ctrl     (dec_ctrl  ),
    .dec      (dec       )
);

assign ds_csr_num = dec_fields.csr_num;
assign ds_flush_req = wb_redirect_req | addr_trans_refetch_req | ws_idle_op | idle_lock | es_br_flush;

// 立即数/分支偏移只依赖译码结果，先在这里生成，后面源操作数和分支信息直接使用。
//   ui5用于移位立即数，实际字段是inst[14:10]；ALU只看src2[4:0]，这里仍显式零扩展。
//   si12也覆盖sltui：指令名里的u表示无符号比较，不表示立即数零扩展。
assign ds_imm = dec_ctrl.src2_is_4 ? 32'h4                              :
                dec_ctrl.need_si20 ? {dec_fields.i20[19:0], 12'b0}      :
                dec_ctrl.need_si14 ? {{16{ds_inst[23]}}, ds_inst[23:10], 2'b0} :
                dec_ctrl.need_ui12 ? {20'b0, dec_fields.i12[11:0]}      :
                dec_ctrl.need_ui5  ? {27'b0, dec_fields.i12[4:0]}       :
              /* si12 */           {{20{dec_fields.i12[11]}}, dec_fields.i12[11:0]};

assign br_offs   = dec_ctrl.need_si26 ? {{ 4{dec_fields.i26[25]}}, dec_fields.i26[25:0], 2'b0}
                                      : {{14{dec_fields.i16[15]}}, dec_fields.i16[15:0], 2'b0};
assign jirl_offs = {{14{dec_fields.i16[15]}}, dec_fields.i16[15:0], 2'b0};

// 后续前递、阻塞、访存和写回控制都会用到的基本译码属性。
assign src_reg_is_rd = dec.rd_source;
assign res_from_mem  = dec.load;
assign mem_we        = dec.store;
assign cacop_pa      = inst_dec.cacop && (dec_fields.cacop_code[4:3] == 2'b10);
assign dst_is_r1     = inst_dec.bl;
assign dst_is_rj     = inst_dec.rdcntid;
assign ds_mem_is_b   = inst_dec.ld_b | inst_dec.ld_bu | inst_dec.st_b;
assign ds_mem_is_h   = inst_dec.ld_h | inst_dec.ld_hu | inst_dec.st_h;
assign ds_mem_is_u   = inst_dec.ld_bu | inst_dec.ld_hu;

// GPR读地址先由译码字段给出；读出的值再进入下面的前递选择。
assign rf_raddr1 = dec_fields.rj;
assign rf_raddr2 = src_reg_is_rd ? dec_fields.rd : dec_fields.rk;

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

// 数据相关判断。
// 旧版曾把load/store/CACOP的数据地址翻译和异常放在ID级检测，不是IF取指地址。
// 这样会形成组合环：先要前递出rj_value算数据虚地址，又用该异常结果反过来影响源寄存器前递判断。
//   rj_value -> 数据虚地址 -> 地址翻译/异常 -> error_inst/源寄存器使用判断
//   -> src_reads_rj -> rj_match_pipeline_dest -> rj_forward_from_es -> rj_value
// 当error_inst=1时，本条指令只会触发INE异常，不会写回；是否前递源寄存器不影响架构结果。
// src_reads_*由“会读取对应字段的合法作用类别”OR出来。
// 不能反过来只用src_reads_*组成dec.valid_inst：syscall/ertn/idle等合法指令不读源寄存器。
wire source_read_suppressed = has_int | ds_fetch_adef | ds_fetch_trans_ex;
wire src_reads_rj = ~source_read_suppressed
                  && (dec.alu_reg | dec.alu_imm_rj
                    | dec.mem | dec.cache
                    | dec.branch_cmp | inst_dec.jirl
                    | inst_dec.csrxchg | inst_dec.invtlb);
wire src_reads_rk = ~source_read_suppressed
                  && (dec.alu_reg | inst_dec.invtlb);
wire src_reads_rd = ~source_read_suppressed && dec.rd_source;

wire rj_match_pipeline_dest = (dec_fields.rj != 5'd0) & src_reads_rj
                            & ((dec_fields.rj == es_to_ds_dest) | (dec_fields.rj == ms_to_ds_dest) | (dec_fields.rj == ws_to_ds_dest));
wire rk_match_pipeline_dest = (dec_fields.rk != 5'd0) & src_reads_rk
                            & ((dec_fields.rk == es_to_ds_dest) | (dec_fields.rk == ms_to_ds_dest) | (dec_fields.rk == ws_to_ds_dest));
wire rd_match_pipeline_dest = (dec_fields.rd != 5'd0) & src_reads_rd
                            & ((dec_fields.rd == es_to_ds_dest) | (dec_fields.rd == ms_to_ds_dest) | (dec_fields.rd == ws_to_ds_dest));

// 前递命中条件：优先级是ES > MS > WS。
wire rj_forward_from_es = rj_match_pipeline_dest & (dec_fields.rj == es_to_ds_dest);
wire rj_forward_from_ms = rj_match_pipeline_dest & (dec_fields.rj == ms_to_ds_dest);
wire rj_forward_from_ws = rj_match_pipeline_dest & (dec_fields.rj == ws_to_ds_dest);
wire rk_forward_from_es = rk_match_pipeline_dest & (dec_fields.rk == es_to_ds_dest);
wire rk_forward_from_ms = rk_match_pipeline_dest & (dec_fields.rk == ms_to_ds_dest);
wire rk_forward_from_ws = rk_match_pipeline_dest & (dec_fields.rk == ws_to_ds_dest);
wire rd_forward_from_es = rd_match_pipeline_dest & (dec_fields.rd == es_to_ds_dest);
wire rd_forward_from_ms = rd_match_pipeline_dest & (dec_fields.rd == ms_to_ds_dest);
wire rd_forward_from_ws = rd_match_pipeline_dest & (dec_fields.rd == ws_to_ds_dest);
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

// TLBSRCH/INVTLB共用TLB search port 1：
//   TLBSRCH查CSR.TLBEHI/ASID指定的页，结果写回CSR.TLBIDX。
//   INVTLB需要把前递后的rj/rk值作为ASID/VPPN，提交时按op选择失效范围。
assign s1_asid = inst_dec.tlbsrch ? csr_asid[ 9:0]
               : inst_dec.invtlb  ? rj_value[ 9:0]
                                  : 10'b0;
assign s1_vppn = inst_dec.tlbsrch ? csr_tlbehi[31:13]
               : inst_dec.invtlb  ? rkd_value[31:13]
                                  : 19'b0;
assign s1_va_bit12 = inst_dec.invtlb ? rkd_value[12] : 1'b0;

assign ds_s1_found = inst_dec.tlbsrch & s1_found;
assign error_inv_op = (dec_fields.invtlb_op[4] || dec_fields.invtlb_op[3] || dec_fields.invtlb_op[0] & dec_fields.invtlb_op[1] & dec_fields.invtlb_op[2]) && (inst_dec.invtlb & ds_valid);
// INVTLB会修改TLB，属于架构副作用；ID只把op/asid/vppn沿流水线带到WB，提交时才真正失效TLB项。
assign ds_invtlb      = inst_dec.invtlb;
assign ds_invtlb_op   = dec_fields.invtlb_op;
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
assign ds_we_tlbidx  = inst_dec.tlbsrch | inst_dec.tlbrd;
assign ds_we_tlbehi  = inst_dec.tlbrd;
assign ds_we_tlbelo0 = inst_dec.tlbrd;
assign ds_we_tlbelo1 = inst_dec.tlbrd;
assign ds_we_asid    = inst_dec.tlbrd;
assign ds_index = ({`TLB_IDX_W{ds_s1_found}} & s1_index)
                | ({`TLB_IDX_W{inst_dec.tlbrd }} & ds_r_index);
assign ds_ne    = (inst_dec.tlbsrch & ~s1_found)
                | (inst_dec.tlbrd   & ~tlbrd_entry_valid);
assign ds_vppn  = {19{inst_dec.tlbrd}} & ds_r_vppn;
assign ds_ps    = ({6{inst_dec.tlbsrch}} & 6'h00)
                | ({6{inst_dec.tlbrd  }} & ds_r_ps);
assign ds_asid  = {10{inst_dec.tlbrd}} & ds_r_asid;
assign ds_g     = inst_dec.tlbrd & ds_r_g;
assign ds_ppn0  = {20{inst_dec.tlbrd}} & ds_r_ppn0;
assign ds_plv0  = {2{inst_dec.tlbrd}} & ds_r_plv0;
assign ds_mat0  = {2{inst_dec.tlbrd}} & ds_r_mat0;
assign ds_d0    = inst_dec.tlbrd & ds_r_d0;
assign ds_v0    = inst_dec.tlbrd & ds_r_v0;
assign ds_ppn1  = {20{inst_dec.tlbrd}} & ds_r_ppn1;
assign ds_plv1  = {2{inst_dec.tlbrd}} & ds_r_plv1;
assign ds_mat1  = {2{inst_dec.tlbrd}} & ds_r_mat1;
assign ds_d1    = inst_dec.tlbrd & ds_r_d1;
assign ds_v1    = inst_dec.tlbrd & ds_r_v1;

// 分支重定向在EX生成，不再由ID直接改PC。
assign ds_es_br_op   = {inst_dec.b | inst_dec.bl, inst_dec.beq, inst_dec.bne, inst_dec.blt,
                        inst_dec.bge, inst_dec.bltu, inst_dec.bgeu, inst_dec.jirl};
assign ds_es_br_offs = inst_dec.jirl ? jirl_offs : br_offs;

assign ds_src1_value = dec_ctrl.src1_is_0   ? 32'b0 : rj_value;

// CPUCFG查询：rj_value选择要返回哪一个配置字。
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

assign ds_src2_value = inst_dec.cpucfg    ? cpucfg_result
                     : inst_dec.rdcntid   ? cntid
                     : inst_dec.rdcntvl_w ? cntvl
                     : inst_dec.rdcntvh_w ? cntvh
                     : dec_ctrl.src2_is_0   ? 32'b0 
                                      : rkd_value;

// INE只在取指地址无异常时判断；如果取指已经ADEF/TLB异常，应优先上报取指异常。
// INVTLB主opcode合法但op字段非法时，也按INE上报。
assign error_inst = ~ds_fetch_addr_ex && (~dec.valid_inst | error_inv_op);
	
// IPE：特权指令只能在PLV0执行。CACOP中code[4:3]==2'b10的Hit Invalidate允许PLV3执行，
// 其余CACOP按特权操作处理。|crmd_plv 等价于 crmd_plv != 2'b00。
wire inst_cacop_priv = inst_dec.cacop && (ds_inst[4:3] != 2'b10);
assign inst_priv_err = (dec.privileged | inst_cacop_priv) && |crmd_plv;

// ds_fetch_addr_ex已经合并了取指ADEF和取指TLB/页权限异常，不需要再单独或ds_fetch_trans_ex。
assign ds_ex = (inst_dec.syscall | inst_dec.break_op | error_inst | inst_priv_err | has_int | ds_fetch_addr_ex)
            && ~ds_flush_req
            && ds_valid;
assign ds_ertn_flush = inst_dec.ertn && !inst_priv_err;
assign ds_is_ex = ds_ex | ds_ertn_flush;
assign ds_no_flush_or_ex = ~ds_is_ex & ~ms_is_ex & ~es_is_ex
                         & ~ds_flush_req;

// ecode只是异常编号载荷；是否真的作为异常提交，由ds_ex和后续流水级valid共同决定。
// has_int对应INT，ecode为0，因此没有单独出现在下面的选择链里。
assign ds_ecode = inst_dec.syscall  ? 7'h0b //SYS    0x0B
                : inst_dec.break_op    ? 7'h0c //BREAK  0x0C
                : inst_priv_err ? 7'h0e //IPE    0x0E
                : ds_fetch_adef ? 7'h08 //ADEF   0x08
                : error_inst    ? 7'h0d //INE    0x0D
                : ds_fetch_trans_ex ? ds_fetch_trans_ecode
                                : 7'h00;//INT    0x00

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

// 这里的inst_valid是“ID级当前指令还会参与冒险/副作用判断”的流水线有效性；
// 指令编码是否合法由decode_unit输出的dec.valid_inst表示，二者不是同一层含义。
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
                && (inst_dec.tlbsrch | inst_dec.invtlb | inst_dec.tlbrd | inst_dec.tlbwr | inst_dec.tlbfill);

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
wire csr_tlb_side_effect_pending = (inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg)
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
assign re_asid    = inst_valid && (inst_dec.tlbsrch | res_from_mem | mem_we | cacop_pa);
assign re_tlbehi  = inst_valid && inst_dec.tlbsrch;
assign re_tlbidx  = inst_valid && inst_dec.tlbrd;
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
                                           && (((res_from_mem | mem_we | dec.cache) && rj_forward_from_es)
                                            || (mem_we && src_reg_is_rd && rd_forward_from_es));
assign ds_ready_go = ~load_use_data_wait & ~mem_addr_or_store_data_wait_ex_forward & ~tlb_stall & ~csr_stall;
		
		
wire ds_is_unaligned     = inst_dec.ldl_w | inst_dec.ldr_w | inst_dec.stl_w | inst_dec.str_w;
wire ds_unalign_is_left  = inst_dec.ldl_w | inst_dec.stl_w; // 非对齐扩展访存方向：ldl/stl=left，ldr/str=right

// 写回/CSR控制依赖异常优先级，必须放在ds_ex/error_inst/inst_priv_err之后生成。
assign ds_rf_we = ~dec.store_no_result
                & ~(inst_dec.b | dec.branch_cmp)
                & ~(inst_dec.syscall | inst_dec.break_op | error_inst | inst_priv_err | has_int | ds_fetch_addr_ex)
                & ~(dec.tlb | inst_dec.cacop | dec.barrier | inst_dec.idle | inst_dec.preld);
assign dest     = dst_is_r1 ? 5'd1
                : ds_rf_we  ? (dst_is_rj ? dec_fields.rj
                                         : dec_fields.rd)
                            : 5'b0;
assign ds_csr_we          = dec.csr_write && ds_no_flush_or_ex;
assign ds_result_from_csr = dec.csr;
	
// ID -> EX流水线总线。用struct字段赋值替代旧的手写拼包，避免再靠bit位号维护字段顺序。
// 字段含义和打包顺序统一放在mycpu_bus_types.svh。
assign ds_to_es_bus.invtlb        = ds_invtlb;
assign ds_to_es_bus.invtlb_op     = ds_invtlb_op;
assign ds_to_es_bus.invtlb_asid   = ds_invtlb_asid;
assign ds_to_es_bus.invtlb_vppn   = ds_invtlb_vppn;
assign ds_to_es_bus.idle          = inst_dec.idle;
assign ds_to_es_bus.tlbfill_index = {`TLB_IDX_W{1'b0}};
assign ds_to_es_bus.is_tlbfill    = inst_dec.tlbfill;
assign ds_to_es_bus.is_csr_rstat  = dec_ctrl.is_csr_rstat;
assign ds_to_es_bus.is_cnt_inst   = dec_ctrl.is_cnt_inst;
assign ds_to_es_bus.inst_ibar     = inst_dec.ibar;
assign ds_to_es_bus.is_unaligned  = ds_is_unaligned;
assign ds_to_es_bus.unalign_is_left = ds_unalign_is_left;
assign ds_to_es_bus.inst_sc_w     = inst_dec.sc_w;
assign ds_to_es_bus.inst_ll_w     = inst_dec.ll_w;
assign ds_to_es_bus.inst_cacop    = inst_dec.cacop;
assign ds_to_es_bus.cacop_code    = dec_fields.cacop_code;
assign ds_to_es_bus.vaddr_ex      = ds_fetch_trans_ex;

assign ds_to_es_bus.we_asid       = ds_we_asid;
assign ds_to_es_bus.is_tlbwr      = inst_dec.tlbwr;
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
assign ds_to_es_bus.csr_xchg      = dec_ctrl.csr_xchg;
assign ds_to_es_bus.csr_value     = ds_csr_out_rdata;
// CSR读写类指令写回GPR的是CSR旧值；CSR新值只用于写CSR本身。
assign ds_to_es_bus.result_from_csr = ds_result_from_csr;
assign ds_to_es_bus.csr_num       = ds_csr_num;
assign ds_to_es_bus.csr_we        = ds_csr_we;

assign ds_to_es_bus.mem_is_b      = ds_mem_is_b;
assign ds_to_es_bus.mem_is_h      = ds_mem_is_h;
assign ds_to_es_bus.mem_is_u      = ds_mem_is_u;
assign ds_to_es_bus.md_alu_op     = dec_ctrl.md_alu_op;
assign ds_to_es_bus.alu_op        = dec_ctrl.alu_op;
assign ds_to_es_bus.res_from_mem  = res_from_mem;
assign ds_to_es_bus.src1_is_pc    = dec_ctrl.src1_is_pc;
assign ds_to_es_bus.src2_is_imm   = dec_ctrl.src2_is_imm;
assign ds_to_es_bus.gr_we         = ds_rf_we;
assign ds_to_es_bus.mem_we        = mem_we;
assign ds_to_es_bus.dest          = dest;
assign ds_to_es_bus.imm           = ds_imm;
assign ds_to_es_bus.src1_value    = ds_src1_value;
assign ds_to_es_bus.src2_value    = ds_src2_value;
assign ds_to_es_bus.pc            = ds_pc;

//阻塞控制信号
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

endmodule
