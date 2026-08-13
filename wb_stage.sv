// 写回级：双写口提交并精确处理异常、CSR、TLB、LL/SC和IDLE副作用。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"
// WB级：唯一的精确提交点。
// CSR写、LL/SC状态、IDLE进入、TLB写/失效都在这里用ws_valid和异常/ERTN门控后生效。
// TLB相关字段集中放在“TLB提交裁剪边界”附近，方便后续按测试集裁掉MMU/TLB管理逻辑。

module wb_stage(                                                                                    // 定义 wb_stage 模块。
    input  wire                         clk           ,                                             // 声明模块端口 clk。
    input  wire                         reset         ,                                             // 声明模块端口 reset。
    // 流水线握手
    output wire                         ws_allowin    ,                                             // 声明模块端口 ws_allowin。
    // 来自MEM级
    input  wire                         ms_to_ws_valid,                                             // 声明模块端口 ms_to_ws_valid。
    input  wire ms_to_ws_bus_t          ms_to_ws_bus  ,                                             // 声明模块端口 ms_to_ws_bus_t、ms_to_ws_bus。
    // 写回寄存器堆
    output wire ws_to_rf_bus_t          ws_to_rf_bus  ,                                             // 声明模块端口 ws_to_rf_bus_t、ws_to_rf_bus。
    output wire ws_to_rf_bus_t          ws_to_rf_bus1 ,                                             // 声明模块端口 ws_to_rf_bus_t、ws_to_rf_bus1。
    // trace debug接口
    output wire[31:0] debug_wb_pc      ,                                                            // 声明模块端口 debug_wb_pc。
    output wire[ 3:0] debug_wb_rf_we   ,                                                            // 声明模块端口 debug_wb_rf_we。
    output wire[ 4:0] debug_wb_rf_wnum ,                                                            // 声明模块端口 debug_wb_rf_wnum。
    output wire[31:0] debug_wb_rf_wdata,                                                            // 声明模块端口 debug_wb_rf_wdata。
    output wire[31:0] debug1_wb_pc      ,                                                           // 声明模块端口 debug1_wb_pc。
    output wire       debug1_wb_rf_we   ,                                                           // 声明模块端口 debug1_wb_rf_we。
    output wire[ 4:0] debug1_wb_rf_wnum ,                                                           // 声明模块端口 debug1_wb_rf_wnum。
    output wire[31:0] debug1_wb_rf_wdata,                                                           // 声明模块端口 debug1_wb_rf_wdata。
    // 送回ID做前递/阻塞判断
    output wire[ 4:0] ws_to_ds_dest ,                                                               // 声明模块端口 ws_to_ds_dest。
    output wire[31:0] ws_to_ds_value,                                                               // 声明模块端口 ws_to_ds_value。
    // 冲刷/IDLE控制
    input  wire       wb_redirect_req         ,                                                     // 声明模块端口 wb_redirect_req。
    input  wire       has_int       ,                                                               // 声明模块端口 has_int。
    output wire       idle_lock     ,                                                               // 声明模块端口 idle_lock。
    // 提交到CSR的异常/ERTN信息
    output wire[31:0] ws_pc         ,                                                               // 声明模块端口 ws_pc。
    output wire[ 5:0] ws_ecode      ,                                                               // 声明模块端口 ws_ecode。
    output wire[ 8:0] ws_esubcode   ,                                                               // 声明模块端口 ws_esubcode。
    output wire       ws_ex         ,                                                               // 声明模块端口 ws_ex。
    output wire       ws_ertn_flush ,                                                               // 声明模块端口 ws_ertn_flush。
    output wire[31:0] ws_badv       ,                                                               // 声明模块端口 ws_badv。
    output wire       vaddr_ex      ,                                                               // 声明模块端口 vaddr_ex。
    output wire       error_addr    ,                                                               // 声明模块端口 error_addr。
    // ll/sc提交信号
    output wire       ws_inst_ll_w  ,                                                               // 声明模块端口 ws_inst_ll_w。
    output wire       ws_inst_sc_w  ,                                                               // 声明模块端口 ws_inst_sc_w。
    // CSR精确提交写口
    output wire       ws_csr_we     ,                                                               // 声明模块端口 ws_csr_we。
    output wire[15:0] ws_csr_wnum   ,                                                               // 声明模块端口 ws_csr_wnum。
    output wire[31:0] ws_csr_wdata  ,                                                               // 声明模块端口 ws_csr_wdata。
    // difftest提交信息
    output wire       ws_is_cnt_inst ,                                                              // 声明模块端口 ws_is_cnt_inst。
    output wire       ws_is_csr_rstat,                                                              // 声明模块端口 ws_is_csr_rstat。
`ifndef MYCPU_DISABLE_TLB_MMU
    output wire       ws_is_tlbfill  ,                                                              // 声明模块端口 ws_is_tlbfill。
    output wire [`TLB_IDX_W -1:0] ws_tlbfill_index,                                                 // 声明模块端口 ws_tlbfill_index。
    input  wire [`TLB_IDX_W -1:0] tlbfill_commit_index,                                             // 声明模块端口 tlbfill_commit_index。
    output wire       ws_invtlb_valid,                                                              // 声明模块端口 ws_invtlb_valid。
    output wire [4:0] ws_invtlb_op   ,                                                              // 声明模块端口 ws_invtlb_op。
    output wire [9:0] ws_invtlb_asid ,                                                              // 声明模块端口 ws_invtlb_asid。
    output wire[18:0] ws_invtlb_vppn ,                                                              // 声明模块端口 ws_invtlb_vppn。
`endif
    output wire       ws_refetch_flush,                                                             // 声明模块端口 ws_refetch_flush。
    // IDLE提交输出
    output wire       ws_idle_op     ,                                                              // 声明模块端口 ws_idle_op。
`ifndef MYCPU_DISABLE_TLB_MMU
    // TLB管理副作用提交输出
    output wire         ws_is_tlbwr  ,                                                              // 声明模块端口 ws_is_tlbwr。
    output wire         ws_we_tlbidx ,                                                              // 声明模块端口 ws_we_tlbidx。
    output wire         ws_we_tlbehi ,                                                              // 声明模块端口 ws_we_tlbehi。
    output wire         ws_we_tlbelo0,                                                              // 声明模块端口 ws_we_tlbelo0。
    output wire         ws_we_tlbelo1,                                                              // 声明模块端口 ws_we_tlbelo1。
    output wire         ws_we_asid   ,                                                              // 声明模块端口 ws_we_asid。
    output wire [31:0]  ws_wd_tlbidx ,                                                              // 声明模块端口 ws_wd_tlbidx。
    output wire [31:0]  ws_wd_tlbehi ,                                                              // 声明模块端口 ws_wd_tlbehi。
    output wire [31:0]  ws_wd_tlbelo0,                                                              // 声明模块端口 ws_wd_tlbelo0。
    output wire [31:0]  ws_wd_tlbelo1,                                                              // 声明模块端口 ws_wd_tlbelo1。
    output wire [31:0]  ws_wd_asid,                                                                 // 声明模块端口 ws_wd_asid。
	`endif
	    input  wire [63:0]  difftest_timer_64,                                                      // 声明模块端口 difftest_timer_64。
	    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus,                             // 声明模块端口 difftest_commit_bus。
	    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit1_bus                             // 声明模块端口 difftest_commit1_bus。
`ifdef SIMULATION
        ,
        output wire        verify_commit1_valid,                                                    // 声明模块端口 verify_commit1_valid。
        output wire [31:0] verify_commit1_id,                                                       // 声明模块端口 verify_commit1_id。
        output wire [15:0] verify_commit1_generation                                                // 声明模块端口 verify_commit1_generation。
`endif
	);

