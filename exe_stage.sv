// 执行级：完成ALU、乘除法、分支解析、访存地址生成和数据地址翻译。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module exe_stage #                                                                                  // 定义 exe_stage 模块。
(
    parameter TLBNUM = 32                                                                           // 定义本模块使用的常量或状态编码。
)(
    input  wire                        clk           ,                                              // 声明模块端口 clk。
    input  wire                        reset         ,                                              // 声明模块端口 reset。
    // 流水线握手
    input  wire                        ms_allowin    ,                                              // 声明模块端口 ms_allowin。
    output wire                        es_allowin    ,                                              // 声明模块端口 es_allowin。
    // 来自ID级
    input  wire                        ds_to_es_valid,                                              // 声明模块端口 ds_to_es_valid。
    input  wire ds_to_es_bus_t         ds_to_es_bus  ,                                              // 声明模块端口 ds_to_es_bus_t、ds_to_es_bus。
    // 送往MEM级
    output wire                        es_to_ms_valid,                                              // 声明模块端口 es_to_ms_valid。
    output wire es_to_ms_bus_t         es_to_ms_bus  ,                                              // 声明模块端口 es_to_ms_bus_t、es_to_ms_bus。
    // 数据SRAM/cache请求接口
    output wire       data_sram_req                  ,                                              // 声明模块端口 data_sram_req。
    output wire       data_sram_wr                   ,                                              // 声明模块端口 data_sram_wr。
    output wire[ 1:0] data_sram_size                 ,                                              // 声明模块端口 data_sram_size。
    output wire[ 3:0] data_sram_wstrb                ,                                              // 声明模块端口 data_sram_wstrb。
    output wire[31:0] data_sram_addr                 ,                                              // 声明模块端口 data_sram_addr。
    output wire[31:0] data_sram_wdata                ,                                              // 声明模块端口 data_sram_wdata。
    input  wire       data_sram_addr_ok              ,                                              // 声明模块端口 data_sram_addr_ok。
    input  wire[15:0] data_request_generation        ,                                              // 声明模块端口 data_request_generation。
    output wire       es_mem_type                    ,                                              // 声明模块端口 es_mem_type。
    // 送回ID级的前递/阻塞信息
    output wire[ 4:0] es_to_ds_dest                  ,                                              // 声明模块端口 es_to_ds_dest。
    output wire[31:0] es_to_ds_value                 ,                                              // 声明模块端口 es_to_ds_value。
    output wire       es_slot1_rf_we                 ,                                              // 声明模块端口 es_slot1_rf_we。
    output wire[ 4:0] es_slot1_rf_waddr              ,                                              // 声明模块端口 es_slot1_rf_waddr。
    output wire[31:0] es_slot1_rf_wdata              ,                                              // 声明模块端口 es_slot1_rf_wdata。
    output wire       mem_data                       ,                                              // 声明模块端口 mem_data。
    // 送回ID级和CSR的状态
    output wire       es_csr_we                      ,                                              // 声明模块端口 es_csr_we。
    output wire[15:0] es_csr_wnum                    ,                                              // 声明模块端口 es_csr_wnum。
    output wire[31:0] es_csr_wdata                   ,                                              // 声明模块端口 es_csr_wdata。
    // 冲刷/异常状态
    output wire       es_is_ex      ,                                                               // 声明模块端口 es_is_ex。
    input  wire       wb_redirect_req         ,                                                     // 声明模块端口 wb_redirect_req。
    input  wire       ws_idle_op    ,                                                               // 声明模块端口 ws_idle_op。
    input  wire       ms_is_ex      ,                                                               // 声明模块端口 ms_is_ex。
    input  wire       has_int       ,// 当前有可响应中断；是否真正作为异常提交由流水线valid决定
    // TLB写操作后移到WB精确提交；这里仅向ID提供TLB相关操作标记
    output wire       es_has_tlb_op ,                                                               // 声明模块端口 es_has_tlb_op。
    // EX级数据地址翻译
    input  wire [31:0] csr_asid      ,                                                              // 声明模块端口 csr_asid。
    input  wire        crmd_da       ,                                                              // 声明模块端口 crmd_da。
    input  wire        crmd_pg       ,                                                              // 声明模块端口 crmd_pg。
    input  wire [ 1:0] crmd_plv      ,                                                              // 声明模块端口 crmd_plv。
    input  wire [ 1:0] crmd_datm     ,                                                              // 声明模块端口 crmd_datm。
    input  wire        dmw0_plv0     ,                                                              // 声明模块端口 dmw0_plv0。
    input  wire        dmw0_plv3     ,                                                              // 声明模块端口 dmw0_plv3。
    input  wire [ 1:0] dmw0_mat      ,                                                              // 声明模块端口 dmw0_mat。
    input  wire        dmw1_plv0     ,                                                              // 声明模块端口 dmw1_plv0。
    input  wire        dmw1_plv3     ,                                                              // 声明模块端口 dmw1_plv3。
    input  wire [ 1:0] dmw1_mat      ,                                                              // 声明模块端口 dmw1_mat。
    input  wire [ 2:0] dmw0_vseg     ,                                                              // 声明模块端口 dmw0_vseg。
    input  wire [ 2:0] dmw0_pseg     ,                                                              // 声明模块端口 dmw0_pseg。
    input  wire [ 2:0] dmw1_vseg     ,                                                              // 声明模块端口 dmw1_vseg。
    input  wire [ 2:0] dmw1_pseg     ,                                                              // 声明模块端口 dmw1_pseg。
`ifndef MYCPU_DISABLE_TLB_MMU
    output wire [18:0] s2_vppn       ,                                                              // 声明模块端口 s2_vppn。
    output wire        s2_va_bit12   ,                                                              // 声明模块端口 s2_va_bit12。
    output wire [ 9:0] s2_asid       ,                                                              // 声明模块端口 s2_asid。
    input  wire        s2_found      ,                                                              // 声明模块端口 s2_found。
    input  wire [19:0] s2_ppn        ,                                                              // 声明模块端口 s2_ppn。
    input  wire [ 5:0] s2_ps         ,                                                              // 声明模块端口 s2_ps。
    input  wire [ 1:0] s2_plv        ,                                                              // 声明模块端口 s2_plv。
    input  wire [ 1:0] s2_mat        ,                                                              // 声明模块端口 s2_mat。
    input  wire        s2_d          ,                                                              // 声明模块端口 s2_d。
    input  wire        s2_v          ,                                                              // 声明模块端口 s2_v。
`endif
    // Cache维护操作
    output wire         cacop_valid,                                                                // 声明模块端口 cacop_valid。
    output wire [  4:0] cacop_code ,                                                                // 声明模块端口 cacop_code。
    output wire         ibar_flush ,                                                                // 声明模块端口 ibar_flush。
    // 地址翻译状态改变后，要求前端从EX下一条重新取指
    output wire         addr_trans_refetch_req,                                                     // 声明模块端口 addr_trans_refetch_req。
    output wire [31:0]  addr_trans_refetch_pc,                                                      // 声明模块端口 addr_trans_refetch_pc。
    // EX级分支重定向结果
    output wire         es_br_flush  ,                                                              // 声明模块端口 es_br_flush。
    output wire [31:0]  es_br_target ,                                                              // 声明模块端口 es_br_target。
    output wire bpu_update_t bpu_update,                                                            // 声明模块端口 bpu_update_t、bpu_update。
    // sc.w使用的LLbit状态
    input  wire         LLbit                                                                       // 声明模块端口 LLbit。
`ifdef SIMULATION
    ,
    output wire         verify_slot1_kill_valid,                                                    // 声明模块端口 verify_slot1_kill_valid。
    output wire [31:0]  verify_slot1_kill_id,                                                       // 声明模块端口 verify_slot1_kill_id。
    output wire [15:0]  verify_slot1_kill_generation                                                // 声明模块端口 verify_slot1_kill_generation。
`endif
);
reg         es_valid      ;                                                                         // 声明内部信号 es_valid。
wire        es_ready_go   ;                                                                         // 声明内部信号 es_ready_go。

