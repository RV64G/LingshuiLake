`include "mycpu.h"
`include "mycpu_bus_types.svh"
// ============================================================================
// wb_stage.sv — Modified from exp23-old for the following fixes:
//
// A. Deferred TLB write commit
//    All TLB write fields arrive through pipeline bus. Commit ONLY when
//    ws_valid && !ws_ex_f && !ws_ertn_flush_f (precise exception safety).
//    Outputs: ws_tlb_we, ws_we_tlbidx/ehi/elo0/elo1/asid with full entry.
//
// B. Precise CSR commit
//    ws_csr_we, ws_csr_wnum, ws_csr_wdata — only asserted on clean commit.
//    Prevents speculative CSR writes from instructions that later except.
//
// C. ll.w/sc.w atomic commit
//    ws_inst_ll_w, ws_inst_sc_w asserted only on clean commit.
//    LLbit set by ll.w, cleared by ERTN (unless KLO), WCLLB, or sc.w.
//
// D. IDLE instruction support
//    ws_idle_op output (IDLE commit), idle_lock output (pipeline halt).
//    idle_lock_r: set by ws_idle_op, cleared by has_int (interrupt wakeup).
//
// E. Difftest outputs
//    ws_is_cnt_inst, ws_is_csr_rstat, ws_is_tlbfill, ws_tlbfill_index,
//    ws_data_addr_pa (physical address for load/store events).
//
// F. Pipeline bus expansion
//    Extracts ~330 bits from ms_to_ws_bus_r for all deferred fields.
// ============================================================================

module wb_stage(
    input  wire                         clk           ,
    input  wire                         reset         ,
    //allowin
    output wire                         ws_allowin    ,
    //from ms
    input  wire                         ms_to_ws_valid,
    input  wire ms_to_ws_bus_t          ms_to_ws_bus  ,
    //to rf: for write back
    output wire ws_to_rf_bus_t          ws_to_rf_bus  ,
    //trace debug interface
    output wire[31:0] debug_wb_pc      ,
    output wire[ 3:0] debug_wb_rf_we   ,
    output wire[ 4:0] debug_wb_rf_wnum ,
    output wire[31:0] debug_wb_rf_wdata,
    //to ds(stall)
    output wire[ 4:0] ws_to_ds_dest ,
    output wire[31:0] ws_to_ds_value,
    //ex
    input  wire       wb_redirect_req         ,
    input  wire       has_int       ,
    output wire       idle_lock     ,
    //to csr(exception)
    output wire[31:0] ws_pc         ,
    output wire[ 6:0] ws_ecode      ,
    output wire[ 8:0] ws_esubcode   ,
    output wire       ws_ex         ,
    output wire       ws_ertn_flush ,
    output wire[31:0] ws_badv       ,
    output wire       vaddr_ex      ,
    output wire       error_addr    ,
    // ll/sc commit signals
    output wire       ws_inst_ll_w  ,
    output wire       ws_inst_sc_w  ,
    // CSR write (deferred from EXE to WB for precise commit)
    output wire       ws_csr_we     ,
    output wire[15:0] ws_csr_wnum   ,
    output wire[31:0] ws_csr_wdata  ,
    // Difftest pipeline signals
    output wire       ws_is_cnt_inst ,
    output wire       ws_is_csr_rstat,
    output wire       ws_is_tlbfill  ,
    output wire [`TLB_IDX_W -1:0] ws_tlbfill_index,
    input  wire [`TLB_IDX_W -1:0] tlbfill_commit_index,
    output wire       ws_invtlb_valid,
    output wire [4:0] ws_invtlb_op   ,
    output wire [9:0] ws_invtlb_asid ,
    output wire[18:0] ws_invtlb_vppn ,
    output wire       ws_refetch_flush,
    // IDLE instruction output
    output wire       ws_idle_op     ,
    // Deferred TLB write outputs (committed at WB stage)
    output wire         ws_tlb_we    ,
    output wire         ws_we_tlbidx ,
    output wire         ws_we_tlbehi ,
    output wire         ws_we_tlbelo0,
    output wire         ws_we_tlbelo1,
    output wire         ws_we_asid   ,
    output wire [31:0]  ws_wd_tlbidx ,
    output wire [31:0]  ws_wd_tlbehi ,
    output wire [31:0]  ws_wd_tlbelo0,
    output wire [31:0]  ws_wd_tlbelo1,
    output wire [31:0]  ws_wd_asid,
    input  wire [63:0]  difftest_timer_64,
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus
);

