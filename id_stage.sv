// 译码级：译码、读寄存器、前递、冒险判断和非对称双发配对。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module id_stage #                                                                                   // 定义 id_stage 模块。
(
    parameter TLBNUM = 32                                                                           // 定义本模块使用的常量或状态编码。
)(
    input  wire                        clk           ,                                              // 声明模块端口 clk。
    input  wire                        reset         ,                                              // 声明模块端口 reset。
    //allowin
    input  wire                        es_allowin    ,                                              // 声明模块端口 es_allowin。
    output wire                        ds_allowin    ,                                              // 声明模块端口 ds_allowin。
    //from fs
    input  wire                        fs_to_ds_valid,                                              // 声明模块端口 fs_to_ds_valid。
    input  wire fs_to_ds_bus_t         fs_to_ds_bus  ,                                              // 声明模块端口 fs_to_ds_bus_t、fs_to_ds_bus。
    input  wire                        fs_to_ds_slot1_valid,                                        // 声明模块端口 fs_to_ds_slot1_valid。
    input  wire fs_to_ds_bus_t         fs_to_ds_slot1_bus,                                          // 声明模块端口 fs_to_ds_bus_t、fs_to_ds_slot1_bus。
    output wire                        ds_pop_two    ,                                              // 声明模块端口 ds_pop_two。
    //to es
    output wire                        ds_to_es_valid,                                              // 声明模块端口 ds_to_es_valid。
    output wire ds_to_es_bus_t         ds_to_es_bus  ,                                              // 声明模块端口 ds_to_es_bus_t、ds_to_es_bus。
    // GPR读口：寄存器堆在core顶层例化，ID只给读地址并接收读数据。
    output wire[4 :0]                   rf_raddr1     ,                                             // 声明模块端口 rf_raddr1。
    input  wire[31:0]                   rf_rdata1     ,                                             // 声明模块端口 rf_rdata1。
    output wire[4 :0]                   rf_raddr2     ,                                             // 声明模块端口 rf_raddr2。
    input  wire[31:0]                   rf_rdata2     ,                                             // 声明模块端口 rf_rdata2。
    output wire[4 :0]                   rf_raddr3     ,                                             // 声明模块端口 rf_raddr3。
    input  wire[31:0]                   rf_rdata3     ,                                             // 声明模块端口 rf_rdata3。
    output wire[4 :0]                   rf_raddr4     ,                                             // 声明模块端口 rf_raddr4。
    input  wire[31:0]                   rf_rdata4     ,                                             // 声明模块端口 rf_rdata4。
    //冲突
    input  wire[4 :0]                   es_to_ds_dest ,                                             // 声明模块端口 es_to_ds_dest。
    input  wire[4 :0]                   ms_to_ds_dest ,                                             // 声明模块端口 ms_to_ds_dest。
    input  wire[4 :0]                   ws_to_ds_dest ,                                             // 声明模块端口 ws_to_ds_dest。
    input  wire[31:0]                   es_to_ds_value,                                             // 声明模块端口 es_to_ds_value。
    input  wire[31:0]                   ms_to_ds_value,                                             // 声明模块端口 ms_to_ds_value。
    input  wire[31:0]                   ws_to_ds_value,                                             // 声明模块端口 ws_to_ds_value。
	input  wire                         es_slot1_rf_we,                                             // 声明模块端口 es_slot1_rf_we。
	input  wire[4 :0]                   es_slot1_rf_waddr,                                          // 声明模块端口 es_slot1_rf_waddr。
	input  wire[31:0]                   es_slot1_rf_wdata,                                          // 声明模块端口 es_slot1_rf_wdata。
	input  wire                         ms_slot1_rf_we,                                             // 声明模块端口 ms_slot1_rf_we。
	input  wire[4 :0]                   ms_slot1_rf_waddr,                                          // 声明模块端口 ms_slot1_rf_waddr。
	input  wire[31:0]                   ms_slot1_rf_wdata,                                          // 声明模块端口 ms_slot1_rf_wdata。
	input  wire                         ws_slot1_rf_we,                                             // 声明模块端口 ws_slot1_rf_we。
	input  wire[4 :0]                   ws_slot1_rf_waddr,                                          // 声明模块端口 ws_slot1_rf_waddr。
	input  wire[31:0]                   ws_slot1_rf_wdata,                                          // 声明模块端口 ws_slot1_rf_wdata。
	input  wire                         mem_data      , // EX级指令结果来自load，数据要到MEM/cache后才可前递
    input  wire                         ms_ld_valid   ,                                             // 声明模块端口 ms_ld_valid。
    //ex
    input  wire                         wb_redirect_req         ,                                   // 声明模块端口 wb_redirect_req。
    input  wire                         ws_idle_op    ,                                             // 声明模块端口 ws_idle_op。
    input  wire                         es_is_ex      ,                                             // 声明模块端口 es_is_ex。
    input  wire                         ms_is_ex      ,                                             // 声明模块端口 ms_is_ex。
    input  wire                         has_int       ,                                             // 声明模块端口 has_int。
    //cnt
    input  wire[31:0]                   cntid         ,                                             // 声明模块端口 cntid。
    input  wire[31:0]                   cntvl         ,                                             // 声明模块端口 cntvl。
    input  wire[31:0]                   cntvh         ,                                             // 声明模块端口 cntvh。
    // csr读取接口
    output wire[15:0]                   ds_csr_num   ,                                              // 声明模块端口 ds_csr_num。
    input  wire[31:0]                   ds_csr_out_rdata,                                           // 声明模块端口 ds_csr_out_rdata。
    // CSR寄存器堆在core顶层统一实例化；ID负责给出读地址并接收读数据。
    // 下面几组写回信息只用于ID做CSR RAW冒险判断，避免读到前面流水级尚未提交的旧CSR值。
    input  wire                         es_csr_we     ,                                             // 声明模块端口 es_csr_we。
    input  wire[15:0]                   es_csr_wnum   ,                                             // 声明模块端口 es_csr_wnum。
    input  wire                         ms_csr_we     ,                                             // 声明模块端口 ms_csr_we。
    input  wire[15:0]                   ms_csr_wnum   ,                                             // 声明模块端口 ms_csr_wnum。
    input  wire                         ws_csr_we     ,                                             // 声明模块端口 ws_csr_we。
    input  wire[15:0]                   ws_csr_wnum   ,                                             // 声明模块端口 ws_csr_wnum。
`ifndef MYCPU_DISABLE_TLB_MMU
    // TLB管理指令会直接使用这些TLB相关CSR的当前值。
    // csr_asid来自CSR.ASID，低10位是TLBSRCH查询使用的ASID。
    input  wire[31:0]                   csr_asid      ,                                             // 声明模块端口 csr_asid。
    input  wire[31:0]                   csr_tlbehi    ,                                             // 声明模块端口 csr_tlbehi。
    input  wire[31:0]                   csr_tlbidx    ,                                             // 声明模块端口 csr_tlbidx。
    input  wire                         wb_we_tlbidx  ,                                             // 声明模块端口 wb_we_tlbidx。
    input  wire                         wb_we_tlbehi  ,                                             // 声明模块端口 wb_we_tlbehi。
    input  wire                         wb_we_tlbelo0 ,                                             // 声明模块端口 wb_we_tlbelo0。
    input  wire                         wb_we_tlbelo1 ,                                             // 声明模块端口 wb_we_tlbelo1。
    input  wire                         wb_we_asid    ,                                             // 声明模块端口 wb_we_asid。
    // TLB search port 1：ID只给TLBSRCH发查询key，命中结果写回CSR.TLBIDX。
    // INVTLB提交时走WB独立失效端口，不再占用这个组合search端口。
    output wire[  18:0] s1_vppn         ,                                                           // 声明模块端口 s1_vppn。
    output wire[   9:0] s1_asid         ,                                                           // 声明模块端口 s1_asid。
    input  wire         s1_found        ,                                                           // 声明模块端口 s1_found。
    input  wire[$clog2(TLBNUM) -1:0] s1_index,                                                      // 声明模块端口 s1_index。
    // TLB read port：TLBRD按r_index读取整项，ID整理后带到WB写回TLB相关CSR。
    input  wire         tlbrd_entry_valid,                                                          // 声明模块端口 tlbrd_entry_valid。
    input  wire[  18:0] r_vppn  ,                                                                   // 声明模块端口 r_vppn。
    input  wire[   5:0] r_ps    ,                                                                   // 声明模块端口 r_ps。
    input  wire[   9:0] r_asid  ,                                                                   // 声明模块端口 r_asid。
    input  wire         r_g     ,                                                                   // 声明模块端口 r_g。
    input  wire[  19:0] r_ppn0  ,                                                                   // 声明模块端口 r_ppn0。
    input  wire[   1:0] r_plv0  ,                                                                   // 声明模块端口 r_plv0。
    input  wire[   1:0] r_mat0  ,                                                                   // 声明模块端口 r_mat0。
    input  wire         r_d0    ,                                                                   // 声明模块端口 r_d0。
    input  wire         r_v0    ,                                                                   // 声明模块端口 r_v0。
    input  wire[  19:0] r_ppn1  ,                                                                   // 声明模块端口 r_ppn1。
    input  wire[   1:0] r_plv1  ,                                                                   // 声明模块端口 r_plv1。
    input  wire[   1:0] r_mat1  ,                                                                   // 声明模块端口 r_mat1。
    input  wire         r_d1    ,                                                                   // 声明模块端口 r_d1。
    input  wire         r_v1    ,                                                                   // 声明模块端口 r_v1。
    output wire[$clog2(TLBNUM) -1:0] r_index,                                                       // 声明模块端口 r_index。
    // WB提交侧的TLB副作用和写索引，用于ID判断后续TLB管理指令是否需要等待。
    input  wire         wb_tlb_side_effect,                                                         // 声明模块端口 wb_tlb_side_effect。
    // EX/MEM中尚未提交的TLB管理指令，用于ID阶段串行化TLB副作用。
    input  wire         es_has_tlb_op,                                                              // 声明模块端口 es_has_tlb_op。
    input  wire         ms_has_tlb_op,                                                              // 声明模块端口 ms_has_tlb_op。
`endif
    // 当前特权级：ID用来判断特权指令权限；完整地址翻译状态在IF/EX使用。
    input  wire [ 1:0]  crmd_plv,                                                                   // 声明模块端口 crmd_plv。
    // 地址翻译状态改变引发的前端refetch，也需要清掉ID级年轻指令
    input  wire         addr_trans_refetch_req    ,                                                 // 声明模块端口 addr_trans_refetch_req。
    // EX级最终确认分支跳转时，冲掉ID级按旧PC取到的年轻指令
    input  wire         es_br_flush                                                                 // 声明模块端口 es_br_flush。
);

reg         ds_valid   ;                                                                            // 声明内部信号 ds_valid。
wire        ds_ready_go;                                                                            // 声明内部信号 ds_ready_go。
wire        ds_flush_req;       // 更老流水级/前端要求冲刷ID：本拍不能再向EX发出年轻指令

fs_to_ds_bus_t fs_to_ds_bus_r;                                                                      // 声明内部信号 fs_to_ds_bus_t、fs_to_ds_bus_r。
slot1_issue_entry_t slot1_issue_entry;                                                              // 声明内部信号 slot1_issue_entry_t、slot1_issue_entry。
slot1_issue_entry_t slot1_ds_entry_r;                                                               // 声明内部信号 slot1_issue_entry_t、slot1_ds_entry_r。
// Keep the narrow occupancy/control bit independent from the wide slot1
// payload.  A single-issued replacement only clears this bit; the payload
// flops retain their value and therefore no longer see a wide clear-data mux
// on every ID replacement.
reg slot1_ds_valid_r;                                                                               // 声明内部信号 slot1_ds_valid_r。

wire slot1_forward_data_wait;                                                                       // 声明内部信号 slot1_forward_data_wait。

wire [31:0] ds_inst              = fs_to_ds_bus_r.inst;                                             // 声明内部信号 ds_inst、fs_to_ds_bus_r、inst。
wire [31:0] ds_pc                = fs_to_ds_bus_r.pc;                                               // 声明内部信号 ds_pc、fs_to_ds_bus_r、pc。
wire        ds_fetch_adef        = fs_to_ds_bus_r.error_faddr; // IF带来的取指地址错误ADEF：LA32R r1p04下为PC非4字节对齐
wire        ds_fetch_trans_ex    = fs_to_ds_bus_r.vaddr_ex;    // IF带来的取指地址翻译异常：TLBR/PIF/PPI
wire [ 5:0] ds_fetch_trans_ecode = fs_to_ds_bus_r.ecode;       // IF带来的取指翻译异常ecode
wire [31:0] ds_fetch_badv        = fs_to_ds_bus_r.badv;        // IF带来的异常虚地址，发生取指异常时写入CSR.BADV
wire        ds_fetch_ex;            // ID入口这条指令是否带IF级发现的取指异常