ds_to_es_bus_t ds_to_es_bus_r;                                                                      // 声明内部信号 ds_to_es_bus_t、ds_to_es_bus_r。
wire        md_result_ready;                                                                        // 声明内部信号 md_result_ready。
wire [ 6:0] es_md_alu_op = ds_to_es_bus_r.md_alu_op;                                                // 声明内部信号 es_md_alu_op、ds_to_es_bus_r、md_alu_op。
wire [ 6:0] es_md_alu_op_allowed;                                                                   // 声明内部信号 es_md_alu_op_allowed。
wire alu_op_t es_alu_op = ds_to_es_bus_r.alu_op;                                                    // 声明内部信号 es_alu_op、ds_to_es_bus_r、alu_op。
wire        es_src1_is_pc = ds_to_es_bus_r.src1_is_pc;                                              // 声明内部信号 es_src1_is_pc、ds_to_es_bus_r、src1_is_pc。
wire        es_src2_is_imm = ds_to_es_bus_r.src2_is_imm;                                            // 声明内部信号 es_src2_is_imm、ds_to_es_bus_r、src2_is_imm。
wire        es_gr_we      ;                                                                         // 声明内部信号 es_gr_we。
wire        es_gr_we_raw = ds_to_es_bus_r.gr_we; // ID传来的GPR写回属性；EX级异常会在本级再屏蔽
wire        es_mem_we     ;                                                                         // 声明内部信号 es_mem_we。
wire [ 4:0] es_dest = ds_to_es_bus_r.dest;                                                          // 声明内部信号 es_dest、ds_to_es_bus_r、dest。
wire [31:0] es_imm = ds_to_es_bus_r.imm;                                                            // 声明内部信号 es_imm、ds_to_es_bus_r、imm。
wire [31:0] es_rj_value = ds_to_es_bus_r.src1_value;                                                // 声明内部信号 es_rj_value、ds_to_es_bus_r、src1_value。
wire [31:0] es_rkd_value = ds_to_es_bus_r.src2_value;                                               // 声明内部信号 es_rkd_value、ds_to_es_bus_r、src2_value。
wire [31:0] es_pc = ds_to_es_bus_r.pc;                                                              // 声明内部信号 es_pc、ds_to_es_bus_r、pc。
wire branch_op_t es_br_op = ds_to_es_bus_r.br_op;                                                   // 声明内部信号 es_br_op、ds_to_es_bus_r、br_op。
wire [31:0] es_br_offs = ds_to_es_bus_r.br_offs;                                                    // 声明内部信号 es_br_offs、ds_to_es_bus_r、br_offs。
wire        es_br_is_cond = ds_to_es_bus_r.br_is_cond;                                              // 声明内部信号 es_br_is_cond、ds_to_es_bus_r、br_is_cond。
wire        es_br_is_call = ds_to_es_bus_r.br_is_call;                                              // 声明内部信号 es_br_is_call、ds_to_es_bus_r、br_is_call。
wire        es_br_is_return = ds_to_es_bus_r.br_is_return;                                          // 声明内部信号 es_br_is_return、ds_to_es_bus_r、br_is_return。
wire        es_br_pred_taken = ds_to_es_bus_r.br_pred_taken;                                        // 声明内部信号 es_br_pred_taken、ds_to_es_bus_r、br_pred_taken。
wire [31:0] es_br_pred_target = ds_to_es_bus_r.br_pred_target;                                      // 声明内部信号 es_br_pred_target、ds_to_es_bus_r、br_pred_target。
wire [31:0] es_result     ;                                                                         // 声明内部信号 es_result。

wire es_result_from_csr = ds_to_es_bus_r.result_from_csr;                                           // 声明内部信号 es_result_from_csr、ds_to_es_bus_r、result_from_csr。
wire es_res_from_mem = ds_to_es_bus_r.res_from_mem;                                                 // 声明内部信号 es_res_from_mem、ds_to_es_bus_r、res_from_mem。
wire es_uses_md_alu; // 当前EX指令需要使用乘除单元，并且没有被更老的冲刷/异常压掉

wire es_mem_is_b = ds_to_es_bus_r.mem_is_b;                                                         // 声明内部信号 es_mem_is_b、ds_to_es_bus_r、mem_is_b。
wire es_mem_is_h = ds_to_es_bus_r.mem_is_h;                                                         // 声明内部信号 es_mem_is_h、ds_to_es_bus_r、mem_is_h。
wire es_mem_is_u = ds_to_es_bus_r.mem_is_u;                                                         // 声明内部信号 es_mem_is_u、ds_to_es_bus_r、mem_is_u。

wire es_inst_ll_w = ds_to_es_bus_r.inst_ll_w;                                                       // 声明内部信号 es_inst_ll_w、ds_to_es_bus_r、inst_ll_w。
wire es_inst_sc_w = ds_to_es_bus_r.inst_sc_w;                                                       // 声明内部信号 es_inst_sc_w、ds_to_es_bus_r、inst_sc_w。
wire sc_w_fail;                                                                                     // 声明内部信号 sc_w_fail。

wire        es_csr_xchg = ds_to_es_bus_r.csr_xchg;                                                  // 声明内部信号 es_csr_xchg、ds_to_es_bus_r、csr_xchg。

wire        es_ex;                                                                                  // 声明内部信号 es_ex。
wire        es_id_ex = ds_to_es_bus_r.ex; // ID/IF带来的异常标记，EX级在此基础上叠加访存异常/中断
wire        es_ertn_flush = ds_to_es_bus_r.ertn_flush;                                              // 声明内部信号 es_ertn_flush、ds_to_es_bus_r、ertn_flush。
wire [5:0]  es_ecode;                                                                               // 声明内部信号 es_ecode。
wire [5:0]  es_id_ecode = ds_to_es_bus_r.ecode;                                                     // 声明内部信号 es_id_ecode、ds_to_es_bus_r、ecode。
wire [8:0]  es_esubcode;                                                                            // 声明内部信号 es_esubcode。
wire [8:0]  es_id_esubcode = ds_to_es_bus_r.esubcode;                                               // 声明内部信号 es_id_esubcode、ds_to_es_bus_r、esubcode。

wire es_mem_we_raw = ds_to_es_bus_r.mem_we; // ID传来的store属性；真正写使能还要在EX按异常/LLbit/valid过滤
wire side_effect_blocked; // 本级或更老流水级已有冲刷事件，EX不能再发store/CACOP/CSR写等副作用
wire es_side_effect_blocked; // 本级副作用阻塞，不包含live selfloop INT
wire addr_trans_refetch_blocked; // CSR/IBAR refetch专用阻塞，不依赖数据访存异常

wire [31:0] es_csr_data = ds_to_es_bus_r.csr_value; // ID级读出的CSR旧值
wire [31:0] es_id_badv = ds_to_es_bus_r.badv;                                                       // 声明内部信号 es_id_badv、ds_to_es_bus_r、badv。
wire [31:0] es_data_ale_badv;                                                                       // 声明内部信号 es_data_ale_badv。
wire [31:0] es_badv;                                                                                // 声明内部信号 es_badv。
wire        es_fetch_ex = ds_to_es_bus_r.error_addr;                                                // 声明内部信号 es_fetch_ex、ds_to_es_bus_r、error_addr。
wire        es_data_ale;                                                                            // 声明内部信号 es_data_ale。
wire        es_addr_ex;                                                                             // 声明内部信号 es_addr_ex。

wire        es_csr_we_r = ds_to_es_bus_r.csr_we;                                                    // 声明内部信号 es_csr_we_r、ds_to_es_bus_r、csr_we。
wire        es_idle = ds_to_es_bus_r.idle;                                                          // 声明内部信号 es_idle、ds_to_es_bus_r、idle。
 