reg         ws_valid;
wire        ws_ready_go;

ms_to_ws_bus_t ms_to_ws_bus_r;
wire        ws_gr_we;
wire [ 4:0] ws_dest;
wire [31:0] ws_final_result;
wire [31:0] ws_data_addr_pa;
wire ws_res_from_mem_f;
wire [31:0] ws_st_data;
wire [ 7:0] ws_inst_st_en;
wire [31:0] ws_st_vaddr;
wire ws_ex_f;
wire ws_ertn_flush_f;
wire ws_inst_ll_w_f;
wire ws_inst_sc_w_f;
wire        ws_csr_we_f;
wire [15:0] ws_csr_wnum_f;
wire [31:0] ws_csr_wdata_f;
wire        ws_is_cnt_inst_f;
wire        ws_is_csr_rstat_f;
wire        ws_is_tlbfill_f;
wire [`TLB_IDX_W -1:0] ws_tlbfill_index_f;
wire        ws_invtlb_f;
wire [ 4:0] ws_invtlb_op_f;
wire [ 9:0] ws_invtlb_asid_f;
wire [18:0] ws_invtlb_vppn_f;
// Deferred TLB write fields from pipeline
wire        ws_tlb_we_f;
wire        ws_we_tlbidx_f;
wire        ws_we_tlbehi_f;
wire        ws_we_tlbelo0_f;
wire        ws_we_tlbelo1_f;
wire        ws_we_asid_f;
wire        ws_tlb_ne_f;
wire [`TLB_IDX_W -1:0] ws_tlb_index_f;
wire        ws_tlb_e_f;
wire [18:0] ws_tlb_vppn_f;
wire [ 5:0] ws_tlb_ps_f;
wire [ 9:0] ws_tlb_asid_f;
wire        ws_tlb_g_f;
wire [19:0] ws_tlb_ppn0_f;
wire [ 1:0] ws_tlb_plv0_f;
wire [ 1:0] ws_tlb_mat0_f;
wire        ws_tlb_d0_f;
wire        ws_tlb_v0_f;
wire [19:0] ws_tlb_ppn1_f;
wire [ 1:0] ws_tlb_plv1_f;
wire [ 1:0] ws_tlb_mat1_f;
wire        ws_tlb_d1_f;
wire        ws_tlb_v1_f;
wire        ws_idle_f;

assign {ws_invtlb_f    ,
	        ws_invtlb_op_f ,
	        ws_invtlb_asid_f,
	        ws_invtlb_vppn_f,
	        ws_st_data     ,  //385:354
	        ws_inst_st_en  ,  //353:346
	        ws_st_vaddr    ,  //345:314
	        ws_data_addr_pa ,  //313:282
        ws_res_from_mem_f,//281
        ws_idle_f       ,  //280
        // Deferred TLB write data (100 bits) [279:180]
        ws_tlb_we_f    ,  //279
        ws_we_tlbidx_f ,  //278
        ws_we_tlbehi_f ,  //277
        ws_we_tlbelo0_f,  //276
        ws_we_tlbelo1_f,  //275
        ws_we_asid_f   ,  //274
        ws_tlb_ne_f    ,  //273
        ws_tlb_index_f ,  //272:269
        ws_tlb_e_f     ,  //268
        ws_tlb_vppn_f  ,  //267:249
        ws_tlb_ps_f    ,  //248:243
        ws_tlb_asid_f  ,  //242:233
        ws_tlb_g_f     ,  //232
        ws_tlb_ppn0_f  ,  //231:212
        ws_tlb_plv0_f  ,  //211:210
        ws_tlb_mat0_f  ,  //209:208
        ws_tlb_d0_f    ,  //207
        ws_tlb_v0_f    ,  //206
        ws_tlb_ppn1_f  ,  //205:186
        ws_tlb_plv1_f  ,  //185:184
        ws_tlb_mat1_f  ,  //183:182
        ws_tlb_d1_f    ,  //181
        ws_tlb_v1_f    ,  //180
        // Existing fields [179:0]
        ws_tlbfill_index_f,//179:176
        ws_is_tlbfill_f ,  //175:175
        ws_is_csr_rstat_f,  //174:174
        ws_is_cnt_inst_f ,  //173:173
        ws_csr_wdata_f  ,  //172:141
        ws_csr_wnum_f   ,  //140:125
        ws_csr_we_f     ,  //124:124
        ws_inst_ll_w_f  ,  //123:123
        ws_inst_sc_w_f  ,  //122:122
        vaddr_ex       ,  //121:121
        ws_badv        ,  //120:89
        error_addr     ,  //88:88
        ws_esubcode    ,  //87:79
        ws_ecode       ,  //78:72
        ws_ex_f        ,  //71:71
        ws_ertn_flush_f,  //70:70
        ws_gr_we       ,  //69:69
        ws_dest        ,  //68:64
        ws_final_result,  //63:32
        ws_pc             //31:0
       } = ms_to_ws_bus_r;