reg         ws_valid;                                                                               // 声明内部信号 ws_valid。
wire        ws_ready_go;                                                                            // 声明内部信号 ws_ready_go。

ms_to_ws_bus_t ms_to_ws_bus_r;                                                                      // 声明内部信号 ms_to_ws_bus_t、ms_to_ws_bus_r。
wire        ws_gr_we = ms_to_ws_bus_r.gr_we;                                                        // 声明内部信号 ws_gr_we、ms_to_ws_bus_r、gr_we。
wire [ 4:0] ws_dest = ms_to_ws_bus_r.dest;                                                          // 声明内部信号 ws_dest、ms_to_ws_bus_r、dest。
wire [31:0] ws_final_result = ms_to_ws_bus_r.final_result;                                          // 声明内部信号 ws_final_result、ms_to_ws_bus_r、final_result。
wire [31:0] ws_data_addr_pa = ms_to_ws_bus_r.data_addr_pa;                                          // 声明内部信号 ws_data_addr_pa、ms_to_ws_bus_r、data_addr_pa。
wire ws_res_from_mem_f = ms_to_ws_bus_r.res_from_mem;                                               // 声明内部信号 ws_res_from_mem_f、ms_to_ws_bus_r、res_from_mem。
wire [31:0] ws_st_data = ms_to_ws_bus_r.st_data;                                                    // 声明内部信号 ws_st_data、ms_to_ws_bus_r、st_data。
wire [ 7:0] ws_inst_st_en = ms_to_ws_bus_r.inst_st_en;                                              // 声明内部信号 ws_inst_st_en、ms_to_ws_bus_r、inst_st_en。
wire [31:0] ws_st_vaddr = ms_to_ws_bus_r.st_vaddr;                                                  // 声明内部信号 ws_st_vaddr、ms_to_ws_bus_r、st_vaddr。
wire ws_ex_f = ms_to_ws_bus_r.ex;                                                                   // 声明内部信号 ws_ex_f、ms_to_ws_bus_r、ex。
wire ws_ertn_flush_f = ms_to_ws_bus_r.ertn_flush;                                                   // 声明内部信号 ws_ertn_flush_f、ms_to_ws_bus_r、ertn_flush。
wire ws_inst_ll_w_f = ms_to_ws_bus_r.inst_ll_w;                                                     // 声明内部信号 ws_inst_ll_w_f、ms_to_ws_bus_r、inst_ll_w。
wire ws_inst_sc_w_f = ms_to_ws_bus_r.inst_sc_w;                                                     // 声明内部信号 ws_inst_sc_w_f、ms_to_ws_bus_r、inst_sc_w。
wire        ws_csr_we_f = ms_to_ws_bus_r.csr_we;                                                    // 声明内部信号 ws_csr_we_f、ms_to_ws_bus_r、csr_we。
wire [15:0] ws_csr_wnum_f = ms_to_ws_bus_r.csr_wnum;                                                // 声明内部信号 ws_csr_wnum_f、ms_to_ws_bus_r、csr_wnum。
wire [31:0] ws_csr_wdata_f = ms_to_ws_bus_r.csr_wdata;                                              // 声明内部信号 ws_csr_wdata_f、ms_to_ws_bus_r、csr_wdata。
wire        ws_is_cnt_inst_f = ms_to_ws_bus_r.is_cnt_inst;                                          // 声明内部信号 ws_is_cnt_inst_f、ms_to_ws_bus_r、is_cnt_inst。
wire        ws_is_csr_rstat_f = ms_to_ws_bus_r.is_csr_rstat;                                        // 声明内部信号 ws_is_csr_rstat_f、ms_to_ws_bus_r、is_csr_rstat。
wire        ws_idle_f = ms_to_ws_bus_r.idle;                                                        // 声明内部信号 ws_idle_f、ms_to_ws_bus_r、idle。
wire        ws_slot1_valid = ms_to_ws_bus_r.slot1_valid;                                            // 声明内部信号 ws_slot1_valid、ms_to_ws_bus_r、slot1_valid。
`ifdef SIMULATION
wire [31:0] ws_slot1_verify_id = ms_to_ws_bus_r.slot1_verify_id;                                    // 声明内部信号 ws_slot1_verify_id、ms_to_ws_bus_r、slot1_verify_id。
wire [15:0] ws_slot1_verify_generation = ms_to_ws_bus_r.slot1_verify_generation;                    // 声明内部信号 ws_slot1_verify_generation、ms_to_ws_bus_r、slot1_verify_generation。
wire [31:0] ws_inst = ms_to_ws_bus_r.inst;                                                          // 声明内部信号 ws_inst、ms_to_ws_bus_r、inst。
`else
wire [31:0] ws_inst = 32'b0;                                                                        // 声明内部信号 ws_inst、b0。
`endif
wire [31:0] ws_slot1_pc = ms_to_ws_bus_r.slot1_pc;                                                  // 声明内部信号 ws_slot1_pc、ms_to_ws_bus_r、slot1_pc。
wire [31:0] ws_slot1_inst = ms_to_ws_bus_r.slot1_inst;                                              // 声明内部信号 ws_slot1_inst、ms_to_ws_bus_r、slot1_inst。
wire        ws_slot1_rf_we_f = ms_to_ws_bus_r.slot1_rf_we;                                          // 声明内部信号 ws_slot1_rf_we_f、ms_to_ws_bus_r、slot1_rf_we。
wire [ 4:0] ws_slot1_rf_waddr_f = ms_to_ws_bus_r.slot1_rf_waddr;                                    // 声明内部信号 ws_slot1_rf_waddr_f、ms_to_ws_bus_r、slot1_rf_waddr。
wire [31:0] ws_slot1_rf_wdata_f = ms_to_ws_bus_r.slot1_rf_wdata;                                    // 声明内部信号 ws_slot1_rf_wdata_f、ms_to_ws_bus_r、slot1_rf_wdata。
wire        ws_commit_valid = ws_valid;                                                             // 声明内部信号 ws_commit_valid、ws_valid。
wire        ws_commit1_valid = ws_commit_valid && ws_slot1_valid                                    // 声明内部信号 ws_commit1_valid、ws_commit_valid、ws_slot1_valid。
                              && !ws_ex_f && !ws_ertn_flush_f && !ws_refetch_flush;
`ifdef SIMULATION
assign verify_commit1_valid      = ws_commit1_valid;                                                // 组合生成 verify_commit1_valid。
assign verify_commit1_id         = ws_slot1_verify_id;                                              // 组合生成 verify_commit1_id。
assign verify_commit1_generation = ws_slot1_verify_generation;                                      // 组合生成 verify_commit1_generation。
`endif

assign vaddr_ex    = ms_to_ws_bus_r.vaddr_ex;                                                       // 组合生成 vaddr_ex。
assign ws_badv     = ms_to_ws_bus_r.badv;                                                           // 组合生成 ws_badv。
assign error_addr  = ms_to_ws_bus_r.error_addr;                                                     // 组合生成 error_addr。
assign ws_esubcode = ms_to_ws_bus_r.esubcode;                                                       // 组合生成 ws_esubcode。
assign ws_ecode    = ms_to_ws_bus_r.ecode;                                                          // 组合生成 ws_ecode。
assign ws_pc       = ms_to_ws_bus_r.pc;                                                             // 组合生成 ws_pc。
assign ws_ex         = ws_commit_valid && ws_ex_f;                                                  // 组合生成 ws_ex。
assign ws_ertn_flush = ws_commit_valid && ws_ertn_flush_f;                                          // 组合生成 ws_ertn_flush。

// ll.w/sc.w只在正常提交时更新LLbit相关状态。
assign ws_inst_ll_w  = ws_commit_valid && ws_inst_ll_w_f && !ws_ex_f && !ws_ertn_flush_f;           // 组合生成 ws_inst_ll_w。
assign ws_inst_sc_w  = ws_commit_valid && ws_inst_sc_w_f && !ws_ex_f && !ws_ertn_flush_f;           // 组合生成 ws_inst_sc_w。

// CSR写在WB提交，避免异常/冲刷后的年轻指令提前改CSR。
assign ws_csr_we    = ws_commit_valid && ws_csr_we_f && !ws_ex_f && !ws_ertn_flush_f;               // 组合生成 ws_csr_we。
assign ws_csr_wnum  = ws_csr_wnum_f;                                                                // 组合生成 ws_csr_wnum。
assign ws_csr_wdata = ws_csr_wdata_f;                                                               // 组合生成 ws_csr_wdata。

// difftest提交事件只统计无异常/无ERTN的普通退休指令。
assign ws_is_cnt_inst  = ws_commit_valid && ws_is_cnt_inst_f  && !ws_ex_f && !ws_ertn_flush_f;      // 组合生成 ws_is_cnt_inst。
assign ws_is_csr_rstat = ws_commit_valid && ws_is_csr_rstat_f && !ws_ex_f && !ws_ertn_flush_f;      // 组合生成 ws_is_csr_rstat。
assign ws_idle_op = ws_idle_f && ws_commit_valid && !ws_ex_f && !ws_ertn_flush_f;                   // 组合生成 ws_idle_op。

// IDLE提交后进入等待中断状态；IF看到idle_lock后暂停取指，has_int到来后唤醒。
// 不能提前在IF凭has_int伪造异常入口，因为CSR异常状态必须等真正异常提交后才可靠。
reg idle_lock_r;                                                                                    // 声明内部信号 idle_lock_r。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset)                                                                                      // 条件成立时执行该分支。
        idle_lock_r <= 1'b0;                                                                        // 时钟沿更新 idle_lock_r。
    else if (ws_idle_op)                                                                            // 条件成立时执行该分支。
        idle_lock_r <= 1'b1;                                                                        // 时钟沿更新 idle_lock_r。
    else if (has_int)                                                                               // 条件成立时执行该分支。
        idle_lock_r <= 1'b0;                                                                        // 时钟沿更新 idle_lock_r。
end
assign idle_lock = idle_lock_r;                                                                     // 组合生成 idle_lock。
assign ws_to_ds_dest = ws_commit_valid ? ws_dest : 5'b0;                                            // 组合生成 ws_to_ds_dest。

wire        rf_we;                                                                                  // 声明内部信号 rf_we。
wire [4 :0] rf_waddr;                                                                               // 声明内部信号 rf_waddr。
wire [31:0] rf_wdata;                                                                               // 声明内部信号 rf_wdata。
assign ws_to_rf_bus.rf_we    = rf_we;                                                               // 组合生成 ws_to_rf_bus.rf_we。
assign ws_to_rf_bus.rf_waddr = rf_waddr;                                                            // 组合生成 ws_to_rf_bus.rf_waddr。
assign ws_to_rf_bus.rf_wdata = rf_wdata;                                                            // 组合生成 ws_to_rf_bus.rf_wdata。
assign ws_to_rf_bus1.rf_we    = ws_commit1_valid && ws_slot1_rf_we_f;                               // 组合生成 ws_to_rf_bus1.rf_we。
assign ws_to_rf_bus1.rf_waddr = ws_slot1_rf_waddr_f;                                                // 组合生成 ws_to_rf_bus1.rf_waddr。
assign ws_to_rf_bus1.rf_wdata = ws_slot1_rf_wdata_f;                                                // 组合生成 ws_to_rf_bus1.rf_wdata。

assign ws_to_ds_value = ws_final_result;                                                            // 组合生成 ws_to_ds_value。

// WB级永远一拍可提交；IDLE导致的后端排空由MEM的ms_to_ws_valid门控完成。
assign ws_ready_go = 1'b1;                                                                          // 组合生成 ws_ready_go。
assign ws_allowin  = !ws_valid || ws_ready_go;                                                      // 组合生成 ws_allowin。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        ws_valid <= 1'b0;                                                                           // 时钟沿更新 ws_valid。
    end
    else if (wb_redirect_req) begin                                                                 // 条件成立时执行该分支。
        ws_valid <= 1'b0;                                                                           // 时钟沿更新 ws_valid。
    end
    else begin
        if (ws_allowin)                                                                             // 条件成立时执行该分支。
            ws_valid <= ms_to_ws_valid;                                                             // 时钟沿更新 ws_valid。
    end
    if (reset) begin                                                                                // 条件成立时执行该分支。
        ms_to_ws_bus_r <= '{default: '0};                                                           // 时钟沿更新 ms_to_ws_bus_r。
    end
    else if (ms_to_ws_valid && ws_allowin) begin                                                    // 条件成立时执行该分支。
        ms_to_ws_bus_r <= ms_to_ws_bus;                                                             // 时钟沿更新 ms_to_ws_bus_r。
    end
end

assign rf_we    = ws_gr_we && ws_commit_valid && !ws_ex_f && !ws_ertn_flush_f;                      // 组合生成 rf_we。
assign rf_waddr = ws_dest;                                                                          // 组合生成 rf_waddr。
assign rf_wdata = ws_final_result;                                                                  // 组合生成 rf_wdata。

// debug信息
assign debug_wb_pc       = ws_pc;                                                                   // 组合生成 debug_wb_pc。
assign debug_wb_rf_we   = {4{rf_we}};                                                               // 组合生成 debug_wb_rf_we。
assign debug_wb_rf_wnum  = ws_dest;                                                                 // 组合生成 debug_wb_rf_wnum。
assign debug_wb_rf_wdata = ws_final_result;                                                         // 组合生成 debug_wb_rf_wdata。
assign debug1_wb_pc       = ws_slot1_pc;                                                            // 组合生成 debug1_wb_pc。
assign debug1_wb_rf_we    = ws_commit1_valid && ws_slot1_rf_we_f;                                   // 组合生成 debug1_wb_rf_we。
assign debug1_wb_rf_wnum  = ws_slot1_rf_waddr_f;                                                    // 组合生成 debug1_wb_rf_wnum。
assign debug1_wb_rf_wdata = ws_slot1_rf_wdata_f;                                                    // 组合生成 debug1_wb_rf_wdata。

// ============================================================================
// WB级TLB提交集中裁剪边界
// ============================================================================
// TLBWR/TLBFILL/INVTLB和TLB相关CSR写回都必须在WB干净提交后才生效。
// no-TLB构建时，外部TLB副作用端口被裁掉；这里只保留difftest提交包需要的常量占位。
`ifdef MYCPU_DISABLE_TLB_MMU
wire        ws_is_tlbfill = 1'b0;                                                                   // 声明内部信号 ws_is_tlbfill、b0。
wire [`TLB_IDX_W -1:0] ws_tlbfill_index = {`TLB_IDX_W{1'b0}};                                       // 声明内部信号 ws_tlbfill_index、TLB_IDX_W、b0。
assign ws_refetch_flush = 1'b0;                                                                     // 组合生成 ws_refetch_flush。
`else
wire        ws_is_tlbfill_f = ms_to_ws_bus_r.is_tlbfill;                                            // 声明内部信号 ws_is_tlbfill_f、ms_to_ws_bus_r、is_tlbfill。
wire [`TLB_IDX_W -1:0] ws_tlbfill_index_f = ms_to_ws_bus_r.tlbfill_index;                           // 声明内部信号 ws_tlbfill_index_f、ms_to_ws_bus_r、tlbfill_index。
wire        ws_invtlb_f = ms_to_ws_bus_r.invtlb;                                                    // 声明内部信号 ws_invtlb_f、ms_to_ws_bus_r、invtlb。
wire [ 4:0] ws_invtlb_op_f = ms_to_ws_bus_r.invtlb_op;                                              // 声明内部信号 ws_invtlb_op_f、ms_to_ws_bus_r、invtlb_op。
wire [ 9:0] ws_invtlb_asid_f = ms_to_ws_bus_r.invtlb_asid;                                          // 声明内部信号 ws_invtlb_asid_f、ms_to_ws_bus_r、invtlb_asid。
wire [18:0] ws_invtlb_vppn_f = ms_to_ws_bus_r.invtlb_vppn;                                          // 声明内部信号 ws_invtlb_vppn_f、ms_to_ws_bus_r、invtlb_vppn。
wire        ws_is_tlbwr_f = ms_to_ws_bus_r.is_tlbwr;                                                // 声明内部信号 ws_is_tlbwr_f、ms_to_ws_bus_r、is_tlbwr。
wire        ws_we_tlbidx_f = ms_to_ws_bus_r.we_tlbidx;                                              // 声明内部信号 ws_we_tlbidx_f、ms_to_ws_bus_r、we_tlbidx。
wire        ws_we_tlbehi_f = ms_to_ws_bus_r.we_tlbehi;                                              // 声明内部信号 ws_we_tlbehi_f、ms_to_ws_bus_r、we_tlbehi。
wire        ws_we_tlbelo0_f = ms_to_ws_bus_r.we_tlbelo0;                                            // 声明内部信号 ws_we_tlbelo0_f、ms_to_ws_bus_r、we_tlbelo0。
wire        ws_we_tlbelo1_f = ms_to_ws_bus_r.we_tlbelo1;                                            // 声明内部信号 ws_we_tlbelo1_f、ms_to_ws_bus_r、we_tlbelo1。
wire        ws_we_asid_f = ms_to_ws_bus_r.we_asid;                                                  // 声明内部信号 ws_we_asid_f、ms_to_ws_bus_r、we_asid。
wire        ws_tlb_ne_f = ms_to_ws_bus_r.tlb_ne;                                                    // 声明内部信号 ws_tlb_ne_f、ms_to_ws_bus_r、tlb_ne。
wire [`TLB_IDX_W -1:0] ws_tlb_index_f = ms_to_ws_bus_r.tlb_index;                                   // 声明内部信号 ws_tlb_index_f、ms_to_ws_bus_r、tlb_index。
wire [18:0] ws_tlb_vppn_f = ms_to_ws_bus_r.tlb_vppn;                                                // 声明内部信号 ws_tlb_vppn_f、ms_to_ws_bus_r、tlb_vppn。
wire [ 5:0] ws_tlb_ps_f = ms_to_ws_bus_r.tlb_ps;                                                    // 声明内部信号 ws_tlb_ps_f、ms_to_ws_bus_r、tlb_ps。
wire [ 9:0] ws_tlb_asid_f = ms_to_ws_bus_r.tlb_asid;                                                // 声明内部信号 ws_tlb_asid_f、ms_to_ws_bus_r、tlb_asid。
wire        ws_tlb_g_f = ms_to_ws_bus_r.tlb_g;                                                      // 声明内部信号 ws_tlb_g_f、ms_to_ws_bus_r、tlb_g。
wire [19:0] ws_tlb_ppn0_f = ms_to_ws_bus_r.tlb_ppn0;                                                // 声明内部信号 ws_tlb_ppn0_f、ms_to_ws_bus_r、tlb_ppn0。
wire [ 1:0] ws_tlb_plv0_f = ms_to_ws_bus_r.tlb_plv0;                                                // 声明内部信号 ws_tlb_plv0_f、ms_to_ws_bus_r、tlb_plv0。
wire [ 1:0] ws_tlb_mat0_f = ms_to_ws_bus_r.tlb_mat0;                                                // 声明内部信号 ws_tlb_mat0_f、ms_to_ws_bus_r、tlb_mat0。
wire        ws_tlb_d0_f = ms_to_ws_bus_r.tlb_d0;                                                    // 声明内部信号 ws_tlb_d0_f、ms_to_ws_bus_r、tlb_d0。
wire        ws_tlb_v0_f = ms_to_ws_bus_r.tlb_v0;                                                    // 声明内部信号 ws_tlb_v0_f、ms_to_ws_bus_r、tlb_v0。
wire [19:0] ws_tlb_ppn1_f = ms_to_ws_bus_r.tlb_ppn1;                                                // 声明内部信号 ws_tlb_ppn1_f、ms_to_ws_bus_r、tlb_ppn1。
wire [ 1:0] ws_tlb_plv1_f = ms_to_ws_bus_r.tlb_plv1;                                                // 声明内部信号 ws_tlb_plv1_f、ms_to_ws_bus_r、tlb_plv1。
wire [ 1:0] ws_tlb_mat1_f = ms_to_ws_bus_r.tlb_mat1;                                                // 声明内部信号 ws_tlb_mat1_f、ms_to_ws_bus_r、tlb_mat1。
wire        ws_tlb_d1_f = ms_to_ws_bus_r.tlb_d1;                                                    // 声明内部信号 ws_tlb_d1_f、ms_to_ws_bus_r、tlb_d1。
wire        ws_tlb_v1_f = ms_to_ws_bus_r.tlb_v1;                                                    // 声明内部信号 ws_tlb_v1_f、ms_to_ws_bus_r、tlb_v1。
wire        ws_tlb_commit = ws_commit_valid && !ws_ex_f && !ws_ertn_flush_f;                        // 声明内部信号 ws_commit_valid、ws_ex_f、ws_ertn_flush_f。

assign ws_is_tlbfill    = ws_commit_valid && ws_is_tlbfill_f && !ws_ex_f && !ws_ertn_flush_f;       // 组合生成 ws_is_tlbfill。
assign ws_tlbfill_index = tlbfill_commit_index;                                                     // 组合生成 ws_tlbfill_index。
assign ws_invtlb_valid  = ws_commit_valid && ws_invtlb_f && !ws_ex_f && !ws_ertn_flush_f;           // 组合生成 ws_invtlb_valid。
assign ws_invtlb_op     = ws_invtlb_op_f;                                                           // 组合生成 ws_invtlb_op。
assign ws_invtlb_asid   = ws_invtlb_asid_f;                                                         // 组合生成 ws_invtlb_asid。
assign ws_invtlb_vppn   = ws_invtlb_vppn_f;                                                         // 组合生成 ws_invtlb_vppn。

// TLB管理指令在WB提交后会改变TLB表项或TLB相关CSR。
// 年轻指令可能已经按旧状态取指/翻译，所以提交后要求前端从下一条重新取。
assign ws_refetch_flush = ws_commit_valid && !ws_ex_f && !ws_ertn_flush_f                           // 组合生成 ws_refetch_flush。
                       && (ws_is_tlbwr_f || ws_is_tlbfill_f || ws_invtlb_f
                        || ws_we_tlbidx_f || ws_we_tlbehi_f
                        || ws_we_tlbelo0_f || ws_we_tlbelo1_f
                        || ws_we_asid_f);

assign ws_is_tlbwr   = ws_is_tlbwr_f  & ws_tlb_commit;                                              // 组合生成 ws_is_tlbwr。
assign ws_we_tlbidx  = ws_we_tlbidx_f & ws_tlb_commit;                                              // 组合生成 ws_we_tlbidx。
assign ws_we_tlbehi  = ws_we_tlbehi_f & ws_tlb_commit;                                              // 组合生成 ws_we_tlbehi。
assign ws_we_tlbelo0 = ws_we_tlbelo0_f & ws_tlb_commit;                                             // 组合生成 ws_we_tlbelo0。
assign ws_we_tlbelo1 = ws_we_tlbelo1_f & ws_tlb_commit;                                             // 组合生成 ws_we_tlbelo1。
assign ws_we_asid    = ws_we_asid_f   & ws_tlb_commit;                                              // 组合生成 ws_we_asid。
// 按CSR寄存器格式重组写回数据。
assign ws_wd_tlbidx  = {ws_tlb_ne_f, 1'b0, ws_tlb_ps_f, 19'b0, ws_tlb_index_f};                     // 组合生成 ws_wd_tlbidx。
assign ws_wd_tlbehi  = {ws_tlb_vppn_f, 13'b0};                                                      // 组合生成 ws_wd_tlbehi。
assign ws_wd_tlbelo0 = {4'b0, ws_tlb_ppn0_f, 1'b0, ws_tlb_g_f, ws_tlb_mat0_f, ws_tlb_plv0_f, ws_tlb_d0_f, ws_tlb_v0_f}; // 组合生成 ws_wd_tlbelo0。
assign ws_wd_tlbelo1 = {4'b0, ws_tlb_ppn1_f, 1'b0, ws_tlb_g_f, ws_tlb_mat1_f, ws_tlb_plv1_f, ws_tlb_d1_f, ws_tlb_v1_f}; // 组合生成 ws_wd_tlbelo1。
assign ws_wd_asid    = {22'b0, ws_tlb_asid_f};                                                      // 组合生成 ws_wd_asid。
`endif

assign difftest_commit_bus = {                                                                      // 组合生成 difftest_commit_bus。
    ws_commit_valid,
    ws_ex,
    ws_ertn_flush,
    ws_ecode,
    debug_wb_pc,
    ws_inst,
    debug_wb_rf_we,
    debug_wb_rf_wnum,
    debug_wb_rf_wdata,
    ws_is_cnt_inst,
    ws_is_csr_rstat,
    ws_is_tlbfill,
    ws_tlbfill_index,
    ws_res_from_mem_f,
    ws_data_addr_pa,
    ws_inst_st_en,
    ws_st_vaddr,
    ws_st_data,
    difftest_timer_64
};

assign difftest_commit1_bus = {                                                                     // 组合生成 difftest_commit1_bus。
    ws_commit1_valid,
    1'b0,
    1'b0,
    6'b0,
    debug1_wb_pc,
    ws_slot1_inst,
    {4{debug1_wb_rf_we}},
    debug1_wb_rf_wnum,
    debug1_wb_rf_wdata,
    1'b0,
    1'b0,
    1'b0,
    {`TLB_IDX_W{1'b0}},
    1'b0,
    32'b0,
    8'b0,
    32'b0,
    32'b0,
    difftest_timer_64
};

// synthesis translate_off
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!reset) begin                                                                               // 条件成立时执行该分支。
        if (ws_commit1_valid && (!ws_commit_valid || ws_ex_f || ws_ertn_flush_f                     // 条件成立时执行该分支。
            || ws_refetch_flush || ws_idle_op))
            $fatal(1, "commit1 must retire with a normal older commit0");
        if (ws_commit1_valid && (ws_slot1_pc != (ws_pc + 32'd4)))                                   // 条件成立时执行该分支。
            $fatal(1, "commit1 is not the sequential younger instruction");
        if (rf_we && ws_to_rf_bus1.rf_we && (rf_waddr != 5'd0)                                      // 条件成立时执行该分支。
            && (rf_waddr == ws_to_rf_bus1.rf_waddr))
            $fatal(1, "commit0 and commit1 write the same GPR");
        if ((ws_to_rf_bus.rf_we != (|debug_wb_rf_we))                                               // 条件成立时执行该分支。
            || (ws_to_rf_bus.rf_we && ((ws_to_rf_bus.rf_waddr != debug_wb_rf_wnum)
                                    || (ws_to_rf_bus.rf_wdata != debug_wb_rf_wdata))))
            $fatal(1, "write port 0 and debug0 disagree");
        if ((ws_to_rf_bus1.rf_we != debug1_wb_rf_we)                                                // 条件成立时执行该分支。
            || (ws_to_rf_bus1.rf_we && ((ws_to_rf_bus1.rf_waddr != debug1_wb_rf_wnum)
                                     || (ws_to_rf_bus1.rf_wdata != debug1_wb_rf_wdata))))
            $fatal(1, "write port 1 and debug1 disagree");
    end
end
// synthesis translate_on

endmodule