// 数据访存地址翻译和异常
wire        data_tlb_priv_ex;                                                                       // 声明内部信号 data_tlb_priv_ex。
wire        data_tlb_dirty_ex;                                                                      // 声明内部信号 data_tlb_dirty_ex。
wire        data_tlb_invalid_ex;                                                                    // 声明内部信号 data_tlb_invalid_ex。
wire        data_tlb_miss_ex;                                                                       // 声明内部信号 data_tlb_miss_ex。
wire        es_data_tlb_ex;                                                                         // 声明内部信号 es_data_tlb_ex。
wire        es_fetch_tlb_ex = ds_to_es_bus_r.vaddr_ex;                                              // 声明内部信号 es_fetch_tlb_ex、ds_to_es_bus_r、vaddr_ex。
wire        es_any_tlb_ex;                                                                          // 声明内部信号 es_any_tlb_ex。
wire [31:0] data_access_vaddr;                                                                      // 声明内部信号 data_access_vaddr。
wire [31:0] es_data_tlb_badv;                                                                       // 声明内部信号 es_data_tlb_badv。
wire [31:0] data_sram_req_addr; // 最终送给data/cache的地址；普通访存是物理地址，index类CACOP是原始地址字段
wire [31:0] data_access_paddr;  // vaddr_trans翻译得到的物理地址
wire        data_access_needs_trans;                                                                // 声明内部信号 data_access_needs_trans。
wire        data_load_active;                                                                       // 声明内部信号 data_load_active。
wire        data_store_active;                                                                      // 声明内部信号 data_store_active。
wire        data_access_active;                                                                     // 声明内部信号 data_access_active。
wire        data_trans_ex_allowed;                                                                  // 声明内部信号 data_trans_ex_allowed。
wire        data_addr_handshake_needed;                                                             // 声明内部信号 data_addr_handshake_needed。
wire        cacop_hit_needs_trans;                                                                  // 声明内部信号 cacop_hit_needs_trans。
wire        data_mem_type;                                                                          // 声明内部信号 data_mem_type。
wire        data_trans_direct;                                                                      // 声明内部信号 data_trans_direct。
wire        data_trans_dmw0;                                                                        // 声明内部信号 data_trans_dmw0。
wire        data_trans_dmw1;                                                                        // 声明内部信号 data_trans_dmw1。
wire        data_trans_tlb;                                                                         // 声明内部信号 data_trans_tlb。
wire        data_trans_priv_fault;                                                                  // 声明内部信号 data_trans_priv_fault。
wire        data_trans_dirty_fault;                                                                 // 声明内部信号 data_trans_dirty_fault。
wire        data_trans_page_invalid;                                                                // 声明内部信号 data_trans_page_invalid。
wire        data_trans_tlb_miss;                                                                    // 声明内部信号 data_trans_tlb_miss。
wire [7:0]  es_store_diff_en;                                                                       // 声明内部信号 es_store_diff_en。
wire [31:0] es_store_diff_data;                                                                     // 声明内部信号 es_store_diff_data。

wire        addr_trans_refetch_csr; // CSR修改地址翻译状态，旧取指需要丢弃并重新翻译
wire        cacop_valid_raw = ds_to_es_bus_r.inst_cacop; // ID传来的CACOP属性；真正发给cache还要等EX有效且MEM可接收
wire        es_inst_ibar = ds_to_es_bus_r.inst_ibar;                                                // 声明内部信号 es_inst_ibar、ds_to_es_bus_r、inst_ibar。

wire        es_is_cnt_inst = ds_to_es_bus_r.is_cnt_inst;                                            // 声明内部信号 es_is_cnt_inst、ds_to_es_bus_r、is_cnt_inst。
wire        es_is_csr_rstat = ds_to_es_bus_r.is_csr_rstat;                                          // 声明内部信号 es_is_csr_rstat、ds_to_es_bus_r、is_csr_rstat。

// CSR/IBAR refetch只和本条CSR/IBAR是否合法、以及更老级flush有关。
// 它不需要等待本条数据访存异常判断；CSR/IBAR与load/store/CACOP数据异常互斥，
// 把es_data_ale/es_data_tlb_ex并进来会形成 EX数据TLB -> 前端refetch 的假组合依赖。
assign addr_trans_refetch_blocked = (es_valid && (es_id_ex | es_ertn_flush))                        // 组合生成 addr_trans_refetch_blocked。
                                  | ms_is_ex | wb_redirect_req | ws_idle_op;