/*
ADEF = Address Error for Fetch        取指地址错
ADEM = Address Error for Memory       访存地址错；LA32R r1p04下本核不再生成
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

// 数据访存对齐/TLB类异常放到EX级处理，避免ID里形成
// rj_value -> 地址翻译 -> 异常 -> 阻塞/前递判断 -> rj_value 的组合环。
assign ds_fetch_ex       = ds_fetch_adef | ds_fetch_trans_ex;                                       // 组合生成 ds_fetch_ex。
decode_fields_t dec_fields; // 指令字段切片：rd/rj/rk/立即数/CSR号/CACOP码等
decode_inst_t   inst_dec;   // 当前指令是哪一种：one-hot译码结果
decode_ctrl_t   dec_ctrl;   // 译码直接给出的控制位：ALU op、立即数选择、CSR交换等
decode_info_t   dec;        // 按作用归类后的译码结果：ALU/访存/CSR/TLB/异常等

wire        res_from_mem;                                                                           // 声明内部信号 res_from_mem。
wire        dst_is_r1;                                                                              // 声明内部信号 dst_is_r1。
wire        dst_is_rj;                                                                              // 声明内部信号 dst_is_rj。
wire        ds_rf_we;                                                                               // 声明内部信号 ds_rf_we。
wire        mem_we;               // store/sc.w指令属性载荷；真正写SRAM在EX级再用es_valid/异常/LLbit门控
wire        src_reg_is_rd;                                                                          // 声明内部信号 src_reg_is_rd。
wire        pair_issue_fire;                                                                        // 声明内部信号 pair_issue_fire。
wire        pair_issue_legal;                                                                       // 声明内部信号 pair_issue_legal。
wire        ds_is_ex;                                                                               // 声明内部信号 ds_is_ex。
wire        ds_no_flush_or_ex;    // 当前ID指令及更老流水级都没有异常/冲刷，允许产生副作用

// 异常/ERTN控制：ID在这里决定本指令是否触发同步异常，或是否执行ERTN返回。
wire        error_inst;                                                                             // 声明内部信号 error_inst。
wire        inst_priv_err;                                                                          // 声明内部信号 inst_priv_err。
wire        ds_ex;                                                                                  // 声明内部信号 ds_ex。
wire        ds_ertn_flush;                                                                          // 声明内部信号 ds_ertn_flush。
wire [5:0]  ds_ecode;                                                                               // 声明内部信号 ds_ecode。

// CSR控制和CSR结果选择。
wire        ds_csr_we;            // 当前ID指令会写CSR，且没有更老异常/冲刷时置位
wire        ds_result_from_csr;   // CSRRD/CSRWR/CSRXCHG的GPR写回结果来自CSR旧值

// 送往EX的两个源操作数。rj/rkd_value已经处理过前递；这里再处理“强制为0/特殊结果”等选择。
wire [31:0] ds_src1_value;                                                                          // 声明内部信号 ds_src1_value。
wire [31:0] ds_src2_value;                                                                          // 声明内部信号 ds_src2_value。

// 访存宽度/符号属性，供EX发起数据SRAM请求、MEM做load结果扩展。
wire ds_mem_is_b; // 字节访存
wire ds_mem_is_h; // 半字访存
wire ds_mem_is_u; // load结果零扩展，而不是符号扩展

wire [4: 0] dest;                                                                                   // 声明内部信号 dest。
wire [31:0] rj_value;                                                                               // 声明内部信号 rj_value。
wire [31:0] rkd_value;                                                                              // 声明内部信号 rkd_value。
wire [31:0] ds_imm;                                                                                 // 声明内部信号 ds_imm。
wire [31:0] br_offs;                                                                                // 声明内部信号 br_offs。
wire [31:0] jirl_offs;                                                                              // 声明内部信号 jirl_offs。
wire        ds_br_is_cond;                                                                          // 声明内部信号 ds_br_is_cond。
wire        ds_br_is_call;                                                                          // 声明内部信号 ds_br_is_call。
wire        ds_br_is_return;                                                                        // 声明内部信号 ds_br_is_return。

wire        cacop_pa;                                                                               // 声明内部信号 cacop_pa。

wire        csr_read_after_write_stall;                                                             // 声明内部信号 csr_read_after_write_stall。
wire        csr_stall;                                                                              // 声明内部信号 csr_stall。
wire        tlb_stall;      // TLB管理指令串行化阻塞；具体逻辑集中在文件后部TLB裁剪边界
wire        csr_tlb_stall;  // 访问TLB相关CSR时等待旧TLB副作用提交；no-TLB构建固定为0
wire        error_inv_op;   // INVTLB的op编码非法；no-TLB构建固定为0
wire        csr_tlb_side_effect_pending; // 普通CSR访问TLB相关CSR时是否需要等旧TLB副作用

decode_unit u_decode(                                                                               // 实例化 decode_unit 子模块。
    .inst     (ds_inst   ),
    .fields   (dec_fields),
    .inst_dec (inst_dec  ),
    .ctrl     (dec_ctrl  ),
    .dec      (dec       )
);

assign ds_csr_num = dec_fields.csr_num;                                                             // 组合生成 ds_csr_num。
assign ds_flush_req = wb_redirect_req | addr_trans_refetch_req | ws_idle_op | es_br_flush;          // 组合生成 ds_flush_req。

// 立即数/分支偏移只依赖译码结果，先在这里生成，后面源操作数和分支信息直接使用。
//   ui5用于移位立即数，实际字段是inst[14:10]；ALU只看src2[4:0]，这里仍显式零扩展。
//   si12也覆盖sltui：指令名里的u表示无符号比较，不表示立即数零扩展。
assign ds_imm = dec_ctrl.src2_is_4 ? 32'h4                              :                           // 组合生成 ds_imm。
                dec_ctrl.need_si20 ? {dec_fields.i20[19:0], 12'b0}      :
                dec_ctrl.need_si14 ? {{16{ds_inst[23]}}, ds_inst[23:10], 2'b0} :
                dec_ctrl.need_ui12 ? {20'b0, dec_fields.i12[11:0]}      :
                dec_ctrl.need_ui5  ? {27'b0, dec_fields.i12[4:0]}       :
              /* si12 */           {{20{dec_fields.i12[11]}}, dec_fields.i12[11:0]};