assign ws_ex         = ws_valid && ws_ex_f;
assign ws_ertn_flush = ws_valid && ws_ertn_flush_f;
// ll.w/sc.w commit when instruction retires without exception
assign ws_inst_ll_w  = ws_valid && ws_inst_ll_w_f && !ws_ex_f && !ws_ertn_flush_f;
assign ws_inst_sc_w  = ws_valid && ws_inst_sc_w_f && !ws_ex_f && !ws_ertn_flush_f;
// CSR write at commit (WB stage) for precise timing
assign ws_csr_we    = ws_valid && ws_csr_we_f && !ws_ex_f && !ws_ertn_flush_f;
assign ws_csr_wnum  = ws_csr_wnum_f;
assign ws_csr_wdata = ws_csr_wdata_f;
// Difftest: valid only on normal commit (no exception/ERTN)
assign ws_is_cnt_inst  = ws_valid && ws_is_cnt_inst_f  && !ws_ex_f && !ws_ertn_flush_f;
assign ws_is_csr_rstat = ws_valid && ws_is_csr_rstat_f && !ws_ex_f && !ws_ertn_flush_f;
assign ws_is_tlbfill   = ws_valid && ws_is_tlbfill_f   && !ws_ex_f && !ws_ertn_flush_f;
assign ws_tlbfill_index = tlbfill_commit_index;
assign ws_invtlb_valid = ws_valid && ws_invtlb_f && !ws_ex_f && !ws_ertn_flush_f;
assign ws_invtlb_op    = ws_invtlb_op_f;
assign ws_invtlb_asid  = ws_invtlb_asid_f;
assign ws_invtlb_vppn  = ws_invtlb_vppn_f;
assign ws_idle_op = ws_idle_f && ws_valid && !ws_ex_f && !ws_ertn_flush_f;

// Commit-stage refetch for TLB-management side effects.  TLBWR/TLBFILL/INVTLB
// change the table at WB; TLBRD/TLBSRCH update TLB-related CSRs.  Younger work
// may have been fetched or translated against the pre-commit state, so discard
// it and restart at the next instruction after the management op commits.
assign ws_refetch_flush = ws_valid && !ws_ex_f && !ws_ertn_flush_f
                       && (ws_tlb_we_f || ws_invtlb_f
                        || ws_we_tlbidx_f || ws_we_tlbehi_f
                        || ws_we_tlbelo0_f || ws_we_tlbelo1_f
                        || ws_we_asid_f);

// IDLE lock: halt pipeline until interrupt wakes CPU.
// idle_lock_r is set by ws_idle_op (which stays stable because we don't
// flush ws_valid on IDLE). Cleared by has_int to wake the CPU.
reg idle_lock_r;
always @(posedge clk) begin
    if (reset)
        idle_lock_r <= 1'b0;
    else if (ws_idle_op)
        idle_lock_r <= 1'b1;
    else if (has_int)
        idle_lock_r <= 1'b0;
end
assign idle_lock = idle_lock_r;