assign addr_trans_refetch_req   = (addr_trans_refetch_csr | es_inst_ibar) & es_valid & ~addr_trans_refetch_blocked; // 组合生成 addr_trans_refetch_req。
`ifdef MYCPU_DISABLE_TLB_MMU
assign addr_trans_refetch_csr = 1'b0;                                                               // 组合生成 addr_trans_refetch_csr。
`else
assign addr_trans_refetch_csr = es_csr_we_r & ((es_csr_wnum == 16'h00 )// CRMD：直接地址/分页模式改变
                                  | (es_csr_wnum == 16'h18 )// ASID：TLB查询地址空间改变
                                  | (es_csr_wnum == 16'h180)// DMW0：直接映射窗口0改变
                                  | (es_csr_wnum == 16'h181));// DMW1：直接映射窗口1改变
`endif
assign addr_trans_refetch_pc = es_pc + 32'h4;                                                       // 组合生成 addr_trans_refetch_pc。


// EX级存在会冲刷更年轻指令的事件：异常或ERTN。必须用es_valid门控，
// 否则EX被冲空后，旧流水线bus里残留的ex位可能继续影响ID/EX副作用判断。
assign es_is_ex    = es_valid && (es_ex | es_ertn_flush);                                           // 组合生成 es_is_ex。
// 副作用门控刻意不包含EX live selfloop INT：
// selfloop INT仍通过es_ex/es_is_ex提交异常并抑制分支flush；但自环分支本身没有
// store/CACOP/CSR/MD副作用，若让has_int进入这里，会把CSR中断组合路径拖进数据请求时序。
assign es_side_effect_blocked = es_valid && (es_data_ale | es_data_tlb_ex | es_id_ex | es_ertn_flush); // 组合生成 es_side_effect_blocked。
// 更老或本级已经出现会冲刷年轻指令的事件时，本级不能再发store/CACOP/CSR写等副作用。
// idle_lock只负责IDLE等待期间暂停IF；后端年轻流水在ws_idle_op提交当拍已经被清空。
assign side_effect_blocked   = es_side_effect_blocked | ms_is_ex | wb_redirect_req | ws_idle_op;    // 组合生成 side_effect_blocked。
// sc.w在LLbit=0时失败：不发store，写回结果为0
assign sc_w_fail          = es_inst_sc_w & ~LLbit;                                                  // 组合生成 sc_w_fail。
assign data_load_active   = es_valid && es_res_from_mem;                                            // 组合生成 data_load_active。
assign data_store_active  = es_valid && es_mem_we_raw && ~sc_w_fail;                                // 组合生成 data_store_active。
assign data_access_active = data_load_active | data_store_active;                                   // 组合生成 data_access_active。
assign es_mem_we          = es_mem_we_raw && ~side_effect_blocked && es_valid && ~sc_w_fail;        // 组合生成 es_mem_we。

wire data_align_check_en = data_access_active && ~es_id_ex;                                         // 声明内部信号 data_align_check_en、data_access_active、es_id_ex。
wire data_align_word = ~es_mem_is_h && ~es_mem_is_b;                                                // 声明内部信号 data_align_word、es_mem_is_h、es_mem_is_b。
wire data_align_half =  es_mem_is_h;                                                                // 声明内部信号 data_align_half、es_mem_is_h。
wire data_word_unaligned = |data_access_vaddr[1:0];                                                 // 声明内部信号 data_word_unaligned、data_access_vaddr。
wire data_half_unaligned =  data_access_vaddr[0];                                                   // 声明内部信号 data_half_unaligned、data_access_vaddr。

assign es_addr_ex = es_fetch_ex | es_data_ale | es_data_tlb_ex;                                     // 组合生成 es_addr_ex。
assign es_badv = es_fetch_ex ? es_id_badv                                                           // 组合生成 es_badv。
               : es_data_ale ? es_data_ale_badv
               : es_data_tlb_ex ? es_data_tlb_badv
                             : 32'b0;

// data_sram_req_addr由文件末尾“数据地址翻译/TLB裁剪边界”统一生成。
assign data_sram_addr = data_sram_req_addr;                                                         // 组合生成 data_sram_addr。

assign es_data_ale = data_align_check_en                                                            // 组合生成 es_data_ale。
                   && ((data_align_word && data_word_unaligned)
                    || (data_align_half && data_half_unaligned));
assign es_data_ale_badv   = es_data_ale ? data_access_vaddr : 32'b0;                                // 组合生成 es_data_ale_badv。
wire es_br_taken_raw;                                                                               // 声明内部信号 es_br_taken_raw。
wire es_br_self_loop;                                                                               // 声明内部信号 es_br_self_loop。
wire es_int_ex = has_int && es_valid && !es_id_ex && !es_ertn_flush                                 // 声明内部信号 es_valid、es_id_ex、es_ertn_flush。
              && es_br_self_loop
              && !(ms_is_ex | wb_redirect_req | ws_idle_op);
assign es_ex       = es_data_ale | es_data_tlb_ex | es_int_ex | es_id_ex;                           // 组合生成 es_ex。
assign es_ecode    = es_data_ale ? 6'h09                                                            // 组合生成 es_ecode。
                   : data_tlb_miss_ex    ? 6'h3f
                   : data_tlb_priv_ex      ? 6'h07
                   : data_tlb_dirty_ex        ? 6'h04
                   : data_tlb_invalid_ex        ? (es_mem_we_raw ? 6'h02 : 6'h01)
                   : es_int_ex   ? 6'h00
                                 : es_id_ecode;//TODO：其实优先级最高的应该是id ecode传过来的信息，后续可以看看能不能利用这个优先级抑制或者打散这条链
assign es_esubcode = es_data_ale  ? 9'h00                                                           // 组合生成 es_esubcode。
                                 : es_id_esubcode;
assign es_gr_we    = (es_data_ale | es_data_tlb_ex) ? 1'b0                                          // 组合生成 es_gr_we。
                                                              : es_gr_we_raw;

assign es_csr_we = es_csr_we_r & es_valid & ~side_effect_blocked;                                   // 组合生成 es_csr_we。
assign es_csr_wnum = ds_to_es_bus_r.csr_num;                                                        // 组合生成 es_csr_wnum。
assign cacop_code = ds_to_es_bus_r.cacop_code;                                                      // 组合生成 cacop_code。
 
assign es_to_ds_dest = es_valid ? es_dest : 5'b0;                                                   // 组合生成 es_to_ds_dest。

// 原始es_md_alu_op只说明“译码上是乘除指令”。
// 若更老流水级已经要求冲刷，本级指令不能再启动多周期乘除单元，因此这里先做一次使能过滤。
assign es_md_alu_op_allowed = es_md_alu_op & {7{~side_effect_blocked}};                             // 组合生成 es_md_alu_op_allowed。
assign es_uses_md_alu      = |es_md_alu_op_allowed;                                                 // 组合生成 es_uses_md_alu。

wire [31:0] es_alu_src1   ;                                                                         // 声明内部信号 es_alu_src1。
wire [31:0] es_alu_src2   ;                                                                         // 声明内部信号 es_alu_src2。
wire [31:0] es_alu1_result;                                                                         // 声明内部信号 es_alu1_result。
wire [31:0] es_alu2_result;                                                                         // 声明内部信号 es_alu2_result。
wire [31:0] es_addr_result;                                                                         // 声明内部信号 es_addr_result。
wire [31:0] es_slot1_alu_src1 = ds_to_es_bus_r.slot1_src1_from_slot0                                // 声明内部信号 es_slot1_alu_src1、ds_to_es_bus_r、slot1_src1_from_slot0。
                               ? es_alu1_result : ds_to_es_bus_r.slot1_alu_src1;
wire [31:0] es_slot1_alu_src2 = ds_to_es_bus_r.slot1_src2_from_slot0                                // 声明内部信号 es_slot1_alu_src2、ds_to_es_bus_r、slot1_src2_from_slot0。
                               ? es_alu1_result : ds_to_es_bus_r.slot1_alu_src2;
wire [31:0] es_slot1_alu_result;                                                                    // 声明内部信号 es_slot1_alu_result。
alu u_slot1_alu(                                                                                    // 实例化 alu 子模块。
    .alu_op     (ds_to_es_bus_r.slot1_alu_op),
    .alu_src1   (es_slot1_alu_src1),
    .alu_src2   (es_slot1_alu_src2),
    .alu_result (es_slot1_alu_result)
);
wire [ 1:0] byte_addr = es_addr_result[1:0]; // 访存地址低两位，用来选择字节/半字写使能

assign mem_data = es_valid & es_res_from_mem;                                                       // 组合生成 mem_data。
assign es_store_diff_en = (es_mem_we_raw && ~sc_w_fail) ?                                           // 组合生成 es_store_diff_en。
                          {4'b0, es_inst_sc_w, ~(es_mem_is_h | es_mem_is_b), es_mem_is_h, es_mem_is_b} :
                          8'b0;
assign es_store_diff_data = data_sram_wdata & {{8{data_sram_byte_we[3]}},                           // 组合生成 es_store_diff_data。
                                               {8{data_sram_byte_we[2]}},
                                               {8{data_sram_byte_we[1]}},
                                               {8{data_sram_byte_we[0]}}};//difftest这么要求的
// EX -> MEM流水线总线。逐字段赋值比手写拼包更适合继续做TLB字段裁剪。
assign es_to_ms_bus.store_diff_data = es_store_diff_data;                                           // 组合生成 es_to_ms_bus.store_diff_data。
assign es_to_ms_bus.store_diff_en   = es_store_diff_en;                                             // 组合生成 es_to_ms_bus.store_diff_en。
assign es_to_ms_bus.st_vaddr        = data_access_vaddr;                                            // 组合生成 es_to_ms_bus.st_vaddr。
assign es_to_ms_bus.data_addr_pa    = data_sram_req_addr;                                           // 组合生成 es_to_ms_bus.data_addr_pa。
assign es_to_ms_bus.data_request_generation = data_request_generation;                              // 组合生成 es_to_ms_bus.data_request_generation。
assign es_to_ms_bus.data_request_valid      = data_sram_req && data_sram_addr_ok;                   // 组合生成 es_to_ms_bus.data_request_valid。

assign es_to_ms_bus.idle            = es_idle;                                                      // 组合生成 es_to_ms_bus.idle。
assign es_to_ms_bus.is_csr_rstat    = es_is_csr_rstat;                                              // 组合生成 es_to_ms_bus.is_csr_rstat。
assign es_to_ms_bus.is_cnt_inst     = es_is_cnt_inst;                                               // 组合生成 es_to_ms_bus.is_cnt_inst。
assign es_to_ms_bus.csr_wdata       = es_csr_wdata;                                                 // 组合生成 es_to_ms_bus.csr_wdata。
assign es_to_ms_bus.csr_wnum        = es_csr_wnum;                                                  // 组合生成 es_to_ms_bus.csr_wnum。
assign es_to_ms_bus.csr_we          = es_csr_we_r;                                                  // 组合生成 es_to_ms_bus.csr_we。
assign es_to_ms_bus.inst_ll_w       = es_inst_ll_w;                                                 // 组合生成 es_to_ms_bus.inst_ll_w。
assign es_to_ms_bus.inst_sc_w       = es_inst_sc_w;                                                 // 组合生成 es_to_ms_bus.inst_sc_w。
assign es_to_ms_bus.cacop_valid     = cacop_valid;                                                  // 组合生成 es_to_ms_bus.cacop_valid。
assign es_to_ms_bus.vaddr_ex        = es_any_tlb_ex;                                                // 组合生成 es_to_ms_bus.vaddr_ex。
assign es_to_ms_bus.sram_req        = data_sram_req;                                                // 组合生成 es_to_ms_bus.sram_req。
assign es_to_ms_bus.data_mem_type   = data_mem_type;                                                // 组合生成 es_to_ms_bus.data_mem_type。
assign es_to_ms_bus.badv            = es_badv;                                                      // 组合生成 es_to_ms_bus.badv。
assign es_to_ms_bus.error_addr      = es_addr_ex;                                                   // 组合生成 es_to_ms_bus.error_addr。
assign es_to_ms_bus.esubcode        = es_esubcode;                                                  // 组合生成 es_to_ms_bus.esubcode。
assign es_to_ms_bus.ecode           = es_ecode;                                                     // 组合生成 es_to_ms_bus.ecode。
assign es_to_ms_bus.ex              = es_ex;                                                        // 组合生成 es_to_ms_bus.ex。
assign es_to_ms_bus.ertn_flush      = es_ertn_flush;                                                // 组合生成 es_to_ms_bus.ertn_flush。
assign es_to_ms_bus.byte_addr       = byte_addr;                                                    // 组合生成 es_to_ms_bus.byte_addr。
assign es_to_ms_bus.mem_is_b        = es_mem_is_b;                                                  // 组合生成 es_to_ms_bus.mem_is_b。
assign es_to_ms_bus.mem_is_h        = es_mem_is_h;                                                  // 组合生成 es_to_ms_bus.mem_is_h。
assign es_to_ms_bus.mem_is_u        = es_mem_is_u;                                                  // 组合生成 es_to_ms_bus.mem_is_u。
assign es_to_ms_bus.res_from_mem    = es_res_from_mem;                                              // 组合生成 es_to_ms_bus.res_from_mem。
assign es_to_ms_bus.gr_we           = es_gr_we;                                                     // 组合生成 es_to_ms_bus.gr_we。
assign es_to_ms_bus.dest            = es_dest;                                                      // 组合生成 es_to_ms_bus.dest。
assign es_to_ms_bus.result          = es_result;                                                    // 组合生成 es_to_ms_bus.result。
assign es_to_ms_bus.pc              = es_pc;                                                        // 组合生成 es_to_ms_bus.pc。
assign es_to_ms_bus.slot1_valid     = ds_to_es_bus_r.slot1_valid                                    // 组合生成 es_to_ms_bus.slot1_valid。
                                    && !es_ex && !es_br_flush;
`ifdef SIMULATION
assign es_to_ms_bus.slot1_verify_id         = ds_to_es_bus_r.slot1_verify_id;                       // 组合生成 es_to_ms_bus.slot1_verify_id。
assign es_to_ms_bus.slot1_verify_generation = ds_to_es_bus_r.slot1_verify_generation;               // 组合生成 es_to_ms_bus.slot1_verify_generation。
assign es_to_ms_bus.inst                    = ds_to_es_bus_r.inst;                                  // 组合生成 es_to_ms_bus.inst。
`endif
assign es_to_ms_bus.slot1_pc        = ds_to_es_bus_r.slot1_pc;                                      // 组合生成 es_to_ms_bus.slot1_pc。
assign es_to_ms_bus.slot1_inst      = ds_to_es_bus_r.slot1_inst;                                    // 组合生成 es_to_ms_bus.slot1_inst。
assign es_to_ms_bus.slot1_rf_we     = ds_to_es_bus_r.slot1_rf_we;                                   // 组合生成 es_to_ms_bus.slot1_rf_we。
assign es_to_ms_bus.slot1_rf_waddr  = ds_to_es_bus_r.slot1_rf_waddr;                                // 组合生成 es_to_ms_bus.slot1_rf_waddr。
assign es_to_ms_bus.slot1_rf_wdata  = es_slot1_alu_result;                                          // 组合生成 es_to_ms_bus.slot1_rf_wdata。

assign es_to_ds_value = es_result;                                                                  // 组合生成 es_to_ds_value。
assign es_slot1_rf_we = es_valid && ds_to_es_bus_r.slot1_valid                                      // 组合生成 es_slot1_rf_we。
                      && ds_to_es_bus_r.slot1_rf_we
                      && !es_ex && !es_br_flush;
assign es_slot1_rf_waddr = ds_to_es_bus_r.slot1_rf_waddr;                                           // 组合生成 es_slot1_rf_waddr。
assign es_slot1_rf_wdata = es_slot1_alu_result;                                                     // 组合生成 es_slot1_rf_wdata。
`ifdef SIMULATION
assign verify_slot1_kill_valid = es_to_ms_valid && ms_allowin                                       // 组合生成 verify_slot1_kill_valid。
                               && ds_to_es_bus_r.slot1_valid
                               && (es_ex || es_br_flush);
assign verify_slot1_kill_id = ds_to_es_bus_r.slot1_verify_id;                                       // 组合生成 verify_slot1_kill_id。
assign verify_slot1_kill_generation = ds_to_es_bus_r.slot1_verify_generation;                       // 组合生成 verify_slot1_kill_generation。
`endif

// synthesis translate_off
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!reset && es_valid && ds_to_es_bus_r.slot1_valid) begin                                     // 条件成立时执行该分支。
        if (addr_trans_refetch_req)                                                                 // 条件成立时执行该分支。
            $fatal(1, "serializing slot0 carried slot1 into an EX refetch");
        if ((es_ex || es_br_flush) && es_to_ms_bus.slot1_valid)                                     // 条件成立时执行该分支。
            $fatal(1, "slot0 EX kill did not invalidate attached slot1");
    end
end
// synthesis translate_on

// EX级握手：
// - load/store/CACOP属于数据侧请求，必须等cache/SRAM地址通道用addr_ok接收；
// - 非数据侧请求只需要等乘除单元ready。md_result_ready对普通ALU指令为1。
assign data_addr_handshake_needed = ~side_effect_blocked && (data_access_active | (es_valid && cacop_valid_raw)); // 组合生成 data_addr_handshake_needed。
assign es_ready_go    = data_addr_handshake_needed ? data_sram_addr_ok                              // 组合生成 es_ready_go。
                                                   : md_result_ready;//普通alu的话这里就始终是高
assign es_allowin     = !es_valid || es_ready_go && ms_allowin;                                     // 组合生成 es_allowin。
assign es_to_ms_valid =  es_valid && es_ready_go;                                                   // 组合生成 es_to_ms_valid。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        es_valid <= 1'b0;                                                                           // 时钟沿更新 es_valid。
        ds_to_es_bus_r <= '{default: '0};                                                           // 时钟沿更新 ds_to_es_bus_r。
    end
    else if (wb_redirect_req | ws_idle_op) begin                                                    // 条件成立时执行该分支。
        es_valid <= 1'b0; // 冲掉EX级年轻指令
    end
    else if (es_allowin) begin                                                                      // 条件成立时执行该分支。
        es_valid <= ds_to_es_valid;                                                                 // 时钟沿更新 es_valid。
    end

    if (ds_to_es_valid && es_allowin) begin                                                         // 条件成立时执行该分支。
        ds_to_es_bus_r <= ds_to_es_bus;                                                             // 时钟沿更新 ds_to_es_bus_r。
    end
end

assign es_alu_src1 = es_csr_xchg ? (es_csr_data & ~es_rj_value)//指的是csr的旧数据
                   : es_src1_is_pc   ? es_pc[31:0]
                                     : es_rj_value;

// CSRXCHG写CSR的语义是：(old_csr & ~mask) | (new_value & mask)，这里复用OR类ALU完成合成。
assign es_alu_src2 = es_csr_xchg ? (es_rkd_value & es_rj_value)                                     // 组合生成 es_alu_src2。
                   : es_src2_is_imm ? es_imm :
                                      es_rkd_value;

// 普通整数ALU
alu u_alu1(                                                                                         // 实例化 alu 子模块。
    .alu_op     (es_alu_op    ),
    .alu_src1   (es_alu_src1  ),
    .alu_src2   (es_alu_src2  ),
    .alu_result (es_alu1_result)
    );

// load/store/CACOP地址固定是rj + si12，单独计算，避免复用通用ALU时把PC/CSR选择控制串进数据TLB路径。
assign es_addr_result = es_rj_value + es_imm;                                                       // 组合生成 es_addr_result。

// 乘除法多周期执行单元
md_alu u_alu2(                                                                                      // 实例化 md_alu 子模块。
  .clk            (clk           ),
  .reset          (reset         ),
  .md_alu_op      (es_md_alu_op_allowed),
  .alu_src1       (es_alu_src1   ),
  .alu_src2       (es_alu_src2   ),
  .es_allowin     (es_allowin    ),
  .es_valid       (es_valid      ),
  .ds_to_es_valid (ds_to_es_valid),
  .md_alu_valid   (md_result_ready),
  .md_alu_result  (es_alu2_result)
    );

wire [3:0] data_sram_h_we = byte_addr[1] ? 4'b1100 : 4'b0011;                                       // 声明内部信号 byte_addr、b1100、b0011。
wire [3:0] data_sram_b_we = (byte_addr == 2'b00) ? 4'b0001                                          // 声明内部信号 byte_addr、b00、b0001。
                           : (byte_addr == 2'b01) ? 4'b0010
                           : (byte_addr == 2'b10) ? 4'b0100
                                                  : 4'b1000;

wire [3:0] data_sram_byte_we = es_mem_is_h ? data_sram_h_we                                         // 声明内部信号 data_sram_byte_we、es_mem_is_h、data_sram_h_we。
                              : es_mem_is_b ? data_sram_b_we
                              :      /*is_w*/ 4'b1111;

assign es_csr_wdata    = es_alu1_result;                                                            // 组合生成 es_csr_wdata。

assign es_result       = es_inst_sc_w ? {31'b0, LLbit}                                              // 组合生成 es_result。
                       : es_result_from_csr ? es_csr_data 
                       : es_uses_md_alu ? es_alu2_result
                                   : es_alu1_result;

assign data_sram_size  = es_mem_is_h ? 2'b01                                                        // 组合生成 data_sram_size。
                       : es_mem_is_b ? 2'b00
                       :      /*is_w*/ 2'b10;
assign data_sram_wr    = es_mem_we;                                                                 // 组合生成 data_sram_wr。
// 只有EX指令能进入MEM时才启动cache副作用。
// 否则MEM若正被阻塞，cache可能先完成CACOP，而MEM还没开始等待对应data_ok。
assign cacop_valid     = cacop_valid_raw && ~side_effect_blocked && es_valid && ms_allowin;         // 组合生成 cacop_valid。
assign ibar_flush      = es_inst_ibar && ~side_effect_blocked && es_valid && ms_allowin;            // 组合生成 ibar_flush。
assign data_sram_req   = data_addr_handshake_needed && ms_allowin && ~cacop_valid;                  // 组合生成 data_sram_req。
assign data_sram_wstrb = es_mem_we ? data_sram_byte_we : 4'h0;                                      // 组合生成 data_sram_wstrb。
assign data_access_vaddr= es_addr_result;                                                           // 组合生成 data_access_vaddr。
assign data_sram_wdata = es_mem_is_h ? {2{es_rkd_value[15:0]}}                                      // 组合生成 data_sram_wdata。
                       : es_mem_is_b ? {4{es_rkd_value[ 7:0]}}
                       :      /*is_w*/    es_rkd_value[31:0];

// EX级分支判断。
wire        es_br_rj_eq_rkd;                                                                        // 声明内部信号 es_br_rj_eq_rkd。
wire        es_br_rj_lt_rkd;                                                                        // 声明内部信号 es_br_rj_lt_rkd。
wire        es_br_rj_lt_rkd_u;                                                                      // 声明内部信号 es_br_rj_lt_rkd_u。
assign es_br_rj_eq_rkd   = (es_rj_value == es_rkd_value);                                           // 组合生成 es_br_rj_eq_rkd。
assign es_br_rj_lt_rkd   = ($signed(es_rj_value) < $signed(es_rkd_value));                          // 组合生成 es_br_rj_lt_rkd。
assign es_br_rj_lt_rkd_u = (es_rj_value < es_rkd_value);                                            // 组合生成 es_br_rj_lt_rkd_u。
wire es_br_taken_w;                                                                                 // 声明内部信号 es_br_taken_w。
wire es_br_taken_by_cond;                                                                           // 声明内部信号 es_br_taken_by_cond。
wire es_br_is_branch;                                                                               // 声明内部信号 es_br_is_branch。
wire [31:0] es_br_actual_target;                                                                    // 声明内部信号 es_br_actual_target。
wire        es_br_mispredict;                                                                       // 声明内部信号 es_br_mispredict。
wire        es_bpu_clear_wrong_hit;                                                                 // 声明内部信号 es_bpu_clear_wrong_hit。
assign es_br_taken_by_cond = es_br_op.uncond_pc                                                     // 组合生成 es_br_taken_by_cond。
                            | (es_br_op.beq  &&  es_br_rj_eq_rkd )
                            | (es_br_op.bne  && !es_br_rj_eq_rkd )
                            | (es_br_op.blt  &&  es_br_rj_lt_rkd )
                            | (es_br_op.bge  && !es_br_rj_lt_rkd )
                            | (es_br_op.bltu &&  es_br_rj_lt_rkd_u)
                            | (es_br_op.bgeu && !es_br_rj_lt_rkd_u)
                            |  es_br_op.jirl;
assign es_br_is_branch = es_br_op.uncond_pc                                                         // 组合生成 es_br_is_branch。
                        | es_br_op.beq | es_br_op.bne | es_br_op.blt | es_br_op.bge
                        | es_br_op.bltu | es_br_op.bgeu | es_br_op.jirl;
assign es_br_taken_raw = es_valid && es_br_taken_by_cond;                                           // 组合生成 es_br_taken_raw。
assign es_br_actual_target = es_br_op.jirl ? (es_rj_value + es_br_offs)   // jirl
                                           : (es_pc       + es_br_offs);  // b/bl/条件分支
assign es_br_self_loop = es_br_taken_raw && (es_br_actual_target == es_pc);                         // 组合生成 es_br_self_loop。
assign es_br_taken_w = es_br_taken_raw && ~es_is_ex;                                                // 组合生成 es_br_taken_w。
assign es_br_mispredict = (es_br_taken_w != es_br_pred_taken)                                       // 组合生成 es_br_mispredict。
                        | (es_br_taken_w && es_br_pred_taken
                        && (es_br_actual_target != es_br_pred_target));
assign es_br_flush  = es_valid && ~es_is_ex && es_br_mispredict;                                    // 组合生成 es_br_flush。
assign es_br_target = es_br_taken_w ? es_br_actual_target : (es_pc + 32'h4);                        // 组合生成 es_br_target。
assign es_bpu_clear_wrong_hit = es_valid && ~es_is_ex && !es_br_is_branch && es_br_pred_taken;      // 组合生成 es_bpu_clear_wrong_hit。
assign bpu_update.valid     = es_valid && ~es_is_ex && (es_br_is_branch | es_bpu_clear_wrong_hit);  // 组合生成 bpu_update.valid。
assign bpu_update.is_branch = es_br_is_branch;                                                      // 组合生成 bpu_update.is_branch。
assign bpu_update.is_cond   = es_br_is_cond;                                                        // 组合生成 bpu_update.is_cond。
assign bpu_update.is_call   = es_br_is_call;                                                        // 组合生成 bpu_update.is_call。
assign bpu_update.is_return = es_br_is_return;                                                      // 组合生成 bpu_update.is_return。
assign bpu_update.is_jirl   = es_br_op.jirl;                                                        // 组合生成 bpu_update.is_jirl。
assign bpu_update.taken     = es_br_taken_w;                                                        // 组合生成 bpu_update.taken。
assign bpu_update.pc        = es_pc;                                                                // 组合生成 bpu_update.pc。
assign bpu_update.target    = es_br_actual_target;                                                  // 组合生成 bpu_update.target。


// ============================================================================
// EX级TLB管理字段集中裁剪边界
// ============================================================================
// 这些字段只服务TLB管理指令和TLB相关CSR专用写回，真正写TLB仍在WB精确提交。
// no-TLB构建时，结构体字段本身被预处理裁掉，不再需要在主流程里接0。
`ifdef MYCPU_DISABLE_TLB_MMU
assign es_has_tlb_op = 1'b0;                                                                        // 组合生成 es_has_tlb_op。
`else
wire        es_is_tlbwr      = ds_to_es_bus_r.is_tlbwr;                                             // 声明内部信号 es_is_tlbwr、ds_to_es_bus_r、is_tlbwr。
wire [18:0] es_vppn          = ds_to_es_bus_r.tlb_vppn;                                             // 声明内部信号 es_vppn、ds_to_es_bus_r、tlb_vppn。
wire [ 9:0] es_asid          = ds_to_es_bus_r.tlb_asid;                                             // 声明内部信号 es_asid、ds_to_es_bus_r、tlb_asid。
wire        es_g             = ds_to_es_bus_r.tlb_g;                                                // 声明内部信号 es_g、ds_to_es_bus_r、tlb_g。
wire [19:0] es_ppn0          = ds_to_es_bus_r.tlb_ppn0;                                             // 声明内部信号 es_ppn0、ds_to_es_bus_r、tlb_ppn0。
wire [ 1:0] es_plv0          = ds_to_es_bus_r.tlb_plv0;                                             // 声明内部信号 es_plv0、ds_to_es_bus_r、tlb_plv0。
wire [ 1:0] es_mat0          = ds_to_es_bus_r.tlb_mat0;                                             // 声明内部信号 es_mat0、ds_to_es_bus_r、tlb_mat0。
wire        es_d0            = ds_to_es_bus_r.tlb_d0;                                               // 声明内部信号 es_d0、ds_to_es_bus_r、tlb_d0。
wire        es_v0            = ds_to_es_bus_r.tlb_v0;                                               // 声明内部信号 es_v0、ds_to_es_bus_r、tlb_v0。
wire [19:0] es_ppn1          = ds_to_es_bus_r.tlb_ppn1;                                             // 声明内部信号 es_ppn1、ds_to_es_bus_r、tlb_ppn1。
wire [ 1:0] es_plv1          = ds_to_es_bus_r.tlb_plv1;                                             // 声明内部信号 es_plv1、ds_to_es_bus_r、tlb_plv1。
wire [ 1:0] es_mat1          = ds_to_es_bus_r.tlb_mat1;                                             // 声明内部信号 es_mat1、ds_to_es_bus_r、tlb_mat1。
wire        es_d1            = ds_to_es_bus_r.tlb_d1;                                               // 声明内部信号 es_d1、ds_to_es_bus_r、tlb_d1。
wire        es_v1            = ds_to_es_bus_r.tlb_v1;                                               // 声明内部信号 es_v1、ds_to_es_bus_r、tlb_v1。
wire [`TLB_IDX_W -1:0] es_index = ds_to_es_bus_r.tlb_index;                                         // 声明内部信号 es_index、ds_to_es_bus_r、tlb_index。
wire [ 5:0] es_ps            = ds_to_es_bus_r.tlb_ps;                                               // 声明内部信号 es_ps、ds_to_es_bus_r、tlb_ps。
wire        es_ne            = ds_to_es_bus_r.tlb_ne;                                               // 声明内部信号 es_ne、ds_to_es_bus_r、tlb_ne。
wire        es_we_tlbidx     = ds_to_es_bus_r.we_tlbidx;                                            // 声明内部信号 es_we_tlbidx、ds_to_es_bus_r、we_tlbidx。
wire        es_we_tlbehi     = ds_to_es_bus_r.we_tlbehi;                                            // 声明内部信号 es_we_tlbehi、ds_to_es_bus_r、we_tlbehi。
wire        es_we_tlbelo0    = ds_to_es_bus_r.we_tlbelo0;                                           // 声明内部信号 es_we_tlbelo0、ds_to_es_bus_r、we_tlbelo0。
wire        es_we_tlbelo1    = ds_to_es_bus_r.we_tlbelo1;                                           // 声明内部信号 es_we_tlbelo1、ds_to_es_bus_r、we_tlbelo1。
wire        es_we_asid       = ds_to_es_bus_r.we_asid;                                              // 声明内部信号 es_we_asid、ds_to_es_bus_r、we_asid。
wire        es_invtlb        = ds_to_es_bus_r.invtlb;                                               // 声明内部信号 es_invtlb、ds_to_es_bus_r、invtlb。
wire [ 4:0] es_invtlb_op     = ds_to_es_bus_r.invtlb_op;                                            // 声明内部信号 es_invtlb_op、ds_to_es_bus_r、invtlb_op。
wire [ 9:0] es_invtlb_asid   = ds_to_es_bus_r.invtlb_asid;                                          // 声明内部信号 es_invtlb_asid、ds_to_es_bus_r、invtlb_asid。
wire [18:0] es_invtlb_vppn   = ds_to_es_bus_r.invtlb_vppn;                                          // 声明内部信号 es_invtlb_vppn、ds_to_es_bus_r、invtlb_vppn。
wire        es_is_tlbfill    = ds_to_es_bus_r.is_tlbfill;                                           // 声明内部信号 es_is_tlbfill、ds_to_es_bus_r、is_tlbfill。
wire [`TLB_IDX_W -1:0] es_tlbfill_index = ds_to_es_bus_r.tlbfill_index;                             // 声明内部信号 es_tlbfill_index、ds_to_es_bus_r、tlbfill_index。

// TLB写使能和写数据后移到WB精确提交；EX这里只生成给ID冒险检测用的“有TLB相关操作”标记。
assign es_has_tlb_op = es_valid & (es_is_tlbwr | es_is_tlbfill | es_invtlb                          // 组合生成 es_has_tlb_op。
                                | es_we_tlbidx | es_we_tlbehi | es_we_tlbelo0
                                | es_we_tlbelo1 | es_we_asid);

assign es_to_ms_bus.invtlb          = es_invtlb;                                                    // 组合生成 es_to_ms_bus.invtlb。
assign es_to_ms_bus.invtlb_op       = es_invtlb_op;                                                 // 组合生成 es_to_ms_bus.invtlb_op。
assign es_to_ms_bus.invtlb_asid     = es_invtlb_asid;                                               // 组合生成 es_to_ms_bus.invtlb_asid。
assign es_to_ms_bus.invtlb_vppn     = es_invtlb_vppn;                                               // 组合生成 es_to_ms_bus.invtlb_vppn。
assign es_to_ms_bus.is_tlbwr        = es_is_tlbwr;                                                  // 组合生成 es_to_ms_bus.is_tlbwr。
assign es_to_ms_bus.we_tlbidx       = es_we_tlbidx;                                                 // 组合生成 es_to_ms_bus.we_tlbidx。
assign es_to_ms_bus.we_tlbehi       = es_we_tlbehi;                                                 // 组合生成 es_to_ms_bus.we_tlbehi。
assign es_to_ms_bus.we_tlbelo0      = es_we_tlbelo0;                                                // 组合生成 es_to_ms_bus.we_tlbelo0。
assign es_to_ms_bus.we_tlbelo1      = es_we_tlbelo1;                                                // 组合生成 es_to_ms_bus.we_tlbelo1。
assign es_to_ms_bus.we_asid         = es_we_asid;                                                   // 组合生成 es_to_ms_bus.we_asid。
assign es_to_ms_bus.tlb_ne          = es_ne;                                                        // 组合生成 es_to_ms_bus.tlb_ne。
assign es_to_ms_bus.tlb_index       = es_index;                                                     // 组合生成 es_to_ms_bus.tlb_index。
assign es_to_ms_bus.tlb_vppn        = es_vppn;                                                      // 组合生成 es_to_ms_bus.tlb_vppn。
assign es_to_ms_bus.tlb_ps          = es_ps;                                                        // 组合生成 es_to_ms_bus.tlb_ps。
assign es_to_ms_bus.tlb_asid        = es_asid;                                                      // 组合生成 es_to_ms_bus.tlb_asid。
assign es_to_ms_bus.tlb_g           = es_g;                                                         // 组合生成 es_to_ms_bus.tlb_g。
assign es_to_ms_bus.tlb_ppn0        = es_ppn0;                                                      // 组合生成 es_to_ms_bus.tlb_ppn0。
assign es_to_ms_bus.tlb_plv0        = es_plv0;                                                      // 组合生成 es_to_ms_bus.tlb_plv0。
assign es_to_ms_bus.tlb_mat0        = es_mat0;                                                      // 组合生成 es_to_ms_bus.tlb_mat0。
assign es_to_ms_bus.tlb_d0          = es_d0;                                                        // 组合生成 es_to_ms_bus.tlb_d0。
assign es_to_ms_bus.tlb_v0          = es_v0;                                                        // 组合生成 es_to_ms_bus.tlb_v0。
assign es_to_ms_bus.tlb_ppn1        = es_ppn1;                                                      // 组合生成 es_to_ms_bus.tlb_ppn1。
assign es_to_ms_bus.tlb_plv1        = es_plv1;                                                      // 组合生成 es_to_ms_bus.tlb_plv1。
assign es_to_ms_bus.tlb_mat1        = es_mat1;                                                      // 组合生成 es_to_ms_bus.tlb_mat1。
assign es_to_ms_bus.tlb_d1          = es_d1;                                                        // 组合生成 es_to_ms_bus.tlb_d1。
assign es_to_ms_bus.tlb_v1          = es_v1;                                                        // 组合生成 es_to_ms_bus.tlb_v1。
assign es_to_ms_bus.tlbfill_index   = es_tlbfill_index;                                             // 组合生成 es_to_ms_bus.tlbfill_index。
assign es_to_ms_bus.is_tlbfill      = es_is_tlbfill;                                                // 组合生成 es_to_ms_bus.is_tlbfill。
`endif

// ============================================================================
// 数据地址翻译/TLB裁剪边界
// ============================================================================
// 这一段集中处理EX级数据访问的VA->PA翻译、TLB查询端口2、DMW、访存属性和数据翻译异常。
// 后续若按测试集裁掉MMU/TLB，优先从这里和流水线bus里的TLB管理字段一起包宏。
`ifdef MYCPU_DISABLE_TLB_MMU
wire data_no_tlb_direct = crmd_da && !crmd_pg;                                                      // 声明内部信号 data_no_tlb_direct、crmd_da、crmd_pg。
wire data_no_tlb_dmw0 = !data_no_tlb_direct                                                         // 声明内部信号 data_no_tlb_dmw0、data_no_tlb_direct。
                      && data_access_vaddr[31:29] == dmw0_vseg
                      && ((dmw0_plv0 && crmd_plv == 2'b00)
                       || (dmw0_plv3 && crmd_plv == 2'b11));
wire data_no_tlb_dmw1 = !data_no_tlb_direct                                                         // 声明内部信号 data_no_tlb_dmw1、data_no_tlb_direct。
                      && data_access_vaddr[31:29] == dmw1_vseg
                      && ((dmw1_plv0 && crmd_plv == 2'b00)
                       || (dmw1_plv3 && crmd_plv == 2'b11));

// 性能构建只裁掉全相联TLB；直连模式和DMW仍遵循软件写入的CRMD/MAT配置。
assign data_access_paddr = data_no_tlb_direct ? data_access_vaddr                                   // 组合生成 data_access_paddr。
                         : data_no_tlb_dmw0   ? {dmw0_pseg, data_access_vaddr[28:0]}
                         : data_no_tlb_dmw1   ? {dmw1_pseg, data_access_vaddr[28:0]}
                                             : data_access_vaddr;
assign data_mem_type = data_no_tlb_direct ? crmd_datm[0]                                            // 组合生成 data_mem_type。
                     : data_no_tlb_dmw0   ? dmw0_mat[0]
                     : data_no_tlb_dmw1   ? dmw1_mat[0]
                                         : crmd_datm[0];
assign data_trans_direct = data_no_tlb_direct;                                                      // 组合生成 data_trans_direct。
assign data_trans_dmw0 = data_no_tlb_dmw0;                                                          // 组合生成 data_trans_dmw0。
assign data_trans_dmw1 = data_no_tlb_dmw1;                                                          // 组合生成 data_trans_dmw1。
assign data_trans_tlb = 1'b0;                                                                       // 组合生成 data_trans_tlb。
assign data_trans_priv_fault   = 1'b0;                                                              // 组合生成 data_trans_priv_fault。
assign data_trans_page_invalid = 1'b0;                                                              // 组合生成 data_trans_page_invalid。
assign data_trans_dirty_fault  = 1'b0;                                                              // 组合生成 data_trans_dirty_fault。
assign data_trans_tlb_miss     = 1'b0;                                                              // 组合生成 data_trans_tlb_miss。
`else
vaddr_trans data_vaddr_ex(                                                                          // 实例化 vaddr_trans 子模块。
    .crmd_da      (crmd_da      ),
    .crmd_pg      (crmd_pg      ),
    .crmd_plv     (crmd_plv     ),
    .crmd_datm    (crmd_datm    ),
    .asid         (csr_asid[9:0]),
    .dmw0_plv0    (dmw0_plv0    ),
    .dmw0_plv3    (dmw0_plv3    ),
    .dmw0_mat     (dmw0_mat     ),
    .dmw1_plv0    (dmw1_plv0    ),
    .dmw1_plv3    (dmw1_plv3    ),
    .dmw1_mat     (dmw1_mat     ),
    .dmw0_vseg    (dmw0_vseg    ),
    .dmw0_pseg    (dmw0_pseg    ),
    .dmw1_vseg    (dmw1_vseg    ),
    .dmw1_pseg    (dmw1_pseg    ),
    .s_vppn       (s2_vppn      ),
    .s_va_bit12   (s2_va_bit12  ),
    .s_asid       (s2_asid      ),
    .s_found      (s2_found     ),
    .s_ppn        (s2_ppn       ),
    .s_ps         (s2_ps        ),
    .s_plv        (s2_plv       ),
    .s_mat        (s2_mat       ),
    .s_d          (s2_d         ),
    .s_v          (s2_v         ),
    .vaddr        (data_access_vaddr),
    .paddr        (data_access_paddr ),
    .mem_type     (data_mem_type     ),
    .trans_direct (data_trans_direct ),
    .trans_dmw0   (data_trans_dmw0   ),
    .trans_dmw1   (data_trans_dmw1   ),
    .trans_tlb    (data_trans_tlb    ),
    .ex_plv       (data_trans_priv_fault  ),
    .ex_v         (data_trans_page_invalid),
    .ex_d         (data_trans_dirty_fault ),
    .miss         (data_trans_tlb_miss    )
);
`endif

// hit类CACOP按地址查cache line，需要像load一样做VA->PA翻译；index类CACOP不需要。
assign cacop_hit_needs_trans = cacop_valid_raw & (cacop_code[4:3] == 2'b10);                        // 组合生成 cacop_hit_needs_trans。
// 失败的sc.w架构上不发生访存：只写回rd=0，不做对齐/TLB/权限检查。
assign data_access_needs_trans = data_access_active | (es_valid && cacop_hit_needs_trans);          // 组合生成 data_access_needs_trans。

// 数据翻译异常优先级低于ID/IF已带来的异常，也低于EX本级先发现的数据ALE。
// 这里不是“没有前级流水异常”，而是“本条指令还允许用数据翻译异常覆盖ecode/badv”。
assign data_trans_ex_allowed = ~es_id_ex & ~es_data_ale;                                            // 组合生成 data_trans_ex_allowed。
assign data_tlb_miss_ex      = data_trans_tlb_miss     & data_trans_ex_allowed & data_access_needs_trans;//最后这个条件为了过滤tlb收到的无效信号给出的结果
assign data_tlb_priv_ex      = data_trans_priv_fault   & data_trans_ex_allowed & data_access_needs_trans; // 组合生成 data_tlb_priv_ex。
assign data_tlb_invalid_ex   = data_trans_page_invalid & data_trans_ex_allowed & data_access_needs_trans; // 组合生成 data_tlb_invalid_ex。
assign data_tlb_dirty_ex     = data_trans_dirty_fault  & data_trans_ex_allowed & data_store_active; // D位异常只可能来自真正发出的store
assign es_data_tlb_ex        = data_tlb_miss_ex | data_tlb_priv_ex | data_tlb_invalid_ex | data_tlb_dirty_ex; // 组合生成 es_data_tlb_ex。
assign es_any_tlb_ex         = es_fetch_tlb_ex | es_data_tlb_ex;                                    // 组合生成 es_any_tlb_ex。
assign es_data_tlb_badv      = data_access_vaddr;                                                   // 组合生成 es_data_tlb_badv。

// hit类CACOP和普通load/store一样使用翻译后的物理地址；
// index类CACOP的地址字段用于选择cache内部index/way，不按普通VA->PA语义使用。
assign data_sram_req_addr = (cacop_valid_raw && !cacop_hit_needs_trans) ? data_access_vaddr         // 组合生成 data_sram_req_addr。
                                                                        : data_access_paddr;
assign es_mem_type        = cacop_valid_raw ? 1'b1 : data_mem_type;                                 // 组合生成 es_mem_type。

endmodule