assign br_offs   = dec_ctrl.need_si26 ? {{ 4{dec_fields.i26[25]}}, dec_fields.i26[25:0], 2'b0}      // 组合生成 br_offs。
                                      : {{14{dec_fields.i16[15]}}, dec_fields.i16[15:0], 2'b0};
assign jirl_offs = {{14{dec_fields.i16[15]}}, dec_fields.i16[15:0], 2'b0};                          // 组合生成 jirl_offs。
assign ds_br_is_cond   = dec.branch_cmp;                                                            // 组合生成 ds_br_is_cond。
assign ds_br_is_call   = inst_dec.bl | (inst_dec.jirl && (dec_fields.rd == 5'd1));                  // 组合生成 ds_br_is_call。
assign ds_br_is_return = inst_dec.jirl && (dec_fields.rd == 5'd0)                                   // 组合生成 ds_br_is_return。
                       && (dec_fields.rj == 5'd1) && (jirl_offs == 32'b0);

// 后续前递、阻塞、访存和写回控制都会用到的基本译码属性。
assign src_reg_is_rd = dec.rd_source;                                                               // 组合生成 src_reg_is_rd。
assign res_from_mem  = dec.load;                                                                    // 组合生成 res_from_mem。
assign mem_we        = dec.store;                                                                   // 组合生成 mem_we。
assign cacop_pa      = inst_dec.cacop && (dec_fields.cacop_code[4:3] == 2'b10);                     // 组合生成 cacop_pa。
assign dst_is_r1     = inst_dec.bl;                                                                 // 组合生成 dst_is_r1。
assign dst_is_rj     = inst_dec.rdcntid;                                                            // 组合生成 dst_is_rj。
assign ds_mem_is_b   = inst_dec.ld_b | inst_dec.ld_bu | inst_dec.st_b;                              // 组合生成 ds_mem_is_b。
assign ds_mem_is_h   = inst_dec.ld_h | inst_dec.ld_hu | inst_dec.st_h;                              // 组合生成 ds_mem_is_h。
assign ds_mem_is_u   = inst_dec.ld_bu | inst_dec.ld_hu;                                             // 组合生成 ds_mem_is_u。

// GPR读地址先由译码字段给出；读出的值再进入下面的前递选择。
assign rf_raddr1 = dec_fields.rj;                                                                   // 组合生成 rf_raddr1。
assign rf_raddr2 = src_reg_is_rd ? dec_fields.rd : dec_fields.rk;                                   // 组合生成 rf_raddr2。

// 数据相关判断。
// 操作数前递和冒险阻塞分开算：
//   * src_uses_*_value只由译码决定，用来并行形成rj_value/rkd_value。
//   * 冒险阻塞复用前递命中结果，再叠加异常/中断抑制，只用于制造load-use/EX-forward stall。
// 这样取指异常/中断不会串进前递选择，再从rj_value/rkd_value扇出到TLB/CPUCFG/EX bus。
// 不能反过来只用src_uses_*_value组成dec.valid_inst：syscall/ertn/idle等合法指令不读源寄存器。
wire suppress_src_hazard_check = has_int | ds_fetch_ex;                                             // 声明内部信号 suppress_src_hazard_check、has_int、ds_fetch_ex。
wire src_uses_rj_value = dec.alu_reg | dec.alu_imm_rj                                               // 声明内部信号 alu_reg、dec、alu_imm_rj。
                       | dec.mem | dec.cache
                       | dec.branch_cmp | inst_dec.jirl
                       | inst_dec.csrxchg | inst_dec.invtlb;
wire src_uses_rk_value = dec.alu_reg | inst_dec.invtlb;                                             // 声明内部信号 alu_reg、inst_dec、invtlb。
wire src_uses_rd_value = dec.rd_source;                                                             // 声明内部信号 src_uses_rd_value、dec、rd_source。

wire rj_forward_from_es_slot1 = es_slot1_rf_we && (dec_fields.rj != 5'd0)                           // 声明内部信号 dec_fields、rj、d0。
                              && src_uses_rj_value && (dec_fields.rj == es_slot1_rf_waddr);
wire rk_forward_from_es_slot1 = es_slot1_rf_we && (dec_fields.rk != 5'd0)                           // 声明内部信号 dec_fields、rk、d0。
                              && src_uses_rk_value && (dec_fields.rk == es_slot1_rf_waddr);
wire rd_forward_from_es_slot1 = es_slot1_rf_we && (dec_fields.rd != 5'd0)                           // 声明内部信号 dec_fields、rd、d0。
                              && src_uses_rd_value && (dec_fields.rd == es_slot1_rf_waddr);
wire rj_forward_from_ms_slot1 = ms_slot1_rf_we && (dec_fields.rj != 5'd0)                           // 声明内部信号 dec_fields、rj、d0。
                              && src_uses_rj_value && (dec_fields.rj == ms_slot1_rf_waddr);
wire rk_forward_from_ms_slot1 = ms_slot1_rf_we && (dec_fields.rk != 5'd0)                           // 声明内部信号 dec_fields、rk、d0。
                              && src_uses_rk_value && (dec_fields.rk == ms_slot1_rf_waddr);
wire rd_forward_from_ms_slot1 = ms_slot1_rf_we && (dec_fields.rd != 5'd0)                           // 声明内部信号 dec_fields、rd、d0。
                              && src_uses_rd_value && (dec_fields.rd == ms_slot1_rf_waddr);
wire rj_forward_from_ws_slot1 = ws_slot1_rf_we && (dec_fields.rj != 5'd0)                           // 声明内部信号 dec_fields、rj、d0。
                              && src_uses_rj_value && (dec_fields.rj == ws_slot1_rf_waddr);
wire rk_forward_from_ws_slot1 = ws_slot1_rf_we && (dec_fields.rk != 5'd0)                           // 声明内部信号 dec_fields、rk、d0。
                              && src_uses_rk_value && (dec_fields.rk == ws_slot1_rf_waddr);
wire rd_forward_from_ws_slot1 = ws_slot1_rf_we && (dec_fields.rd != 5'd0)                           // 声明内部信号 dec_fields、rd、d0。
                              && src_uses_rd_value && (dec_fields.rd == ws_slot1_rf_waddr);

wire rj_forward_match = (dec_fields.rj != 5'd0) & src_uses_rj_value                                 // 声明内部信号 rj、d0、src_uses_rj_value。
                      & ((dec_fields.rj == es_to_ds_dest) | (dec_fields.rj == ms_to_ds_dest) | (dec_fields.rj == ws_to_ds_dest));
wire rk_forward_match = (dec_fields.rk != 5'd0) & src_uses_rk_value                                 // 声明内部信号 rk、d0、src_uses_rk_value。
                      & ((dec_fields.rk == es_to_ds_dest) | (dec_fields.rk == ms_to_ds_dest) | (dec_fields.rk == ws_to_ds_dest));
wire rd_forward_match = (dec_fields.rd != 5'd0) & src_uses_rd_value                                 // 声明内部信号 rd、d0、src_uses_rd_value。
                      & ((dec_fields.rd == es_to_ds_dest) | (dec_fields.rd == ms_to_ds_dest) | (dec_fields.rd == ws_to_ds_dest));

// 前递命中条件：优先级是ES > MS > WS。
wire rj_forward_from_es = rj_forward_match & (dec_fields.rj == es_to_ds_dest);                      // 声明内部信号 dec_fields、rj、es_to_ds_dest。
wire rj_forward_from_ms = rj_forward_match & (dec_fields.rj == ms_to_ds_dest);                      // 声明内部信号 dec_fields、rj、ms_to_ds_dest。
wire rj_forward_from_ws = rj_forward_match & (dec_fields.rj == ws_to_ds_dest);                      // 声明内部信号 dec_fields、rj、ws_to_ds_dest。
wire rk_forward_from_es = rk_forward_match & (dec_fields.rk == es_to_ds_dest);                      // 声明内部信号 dec_fields、rk、es_to_ds_dest。
wire rk_forward_from_ms = rk_forward_match & (dec_fields.rk == ms_to_ds_dest);                      // 声明内部信号 dec_fields、rk、ms_to_ds_dest。
wire rk_forward_from_ws = rk_forward_match & (dec_fields.rk == ws_to_ds_dest);                      // 声明内部信号 dec_fields、rk、ws_to_ds_dest。
wire rd_forward_from_es = rd_forward_match & (dec_fields.rd == es_to_ds_dest);                      // 声明内部信号 dec_fields、rd、es_to_ds_dest。
wire rd_forward_from_ms = rd_forward_match & (dec_fields.rd == ms_to_ds_dest);                      // 声明内部信号 dec_fields、rd、ms_to_ds_dest。
wire rd_forward_from_ws = rd_forward_match & (dec_fields.rd == ws_to_ds_dest);                      // 声明内部信号 dec_fields、rd、ws_to_ds_dest。

wire rj_hazard_from_es = rj_forward_from_es & ~suppress_src_hazard_check;                           // 声明内部信号 rj_hazard_from_es、rj_forward_from_es、suppress_src_hazard_check。
wire rk_hazard_from_es = rk_forward_from_es & ~suppress_src_hazard_check;                           // 声明内部信号 rk_hazard_from_es、rk_forward_from_es、suppress_src_hazard_check。
wire rd_hazard_from_es = rd_forward_from_es & ~suppress_src_hazard_check;                           // 声明内部信号 rd_hazard_from_es、rd_forward_from_es、suppress_src_hazard_check。
wire rj_hazard_from_ms = rj_forward_from_ms & ~suppress_src_hazard_check;                           // 声明内部信号 rj_hazard_from_ms、rj_forward_from_ms、suppress_src_hazard_check。
wire rk_hazard_from_ms = rk_forward_from_ms & ~suppress_src_hazard_check;                           // 声明内部信号 rk_hazard_from_ms、rk_forward_from_ms、suppress_src_hazard_check。
wire rd_hazard_from_ms = rd_forward_from_ms & ~suppress_src_hazard_check;                           // 声明内部信号 rd_hazard_from_ms、rd_forward_from_ms、suppress_src_hazard_check。
wire id_has_es_hazard = rj_hazard_from_es | rk_hazard_from_es | rd_hazard_from_es;                  // 声明内部信号 rj_hazard_from_es、rk_hazard_from_es、rd_hazard_from_es。
wire id_has_ms_hazard = rj_hazard_from_ms | rk_hazard_from_ms | rd_hazard_from_ms;                  // 声明内部信号 rj_hazard_from_ms、rk_hazard_from_ms、rd_hazard_from_ms。

// rj的值选择：ES > MS > WS > 寄存器堆。
assign rj_value = rj_forward_from_es_slot1 ? es_slot1_rf_wdata :                                    // 组合生成 rj_value。
                  rj_forward_from_es ? es_to_ds_value :
                  rj_forward_from_ms_slot1 ? ms_slot1_rf_wdata :
                  rj_forward_from_ms ? ms_to_ds_value :
                  rj_forward_from_ws_slot1 ? ws_slot1_rf_wdata :
                  rj_forward_from_ws ? ws_to_ds_value :
                  rf_rdata1;

// rk/rd的值选择；两者都来自寄存器堆读口2，只是按指令格式解释成rk或rd。
wire [31:0] rk_raw_value = rk_forward_from_es_slot1 ? es_slot1_rf_wdata :                           // 声明内部信号 rk_raw_value、rk_forward_from_es_slot1、es_slot1_rf_wdata。
                           rk_forward_from_es ? es_to_ds_value :
                           rk_forward_from_ms_slot1 ? ms_slot1_rf_wdata :
                           rk_forward_from_ms ? ms_to_ds_value :
                           rk_forward_from_ws_slot1 ? ws_slot1_rf_wdata :
                           rk_forward_from_ws ? ws_to_ds_value :
                           rf_rdata2;
wire [31:0] rd_raw_value = rd_forward_from_es_slot1 ? es_slot1_rf_wdata :                           // 声明内部信号 rd_raw_value、rd_forward_from_es_slot1、es_slot1_rf_wdata。
                           rd_forward_from_es ? es_to_ds_value :
                           rd_forward_from_ms_slot1 ? ms_slot1_rf_wdata :
                           rd_forward_from_ms ? ms_to_ds_value :
                           rd_forward_from_ws_slot1 ? ws_slot1_rf_wdata :
                           rd_forward_from_ws ? ws_to_ds_value :
                           rf_rdata2;
	
assign rkd_value = src_reg_is_rd ? rd_raw_value : rk_raw_value;                                     // 组合生成 rkd_value。

assign ds_src1_value = dec_ctrl.src1_is_0   ? 32'b0 : rj_value;                                     // 组合生成 ds_src1_value。

// CPUCFG查询：rj_value选择要返回哪一个配置字。
wire [31:0] cpucfg_result;                                                                          // 声明内部信号 cpucfg_result。
assign cpucfg_result = (rj_value == 32'd1) ? 32'h00020203 :  // PABITS=32, VABITS=32, PAGING=1, GPR32=1
                       (rj_value == 32'd2) ? 32'h00000000 :  // No FP/vector
                       (rj_value == 32'd3) ? 32'h00000000 :
                       (rj_value == 32'd4) ? 32'h01F78A40 :  // CC_FREQ = 33MHz
                       (rj_value == 32'd5) ? 32'h00010001 :  // CC_MUL=1, CC_DIV=1
                       (rj_value == 32'h10) ? 32'h00000005 : // L1 I-cache + L1 D-cache, no L2/L3
                       (rj_value == 32'h11) ? 32'h04080001 : // L1 I$: 2 ways, 256 sets, 16-byte lines
                       (rj_value == 32'h12) ? 32'h04080001 : // L1 D$: 2 ways, 256 sets, 16-byte lines
                       32'h00000000;

assign ds_src2_value = inst_dec.cpucfg    ? cpucfg_result                                           // 组合生成 ds_src2_value。
                     : inst_dec.rdcntid   ? cntid
                     : inst_dec.rdcntvl_w ? cntvl
                     : inst_dec.rdcntvh_w ? cntvh
                     : dec_ctrl.src2_is_0   ? 32'b0 
                                      : rkd_value;

// INE只在没有取指异常时判断；如果取指已经ADEF/TLB异常，应优先上报取指异常。
// INVTLB主opcode合法但op字段非法时，也按INE上报。
assign error_inst = ~ds_fetch_ex && (~dec.valid_inst | error_inv_op);                               // 组合生成 error_inst。
	
// IPE：特权指令只能在PLV0执行。CACOP中code[4:3]==2'b10的Hit Invalidate允许PLV3执行，
// 其余CACOP按特权操作处理。|crmd_plv 等价于 crmd_plv != 2'b00。
wire inst_cacop_priv = inst_dec.cacop && (ds_inst[4:3] != 2'b10);                                   // 声明内部信号 cacop、ds_inst、b10。
assign inst_priv_err = (dec.privileged | inst_cacop_priv) && |crmd_plv;                             // 组合生成 inst_priv_err。

// ds_fetch_ex已经合并了取指ADEF和取指TLB/页权限异常，不需要再单独或ds_fetch_trans_ex。
assign ds_ex = (inst_dec.syscall | inst_dec.break_op | error_inst | inst_priv_err | has_int | ds_fetch_ex) // 组合生成 ds_ex。
            && ~ds_flush_req
            && ds_valid;
assign ds_ertn_flush = inst_dec.ertn && !inst_priv_err;                                             // 组合生成 ds_ertn_flush。
assign ds_is_ex = ds_ex | ds_ertn_flush;                                                            // 组合生成 ds_is_ex。
assign ds_no_flush_or_ex = ~ds_is_ex & ~ms_is_ex & ~es_is_ex                                        // 组合生成 ds_no_flush_or_ex。
                         & ~ds_flush_req;

// ecode只是异常编号载荷；是否真的作为异常提交，由ds_ex和后续流水级valid共同决定。
// has_int对应INT，ecode为0，因此没有单独出现在下面的选择链里。
assign ds_ecode = inst_dec.syscall  ? 6'h0b //SYS    0x0B
                : inst_dec.break_op ? 6'h0c //BREAK  0x0C
                : inst_priv_err     ? 6'h0e //IPE    0x0E
                : ds_fetch_adef     ? 6'h08 //ADEF   0x08
                : error_inst        ? 6'h0d //INE    0x0D
                : ds_fetch_trans_ex ? ds_fetch_trans_ecode
                                    : 6'h00;//INT    0x00

wire        stall_csr_va;  // 等待CRMD/DMW更新；访存虚地址翻译不能使用旧地址翻译状态
wire        re_csr_va;     // 当前指令会做数据地址翻译，需要CRMD/DMW状态稳定

// 这里的inst_valid是“ID级当前指令还会参与冒险/副作用判断”的流水线有效性；
// 指令编码是否合法由decode_unit输出的dec.valid_inst表示，二者不是同一层含义。
wire        inst_valid;                                                                             // 声明内部信号 inst_valid。
assign inst_valid = ds_valid & ds_no_flush_or_ex;                                                   // 组合生成 inst_valid。

wire csr_same_num_write_pending = ((ds_csr_num == es_csr_wnum) & es_csr_we)                         // 声明内部信号 ds_csr_num、es_csr_wnum、es_csr_we。
                                | ((ds_csr_num == ms_csr_wnum) & ms_csr_we)
                                | ((ds_csr_num == ws_csr_wnum) & ws_csr_we);
// IF 在命中返回同拍续发时，ID 会在 CSR 写还停留在 EX/MEM/WB 时就看到后续指令。
// CSR 写的架构效果要到 WB 才可见，而受影响的不只是CSR读，还包括rdtimel/rdtimeh、
// rdcnt*、中断检测和计时器状态；这里采用最保守但可证明正确的策略：任何在途CSR写
// 提交前都暂停ID中的后续指令。
wire csr_any_write_pending = es_csr_we | ms_csr_we | ws_csr_we;                                     // 在途CSR写通用停顿。
// TICLR本身不是ESTAT，但向TICLR写1会清除ESTAT.IS[11]。把这两个CSR视作RAW别名，
// 防止后续csrrd/csrxchg在TICLR真正提交前读到旧中断位。
wire csr_estat_after_ticlr_stall = (ds_csr_num == 16'h0005)                                         // ESTAT读取等待TICLR提交。
                                 && (((es_csr_wnum == 16'h0044) && es_csr_we)
                                  || ((ms_csr_wnum == 16'h0044) && ms_csr_we)
                                  || ((ws_csr_wnum == 16'h0044) && ws_csr_we));
// 更快的IF可能在中断相关CSR写还没到WB时就把下一条指令送进ID；has_int组合前递
// 只覆盖WB写。为避免中断在自循环中晚识别或漏识别，这些CSR写未提交前暂停ID。
wire csr_interrupt_write_pending =
       (es_csr_we && ((es_csr_wnum == 16'h0000) || (es_csr_wnum == 16'h0004)
                    || (es_csr_wnum == 16'h0005) || (es_csr_wnum == 16'h0040)
                    || (es_csr_wnum == 16'h0041) || (es_csr_wnum == 16'h0042)
                    || (es_csr_wnum == 16'h0044)))
     || (ms_csr_we && ((ms_csr_wnum == 16'h0000) || (ms_csr_wnum == 16'h0004)
                    || (ms_csr_wnum == 16'h0005) || (ms_csr_wnum == 16'h0040)
                    || (ms_csr_wnum == 16'h0041) || (ms_csr_wnum == 16'h0042)
                    || (ms_csr_wnum == 16'h0044)))
     || (ws_csr_we && ((ws_csr_wnum == 16'h0000) || (ws_csr_wnum == 16'h0004)
                    || (ws_csr_wnum == 16'h0005) || (ws_csr_wnum == 16'h0040)
                    || (ws_csr_wnum == 16'h0041) || (ws_csr_wnum == 16'h0042)
                    || (ws_csr_wnum == 16'h0044)));                                                 // CRMD/EAR/ESTAT/TID/TCFG/TVAL/TICLR。
wire csr_pgd_dependency_pending = (ds_csr_num == 16'h1b)                                            // 声明内部信号 csr_pgd_dependency_pending、ds_csr_num、h1b。
                                & (((es_csr_wnum == 16'h07 | es_csr_wnum == 16'h19 | es_csr_wnum == 16'h1a) & es_csr_we)
                                 | ((ms_csr_wnum == 16'h07 | ms_csr_wnum == 16'h19 | ms_csr_wnum == 16'h1a) & ms_csr_we)
                                 | ((ws_csr_wnum == 16'h07 | ws_csr_wnum == 16'h19 | ws_csr_wnum == 16'h1a) & ws_csr_we));
// 普通CSR读/写/交换都在ID读CSR旧值；如果前面流水级还没提交相关CSR更新，就必须停住。
// TLB管理指令还会通过专用通道写TLB相关CSR，访问TLBIDX/TLBEHI/TLBELO/ASID时也要等待。
// CSR.PGD不是独立寄存器，而是由BADV[31]在PGDL/PGDH间选择；前面写BADV/PGDL/PGDH时读PGD也要等待。
assign csr_read_after_write_stall = inst_valid && (csr_same_num_write_pending                       // 组合生成 csr_read_after_write_stall。
                                                 || csr_estat_after_ticlr_stall
                                                 || csr_interrupt_write_pending
                                                 || csr_any_write_pending
                                                 | csr_tlb_side_effect_pending
                                                 | csr_pgd_dependency_pending);
assign csr_stall     = csr_read_after_write_stall || csr_tlb_stall || stall_csr_va;                 // 组合生成 csr_stall。

assign re_csr_va  = inst_valid && (res_from_mem | mem_we | cacop_pa);                               // 组合生成 re_csr_va。

assign stall_csr_va  = (es_csr_we & ((es_csr_wnum == 16'h00 )                                       // 组合生成 stall_csr_va。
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
// 已经发生异常/重取/IDLE提交时，当前ID指令会被冲掉，不再额外制造普通数据冒险stall。
wire load_use_data_wait = ~(wb_redirect_req | addr_trans_refetch_req | ws_idle_op)                  // 声明内部信号 wb_redirect_req、addr_trans_refetch_req、ws_idle_op。
                        && (mem_data & id_has_es_hazard || id_has_ms_hazard & ~ms_ld_valid);

// 访存/Cache操作的EX前递时序保护：这是板级时序加固。
// load/store/CACOP会用rj作为地址基址；若rj来自EX同拍前递，会形成
//   EX结果 -> ID前递mux -> rj_value -> 地址相关控制
// 的长组合路径。这里主动等一拍，让结果先进入MS级寄存后再前递。
// store类还可能用rd字段作为写入数据；如果store data来自EX，也同样等一拍。
wire mem_addr_or_store_data_wait_ex_forward = ~(wb_redirect_req | addr_trans_refetch_req | ws_idle_op) // 声明内部信号 wb_redirect_req、addr_trans_refetch_req、ws_idle_op。
                                           && (((res_from_mem | mem_we | dec.cache) && rj_hazard_from_es)
                                            || (mem_we && src_reg_is_rd && rd_hazard_from_es));
assign ds_ready_go = ~load_use_data_wait & ~mem_addr_or_store_data_wait_ex_forward                  // 组合生成 ds_ready_go。
                   & ~slot1_forward_data_wait
                   & ~tlb_stall & ~csr_stall;


// Conservative dual-issue selection at the Fetch Queue -> ID boundary.
// It observes the actual FQ head/head+1 candidates and only pops both when the
// slot1 simple-ALU legality checks below all pass.
wire pair_accept = fs_to_ds_valid && ds_allowin && !ds_flush_req;                                   // 声明内部信号 fs_to_ds_valid、ds_allowin、ds_flush_req。
wire pair_event  = pair_accept && fs_to_ds_slot1_valid;                                             // 声明内部信号 pair_event、pair_accept、fs_to_ds_slot1_valid。

decode_fields_t pair_slot0_fields;                                                                  // 声明内部信号 decode_fields_t、pair_slot0_fields。
decode_inst_t   pair_slot0_inst_dec;                                                                // 声明内部信号 decode_inst_t、pair_slot0_inst_dec。
decode_ctrl_t   pair_slot0_ctrl;                                                                    // 声明内部信号 decode_ctrl_t、pair_slot0_ctrl。
decode_info_t   pair_slot0_dec;                                                                     // 声明内部信号 decode_info_t、pair_slot0_dec。
decode_fields_t pair_slot1_fields;                                                                  // 声明内部信号 decode_fields_t、pair_slot1_fields。
decode_inst_t   pair_slot1_inst_dec;                                                                // 声明内部信号 decode_inst_t、pair_slot1_inst_dec。
decode_ctrl_t   pair_slot1_ctrl;                                                                    // 声明内部信号 decode_ctrl_t、pair_slot1_ctrl。
decode_info_t   pair_slot1_dec;                                                                     // 声明内部信号 decode_info_t、pair_slot1_dec。

decode_unit u_pair_slot0_decode(                                                                    // 实例化 decode_unit 子模块。
    .inst     (fs_to_ds_bus.inst),
    .fields   (pair_slot0_fields),
    .inst_dec (pair_slot0_inst_dec),
    .ctrl     (pair_slot0_ctrl),
    .dec      (pair_slot0_dec)
);

decode_unit u_pair_slot1_decode(                                                                    // 实例化 decode_unit 子模块。
    .inst     (fs_to_ds_slot1_bus.inst),
    .fields   (pair_slot1_fields),
    .inst_dec (pair_slot1_inst_dec),
    .ctrl     (pair_slot1_ctrl),
    .dec      (pair_slot1_dec)
);

wire pair_slot0_fetch_ex = fs_to_ds_bus.error_faddr | fs_to_ds_bus.vaddr_ex;                        // 声明内部信号 error_faddr、fs_to_ds_bus、vaddr_ex。
wire pair_slot1_fetch_ex = fs_to_ds_slot1_bus.error_faddr | fs_to_ds_slot1_bus.vaddr_ex;            // 声明内部信号 error_faddr、fs_to_ds_slot1_bus、vaddr_ex。
wire pair_pc_sequential  = (fs_to_ds_slot1_bus.pc == (fs_to_ds_bus.pc + 32'h4));                    // 声明内部信号 fs_to_ds_bus、pc、h4。

wire pair_slot0_muldiv = pair_slot0_inst_dec.mul_w | pair_slot0_inst_dec.mulh_w                     // 声明内部信号 mul_w、pair_slot0_inst_dec、mulh_w。
                       | pair_slot0_inst_dec.mulh_wu | pair_slot0_inst_dec.div_w
                       | pair_slot0_inst_dec.mod_w | pair_slot0_inst_dec.div_wu
                       | pair_slot0_inst_dec.mod_wu;
wire pair_slot1_muldiv = pair_slot1_inst_dec.mul_w | pair_slot1_inst_dec.mulh_w                     // 声明内部信号 mul_w、pair_slot1_inst_dec、mulh_w。
                       | pair_slot1_inst_dec.mulh_wu | pair_slot1_inst_dec.div_w
                       | pair_slot1_inst_dec.mod_w | pair_slot1_inst_dec.div_wu
                       | pair_slot1_inst_dec.mod_wu;

wire pair_slot0_simple_alu = pair_slot0_dec.alu && !pair_slot0_muldiv                               // 声明内部信号 pair_slot0_dec、alu、pair_slot0_muldiv。
                           && !pair_slot0_dec.counter && !pair_slot0_inst_dec.cpucfg
                           && pair_slot0_dec.valid_inst;
wire pair_slot1_simple_alu = pair_slot1_dec.alu && !pair_slot1_muldiv                               // 声明内部信号 pair_slot1_dec、alu、pair_slot1_muldiv。
                           && !pair_slot1_dec.counter && !pair_slot1_inst_dec.cpucfg
                           && pair_slot1_dec.valid_inst;

wire pair_slot0_exception_like = pair_slot0_dec.exception | pair_slot0_inst_dec.idle                // 声明内部信号 exception、pair_slot0_inst_dec、idle。
                               | !pair_slot0_dec.valid_inst | pair_slot0_fetch_ex;
wire pair_slot1_exception_like = pair_slot1_dec.exception | pair_slot1_inst_dec.idle                // 声明内部信号 exception、pair_slot1_inst_dec、idle。
                               | !pair_slot1_dec.valid_inst | pair_slot1_fetch_ex;
wire pair_slot0_can_head = pair_slot0_dec.valid_inst                                                // 声明内部信号 pair_slot0_can_head、pair_slot0_dec、valid_inst。
                         && !pair_slot0_exception_like
                         && !fs_to_ds_bus.br_pred_taken;
wire pair_slot0_csr_tlb = pair_slot0_dec.csr | pair_slot0_dec.tlb                                   // 声明内部信号 csr、pair_slot0_dec、tlb。
                        | pair_slot0_dec.cache | pair_slot0_dec.barrier;
wire pair_slot1_csr_tlb = pair_slot1_dec.csr | pair_slot1_dec.tlb                                   // 声明内部信号 csr、pair_slot1_dec、tlb。
                        | pair_slot1_dec.cache | pair_slot1_dec.barrier;
// Serializing slot0 instructions keep their full single-issue behavior.  Do
// not attach a younger slot1 until their refetch/side-effect kill semantics
// are explicitly represented in the slot1 metadata.
wire pair_slot0_serializing = pair_slot0_csr_tlb | pair_slot0_inst_dec.ertn;                        // 声明内部信号 pair_slot0_csr_tlb、pair_slot0_inst_dec、ertn。
wire pair_serializing = pair_slot0_serializing | pair_slot1_csr_tlb;                                // 声明内部信号 pair_serializing、pair_slot0_serializing、pair_slot1_csr_tlb。

wire pair_slot0_gr_we = !pair_slot0_dec.store_no_result                                             // 声明内部信号 pair_slot0_gr_we、pair_slot0_dec、store_no_result。
                      && !(pair_slot0_inst_dec.b | pair_slot0_dec.branch_cmp)
                      && !(pair_slot0_inst_dec.syscall | pair_slot0_inst_dec.break_op
                         | pair_slot0_inst_dec.ertn | pair_slot0_inst_dec.idle
                         | !pair_slot0_dec.valid_inst | pair_slot0_fetch_ex)
                      && !(pair_slot0_dec.tlb | pair_slot0_inst_dec.cacop
                         | pair_slot0_dec.barrier | pair_slot0_inst_dec.preld);
wire pair_slot1_gr_we = !pair_slot1_dec.store_no_result                                             // 声明内部信号 pair_slot1_gr_we、pair_slot1_dec、store_no_result。
                      && !(pair_slot1_inst_dec.b | pair_slot1_dec.branch_cmp)
                      && !(pair_slot1_inst_dec.syscall | pair_slot1_inst_dec.break_op
                         | pair_slot1_inst_dec.ertn | pair_slot1_inst_dec.idle
                         | !pair_slot1_dec.valid_inst | pair_slot1_fetch_ex)
                      && !(pair_slot1_dec.tlb | pair_slot1_inst_dec.cacop
                         | pair_slot1_dec.barrier | pair_slot1_inst_dec.preld);

wire [4:0] pair_slot0_dest = pair_slot0_inst_dec.bl ? 5'd1                                          // 声明内部信号 pair_slot0_inst_dec、bl、d1。
                           : pair_slot0_gr_we ? (pair_slot0_inst_dec.rdcntid
                                                ? pair_slot0_fields.rj
                                                : pair_slot0_fields.rd)
                                               : 5'd0;
wire [4:0] pair_slot1_dest = pair_slot1_inst_dec.bl ? 5'd1                                          // 声明内部信号 pair_slot1_inst_dec、bl、d1。
                           : pair_slot1_gr_we ? (pair_slot1_inst_dec.rdcntid
                                                ? pair_slot1_fields.rj
                                                : pair_slot1_fields.rd)
                                               : 5'd0;

wire pair_slot1_uses_rj = pair_slot1_dec.alu_reg | pair_slot1_dec.alu_imm_rj                        // 声明内部信号 alu_reg、pair_slot1_dec、alu_imm_rj。
                        | pair_slot1_dec.mem | pair_slot1_dec.cache
                        | pair_slot1_dec.branch_cmp | pair_slot1_inst_dec.jirl
                        | pair_slot1_inst_dec.csrxchg | pair_slot1_inst_dec.invtlb;
wire pair_slot1_uses_rk = pair_slot1_dec.alu_reg | pair_slot1_inst_dec.invtlb;                      // 声明内部信号 alu_reg、pair_slot1_inst_dec、invtlb。
wire pair_slot1_uses_rd = pair_slot1_dec.rd_source;                                                 // 声明内部信号 pair_slot1_uses_rd、pair_slot1_dec、rd_source。

// 第二条指令驻留ID时，读口3/4跟随其源寄存器地址，供下一拍前递选择使用。
assign rf_raddr3 = slot1_ds_valid_r                                                                 // 组合生成 rf_raddr3。
                 ? slot1_ds_entry_r.src1_raddr : pair_slot1_fields.rj;
assign rf_raddr4 = slot1_ds_valid_r                                                                 // 组合生成 rf_raddr4。
                 ? slot1_ds_entry_r.src2_raddr
                 : (pair_slot1_uses_rd ? pair_slot1_fields.rd : pair_slot1_fields.rk);

// pair_issue_legal is evaluated while the current DS packet may leave for EX
// on the same edge.  Its resident slot1 is not visible through the EX slot1
// forwarding inputs yet, so include it explicitly in the next pair's RAW test.
wire ds_slot1_rf_we = slot1_ds_valid_r && slot1_ds_entry_r.rf_we;                                   // 声明内部信号 slot1_ds_valid_r、slot1_ds_entry_r、rf_we。
wire slot1_rj_inflight_hazard = pair_slot1_uses_rj && (pair_slot1_fields.rj != 5'd0)                // 声明内部信号 pair_slot1_fields、rj、d0。
                              && ((pair_slot1_fields.rj == es_to_ds_dest)
                               || (pair_slot1_fields.rj == ms_to_ds_dest)
                               || (pair_slot1_fields.rj == ws_to_ds_dest)
                               || (ds_slot1_rf_we && (pair_slot1_fields.rj == slot1_ds_entry_r.rf_waddr))
                               || (es_slot1_rf_we && (pair_slot1_fields.rj == es_slot1_rf_waddr))
                               || (ms_slot1_rf_we && (pair_slot1_fields.rj == ms_slot1_rf_waddr))
                               || (ws_slot1_rf_we && (pair_slot1_fields.rj == ws_slot1_rf_waddr))
                               || (ds_valid && ds_rf_we && (pair_slot1_fields.rj == dest)));
wire slot1_rk_inflight_hazard = pair_slot1_uses_rk && (pair_slot1_fields.rk != 5'd0)                // 声明内部信号 pair_slot1_fields、rk、d0。
                              && ((pair_slot1_fields.rk == es_to_ds_dest)
                               || (pair_slot1_fields.rk == ms_to_ds_dest)
                               || (pair_slot1_fields.rk == ws_to_ds_dest)
                               || (ds_slot1_rf_we && (pair_slot1_fields.rk == slot1_ds_entry_r.rf_waddr))
                               || (es_slot1_rf_we && (pair_slot1_fields.rk == es_slot1_rf_waddr))
                               || (ms_slot1_rf_we && (pair_slot1_fields.rk == ms_slot1_rf_waddr))
                               || (ws_slot1_rf_we && (pair_slot1_fields.rk == ws_slot1_rf_waddr))
                               || (ds_valid && ds_rf_we && (pair_slot1_fields.rk == dest)));
wire slot1_rd_inflight_hazard = pair_slot1_uses_rd && (pair_slot1_fields.rd != 5'd0)                // 声明内部信号 pair_slot1_fields、rd、d0。
                              && ((pair_slot1_fields.rd == es_to_ds_dest)
                               || (pair_slot1_fields.rd == ms_to_ds_dest)
                               || (pair_slot1_fields.rd == ws_to_ds_dest)
                               || (ds_slot1_rf_we && (pair_slot1_fields.rd == slot1_ds_entry_r.rf_waddr))
                               || (es_slot1_rf_we && (pair_slot1_fields.rd == es_slot1_rf_waddr))
                               || (ms_slot1_rf_we && (pair_slot1_fields.rd == ms_slot1_rf_waddr))
                               || (ws_slot1_rf_we && (pair_slot1_fields.rd == ws_slot1_rf_waddr))
                               || (ds_valid && ds_rf_we && (pair_slot1_fields.rd == dest)));
wire slot1_inflight_hazard = slot1_rj_inflight_hazard                                               // 声明内部信号 slot1_inflight_hazard、slot1_rj_inflight_hazard。
                           || slot1_rk_inflight_hazard
                           || slot1_rd_inflight_hazard;
// If the producer is the current ID slot0 load, accepting the new pair would
// make its independent slot0 wait for the younger slot1's load result.  Keep
// that case single-issued; all other tracked producers can be observed when
// the pair reaches its resident ID cycle without adding a new stall.
wire slot1_dep_on_current_ds_load = ds_valid && ds_rf_we && res_from_mem                            // 声明内部信号 ds_valid、ds_rf_we、res_from_mem。
                                  && (dest != 5'd0)
                                  && ((pair_slot1_uses_rj
                                     && (pair_slot1_fields.rj == dest))
                                   || (pair_slot1_uses_rk
                                     && (pair_slot1_fields.rk == dest))
                                   || (pair_slot1_uses_rd
                                     && (pair_slot1_fields.rd == dest)));
wire slot1_inflight_block = slot1_inflight_hazard                                                   // 声明内部信号 slot1_inflight_block、slot1_inflight_hazard。
                          && slot1_dep_on_current_ds_load;

wire pair_raw = pair_slot0_gr_we && (pair_slot0_dest != 5'd0)                                       // 声明内部信号 pair_slot0_gr_we、pair_slot0_dest、d0。
              && ((pair_slot1_uses_rj && (pair_slot1_fields.rj == pair_slot0_dest))
               || (pair_slot1_uses_rk && (pair_slot1_fields.rk == pair_slot0_dest))
               || (pair_slot1_uses_rd && (pair_slot1_fields.rd == pair_slot0_dest)));
wire pair_slot1_src1_from_slot0 = pair_slot0_gr_we && (pair_slot0_dest != 5'd0)                     // 声明内部信号 pair_slot0_gr_we、pair_slot0_dest、d0。
                                 && pair_slot1_uses_rj
                                 && (pair_slot1_fields.rj == pair_slot0_dest);
wire pair_slot1_src2_from_slot0 = pair_slot0_gr_we && (pair_slot0_dest != 5'd0)                     // 声明内部信号 pair_slot0_gr_we、pair_slot0_dest、d0。
                                 && ((pair_slot1_uses_rk && (pair_slot1_fields.rk == pair_slot0_dest))
                                  || (pair_slot1_uses_rd && (pair_slot1_fields.rd == pair_slot0_dest)));
wire pair_raw_allowed = !pair_raw || pair_slot0_simple_alu;                                         // 声明内部信号 pair_raw_allowed、pair_raw、pair_slot0_simple_alu。
wire pair_waw = pair_slot0_gr_we && pair_slot1_gr_we && (pair_slot0_dest != 5'd0)                   // 声明内部信号 pair_slot1_gr_we、pair_slot0_dest、d0。
              && (pair_slot0_dest == pair_slot1_dest);

wire pair_block_branch = pair_event && pair_slot0_dec.branch && fs_to_ds_bus.br_pred_taken;         // 声明内部信号 branch、fs_to_ds_bus、br_pred_taken。
wire pair_block_exception_like = pair_event && !pair_block_branch                                   // 声明内部信号 pair_block_exception_like、pair_event、pair_block_branch。
                               && (pair_slot0_exception_like | pair_slot1_exception_like);
wire pair_block_csr_tlb = pair_event && !pair_block_branch                                          // 声明内部信号 pair_block_csr_tlb、pair_event、pair_block_branch。
                        && !(pair_slot0_exception_like | pair_slot1_exception_like)
                        && pair_serializing;
wire pair_block_mem = pair_event && !pair_block_branch                                              // 声明内部信号 pair_block_mem、pair_event、pair_block_branch。
                    && !(pair_slot0_exception_like | pair_slot1_exception_like)
                    && !pair_serializing
                    && pair_slot1_dec.mem;
wire pair_block_muldiv = pair_event && !pair_block_branch                                           // 声明内部信号 pair_block_muldiv、pair_event、pair_block_branch。
                       && !(pair_slot0_exception_like | pair_slot1_exception_like)
                       && !pair_serializing
                       && !pair_slot1_dec.mem
                       && pair_slot1_muldiv;
wire pair_raw_class_base = pair_event && !pair_block_branch                                         // 声明内部信号 pair_raw_class_base、pair_event、pair_block_branch。
                         && !(pair_slot0_exception_like | pair_slot1_exception_like)
                         && !pair_serializing
                         && !pair_slot1_dec.mem
                         && !pair_slot1_muldiv;
wire pair_block_same_packet_raw = pair_raw_class_base && !pair_raw_allowed;                         // 声明内部信号 pair_block_same_packet_raw、pair_raw_class_base、pair_raw_allowed。
wire pair_forward_same_packet_raw = pair_raw_class_base && pair_raw                                 // 声明内部信号 pair_forward_same_packet_raw、pair_raw_class_base、pair_raw。
                                  && pair_raw_allowed;
wire pair_block_inflight_raw = pair_raw_class_base && !pair_raw                                     // 声明内部信号 pair_block_inflight_raw、pair_raw_class_base、pair_raw。
                             && slot1_inflight_block;
wire pair_block_raw = pair_block_same_packet_raw || pair_block_inflight_raw;                        // 声明内部信号 pair_block_raw、pair_block_same_packet_raw、pair_block_inflight_raw。
wire pair_block_waw = pair_event && !pair_block_branch                                              // 声明内部信号 pair_block_waw、pair_event、pair_block_branch。
                    && !(pair_slot0_exception_like | pair_slot1_exception_like)
                    && !pair_serializing
                    && !pair_slot1_dec.mem
                    && !pair_slot1_muldiv
                    && !pair_raw && !slot1_inflight_block && pair_waw;
wire pair_block_slot1_type = pair_event && !pair_block_branch                                       // 声明内部信号 pair_block_slot1_type、pair_event、pair_block_branch。
                           && !(pair_slot0_exception_like | pair_slot1_exception_like)
                           && !pair_serializing
                           && !pair_slot1_dec.mem
                           && !pair_slot1_muldiv
                           && !pair_raw && !slot1_inflight_block && !pair_waw
                           && !pair_slot1_simple_alu;
wire pair_block_other = pair_event && !pair_block_branch                                            // 声明内部信号 pair_block_other、pair_event、pair_block_branch。
                      && !(pair_slot0_exception_like | pair_slot1_exception_like)
                      && !pair_serializing
                      && !pair_slot1_dec.mem
                      && !pair_slot1_muldiv
                      && !pair_raw && !slot1_inflight_block && !pair_waw
                      && pair_slot1_simple_alu
                      && (!pair_slot0_can_head || !pair_pc_sequential);


wire [31:0] slot1_imm = pair_slot1_ctrl.src2_is_4 ? 32'h4                                           // 声明内部信号 pair_slot1_ctrl、src2_is_4、h4。
                      : pair_slot1_ctrl.need_si20 ? {pair_slot1_fields.i20[19:0], 12'b0}
                      : pair_slot1_ctrl.need_si14 ? {{16{fs_to_ds_slot1_bus.inst[23]}}, fs_to_ds_slot1_bus.inst[23:10], 2'b0}
                      : pair_slot1_ctrl.need_ui12 ? {20'b0, pair_slot1_fields.i12[11:0]}
                      : pair_slot1_ctrl.need_ui5  ? {27'b0, pair_slot1_fields.i12[4:0]}
                                                   : {{20{pair_slot1_fields.i12[11]}}, pair_slot1_fields.i12[11:0]};
wire [31:0] slot1_rj_value = rf_rdata3;                                                             // 声明内部信号 slot1_rj_value、rf_rdata3。
wire [31:0] slot1_rkd_value = (pair_slot1_uses_rd ? rf_rdata4 : rf_rdata4);                         // 声明内部信号 pair_slot1_uses_rd、rf_rdata4、rf_rdata4。
wire slot1_src1_uses_reg = !pair_slot1_ctrl.src1_is_0                                               // 声明内部信号 slot1_src1_uses_reg、pair_slot1_ctrl、src1_is_0。
                         && !pair_slot1_ctrl.src1_is_pc;
wire slot1_src2_uses_reg = !pair_slot1_ctrl.src2_is_0                                               // 声明内部信号 slot1_src2_uses_reg、pair_slot1_ctrl、src2_is_0。
                         && !pair_slot1_ctrl.src2_is_imm;
wire [31:0] slot1_alu_src1 = pair_slot1_ctrl.src1_is_0 ? 32'b0                                      // 声明内部信号 pair_slot1_ctrl、src1_is_0、b0。
                             : pair_slot1_ctrl.src1_is_pc ? fs_to_ds_slot1_bus.pc
                                                          : slot1_rj_value;
wire [31:0] slot1_alu_src2 = pair_slot1_ctrl.src2_is_0 ? 32'b0                                      // 声明内部信号 pair_slot1_ctrl、src2_is_0、b0。
                             : pair_slot1_ctrl.src2_is_imm ? slot1_imm
                                                           : slot1_rkd_value;

// A pair spends one cycle resident in ID before entering EX.  Resolve its
// register operands there, after older producers have advanced one stage.
// Within each stage slot1 is younger than slot0, and stages are ordered
// EX > MEM > WB > RF.
wire slot1_ds_src1_forwardable = slot1_ds_valid_r                                                   // 声明内部信号 slot1_ds_src1_forwardable、slot1_ds_valid_r。
                               && slot1_ds_entry_r.src1_uses_reg
                               && !slot1_ds_entry_r.src1_from_slot0
                               && (slot1_ds_entry_r.src1_raddr != 5'd0);
wire slot1_ds_src2_forwardable = slot1_ds_valid_r                                                   // 声明内部信号 slot1_ds_src2_forwardable、slot1_ds_valid_r。
                               && slot1_ds_entry_r.src2_uses_reg
                               && !slot1_ds_entry_r.src2_from_slot0
                               && (slot1_ds_entry_r.src2_raddr != 5'd0);

wire slot1_src1_from_es1 = slot1_ds_src1_forwardable && es_slot1_rf_we                              // 声明内部信号 slot1_src1_from_es1、slot1_ds_src1_forwardable、es_slot1_rf_we。
                          && (slot1_ds_entry_r.src1_raddr == es_slot1_rf_waddr);
wire slot1_src1_from_es0 = slot1_ds_src1_forwardable && !slot1_src1_from_es1                        // 声明内部信号 slot1_src1_from_es0、slot1_ds_src1_forwardable、slot1_src1_from_es1。
                          && (es_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src1_raddr == es_to_ds_dest);
wire slot1_src1_from_ms1 = slot1_ds_src1_forwardable                                                // 声明内部信号 slot1_src1_from_ms1、slot1_ds_src1_forwardable。
                          && !slot1_src1_from_es1 && !slot1_src1_from_es0
                          && ms_slot1_rf_we
                          && (slot1_ds_entry_r.src1_raddr == ms_slot1_rf_waddr);
wire slot1_src1_from_ms0 = slot1_ds_src1_forwardable                                                // 声明内部信号 slot1_src1_from_ms0、slot1_ds_src1_forwardable。
                          && !slot1_src1_from_es1 && !slot1_src1_from_es0
                          && !slot1_src1_from_ms1 && (ms_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src1_raddr == ms_to_ds_dest);
wire slot1_src1_from_ws1 = slot1_ds_src1_forwardable                                                // 声明内部信号 slot1_src1_from_ws1、slot1_ds_src1_forwardable。
                          && !slot1_src1_from_es1 && !slot1_src1_from_es0
                          && !slot1_src1_from_ms1 && !slot1_src1_from_ms0
                          && ws_slot1_rf_we
                          && (slot1_ds_entry_r.src1_raddr == ws_slot1_rf_waddr);
wire slot1_src1_from_ws0 = slot1_ds_src1_forwardable                                                // 声明内部信号 slot1_src1_from_ws0、slot1_ds_src1_forwardable。
                          && !slot1_src1_from_es1 && !slot1_src1_from_es0
                          && !slot1_src1_from_ms1 && !slot1_src1_from_ms0
                          && !slot1_src1_from_ws1 && (ws_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src1_raddr == ws_to_ds_dest);

wire slot1_src2_from_es1 = slot1_ds_src2_forwardable && es_slot1_rf_we                              // 声明内部信号 slot1_src2_from_es1、slot1_ds_src2_forwardable、es_slot1_rf_we。
                          && (slot1_ds_entry_r.src2_raddr == es_slot1_rf_waddr);
wire slot1_src2_from_es0 = slot1_ds_src2_forwardable && !slot1_src2_from_es1                        // 声明内部信号 slot1_src2_from_es0、slot1_ds_src2_forwardable、slot1_src2_from_es1。
                          && (es_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src2_raddr == es_to_ds_dest);
wire slot1_src2_from_ms1 = slot1_ds_src2_forwardable                                                // 声明内部信号 slot1_src2_from_ms1、slot1_ds_src2_forwardable。
                          && !slot1_src2_from_es1 && !slot1_src2_from_es0
                          && ms_slot1_rf_we
                          && (slot1_ds_entry_r.src2_raddr == ms_slot1_rf_waddr);
wire slot1_src2_from_ms0 = slot1_ds_src2_forwardable                                                // 声明内部信号 slot1_src2_from_ms0、slot1_ds_src2_forwardable。
                          && !slot1_src2_from_es1 && !slot1_src2_from_es0
                          && !slot1_src2_from_ms1 && (ms_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src2_raddr == ms_to_ds_dest);
wire slot1_src2_from_ws1 = slot1_ds_src2_forwardable                                                // 声明内部信号 slot1_src2_from_ws1、slot1_ds_src2_forwardable。
                          && !slot1_src2_from_es1 && !slot1_src2_from_es0
                          && !slot1_src2_from_ms1 && !slot1_src2_from_ms0
                          && ws_slot1_rf_we
                          && (slot1_ds_entry_r.src2_raddr == ws_slot1_rf_waddr);
wire slot1_src2_from_ws0 = slot1_ds_src2_forwardable                                                // 声明内部信号 slot1_src2_from_ws0、slot1_ds_src2_forwardable。
                          && !slot1_src2_from_es1 && !slot1_src2_from_es0
                          && !slot1_src2_from_ms1 && !slot1_src2_from_ms0
                          && !slot1_src2_from_ws1 && (ws_to_ds_dest != 5'd0)
                          && (slot1_ds_entry_r.src2_raddr == ws_to_ds_dest);

wire [31:0] slot1_ds_reg_src1 = slot1_src1_from_es1 ? es_slot1_rf_wdata                             // 声明内部信号 slot1_ds_reg_src1、slot1_src1_from_es1、es_slot1_rf_wdata。
                                  : slot1_src1_from_es0 ? es_to_ds_value
                                  : slot1_src1_from_ms1 ? ms_slot1_rf_wdata
                                  : slot1_src1_from_ms0 ? ms_to_ds_value
                                  : slot1_src1_from_ws1 ? ws_slot1_rf_wdata
                                  : slot1_src1_from_ws0 ? ws_to_ds_value
                                                       : rf_rdata3;
wire [31:0] slot1_ds_reg_src2 = slot1_src2_from_es1 ? es_slot1_rf_wdata                             // 声明内部信号 slot1_ds_reg_src2、slot1_src2_from_es1、es_slot1_rf_wdata。
                                  : slot1_src2_from_es0 ? es_to_ds_value
                                  : slot1_src2_from_ms1 ? ms_slot1_rf_wdata
                                  : slot1_src2_from_ms0 ? ms_to_ds_value
                                  : slot1_src2_from_ws1 ? ws_slot1_rf_wdata
                                  : slot1_src2_from_ws0 ? ws_to_ds_value
                                                       : rf_rdata4;
wire [31:0] slot1_ds_alu_src1 = slot1_ds_entry_r.src1_uses_reg                                      // 声明内部信号 slot1_ds_alu_src1、slot1_ds_entry_r、src1_uses_reg。
                               && !slot1_ds_entry_r.src1_from_slot0
                               ? slot1_ds_reg_src1 : slot1_ds_entry_r.alu_src1;
wire [31:0] slot1_ds_alu_src2 = slot1_ds_entry_r.src2_uses_reg                                      // 声明内部信号 slot1_ds_alu_src2、slot1_ds_entry_r、src2_uses_reg。
                               && !slot1_ds_entry_r.src2_from_slot0
                               ? slot1_ds_reg_src2 : slot1_ds_entry_r.alu_src2;

// A previous load is the only ordinary producer whose value can be absent
// when the consumer pair is otherwise ready to enter EX.
assign slot1_forward_data_wait = slot1_ds_valid_r                                                   // 组合生成 slot1_forward_data_wait。
                               && ((mem_data && (slot1_src1_from_es0 || slot1_src2_from_es0))
                                || (!ms_ld_valid && (slot1_src1_from_ms0 || slot1_src2_from_ms0)));
wire [31:0] slot1_alu_result = 32'b0;                                                               // 声明内部信号 slot1_alu_result、b0。

assign pair_issue_legal = pair_event                                                                // 组合生成 pair_issue_legal。
                       && pair_slot0_can_head
                       && pair_slot1_simple_alu
                       && pair_pc_sequential
                       && !(pair_slot0_exception_like | pair_slot1_exception_like)
                       && !pair_serializing
                       && !pair_slot1_dec.mem
                       && !pair_slot1_muldiv
                       && pair_raw_allowed && !pair_waw
                       && !slot1_inflight_block;
assign pair_issue_fire = pair_issue_legal;                                                          // 组合生成 pair_issue_fire。

assign ds_pop_two = pair_issue_fire;                                                                // 组合生成 ds_pop_two。
`ifdef SIMULATION
reg [31:0] slot1_verify_next_id;                                                                    // 声明内部信号 slot1_verify_next_id。
reg [15:0] slot1_verify_generation;                                                                 // 声明内部信号 slot1_verify_generation。
assign slot1_issue_entry.verify_id         = slot1_verify_next_id;                                  // 组合生成 slot1_issue_entry.verify_id。
assign slot1_issue_entry.verify_generation = slot1_verify_generation;                               // 组合生成 slot1_issue_entry.verify_generation。
`endif
assign slot1_issue_entry.pc       = fs_to_ds_slot1_bus.pc;                                          // 组合生成 slot1_issue_entry.pc。
assign slot1_issue_entry.inst     = fs_to_ds_slot1_bus.inst;                                        // 组合生成 slot1_issue_entry.inst。
assign slot1_issue_entry.rf_we    = pair_slot1_gr_we && (pair_slot1_dest != 5'd0);                  // 组合生成 slot1_issue_entry.rf_we。
assign slot1_issue_entry.rf_waddr = pair_slot1_dest;                                                // 组合生成 slot1_issue_entry.rf_waddr。
assign slot1_issue_entry.rf_wdata = slot1_alu_result;                                               // 组合生成 slot1_issue_entry.rf_wdata。
assign slot1_issue_entry.alu_op   = pair_slot1_ctrl.alu_op;                                         // 组合生成 slot1_issue_entry.alu_op。
assign slot1_issue_entry.alu_src1 = slot1_alu_src1;                                                 // 组合生成 slot1_issue_entry.alu_src1。
assign slot1_issue_entry.alu_src2 = slot1_alu_src2;                                                 // 组合生成 slot1_issue_entry.alu_src2。
assign slot1_issue_entry.src1_uses_reg = slot1_src1_uses_reg;                                       // 组合生成 slot1_issue_entry.src1_uses_reg。
assign slot1_issue_entry.src2_uses_reg = slot1_src2_uses_reg;                                       // 组合生成 slot1_issue_entry.src2_uses_reg。
assign slot1_issue_entry.src1_raddr = pair_slot1_fields.rj;                                         // 组合生成 slot1_issue_entry.src1_raddr。
assign slot1_issue_entry.src2_raddr = pair_slot1_uses_rd                                            // 组合生成 slot1_issue_entry.src2_raddr。
                                     ? pair_slot1_fields.rd : pair_slot1_fields.rk;
assign slot1_issue_entry.src1_from_slot0 = pair_slot1_src1_from_slot0;                              // 组合生成 slot1_issue_entry.src1_from_slot0。
assign slot1_issue_entry.src2_from_slot0 = pair_slot1_src2_from_slot0;                              // 组合生成 slot1_issue_entry.src2_from_slot0。

assign ds_to_es_bus.slot1_valid    = slot1_ds_valid_r;                                              // 组合生成 ds_to_es_bus.slot1_valid。
`ifdef SIMULATION
assign ds_to_es_bus.slot1_verify_id         = slot1_ds_entry_r.verify_id;                           // 组合生成 ds_to_es_bus.slot1_verify_id。
assign ds_to_es_bus.slot1_verify_generation = slot1_ds_entry_r.verify_generation;                   // 组合生成 ds_to_es_bus.slot1_verify_generation。
assign ds_to_es_bus.inst                    = ds_inst;                                              // 组合生成 ds_to_es_bus.inst。
`endif
assign ds_to_es_bus.slot1_pc       = slot1_ds_entry_r.pc;                                           // 组合生成 ds_to_es_bus.slot1_pc。
assign ds_to_es_bus.slot1_inst     = slot1_ds_entry_r.inst;                                         // 组合生成 ds_to_es_bus.slot1_inst。
assign ds_to_es_bus.slot1_rf_we    = slot1_ds_entry_r.rf_we;                                        // 组合生成 ds_to_es_bus.slot1_rf_we。
assign ds_to_es_bus.slot1_rf_waddr = slot1_ds_entry_r.rf_waddr;                                     // 组合生成 ds_to_es_bus.slot1_rf_waddr。
assign ds_to_es_bus.slot1_rf_wdata = slot1_ds_entry_r.rf_wdata;                                     // 组合生成 ds_to_es_bus.slot1_rf_wdata。
assign ds_to_es_bus.slot1_alu_op   = slot1_ds_entry_r.alu_op;                                       // 组合生成 ds_to_es_bus.slot1_alu_op。
assign ds_to_es_bus.slot1_alu_src1 = slot1_ds_alu_src1;                                             // 组合生成 ds_to_es_bus.slot1_alu_src1。
assign ds_to_es_bus.slot1_alu_src2 = slot1_ds_alu_src2;                                             // 组合生成 ds_to_es_bus.slot1_alu_src2。
assign ds_to_es_bus.slot1_src1_from_slot0 = slot1_ds_entry_r.src1_from_slot0;                       // 组合生成 ds_to_es_bus.slot1_src1_from_slot0。
assign ds_to_es_bus.slot1_src2_from_slot0 = slot1_ds_entry_r.src2_from_slot0;                       // 组合生成 ds_to_es_bus.slot1_src2_from_slot0。

// 写回/CSR控制依赖异常优先级，必须放在ds_ex/error_inst/inst_priv_err之后生成。
assign ds_rf_we = ~dec.store_no_result                                                              // 组合生成 ds_rf_we。
                & ~(inst_dec.b | dec.branch_cmp)
                & ~(inst_dec.syscall | inst_dec.break_op | error_inst | inst_priv_err | has_int | ds_fetch_ex)
                & ~(dec.tlb | inst_dec.cacop | dec.barrier | inst_dec.idle | inst_dec.preld);
assign dest     = dst_is_r1 ? 5'd1                                                                  // 组合生成 dest。
                : ds_rf_we  ? (dst_is_rj ? dec_fields.rj
                                         : dec_fields.rd)
                            : 5'b0;
assign ds_csr_we          = dec.csr_write && ds_no_flush_or_ex;                                     // 组合生成 ds_csr_we。
assign ds_result_from_csr = dec.csr;                                                                // 组合生成 ds_result_from_csr。
	
// ID -> EX流水线总线。用struct字段赋值替代旧的手写拼包，避免再靠bit位号维护字段顺序。
// 字段含义和打包顺序统一放在mycpu_bus_types.svh。
assign ds_to_es_bus.idle          = inst_dec.idle;                                                  // 组合生成 ds_to_es_bus.idle。
assign ds_to_es_bus.is_csr_rstat  = dec_ctrl.is_csr_rstat;                                          // 组合生成 ds_to_es_bus.is_csr_rstat。
assign ds_to_es_bus.is_cnt_inst   = dec_ctrl.is_cnt_inst;                                           // 组合生成 ds_to_es_bus.is_cnt_inst。
assign ds_to_es_bus.inst_ibar     = inst_dec.ibar;                                                  // 组合生成 ds_to_es_bus.inst_ibar。
assign ds_to_es_bus.inst_sc_w     = inst_dec.sc_w;                                                  // 组合生成 ds_to_es_bus.inst_sc_w。
assign ds_to_es_bus.inst_ll_w     = inst_dec.ll_w;                                                  // 组合生成 ds_to_es_bus.inst_ll_w。
assign ds_to_es_bus.inst_cacop    = inst_dec.cacop;                                                 // 组合生成 ds_to_es_bus.inst_cacop。
assign ds_to_es_bus.cacop_code    = dec_fields.cacop_code;                                          // 组合生成 ds_to_es_bus.cacop_code。
assign ds_to_es_bus.vaddr_ex      = ds_fetch_trans_ex;                                              // 组合生成 ds_to_es_bus.vaddr_ex。

// badv只有在error_addr有效时才会被后级/CSR使用；无异常时不额外清零，避免多一个32位mux。
assign ds_to_es_bus.badv          = ds_fetch_badv;                                                  // 组合生成 ds_to_es_bus.badv。
assign ds_to_es_bus.error_addr    = ds_fetch_ex;                                                    // 组合生成 ds_to_es_bus.error_addr。
// ID级只产生取指异常、INE、IPE、SYS/BREAK/INT；访存ALE/TLB类异常在EX级生成。
assign ds_to_es_bus.esubcode      = 9'b0;                                                           // 组合生成 ds_to_es_bus.esubcode。
assign ds_to_es_bus.ecode         = ds_ecode;                                                       // 组合生成 ds_to_es_bus.ecode。
assign ds_to_es_bus.ex            = ds_ex;                                                          // 组合生成 ds_to_es_bus.ex。
assign ds_to_es_bus.ertn_flush    = ds_ertn_flush;                                                  // 组合生成 ds_to_es_bus.ertn_flush。
assign ds_to_es_bus.csr_xchg      = dec_ctrl.csr_xchg;                                              // 组合生成 ds_to_es_bus.csr_xchg。
assign ds_to_es_bus.csr_value     = ds_csr_out_rdata;                                               // 组合生成 ds_to_es_bus.csr_value。
// CSR读写类指令写回GPR的是CSR旧值；CSR新值只用于写CSR本身。
assign ds_to_es_bus.result_from_csr = ds_result_from_csr;                                           // 组合生成 ds_to_es_bus.result_from_csr。
assign ds_to_es_bus.csr_num       = ds_csr_num;                                                     // 组合生成 ds_to_es_bus.csr_num。
assign ds_to_es_bus.csr_we        = ds_csr_we;                                                      // 组合生成 ds_to_es_bus.csr_we。

assign ds_to_es_bus.mem_is_b      = ds_mem_is_b;                                                    // 组合生成 ds_to_es_bus.mem_is_b。
assign ds_to_es_bus.mem_is_h      = ds_mem_is_h;                                                    // 组合生成 ds_to_es_bus.mem_is_h。
assign ds_to_es_bus.mem_is_u      = ds_mem_is_u;                                                    // 组合生成 ds_to_es_bus.mem_is_u。
assign ds_to_es_bus.md_alu_op     = dec_ctrl.md_alu_op;                                             // 组合生成 ds_to_es_bus.md_alu_op。
assign ds_to_es_bus.alu_op        = dec_ctrl.alu_op;                                                // 组合生成 ds_to_es_bus.alu_op。
assign ds_to_es_bus.res_from_mem  = res_from_mem;                                                   // 组合生成 ds_to_es_bus.res_from_mem。
assign ds_to_es_bus.src1_is_pc    = dec_ctrl.src1_is_pc;                                            // 组合生成 ds_to_es_bus.src1_is_pc。
assign ds_to_es_bus.src2_is_imm   = dec_ctrl.src2_is_imm;                                           // 组合生成 ds_to_es_bus.src2_is_imm。
assign ds_to_es_bus.gr_we         = ds_rf_we;                                                       // 组合生成 ds_to_es_bus.gr_we。
assign ds_to_es_bus.mem_we        = mem_we;                                                         // 组合生成 ds_to_es_bus.mem_we。
assign ds_to_es_bus.dest          = dest;                                                           // 组合生成 ds_to_es_bus.dest。
assign ds_to_es_bus.imm           = ds_imm;                                                         // 组合生成 ds_to_es_bus.imm。
assign ds_to_es_bus.src1_value    = ds_src1_value;                                                  // 组合生成 ds_to_es_bus.src1_value。
assign ds_to_es_bus.src2_value    = ds_src2_value;                                                  // 组合生成 ds_to_es_bus.src2_value。
assign ds_to_es_bus.pc            = ds_pc;                                                          // 组合生成 ds_to_es_bus.pc。
// 分支重定向在EX生成，不再由ID直接改PC；ID只把分支类型和偏移随流水线带过去。
assign ds_to_es_bus.br_op.uncond_pc = inst_dec.b | inst_dec.bl;                                     // 组合生成 ds_to_es_bus.br_op.uncond_pc。
assign ds_to_es_bus.br_op.beq       = inst_dec.beq;                                                 // 组合生成 ds_to_es_bus.br_op.beq。
assign ds_to_es_bus.br_op.bne       = inst_dec.bne;                                                 // 组合生成 ds_to_es_bus.br_op.bne。
assign ds_to_es_bus.br_op.blt       = inst_dec.blt;                                                 // 组合生成 ds_to_es_bus.br_op.blt。
assign ds_to_es_bus.br_op.bge       = inst_dec.bge;                                                 // 组合生成 ds_to_es_bus.br_op.bge。
assign ds_to_es_bus.br_op.bltu      = inst_dec.bltu;                                                // 组合生成 ds_to_es_bus.br_op.bltu。
assign ds_to_es_bus.br_op.bgeu      = inst_dec.bgeu;                                                // 组合生成 ds_to_es_bus.br_op.bgeu。
assign ds_to_es_bus.br_op.jirl      = inst_dec.jirl;                                                // 组合生成 ds_to_es_bus.br_op.jirl。
assign ds_to_es_bus.br_offs       = inst_dec.jirl ? jirl_offs : br_offs;                            // 组合生成 ds_to_es_bus.br_offs。
assign ds_to_es_bus.br_is_cond     = ds_br_is_cond;                                                 // 组合生成 ds_to_es_bus.br_is_cond。
assign ds_to_es_bus.br_is_call     = ds_br_is_call;                                                 // 组合生成 ds_to_es_bus.br_is_call。
assign ds_to_es_bus.br_is_return   = ds_br_is_return;                                               // 组合生成 ds_to_es_bus.br_is_return。
assign ds_to_es_bus.br_pred_taken  = fs_to_ds_bus_r.br_pred_taken;                                  // 组合生成 ds_to_es_bus.br_pred_taken。
assign ds_to_es_bus.br_pred_target = fs_to_ds_bus_r.br_pred_target;                                 // 组合生成 ds_to_es_bus.br_pred_target。

// ============================================================================
// ID级TLB集中裁剪边界
// ============================================================================
// 本段统一收纳ID里的TLB管理指令、TLB相关CSR冒险、以及ID->EX总线的TLB字段。
// 主流程只使用tlb_stall/csr_tlb_stall/error_inv_op/csr_tlb_side_effect_pending这几个结果线，
// no-TLB构建时这些结果固定为0，结构体里的TLB字段也被预处理裁掉，不需要到处接0。
`ifdef MYCPU_DISABLE_TLB_MMU
assign tlb_stall                   = 1'b0;                                                          // 组合生成 tlb_stall。
assign csr_tlb_stall               = 1'b0;                                                          // 组合生成 csr_tlb_stall。
assign error_inv_op                = 1'b0;                                                          // 组合生成 error_inv_op。
assign csr_tlb_side_effect_pending = 1'b0;                                                          // 组合生成 csr_tlb_side_effect_pending。
`else
// TLB管理指令对TLB相关CSR的写回使能。we = write enable，idx = index。
// TLBSRCH/TLBRD会在WB提交时更新这些CSR；普通CSRRD/CSRWR不走这组专用通道。
wire        ds_we_tlbidx ; // 写CSR.TLBIDX：TLBSRCH写命中索引/NE，TLBRD写读出项的PS/NE
wire        ds_we_tlbehi ; // 写CSR.TLBEHI：TLBRD把TLB项的VPPN读回CSR
wire        ds_we_tlbelo0; // 写CSR.TLBELO0：TLBRD把偶页属性读回CSR
wire        ds_we_tlbelo1; // 写CSR.TLBELO1：TLBRD把奇页属性读回CSR
wire        ds_we_asid   ; // 写CSR.ASID：TLBRD把TLB项ASID读回CSR

wire [`TLB_IDX_W -1:0] ds_r_index;                                                                  // 声明内部信号 ds_r_index。
wire [18:0] ds_r_vppn;                                                                              // 声明内部信号 ds_r_vppn。
wire [5 :0] ds_r_ps;                                                                                // 声明内部信号 ds_r_ps。
wire [9 :0] ds_r_asid;                                                                              // 声明内部信号 ds_r_asid。
wire        ds_r_g;                                                                                 // 声明内部信号 ds_r_g。
wire [19:0] ds_r_ppn0;                                                                              // 声明内部信号 ds_r_ppn0。
wire [1 :0] ds_r_plv0;                                                                              // 声明内部信号 ds_r_plv0。
wire [1 :0] ds_r_mat0;                                                                              // 声明内部信号 ds_r_mat0。
wire        ds_r_d0;                                                                                // 声明内部信号 ds_r_d0。
wire        ds_r_v0;                                                                                // 声明内部信号 ds_r_v0。
wire [19:0] ds_r_ppn1;                                                                              // 声明内部信号 ds_r_ppn1。
wire [1 :0] ds_r_plv1;                                                                              // 声明内部信号 ds_r_plv1。
wire [1 :0] ds_r_mat1;                                                                              // 声明内部信号 ds_r_mat1。
wire        ds_r_d1;                                                                                // 声明内部信号 ds_r_d1。
wire        ds_r_v1;                                                                                // 声明内部信号 ds_r_v1。

wire        ds_s1_found;                                                                            // 声明内部信号 ds_s1_found。
wire        ds_invtlb;                                                                              // 声明内部信号 ds_invtlb。
wire [ 4:0] ds_invtlb_op;                                                                           // 声明内部信号 ds_invtlb_op。
wire [ 9:0] ds_invtlb_asid;                                                                         // 声明内部信号 ds_invtlb_asid。
wire [18:0] ds_invtlb_vppn;                                                                         // 声明内部信号 ds_invtlb_vppn。

wire [`TLB_IDX_W -1:0] ds_index;                                                                    // 声明内部信号 ds_index。
wire        ds_ne;                                                                                  // 声明内部信号 ds_ne。
wire [18:0] ds_vppn;                                                                                // 声明内部信号 ds_vppn。
wire [5 :0] ds_ps;                                                                                  // 声明内部信号 ds_ps。
wire [9 :0] ds_asid;                                                                                // 声明内部信号 ds_asid。
wire        ds_g;                                                                                   // 声明内部信号 ds_g。
wire [19:0] ds_ppn0;                                                                                // 声明内部信号 ds_ppn0。
wire [1 :0] ds_plv0;                                                                                // 声明内部信号 ds_plv0。
wire [1 :0] ds_mat0;                                                                                // 声明内部信号 ds_mat0。
wire        ds_d0;                                                                                  // 声明内部信号 ds_d0。
wire        ds_v0;                                                                                  // 声明内部信号 ds_v0。
wire [19:0] ds_ppn1;                                                                                // 声明内部信号 ds_ppn1。
wire [1 :0] ds_plv1;                                                                                // 声明内部信号 ds_plv1。
wire [1 :0] ds_mat1;                                                                                // 声明内部信号 ds_mat1。
wire        ds_d1;                                                                                  // 声明内部信号 ds_d1。
wire        ds_v1;                                                                                  // 声明内部信号 ds_v1。

wire        stall_asid;    // 等待CSR.ASID更新；TLBSRCH/访存翻译会用ASID
wire        stall_tlbehi;  // 等待CSR.TLBEHI更新；TLBSRCH需要VPPN
wire        stall_tlbidx;  // 等待CSR.TLBIDX更新；TLBRD需要index
wire        re_asid;       // 当前指令需要读取/依赖CSR.ASID
wire        re_tlbehi;     // 当前指令需要读取/依赖CSR.TLBEHI
wire        re_tlbidx;     // 当前指令需要读取/依赖CSR.TLBIDX

// TLB search port 1只给TLBSRCH使用：
//   TLBSRCH查CSR.TLBEHI/ASID指定的页，命中结果写回CSR.TLBIDX。
//   INVTLB提交时走WB独立失效端口，不提前驱动组合search，避免把前递操作数串进TLB查找长路径。
assign s1_asid     = inst_dec.tlbsrch ? csr_asid[ 9:0]    : 10'b0;                                  // 组合生成 s1_asid。
assign s1_vppn     = inst_dec.tlbsrch ? csr_tlbehi[31:13] : 19'b0;                                  // 组合生成 s1_vppn。
assign ds_s1_found = inst_dec.tlbsrch & s1_found;                                                   // 组合生成 ds_s1_found。

assign error_inv_op = (dec_fields.invtlb_op[4]                                                      // 组合生成 error_inv_op。
                    || dec_fields.invtlb_op[3]
                    || dec_fields.invtlb_op[0] & dec_fields.invtlb_op[1] & dec_fields.invtlb_op[2])
                   && (inst_dec.invtlb & ds_valid);

// INVTLB会修改TLB，属于架构副作用；ID只把op/asid/vppn沿流水线带到WB，提交时才真正失效TLB项。
assign ds_invtlb      = inst_dec.invtlb;                                                            // 组合生成 ds_invtlb。
assign ds_invtlb_op   = dec_fields.invtlb_op;                                                       // 组合生成 ds_invtlb_op。
assign ds_invtlb_asid = rj_value[ 9:0];                                                             // 组合生成 ds_invtlb_asid。
assign ds_invtlb_vppn = rkd_value[31:13];                                                           // 组合生成 ds_invtlb_vppn。

// TLBWR/TLBFILL：ID只携带指令类型；真正写TLB的index/E/表项内容在WB提交时由CSR生成。
// TLBFILL的随机写入索引在WB提交时才分配；ID提前分配会让被冲刷的指令也消耗随机索引。
// TLBRD：按CSR.TLBIDX指定的index读TLB表项，准备回写到TLB相关CSR。
assign ds_r_index = csr_tlbidx[`TLB_IDX_W -1:0];                                                    // 组合生成 ds_r_index。
assign r_index    = ds_r_index;                                                                     // 组合生成 r_index。
assign ds_r_vppn  = tlbrd_entry_valid ? r_vppn : 19'b0;                                             // 组合生成 ds_r_vppn。
assign ds_r_ps    = tlbrd_entry_valid ? r_ps   :  6'b0;                                             // 组合生成 ds_r_ps。
assign ds_r_asid  = tlbrd_entry_valid ? r_asid : 10'b0;                                             // 组合生成 ds_r_asid。
assign ds_r_g     = tlbrd_entry_valid ? r_g    :  1'b0;                                             // 组合生成 ds_r_g。
assign ds_r_ppn0  = tlbrd_entry_valid ? r_ppn0 : 20'b0;                                             // 组合生成 ds_r_ppn0。
assign ds_r_plv0  = tlbrd_entry_valid ? r_plv0 :  2'b0;                                             // 组合生成 ds_r_plv0。
assign ds_r_mat0  = tlbrd_entry_valid ? r_mat0 :  2'b0;                                             // 组合生成 ds_r_mat0。
assign ds_r_d0    = tlbrd_entry_valid ? r_d0   :  1'b0;                                             // 组合生成 ds_r_d0。
assign ds_r_v0    = tlbrd_entry_valid ? r_v0   :  1'b0;                                             // 组合生成 ds_r_v0。
assign ds_r_ppn1  = tlbrd_entry_valid ? r_ppn1 : 20'b0;                                             // 组合生成 ds_r_ppn1。
assign ds_r_plv1  = tlbrd_entry_valid ? r_plv1 :  2'b0;                                             // 组合生成 ds_r_plv1。
assign ds_r_mat1  = tlbrd_entry_valid ? r_mat1 :  2'b0;                                             // 组合生成 ds_r_mat1。
assign ds_r_d1    = tlbrd_entry_valid ? r_d1   :  1'b0;                                             // 组合生成 ds_r_d1。
assign ds_r_v1    = tlbrd_entry_valid ? r_v1   :  1'b0;                                             // 组合生成 ds_r_v1。

// TLB相关CSR回写选择：
//   TLBSRCH只更新TLBIDX；TLBRD会把整项内容回写到TLBIDX/TLBEHI/TLBELO0/1/ASID。
assign ds_we_tlbidx  = inst_dec.tlbsrch | inst_dec.tlbrd;                                           // 组合生成 ds_we_tlbidx。
assign ds_we_tlbehi  = inst_dec.tlbrd;                                                              // 组合生成 ds_we_tlbehi。
assign ds_we_tlbelo0 = inst_dec.tlbrd;                                                              // 组合生成 ds_we_tlbelo0。
assign ds_we_tlbelo1 = inst_dec.tlbrd;                                                              // 组合生成 ds_we_tlbelo1。
assign ds_we_asid    = inst_dec.tlbrd;                                                              // 组合生成 ds_we_asid。
assign ds_index = ({`TLB_IDX_W{ds_s1_found}} & s1_index)                                            // 组合生成 ds_index。
                | ({`TLB_IDX_W{inst_dec.tlbrd }} & ds_r_index);
assign ds_ne    = (inst_dec.tlbsrch & ~s1_found)                                                    // 组合生成 ds_ne。
                | (inst_dec.tlbrd   & ~tlbrd_entry_valid);
assign ds_vppn  = {19{inst_dec.tlbrd}} & ds_r_vppn;                                                 // 组合生成 ds_vppn。
assign ds_ps    = ({6{inst_dec.tlbsrch}} & 6'h00)                                                   // 组合生成 ds_ps。
                | ({6{inst_dec.tlbrd  }} & ds_r_ps);
assign ds_asid  = {10{inst_dec.tlbrd}} & ds_r_asid;                                                 // 组合生成 ds_asid。
assign ds_g     = inst_dec.tlbrd & ds_r_g;                                                          // 组合生成 ds_g。
assign ds_ppn0  = {20{inst_dec.tlbrd}} & ds_r_ppn0;                                                 // 组合生成 ds_ppn0。
assign ds_plv0  = {2{inst_dec.tlbrd}} & ds_r_plv0;                                                  // 组合生成 ds_plv0。
assign ds_mat0  = {2{inst_dec.tlbrd}} & ds_r_mat0;                                                  // 组合生成 ds_mat0。
assign ds_d0    = inst_dec.tlbrd & ds_r_d0;                                                         // 组合生成 ds_d0。
assign ds_v0    = inst_dec.tlbrd & ds_r_v0;                                                         // 组合生成 ds_v0。
assign ds_ppn1  = {20{inst_dec.tlbrd}} & ds_r_ppn1;                                                 // 组合生成 ds_ppn1。
assign ds_plv1  = {2{inst_dec.tlbrd}} & ds_r_plv1;                                                  // 组合生成 ds_plv1。
assign ds_mat1  = {2{inst_dec.tlbrd}} & ds_r_mat1;                                                  // 组合生成 ds_mat1。
assign ds_d1    = inst_dec.tlbrd & ds_r_d1;                                                         // 组合生成 ds_d1。
assign ds_v1    = inst_dec.tlbrd & ds_r_v1;                                                         // 组合生成 ds_v1。

// 更老的指令存在尚未精确提交的TLB状态更新：
//   es/ms_has_tlb_op：EX/MEM中有TLB管理指令，尚未到WB提交。
//   wb_tlb_side_effect/wb_we_tlbidx：WB本拍正在提交TLB表项/INVTLB或TLB相关CSR写回。
// 当前ID若也是TLB管理指令，需要等旧副作用先提交，避免查/读/写到旧TLB状态。
wire older_tlb_side_effect_pending = wb_tlb_side_effect | wb_we_tlbidx | es_has_tlb_op | ms_has_tlb_op; // 声明内部信号 wb_we_tlbidx、es_has_tlb_op、ms_has_tlb_op。
assign tlb_stall = inst_valid                                                                       // 组合生成 tlb_stall。
                && older_tlb_side_effect_pending
                && (inst_dec.tlbsrch | inst_dec.invtlb | inst_dec.tlbrd | inst_dec.tlbwr | inst_dec.tlbfill);

// 任意前级正在通过普通CSR写指令修改TLB相关CSR；ID读这些CSR时需要等待最新值。
wire any_csr_we_asid    = es_csr_we & (es_csr_wnum == 16'h18)                                       // 声明内部信号 es_csr_we、es_csr_wnum、h18。
                        | ms_csr_we & (ms_csr_wnum == 16'h18)
                        | ws_csr_we & (ws_csr_wnum == 16'h18);
wire any_csr_we_tlbehi  = es_csr_we & (es_csr_wnum == 16'h11)                                       // 声明内部信号 es_csr_we、es_csr_wnum、h11。
                        | ms_csr_we & (ms_csr_wnum == 16'h11)
                        | ws_csr_we & (ws_csr_wnum == 16'h11);
wire any_csr_we_tlbidx  = es_csr_we & (es_csr_wnum == 16'h10)                                       // 声明内部信号 es_csr_we、es_csr_wnum、h10。
                        | ms_csr_we & (ms_csr_wnum == 16'h10)
                        | ws_csr_we & (ws_csr_wnum == 16'h10);
wire ds_access_tlb_csr  = (ds_csr_num == 16'h10)   // TLBIDX
                        | (ds_csr_num == 16'h11)   // TLBEHI
                        | (ds_csr_num == 16'h12)   // TLBELO0
                        | (ds_csr_num == 16'h13)   // TLBELO1
                        | (ds_csr_num == 16'h18);  // ASID
assign csr_tlb_side_effect_pending = (inst_dec.csrrd | inst_dec.csrwr | inst_dec.csrxchg)           // 组合生成 csr_tlb_side_effect_pending。
                                   & older_tlb_side_effect_pending
                                   & ds_access_tlb_csr;
assign re_asid    = inst_valid && (inst_dec.tlbsrch | res_from_mem | mem_we | cacop_pa);            // 组合生成 re_asid。
assign re_tlbehi  = inst_valid && inst_dec.tlbsrch;                                                 // 组合生成 re_tlbehi。
assign re_tlbidx  = inst_valid && inst_dec.tlbrd;                                                   // 组合生成 re_tlbidx。
assign stall_asid   = (wb_we_asid || any_csr_we_asid || es_has_tlb_op || ms_has_tlb_op) && re_asid; // 组合生成 stall_asid。
assign stall_tlbehi = (wb_we_tlbehi || any_csr_we_tlbehi || es_has_tlb_op || ms_has_tlb_op) && re_tlbehi; // 组合生成 stall_tlbehi。
assign stall_tlbidx = (wb_we_tlbidx || any_csr_we_tlbidx || es_has_tlb_op || ms_has_tlb_op) && re_tlbidx; // 组合生成 stall_tlbidx。
assign csr_tlb_stall = stall_asid | stall_tlbehi | stall_tlbidx;                                    // 组合生成 csr_tlb_stall。

assign ds_to_es_bus.invtlb        = ds_invtlb;                                                      // 组合生成 ds_to_es_bus.invtlb。
assign ds_to_es_bus.invtlb_op     = ds_invtlb_op;                                                   // 组合生成 ds_to_es_bus.invtlb_op。
assign ds_to_es_bus.invtlb_asid   = ds_invtlb_asid;                                                 // 组合生成 ds_to_es_bus.invtlb_asid。
assign ds_to_es_bus.invtlb_vppn   = ds_invtlb_vppn;                                                 // 组合生成 ds_to_es_bus.invtlb_vppn。
assign ds_to_es_bus.tlbfill_index = {`TLB_IDX_W{1'b0}};                                             // 组合生成 ds_to_es_bus.tlbfill_index。
assign ds_to_es_bus.is_tlbfill    = inst_dec.tlbfill;                                               // 组合生成 ds_to_es_bus.is_tlbfill。
assign ds_to_es_bus.we_asid       = ds_we_asid;                                                     // 组合生成 ds_to_es_bus.we_asid。
assign ds_to_es_bus.is_tlbwr      = inst_dec.tlbwr;                                                 // 组合生成 ds_to_es_bus.is_tlbwr。
assign ds_to_es_bus.tlb_vppn      = ds_vppn;                                                        // 组合生成 ds_to_es_bus.tlb_vppn。
assign ds_to_es_bus.tlb_asid      = ds_asid;                                                        // 组合生成 ds_to_es_bus.tlb_asid。
assign ds_to_es_bus.tlb_g         = ds_g;                                                           // 组合生成 ds_to_es_bus.tlb_g。
assign ds_to_es_bus.tlb_ppn0      = ds_ppn0;                                                        // 组合生成 ds_to_es_bus.tlb_ppn0。
assign ds_to_es_bus.tlb_plv0      = ds_plv0;                                                        // 组合生成 ds_to_es_bus.tlb_plv0。
assign ds_to_es_bus.tlb_mat0      = ds_mat0;                                                        // 组合生成 ds_to_es_bus.tlb_mat0。
assign ds_to_es_bus.tlb_d0        = ds_d0;                                                          // 组合生成 ds_to_es_bus.tlb_d0。
assign ds_to_es_bus.tlb_v0        = ds_v0;                                                          // 组合生成 ds_to_es_bus.tlb_v0。
assign ds_to_es_bus.tlb_ppn1      = ds_ppn1;                                                        // 组合生成 ds_to_es_bus.tlb_ppn1。
assign ds_to_es_bus.tlb_plv1      = ds_plv1;                                                        // 组合生成 ds_to_es_bus.tlb_plv1。
assign ds_to_es_bus.tlb_mat1      = ds_mat1;                                                        // 组合生成 ds_to_es_bus.tlb_mat1。
assign ds_to_es_bus.tlb_d1        = ds_d1;                                                          // 组合生成 ds_to_es_bus.tlb_d1。
assign ds_to_es_bus.tlb_v1        = ds_v1;                                                          // 组合生成 ds_to_es_bus.tlb_v1。
assign ds_to_es_bus.tlb_index     = ds_index;                                                       // 组合生成 ds_to_es_bus.tlb_index。
assign ds_to_es_bus.tlb_ps        = ds_ps;                                                          // 组合生成 ds_to_es_bus.tlb_ps。
assign ds_to_es_bus.tlb_ne        = ds_ne;                                                          // 组合生成 ds_to_es_bus.tlb_ne。
assign ds_to_es_bus.we_tlbidx     = ds_we_tlbidx;                                                   // 组合生成 ds_to_es_bus.we_tlbidx。
assign ds_to_es_bus.we_tlbehi     = ds_we_tlbehi;                                                   // 组合生成 ds_to_es_bus.we_tlbehi。
assign ds_to_es_bus.we_tlbelo0    = ds_we_tlbelo0;                                                  // 组合生成 ds_to_es_bus.we_tlbelo0。
assign ds_to_es_bus.we_tlbelo1    = ds_we_tlbelo1;                                                  // 组合生成 ds_to_es_bus.we_tlbelo1。
`endif

//阻塞控制信号
wire ds_issue = ds_valid && ds_ready_go && es_allowin && ~ds_flush_req;                             // 声明内部信号 ds_ready_go、es_allowin、ds_flush_req。
assign ds_allowin = !ds_valid || ds_issue;                                                          // 组合生成 ds_allowin。
// 冲刷信号组合门控ID->EX valid；ds_valid寄存器到时钟沿才清零，但本拍不会漏发年轻指令。
assign ds_to_es_valid = ds_valid && ds_ready_go && ~ds_flush_req;                                   // 组合生成 ds_to_es_valid。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        ds_valid        <= 1'b0;                                                                    // 时钟沿更新 ds_valid。
        slot1_ds_valid_r <= 1'b0;                                                                   // 时钟沿更新 slot1_ds_valid_r。
        fs_to_ds_bus_r  <= '{default: '0};                                                          // 时钟沿更新 fs_to_ds_bus_r。
    end
    else begin
        if (ds_flush_req) begin                                                                     // 条件成立时执行该分支。
            ds_valid <= 1'b0;                                                                       // 时钟沿更新 ds_valid。
        end
        else if (ds_allowin) begin                                                                  // 条件成立时执行该分支。
            ds_valid <= fs_to_ds_valid;                                                             // 时钟沿更新 ds_valid。
        end

        if (ds_flush_req) begin                                                                     // 条件成立时执行该分支。
            slot1_ds_valid_r <= 1'b0;                                                               // 时钟沿更新 slot1_ds_valid_r。
        end
        else if (ds_allowin) begin                                                                  // 条件成立时执行该分支。
            slot1_ds_valid_r <= pair_issue_fire;                                                    // 时钟沿更新 slot1_ds_valid_r。
        end

        if (fs_to_ds_valid && ds_allowin)                                                           // 条件成立时执行该分支。
            fs_to_ds_bus_r <= fs_to_ds_bus;                                                         // 时钟沿更新 fs_to_ds_bus_r。

        // The payload changes only for a real pair.  Its value is irrelevant
        // while slot1_ds_valid_r is clear, so reset/single issue need not drive
        // a full-width zero into this register bank.
        if (pair_issue_fire)                                                                        // 条件成立时执行该分支。
            slot1_ds_entry_r <= slot1_issue_entry;                                                  // 时钟沿更新 slot1_ds_entry_r。
    end
end

`ifdef SIMULATION
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        slot1_verify_next_id     <= 32'd1;                                                          // 时钟沿更新 slot1_verify_next_id。
        slot1_verify_generation <= 16'd0;                                                           // 时钟沿更新 slot1_verify_generation。
    end else begin
        if (pair_issue_fire)                                                                        // 条件成立时执行该分支。
            slot1_verify_next_id <= slot1_verify_next_id + 32'd1;                                   // 时钟沿更新 slot1_verify_next_id。
        if (ds_flush_req)                                                                           // 条件成立时执行该分支。
            slot1_verify_generation <= slot1_verify_generation + 16'd1;                             // 时钟沿更新 slot1_verify_generation。
    end
end
`endif

// synthesis translate_off
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!reset) begin                                                                               // 条件成立时执行该分支。
        if (pair_issue_fire && (!pair_pc_sequential || !pair_raw_allowed || pair_waw                // 条件成立时执行该分支。
            || slot1_inflight_block
            || pair_slot0_exception_like || pair_slot1_exception_like
            || pair_serializing || pair_slot1_dec.mem || pair_slot1_muldiv
            || !pair_slot1_simple_alu))
            $fatal(1, "slot1 issued outside the simple-ALU legality envelope");
        if (ds_issue && slot1_ds_valid_r && slot1_forward_data_wait)                                // 条件成立时执行该分支。
            $fatal(1, "slot1 issued before an older load result became valid");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_es1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != es_slot1_rf_wdata))
            $fatal(1, "slot1 src1 EX slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_es0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != es_to_ds_value))
            $fatal(1, "slot1 src1 EX slot0 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_ms1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != ms_slot1_rf_wdata))
            $fatal(1, "slot1 src1 MEM slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_ms0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != ms_to_ds_value))
            $fatal(1, "slot1 src1 MEM slot0 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_ws1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != ws_slot1_rf_wdata))
            $fatal(1, "slot1 src1 WB slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src1_from_ws0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src1 != ws_to_ds_value))
            $fatal(1, "slot1 src1 WB slot0 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_es1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != es_slot1_rf_wdata))
            $fatal(1, "slot1 src2 EX slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_es0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != es_to_ds_value))
            $fatal(1, "slot1 src2 EX slot0 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_ms1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != ms_slot1_rf_wdata))
            $fatal(1, "slot1 src2 MEM slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_ms0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != ms_to_ds_value))
            $fatal(1, "slot1 src2 MEM slot0 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_ws1                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != ws_slot1_rf_wdata))
            $fatal(1, "slot1 src2 WB slot1 forwarding mismatch");
        if (ds_issue && slot1_ds_valid_r && slot1_src2_from_ws0                                     // 条件成立时执行该分支。
            && (slot1_ds_alu_src2 != ws_to_ds_value))
            $fatal(1, "slot1 src2 WB slot0 forwarding mismatch");
`ifdef SIMULATION
        if (ds_to_es_valid && es_allowin && ds_to_es_bus.slot1_valid                                // 条件成立时执行该分支。
            && (ds_to_es_bus.slot1_verify_generation != slot1_verify_generation))
            $fatal(1, "slot1 from a flushed generation reached EX");
`endif
        if (ds_issue && rj_forward_from_es_slot1                                                    // 条件成立时执行该分支。
            && (rj_value != es_slot1_rf_wdata))
            $fatal(1, "slot1 EX rj forwarding mismatch");
        if (ds_issue && !rj_forward_from_es_slot1                                                   // 条件成立时执行该分支。
            && !rj_forward_from_es && rj_forward_from_ms_slot1
            && (rj_value != ms_slot1_rf_wdata))
            $fatal(1, "slot1 MEM rj forwarding mismatch");
        if (ds_issue && src_reg_is_rd && rd_forward_from_es_slot1                                   // 条件成立时执行该分支。
            && (rkd_value != es_slot1_rf_wdata))
            $fatal(1, "slot1 EX rd forwarding mismatch");
        if (ds_issue && src_reg_is_rd && !rd_forward_from_es_slot1 && !rd_forward_from_es           // 条件成立时执行该分支。
            && rd_forward_from_ms_slot1 && (rkd_value != ms_slot1_rf_wdata))
            $fatal(1, "slot1 MEM rd forwarding mismatch");
        if (ds_issue && !src_reg_is_rd && rk_forward_from_es_slot1                                  // 条件成立时执行该分支。
            && (rkd_value != es_slot1_rf_wdata))
            $fatal(1, "slot1 EX rk forwarding mismatch");
        if (ds_issue && !src_reg_is_rd && !rk_forward_from_es_slot1 && !rk_forward_from_es          // 条件成立时执行该分支。
            && rk_forward_from_ms_slot1 && (rkd_value != ms_slot1_rf_wdata))
            $fatal(1, "slot1 MEM rk forwarding mismatch");
    end
end
// synthesis translate_on

endmodule