// Deferred TLB write: commit at WB stage, gated by valid & no exception/ERTN
wire ws_tlb_commit = ws_valid && !ws_ex_f && !ws_ertn_flush_f;
assign ws_tlb_we     = ws_tlb_we_f    & ws_tlb_commit;
assign ws_we_tlbidx  = ws_we_tlbidx_f & ws_tlb_commit;
assign ws_we_tlbehi  = ws_we_tlbehi_f & ws_tlb_commit;
assign ws_we_tlbelo0 = ws_we_tlbelo0_f & ws_tlb_commit;
assign ws_we_tlbelo1 = ws_we_tlbelo1_f & ws_tlb_commit;
assign ws_we_asid    = ws_we_asid_f   & ws_tlb_commit;
// Reconstruct wd_* from raw fields
assign ws_wd_tlbidx  = {ws_tlb_ne_f, 1'b0, ws_tlb_ps_f, 19'b0, ws_tlb_index_f};
assign ws_wd_tlbehi  = {ws_tlb_vppn_f, 13'b0};
assign ws_wd_tlbelo0 = {ws_tlb_ppn0_f, 1'b0, ws_tlb_g_f, ws_tlb_mat0_f, ws_tlb_plv0_f, ws_tlb_d0_f, ws_tlb_v0_f};
assign ws_wd_tlbelo1 = {ws_tlb_ppn1_f, 1'b0, ws_tlb_g_f, ws_tlb_mat1_f, ws_tlb_plv1_f, ws_tlb_d1_f, ws_tlb_v1_f};
assign ws_wd_asid    = {22'b0, ws_tlb_asid_f};
assign ws_to_ds_dest = ws_valid ? ws_dest : 5'b0;

wire        rf_we;
wire [4 :0] rf_waddr;
wire [31:0] rf_wdata;
	assign ws_to_rf_bus.rf_we    = rf_we;
	assign ws_to_rf_bus.rf_waddr = rf_waddr;
	assign ws_to_rf_bus.rf_wdata = rf_wdata;

assign ws_to_ds_value = ws_final_result;

//���������ź�
assign ws_ready_go = 1'b1;
// ws_allowin: ungated. When IDLE fires, ms_to_ws_valid is gated in MEM stage
// (!ws_idle_op), so ws_valid naturally goes to 0 without needing a WB gate.
assign ws_allowin  = !ws_valid || ws_ready_go;
always @(posedge clk) begin
    if (reset) begin
        ws_valid <= 1'b0;
    end
    else if (wb_redirect_req) begin
        ws_valid <= 1'b0;
    end
    else if (ws_allowin) begin
        ws_valid <= ms_to_ws_valid;
    end
    if (reset) begin //ws_ex��ertn_flush��ʼ��Ϊ0
        ms_to_ws_bus_r <= '{default: '0};
    end
    else if (ms_to_ws_valid && ws_allowin) begin
        ms_to_ws_bus_r <= ms_to_ws_bus;
    end
end

assign rf_we    = ws_gr_we && ws_valid && !ws_ex_f && !ws_ertn_flush_f;
assign rf_waddr = ws_dest;
assign rf_wdata = ws_final_result;

// debug info generate
assign debug_wb_pc       = ws_pc;
assign debug_wb_rf_we   = {4{rf_we}};
assign debug_wb_rf_wnum  = ws_dest;
assign debug_wb_rf_wdata = ws_final_result;

assign difftest_commit_bus = {
    ws_valid,
    ws_ex,
    ws_ertn_flush,
    ws_ecode,
    debug_wb_pc,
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

`ifdef VERILATOR_DEBUG_PRINT
reg [31:0] ws_prev_pc;
reg        ws_prev_valid;
always @(posedge clk) begin
    ws_prev_pc <= ws_pc;
    ws_prev_valid <= ws_valid;
    if (ws_valid && ws_prev_valid && ws_pc == ws_prev_pc) begin
        $display("[WB-DUP] pc=%h ex=%b ertn=%b ms2wsv=%b msa=%b wsa=%b",
                 ws_pc, ws_ex_f, ws_ertn_flush_f,
                 ms_to_ws_valid, ms_to_ws_valid, ws_allowin);
    end
end
`endif

endmodule
