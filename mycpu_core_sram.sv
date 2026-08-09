`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module mycpu_core #
(
    parameter TLBNUM = 32
)(
    input  wire       clk               ,
    input  wire       resetn            ,
    
    // 指令SRAM/cache接口
    output wire        inst_sram_req    ,
    output wire [31:0] inst_sram_addr   ,
    output wire [31:0] inst_request_vaddr,
    output wire [15:0] inst_request_generation,
    output wire        inst_request_kill_valid,
    output wire [15:0] inst_request_kill_generation,
    output wire [15:0] cache_flush_generation,
    input  wire        inst_sram_addr_ok,
    input  wire        inst_sram_data_ok,
    input  wire [31:0] inst_sram_rdata  ,
    input  wire [31:0] inst_sram_rdata_next,
    input  wire        inst_sram_rdata_next_valid,
    input  wire        perf_icache_miss,
    input  wire        perf_dcache_load_miss,
    input  wire        perf_dcache_store_miss,
`ifdef MYCPU_ENABLE_PERF_COUNTER
    input  wire        perf_dcache_load_hit_wait,
    input  wire        perf_dcache_load_miss_wait,
    input  wire        perf_dcache_store_hit_wait,
    input  wire        perf_dcache_store_miss_wait,
    input  wire        perf_dcache_uncached_load_wait,
    input  wire        perf_dcache_uncached_store_wait,
    input  wire        perf_dcache_cacop_wait,
    input  wire        perf_dcache_refill_wait,
    input  wire        perf_dcache_writeback_wait,
    input  wire        perf_dcache_replace_wait,
    input  wire        perf_icache_refill_wait,
    input  wire        perf_store_blocked_by_cache_busy,
    input  wire        perf_store_blocked_by_writeback,
`endif
    
    // 数据SRAM/cache接口
    output wire        data_sram_req    ,
    output wire        data_sram_wr     ,
    output wire [ 1:0] data_sram_size   ,
    output wire [31:0] data_sram_addr   ,
    output wire [ 3:0] data_sram_wstrb  ,
    output wire [31:0] data_sram_wdata  ,
    input  wire        data_sram_addr_ok,
    input  wire        data_sram_data_ok,
    input  wire [31:0] data_sram_rdata  ,
    output wire        data_mem_type    ,
    output wire [15:0] data_request_generation,
    output wire        data_request_kill_valid,
    output wire [15:0] data_request_kill_generation,
    output wire [31:0] data_request_pc,
    output wire [31:0] data_request_vaddr,
    output wire        data_request_load_unsigned,
    output wire        data_request_is_llsc,
    // Cache维护/屏障相关输出
    output wire        cacop_valid      ,
    output wire [ 4:0] cacop_code       ,
    output wire        ibar_flush       ,
    // 硬件中断输入
    input  wire [ 7:0] hw_int           ,
    // trace/debug/difftest接口
    output wire [31:0] debug_wb_pc      ,
    output wire [ 3:0] debug_wb_rf_we   ,
    output wire [ 4:0] debug_wb_rf_wnum ,
    output wire [31:0] debug_wb_rf_wdata,
    output wire [31:0] debug1_wb_pc      ,
    output wire        debug1_wb_rf_we   ,
    output wire [ 4:0] debug1_wb_rf_wnum ,
    output wire [31:0] debug1_wb_rf_wdata,
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus,
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit1_bus,
    output wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus,
    output wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus
`ifdef MYCPU_ENABLE_PERF_COUNTER
    ,
    // 性能计数器汇总输出；关闭MYCPU_ENABLE_PERF_COUNTER时，端口和内部事件线都会被预处理裁掉。
    output wire [`MYCPU_PERF_COUNTER_BUS_WD -1:0] perf_debug_bus
`endif
);
reg         reset;
always @(posedge clk) reset <= ~resetn;

reg [15:0] data_request_generation_next;
reg [15:0] data_request_pending_generation;
reg        data_request_pending_valid;
reg        data_request_pending_cached;
reg [15:0] inst_request_generation_next;
reg [15:0] inst_request_pending_generation;
reg        inst_request_pending_valid;
reg [15:0] cache_flush_generation_r;
wire       data_request_accept = data_sram_req && data_sram_addr_ok;
wire       data_request_flush = wb_redirect_req | ws_idle_op;

assign data_request_generation = data_request_generation_next;
assign data_request_kill_valid = data_request_pending_valid
                               && data_request_pending_cached
                               && data_request_flush;
assign data_request_kill_generation = data_request_pending_generation;
assign data_request_pc = es_to_ms_bus.pc;
assign data_request_vaddr = es_to_ms_bus.st_vaddr;
assign data_request_load_unsigned = es_to_ms_bus.mem_is_u;
assign data_request_is_llsc = es_to_ms_bus.inst_ll_w | es_to_ms_bus.inst_sc_w;
assign inst_request_generation = inst_request_generation_next;
assign inst_request_kill_valid = inst_request_pending_valid && fetch_cancel_req;
assign inst_request_kill_generation = inst_request_pending_generation;
assign cache_flush_generation = cache_flush_generation_r;

always @(posedge clk) begin
    if (reset) begin
        data_request_generation_next <= 16'b0;
        data_request_pending_generation <= 16'b0;
        data_request_pending_valid <= 1'b0;
        data_request_pending_cached <= 1'b0;
        inst_request_generation_next <= 16'b0;
        inst_request_pending_generation <= 16'b0;
        inst_request_pending_valid <= 1'b0;
        cache_flush_generation_r <= 16'b0;
    end
    else begin
        if (data_sram_data_ok || data_request_kill_valid)
            data_request_pending_valid <= 1'b0;
        if (data_request_accept) begin
            data_request_generation_next <= data_request_generation_next + 16'b1;
            data_request_pending_generation <= data_request_generation_next;
            data_request_pending_valid <= 1'b1;
            data_request_pending_cached <= data_mem_type;
        end
        if (inst_sram_data_ok || inst_request_kill_valid)
            inst_request_pending_valid <= 1'b0;
        if (inst_sram_req && inst_sram_addr_ok) begin
            inst_request_generation_next <= inst_request_generation_next + 16'b1;
            inst_request_pending_generation <= inst_request_generation_next;
            inst_request_pending_valid <= 1'b1;
        end
        if (fetch_cancel_req)
            cache_flush_generation_r <= cache_flush_generation_r + 16'b1;
    end
end

`ifdef MYCPU_ENABLE_PERF_COUNTER
// ============================================================================
// 仿真/调优性能计数器
// ============================================================================
// 计数器按前端、配对、访存和load-use分类；宏关闭时端口和状态全部被预处理裁掉。
reg [31:0] perf_cycle_cnt;
reg [31:0] perf_commit_cnt;
reg [31:0] perf_if_wait_data_cnt;
reg [31:0] perf_if_backpressure_cnt;
reg [31:0] perf_id_stall_total_cnt;
reg [31:0] perf_id_stall_load_use_cnt;
reg [31:0] perf_id_stall_ex_forward_cnt;
reg [31:0] perf_id_stall_csr_cnt;
reg [31:0] perf_id_stall_tlb_cnt;
reg [31:0] perf_ex_wait_addr_ok_cnt;
reg [31:0] perf_ex_wait_md_cnt;
reg [31:0] perf_mem_wait_data_ok_cnt;
reg [31:0] perf_branch_count_cnt;
reg [31:0] perf_branch_mispredict_cnt;
reg [31:0] perf_icache_miss_cnt;
reg [31:0] perf_dcache_load_miss_cnt;
reg [31:0] perf_dcache_store_miss_cnt;
reg [31:0] perf_branch_flush_cnt;
reg [31:0] perf_wb_redirect_cnt;
reg [31:0] perf_inst_req_fire_cnt;
reg [31:0] perf_data_req_fire_cnt;
reg [31:0] perf_fetchq_push_cnt;
reg [31:0] perf_fetchq_pop_cnt;
reg [31:0] perf_fetchq_full_cycle_cnt;
reg [31:0] perf_fetchq_empty_cycle_cnt;
reg [31:0] perf_fetchq_flush_cnt;
reg [31:0] perf_fetchq_old_resp_drop_cnt;
reg [31:0] perf_pair_total_cnt;
reg [31:0] perf_pair_dual_eligible_cnt;
reg [31:0] perf_pair_block_by_raw_cnt;
reg [31:0] perf_pair_block_by_waw_cnt;
reg [31:0] perf_pair_block_by_branch_cnt;
reg [31:0] perf_pair_block_by_mem_cnt;
reg [31:0] perf_pair_block_by_csr_tlb_cnt;
reg [31:0] perf_pair_block_by_muldiv_cnt;
reg [31:0] perf_pair_block_by_exception_like_cnt;
reg [31:0] perf_pair_block_by_slot1_type_cnt;
reg [31:0] perf_pair_block_by_other_cnt;
reg [31:0] perf_lsu_req_total_cnt;
reg [31:0] perf_lsu_load_req_cnt;
reg [31:0] perf_lsu_store_req_cnt;
reg [31:0] perf_lsu_cached_load_req_cnt;
reg [31:0] perf_lsu_cached_store_req_cnt;
reg [31:0] perf_lsu_uncached_load_req_cnt;
reg [31:0] perf_lsu_uncached_store_req_cnt;
reg [31:0] perf_lsu_cacop_req_cnt;
reg [31:0] perf_lsu_ll_req_cnt;
reg [31:0] perf_lsu_sc_req_cnt;
reg [31:0] perf_dcache_load_hit_wait_cnt;
reg [31:0] perf_dcache_load_miss_wait_cnt;
reg [31:0] perf_dcache_store_hit_wait_cnt;
reg [31:0] perf_dcache_store_miss_wait_cnt;
reg [31:0] perf_dcache_uncached_load_wait_cnt;
reg [31:0] perf_dcache_uncached_store_wait_cnt;
reg [31:0] perf_dcache_cacop_wait_cnt;
reg [31:0] perf_dcache_refill_wait_cnt;
reg [31:0] perf_dcache_writeback_wait_cnt;
reg [31:0] perf_dcache_replace_wait_cnt;
reg [31:0] perf_data_req_wait_addr_ok_cnt;
reg [31:0] perf_data_req_wait_data_ok_cnt;
reg [31:0] perf_load_wait_addr_ok_cnt;
reg [31:0] perf_load_wait_data_ok_cnt;
reg [31:0] perf_store_wait_addr_ok_cnt;
reg [31:0] perf_store_wait_data_ok_cnt;
reg [31:0] perf_uncached_wait_addr_ok_cnt;
reg [31:0] perf_uncached_wait_data_ok_cnt;
reg [31:0] perf_load_use_total_cnt;
reg [31:0] perf_load_use_from_ex_cnt;
reg [31:0] perf_load_use_from_mem_waiting_data_cnt;
reg [31:0] perf_load_use_from_mem_data_ready_cnt;
reg [31:0] perf_load_use_from_wb_cnt;
reg [31:0] perf_load_use_cached_hit_cnt;
reg [31:0] perf_load_use_cached_miss_cnt;
reg [31:0] perf_load_use_uncached_cnt;
reg [31:0] perf_store_wait_total_cnt;
reg [31:0] perf_store_cached_hit_wait_cnt;
reg [31:0] perf_store_cached_miss_wait_cnt;
reg [31:0] perf_store_uncached_wait_cnt;
reg [31:0] perf_store_blocked_by_cache_busy_cnt;
reg [31:0] perf_store_blocked_by_writeback_cnt;
reg [31:0] perf_load_uncached_direct_cnt;
reg [31:0] perf_load_uncached_dmw_cnt;
reg [31:0] perf_load_uncached_tlb_cnt;
reg [31:0] perf_load_uncached_other_cnt;
reg [31:0] perf_load_cached_direct_cnt;
reg [31:0] perf_load_cached_dmw_cnt;
reg [31:0] perf_load_cached_tlb_cnt;
reg [31:0] perf_load_cached_bucket_cnt [0:15];
reg [31:0] perf_load_uncached_bucket_cnt [0:15];
reg [31:0] perf_store_cached_bucket_cnt [0:15];
reg [31:0] perf_store_uncached_bucket_cnt [0:15];
reg        perf_window_active;
`ifndef SYNTHESIS
reg        perf_rdcnt_window_mode;
reg        perf_rdcnt_window_active;
`endif
reg [31:0] perf_win_cycle_cnt;
reg [31:0] perf_win_commit_cnt;
reg [31:0] perf_win_branch_count_cnt;
reg [31:0] perf_win_branch_mispredict_cnt;
reg [31:0] perf_win_fetchq_empty_cycle_cnt;
reg [31:0] perf_win_fetchq_full_cycle_cnt;
reg [31:0] perf_win_icache_miss_cnt;
reg [31:0] perf_win_dcache_load_miss_cnt;
reg [31:0] perf_win_dcache_store_miss_cnt;
reg [31:0] perf_win_lsu_req_total_cnt;
reg [31:0] perf_win_lsu_load_req_cnt;
reg [31:0] perf_win_lsu_store_req_cnt;
reg [31:0] perf_win_lsu_cached_load_req_cnt;
reg [31:0] perf_win_lsu_uncached_load_req_cnt;
reg [31:0] perf_win_lsu_cached_store_req_cnt;
reg [31:0] perf_win_lsu_uncached_store_req_cnt;
reg [31:0] perf_win_mem_wait_data_ok_cnt;
reg [31:0] perf_win_load_wait_data_ok_cnt;
reg [31:0] perf_win_store_wait_data_ok_cnt;
reg [31:0] perf_win_load_use_total_cnt;
reg [31:0] perf_win_load_use_from_ex_cnt;
reg [31:0] perf_win_load_use_from_mem_waiting_data_cnt;
reg [31:0] perf_win_load_use_cached_hit_cnt;
reg [31:0] perf_win_load_use_cached_miss_cnt;
reg [31:0] perf_win_load_use_uncached_cnt;
reg [31:0] perf_win_pair_total_cnt;
reg [31:0] perf_win_pair_dual_eligible_cnt;
reg [31:0] perf_win_branch_cond_cnt;
reg [31:0] perf_win_branch_uncond_cnt;
reg [31:0] perf_win_branch_call_cnt;
reg [31:0] perf_win_branch_ret_cnt;
reg [31:0] perf_win_branch_jirl_cnt;
reg [31:0] perf_win_branch_mispredict_cond_cnt;
reg [31:0] perf_win_branch_mispredict_uncond_cnt;
reg [31:0] perf_win_branch_mispredict_call_cnt;
reg [31:0] perf_win_branch_mispredict_ret_cnt;
reg [31:0] perf_win_branch_mispredict_jirl_cnt;
reg [31:0] perf_win_branch_direction_wrong_cnt;
reg [31:0] perf_win_branch_target_wrong_cnt;
reg [31:0] perf_win_branch_btb_miss_on_taken_cnt;
reg [31:0] perf_win_branch_btb_hit_target_wrong_cnt;
reg [31:0] perf_win_branch_ras_wrong_cnt;
reg [31:0] perf_win_branch_slot1_or_second_word_wrong_cnt;
reg [31:0] perf_win_btb_lookup_cnt;
reg [31:0] perf_win_btb_hit_cnt;
reg [31:0] perf_win_btb_miss_cnt;
reg [31:0] perf_win_bht_lookup_cnt;
reg [31:0] perf_win_bht_taken_pred_cnt;
reg [31:0] perf_win_bht_not_taken_pred_cnt;
reg [31:0] perf_win_ras_push_cnt;
reg [31:0] perf_win_ras_pop_cnt;
reg [31:0] perf_win_ras_empty_pop_cnt;
reg [31:0] perf_win_ras_overflow_cnt;
reg [31:0] perf_win_fetchq_empty_by_icache_wait_cnt;
reg [31:0] perf_win_fetchq_empty_by_icache_miss_cnt;
reg [31:0] perf_win_fetchq_empty_by_branch_redirect_cnt;
reg [31:0] perf_win_fetchq_empty_by_old_resp_drop_cnt;
reg [31:0] perf_win_fetchq_empty_by_no_inst_req_cnt;
reg [31:0] perf_win_fetchq_empty_by_if_cancel_or_refetch_cnt;
reg [31:0] perf_win_fetchq_empty_by_other_cnt;
reg [31:0] perf_win_inst_req_fire_cnt;
reg [31:0] perf_win_inst_addr_ok_wait_cnt;
reg [31:0] perf_win_inst_data_ok_wait_cnt;
reg [31:0] perf_win_icache_hit_return_cnt;
reg [31:0] perf_win_icache_refill_wait_cycle_cnt;
reg [31:0] perf_win_icache_old_resp_drop_cnt;
reg [31:0] perf_win_same_line_slot1_valid_cnt;
reg [31:0] perf_win_same_line_slot1_pushed_cnt;
reg [31:0] perf_win_same_line_slot1_blocked_by_queue_space_cnt;
reg [31:0] perf_win_same_line_slot1_blocked_by_pred_taken_cnt;
reg [31:0] perf_win_same_line_slot1_blocked_by_not_simple_cnt;
reg [31:0] perf_win_same_line_slot1_blocked_by_line_cross_cnt;
reg [31:0] perf_win_same_line_slot1_blocked_by_exception_cnt;
reg [31:0] perf_win_resolved_branch_total_cnt;
reg [31:0] perf_win_resolved_taken_branch_total_cnt;
reg [31:0] perf_win_resolved_not_taken_branch_total_cnt;
reg [31:0] perf_win_resolved_taken_btb_hit_cnt;
reg [31:0] perf_win_resolved_taken_btb_miss_cnt;
reg [31:0] perf_win_resolved_cond_taken_total_cnt;
reg [31:0] perf_win_resolved_cond_taken_btb_hit_cnt;
reg [31:0] perf_win_resolved_cond_taken_btb_miss_cnt;
reg [31:0] perf_win_resolved_uncond_taken_total_cnt;
reg [31:0] perf_win_resolved_uncond_taken_btb_hit_cnt;
reg [31:0] perf_win_resolved_uncond_taken_btb_miss_cnt;
reg [31:0] perf_win_resolved_call_taken_total_cnt;
reg [31:0] perf_win_resolved_call_btb_hit_cnt;
reg [31:0] perf_win_resolved_call_btb_miss_cnt;
reg [31:0] perf_win_resolved_jirl_taken_total_cnt;
reg [31:0] perf_win_resolved_jirl_btb_hit_cnt;
reg [31:0] perf_win_resolved_jirl_btb_miss_cnt;
reg [31:0] perf_win_resolved_ret_total_cnt;
reg [31:0] perf_win_resolved_ret_ras_hit_cnt;
reg [31:0] perf_win_resolved_ret_ras_miss_cnt;
reg [31:0] perf_win_taken_btb_miss_pc_bit2_0_cnt;
reg [31:0] perf_win_taken_btb_miss_pc_bit2_1_cnt;
reg [31:0] perf_win_taken_btb_hit_pc_bit2_0_cnt;
reg [31:0] perf_win_taken_btb_hit_pc_bit2_1_cnt;
reg [31:0] perf_win_branch_mispredict_pc_bit2_0_cnt;
reg [31:0] perf_win_branch_mispredict_pc_bit2_1_cnt;
reg [31:0] perf_win_btb_update_total_cnt;
reg [31:0] perf_win_btb_update_cond_taken_cnt;
reg [31:0] perf_win_btb_update_cond_not_taken_cnt;
reg [31:0] perf_win_btb_update_uncond_cnt;
reg [31:0] perf_win_btb_update_call_cnt;
reg [31:0] perf_win_btb_update_jirl_cnt;
reg [31:0] perf_win_btb_update_ret_cnt;
reg [31:0] perf_win_btb_update_pc_bit2_0_cnt;
reg [31:0] perf_win_btb_update_pc_bit2_1_cnt;
reg [31:0] perf_win_btb_replace_valid_entry_cnt;
reg [31:0] perf_win_btb_replace_invalid_entry_cnt;
reg [31:0] perf_win_btb_replace_same_tag_cnt;
reg [31:0] perf_win_btb_replace_different_tag_cnt;
reg [31:0] perf_win_btb_update_index_collision_cnt;
reg [31:0] perf_win_fetchq_empty_other_after_pop_cnt;
reg [31:0] perf_win_fetchq_empty_other_wait_first_resp_cnt;
reg [31:0] perf_win_fetchq_empty_other_single_outstanding_gap_cnt;
reg [31:0] perf_win_fetchq_empty_other_after_redirect_gap_cnt;
reg [31:0] perf_win_fetchq_empty_other_no_queue_supply_cnt;
reg [31:0] perf_win_fetchq_empty_other_id_consumes_faster_than_fetch_cnt;
reg [31:0] perf_win_fetchq_empty_other_slot1_not_pushed_cnt;
reg [31:0] perf_win_fetchq_empty_other_unknown_cnt;
reg [31:0] perf_win_slot1_not_simple_branch_cnt;
reg [31:0] perf_win_slot1_not_simple_load_cnt;
reg [31:0] perf_win_slot1_not_simple_store_cnt;
reg [31:0] perf_win_slot1_not_simple_csr_tlb_cnt;
reg [31:0] perf_win_slot1_not_simple_muldiv_cnt;
reg [31:0] perf_win_slot1_not_simple_exception_like_cnt;
reg [31:0] perf_win_slot1_not_simple_other_cnt;
reg [31:0] perf_win_btb_miss_index_bucket_cnt [0:15];
reg [31:0] perf_win_btb_hit_index_bucket_cnt [0:15];
reg [31:0] perf_win_btb_update_index_bucket_cnt [0:15];
reg [31:0] perf_io_confreg_load_cnt;
reg [31:0] perf_io_confreg_store_cnt;
reg [31:0] perf_io_timer_load_cnt;
reg [31:0] perf_io_timer_store_cnt;
reg [31:0] perf_io_uart_load_cnt;
reg [31:0] perf_io_uart_store_cnt;
reg [31:0] perf_io_other_load_cnt;
reg [31:0] perf_io_other_store_cnt;
reg [31:0] perf_io_confreg_wait_cnt;
reg [31:0] perf_io_timer_wait_cnt;
reg [31:0] perf_io_uart_wait_cnt;
reg [31:0] perf_io_other_wait_cnt;
integer perf_bucket_i;

wire perf_data_req_fire = data_sram_req && data_sram_addr_ok;
`ifndef SYNTHESIS
wire perf_window_count_en = perf_rdcnt_window_mode
                          ? (perf_rdcnt_window_active && !perf_ws_rdcntvl_valid)
                          : (perf_window_active && !perf_timer_load_req);
`else
wire perf_window_count_en = perf_window_active && !perf_timer_load_req;
`endif
wire perf_win_fetchq_empty_class_branch = perf_window_count_en && perf_fetchq_empty_cycle && es_br_flush;
wire perf_win_fetchq_empty_class_old_resp = perf_window_count_en && perf_fetchq_empty_cycle
                                          && !perf_win_fetchq_empty_class_branch
                                          && perf_fetchq_empty_by_old_resp_drop;
wire perf_win_fetchq_empty_class_icache_miss = perf_window_count_en && perf_fetchq_empty_cycle
                                             && !perf_win_fetchq_empty_class_branch
                                             && !perf_win_fetchq_empty_class_old_resp
                                             && perf_icache_miss;
wire perf_win_fetchq_empty_class_icache_wait = perf_window_count_en && perf_fetchq_empty_cycle
                                             && !perf_win_fetchq_empty_class_branch
                                             && !perf_win_fetchq_empty_class_old_resp
                                             && !perf_win_fetchq_empty_class_icache_miss
                                             && perf_fetchq_empty_by_icache_wait;
wire perf_win_fetchq_empty_class_cancel = perf_window_count_en && perf_fetchq_empty_cycle
                                        && !perf_win_fetchq_empty_class_branch
                                        && !perf_win_fetchq_empty_class_old_resp
                                        && !perf_win_fetchq_empty_class_icache_miss
                                        && !perf_win_fetchq_empty_class_icache_wait
                                        && perf_fetchq_empty_by_if_cancel_or_refetch;
wire perf_win_fetchq_empty_class_no_req = perf_window_count_en && perf_fetchq_empty_cycle
                                        && !perf_win_fetchq_empty_class_branch
                                        && !perf_win_fetchq_empty_class_old_resp
                                        && !perf_win_fetchq_empty_class_icache_miss
                                        && !perf_win_fetchq_empty_class_icache_wait
                                        && !perf_win_fetchq_empty_class_cancel
                                        && perf_fetchq_empty_by_no_inst_req;
wire perf_win_fetchq_empty_class_other = perf_window_count_en && perf_fetchq_empty_cycle
                                       && !perf_win_fetchq_empty_class_branch
                                       && !perf_win_fetchq_empty_class_old_resp
                                       && !perf_win_fetchq_empty_class_icache_miss
                                       && !perf_win_fetchq_empty_class_icache_wait
                                       && !perf_win_fetchq_empty_class_cancel
                                       && !perf_win_fetchq_empty_class_no_req;

`ifndef SYNTHESIS
// post-32B归因只在仿真中启用。FQ empty采用固定优先级，七类严格排他，
// 便于直接检查分类总和是否等于窗口内全部empty周期。
reg        perf_post32_enabled;
reg        perf_post32_prev_window;
reg        perf_post32_branch_recovery;
reg [2:0]  perf_post32_branch_class;
reg        perf_post32_cross_boundary_pending;
reg        perf_post32_prev_dual_pop_empty;
reg [31:0] perf_post32_fq_icache_l2_cnt;
reg [31:0] perf_post32_fq_branch_redirect_cnt;
reg [31:0] perf_post32_fq_dual_consume_cnt;
reg [31:0] perf_post32_fq_cross_boundary_cnt;
reg [31:0] perf_post32_fq_request_gap_cnt;
reg [31:0] perf_post32_fq_backend_backpressure_cnt;
reg [31:0] perf_post32_fq_global_control_cnt;
reg [31:0] perf_post32_branch_btb_miss_cnt;
reg [31:0] perf_post32_branch_bht_direction_cnt;
reg [31:0] perf_post32_branch_jirl_target_cnt;
reg [31:0] perf_post32_branch_ras_cnt;
reg [31:0] perf_post32_branch_other_cnt;
reg [31:0] perf_post32_flush_btb_miss_cycles;
reg [31:0] perf_post32_flush_bht_direction_cycles;
reg [31:0] perf_post32_flush_jirl_target_cycles;
reg [31:0] perf_post32_flush_ras_cycles;
reg [31:0] perf_post32_flush_other_cycles;
reg [31:0] perf_post32_bht_last_pc [0:63];
reg        perf_post32_bht_last_taken [0:63];
reg        perf_post32_bht_last_valid [0:63];
reg [31:0] perf_post32_bht_alias_switch_cnt;
reg [31:0] perf_post32_bht_alias_opposite_cnt;
integer    perf_post32_i;

wire perf_post32_fq_empty = perf_window_count_en && perf_fetchq_empty_cycle;
wire perf_post32_fq_branch = perf_post32_fq_empty
                           && (perf_post32_branch_recovery || es_br_flush);
wire perf_post32_fq_dual_consume = perf_post32_fq_empty
                                 && !perf_post32_fq_branch
                                 && perf_post32_prev_dual_pop_empty;
wire perf_post32_fq_cross_boundary = perf_post32_fq_empty
                                   && !perf_post32_fq_branch
                                   && !perf_post32_fq_dual_consume
                                   && perf_post32_cross_boundary_pending;
wire perf_post32_fq_request_gap = perf_post32_fq_empty
                                && !perf_post32_fq_branch
                                && !perf_post32_fq_dual_consume
                                && !perf_post32_fq_cross_boundary
                                && (perf_fetchq_empty_by_no_inst_req
                                 || perf_fetchq_empty_other_wait_first_resp
                                 || perf_fetchq_empty_other_single_outstanding_gap);
wire perf_post32_fq_backend = perf_post32_fq_empty
                            && !perf_post32_fq_branch
                            && !perf_post32_fq_dual_consume
                            && !perf_post32_fq_cross_boundary
                            && !perf_post32_fq_request_gap
                            && !ds_allowin;
wire perf_post32_fq_icache_l2 = perf_post32_fq_empty
                              && !perf_post32_fq_branch
                              && !perf_post32_fq_dual_consume
                              && !perf_post32_fq_cross_boundary
                              && !perf_post32_fq_request_gap
                              && !perf_post32_fq_backend
                              && (perf_inst_addr_ok_wait
                               || perf_inst_data_ok_wait
                               || perf_inst_data_ok_valid
                               || perf_icache_refill_wait);
wire perf_post32_fq_global = perf_post32_fq_empty
                           && !perf_post32_fq_branch
                           && !perf_post32_fq_dual_consume
                           && !perf_post32_fq_cross_boundary
                           && !perf_post32_fq_request_gap
                           && !perf_post32_fq_backend
                           && !perf_post32_fq_icache_l2;

wire perf_post32_branch_btb_miss = perf_window_count_en && es_br_flush
                                  && perf_branch_btb_miss_on_taken;
wire perf_post32_branch_ras = perf_window_count_en && es_br_flush
                             && !perf_post32_branch_btb_miss
                             && perf_branch_mispredict_ret;
wire perf_post32_branch_jirl = perf_window_count_en && es_br_flush
                              && !perf_post32_branch_btb_miss
                              && !perf_post32_branch_ras
                              && perf_branch_mispredict_jirl;
wire perf_post32_branch_bht = perf_window_count_en && es_br_flush
                             && !perf_post32_branch_btb_miss
                             && !perf_post32_branch_ras
                             && !perf_post32_branch_jirl
                             && perf_branch_mispredict_cond;
wire perf_post32_branch_other = perf_window_count_en && es_br_flush
                               && !perf_post32_branch_btb_miss
                               && !perf_post32_branch_ras
                               && !perf_post32_branch_jirl
                               && !perf_post32_branch_bht;
`ifdef MYCPU_ENABLE_BHT_FOLDED_INDEX
wire [5:0] perf_post32_bht_idx = bpu_update.pc[7:2] ^ bpu_update.pc[13:8];
`else
wire [5:0] perf_post32_bht_idx = bpu_update.pc[7:2];
`endif

initial perf_post32_enabled = $test$plusargs("MYCPU_POST32_ATTR");

always @(posedge clk) begin
    if (reset) begin
        perf_post32_prev_window <= 1'b0;
        perf_post32_branch_recovery <= 1'b0;
        perf_post32_branch_class <= 3'd0;
        perf_post32_cross_boundary_pending <= 1'b0;
        perf_post32_prev_dual_pop_empty <= 1'b0;
        perf_post32_fq_icache_l2_cnt <= 32'b0;
        perf_post32_fq_branch_redirect_cnt <= 32'b0;
        perf_post32_fq_dual_consume_cnt <= 32'b0;
        perf_post32_fq_cross_boundary_cnt <= 32'b0;
        perf_post32_fq_request_gap_cnt <= 32'b0;
        perf_post32_fq_backend_backpressure_cnt <= 32'b0;
        perf_post32_fq_global_control_cnt <= 32'b0;
        perf_post32_branch_btb_miss_cnt <= 32'b0;
        perf_post32_branch_bht_direction_cnt <= 32'b0;
        perf_post32_branch_jirl_target_cnt <= 32'b0;
        perf_post32_branch_ras_cnt <= 32'b0;
        perf_post32_branch_other_cnt <= 32'b0;
        perf_post32_flush_btb_miss_cycles <= 32'b0;
        perf_post32_flush_bht_direction_cycles <= 32'b0;
        perf_post32_flush_jirl_target_cycles <= 32'b0;
        perf_post32_flush_ras_cycles <= 32'b0;
        perf_post32_flush_other_cycles <= 32'b0;
        perf_post32_bht_alias_switch_cnt <= 32'b0;
        perf_post32_bht_alias_opposite_cnt <= 32'b0;
        for (perf_post32_i = 0; perf_post32_i < 64; perf_post32_i = perf_post32_i + 1) begin
            perf_post32_bht_last_pc[perf_post32_i] <= 32'b0;
            perf_post32_bht_last_taken[perf_post32_i] <= 1'b0;
            perf_post32_bht_last_valid[perf_post32_i] <= 1'b0;
        end
    end
    else begin
        perf_post32_prev_window <= perf_window_count_en;
        perf_post32_prev_dual_pop_empty <= perf_window_count_en
                                          && if_stage.fetchq_can_pop2
                                          && (if_stage.fetchq_count_after_pop == 0)
                                          && (if_stage.fetchq_push_count == 0);

        if (perf_window_count_en && perf_same_line_slot1_blocked_by_line_cross)
            perf_post32_cross_boundary_pending <= 1'b1;
        else if (perf_window_count_en && (perf_fetchq_push != 0))
            perf_post32_cross_boundary_pending <= 1'b0;

        if (perf_post32_branch_btb_miss) begin
            perf_post32_branch_recovery <= 1'b1;
            perf_post32_branch_class <= 3'd0;
            perf_post32_branch_btb_miss_cnt <= perf_post32_branch_btb_miss_cnt + 32'b1;
        end
        else if (perf_post32_branch_bht) begin
            perf_post32_branch_recovery <= 1'b1;
            perf_post32_branch_class <= 3'd1;
            perf_post32_branch_bht_direction_cnt <= perf_post32_branch_bht_direction_cnt + 32'b1;
        end
        else if (perf_post32_branch_jirl) begin
            perf_post32_branch_recovery <= 1'b1;
            perf_post32_branch_class <= 3'd2;
            perf_post32_branch_jirl_target_cnt <= perf_post32_branch_jirl_target_cnt + 32'b1;
        end
        else if (perf_post32_branch_ras) begin
            perf_post32_branch_recovery <= 1'b1;
            perf_post32_branch_class <= 3'd3;
            perf_post32_branch_ras_cnt <= perf_post32_branch_ras_cnt + 32'b1;
        end
        else if (perf_post32_branch_other) begin
            perf_post32_branch_recovery <= 1'b1;
            perf_post32_branch_class <= 3'd4;
            perf_post32_branch_other_cnt <= perf_post32_branch_other_cnt + 32'b1;
        end
        else if (perf_post32_branch_recovery && !perf_fetchq_empty_cycle) begin
            perf_post32_branch_recovery <= 1'b0;
        end

        if (perf_post32_branch_recovery && perf_window_count_en
            && perf_fetchq_empty_cycle) begin
            case (perf_post32_branch_class)
                3'd0: perf_post32_flush_btb_miss_cycles <= perf_post32_flush_btb_miss_cycles + 32'b1;
                3'd1: perf_post32_flush_bht_direction_cycles <= perf_post32_flush_bht_direction_cycles + 32'b1;
                3'd2: perf_post32_flush_jirl_target_cycles <= perf_post32_flush_jirl_target_cycles + 32'b1;
                3'd3: perf_post32_flush_ras_cycles <= perf_post32_flush_ras_cycles + 32'b1;
                default: perf_post32_flush_other_cycles <= perf_post32_flush_other_cycles + 32'b1;
            endcase
        end

        if (perf_post32_fq_icache_l2)
            perf_post32_fq_icache_l2_cnt <= perf_post32_fq_icache_l2_cnt + 32'b1;
        if (perf_post32_fq_branch)
            perf_post32_fq_branch_redirect_cnt <= perf_post32_fq_branch_redirect_cnt + 32'b1;
        if (perf_post32_fq_dual_consume)
            perf_post32_fq_dual_consume_cnt <= perf_post32_fq_dual_consume_cnt + 32'b1;
        if (perf_post32_fq_cross_boundary)
            perf_post32_fq_cross_boundary_cnt <= perf_post32_fq_cross_boundary_cnt + 32'b1;
        if (perf_post32_fq_request_gap)
            perf_post32_fq_request_gap_cnt <= perf_post32_fq_request_gap_cnt + 32'b1;
        if (perf_post32_fq_backend)
            perf_post32_fq_backend_backpressure_cnt <= perf_post32_fq_backend_backpressure_cnt + 32'b1;
        if (perf_post32_fq_global)
            perf_post32_fq_global_control_cnt <= perf_post32_fq_global_control_cnt + 32'b1;

        if (perf_window_count_en && bpu_update.valid && bpu_update.is_branch
            && bpu_update.is_cond) begin
            if (perf_post32_bht_last_valid[perf_post32_bht_idx]
                && (perf_post32_bht_last_pc[perf_post32_bht_idx] != bpu_update.pc)) begin
                perf_post32_bht_alias_switch_cnt <= perf_post32_bht_alias_switch_cnt + 32'b1;
                if (perf_post32_bht_last_taken[perf_post32_bht_idx] != bpu_update.taken)
                    perf_post32_bht_alias_opposite_cnt <= perf_post32_bht_alias_opposite_cnt + 32'b1;
            end
            perf_post32_bht_last_pc[perf_post32_bht_idx] <= bpu_update.pc;
            perf_post32_bht_last_taken[perf_post32_bht_idx] <= bpu_update.taken;
            perf_post32_bht_last_valid[perf_post32_bht_idx] <= 1'b1;
        end

        if (perf_post32_enabled && perf_window_count_en && es_br_flush) begin
            $display("MYCPU_POST32_BRANCH pc=%08x class=%0d bht_idx=%0d btb_idx=%0d taken=%0d pred_taken=%0d",
                     exe_stage.es_pc,
                     perf_post32_branch_btb_miss ? 0
                     : perf_post32_branch_bht ? 1
                     : perf_post32_branch_jirl ? 2
                     : perf_post32_branch_ras ? 3 : 4,
                     exe_stage.es_pc[7:2], exe_stage.es_pc[7:2],
                     exe_stage.es_br_taken_w, exe_stage.es_br_pred_taken);
        end

        if (perf_post32_enabled && perf_post32_prev_window
            && !perf_window_count_en) begin
            $display("MYCPU_POST32_FQ window_cycle=%0d total=%0d icache_l2=%0d branch_redirect=%0d dual_consume=%0d cross_boundary=%0d request_gap=%0d backend_backpressure=%0d dcache_or_global=%0d",
                     perf_win_cycle_cnt, perf_win_fetchq_empty_cycle_cnt,
                     perf_post32_fq_icache_l2_cnt,
                     perf_post32_fq_branch_redirect_cnt,
                     perf_post32_fq_dual_consume_cnt,
                     perf_post32_fq_cross_boundary_cnt,
                     perf_post32_fq_request_gap_cnt,
                     perf_post32_fq_backend_backpressure_cnt,
                     perf_post32_fq_global_control_cnt);
            $display("MYCPU_POST32_BRANCH_SUM btb_miss=%0d bht_direction=%0d jirl_target=%0d ras=%0d other=%0d flush_btb=%0d flush_bht=%0d flush_jirl=%0d flush_ras=%0d flush_other=%0d bht_alias_switch=%0d bht_alias_opposite=%0d btb_alias=%0d",
                     perf_post32_branch_btb_miss_cnt,
                     perf_post32_branch_bht_direction_cnt,
                     perf_post32_branch_jirl_target_cnt,
                     perf_post32_branch_ras_cnt,
                     perf_post32_branch_other_cnt,
                     perf_post32_flush_btb_miss_cycles,
                     perf_post32_flush_bht_direction_cycles,
                     perf_post32_flush_jirl_target_cycles,
                     perf_post32_flush_ras_cycles,
                     perf_post32_flush_other_cycles,
                     perf_post32_bht_alias_switch_cnt,
                     perf_post32_bht_alias_opposite_cnt,
                     perf_win_btb_update_index_collision_cnt);
            $display("MYCPU_POST32_ATTR_END");
        end
    end
end

final begin
    if (perf_post32_enabled) begin
        $display("MYCPU_POST32_FQ window_cycle=%0d total=%0d icache_l2=%0d branch_redirect=%0d dual_consume=%0d cross_boundary=%0d request_gap=%0d backend_backpressure=%0d dcache_or_global=%0d",
                 perf_win_cycle_cnt, perf_win_fetchq_empty_cycle_cnt,
                 perf_post32_fq_icache_l2_cnt,
                 perf_post32_fq_branch_redirect_cnt,
                 perf_post32_fq_dual_consume_cnt,
                 perf_post32_fq_cross_boundary_cnt,
                 perf_post32_fq_request_gap_cnt,
                 perf_post32_fq_backend_backpressure_cnt,
                 perf_post32_fq_global_control_cnt);
        $display("MYCPU_POST32_BRANCH_SUM btb_miss=%0d bht_direction=%0d jirl_target=%0d ras=%0d other=%0d flush_btb=%0d flush_bht=%0d flush_jirl=%0d flush_ras=%0d flush_other=%0d bht_alias_switch=%0d bht_alias_opposite=%0d btb_alias=%0d",
                 perf_post32_branch_btb_miss_cnt,
                 perf_post32_branch_bht_direction_cnt,
                 perf_post32_branch_jirl_target_cnt,
                 perf_post32_branch_ras_cnt,
                 perf_post32_branch_other_cnt,
                 perf_post32_flush_btb_miss_cycles,
                 perf_post32_flush_bht_direction_cycles,
                 perf_post32_flush_jirl_target_cycles,
                 perf_post32_flush_ras_cycles,
                 perf_post32_flush_other_cycles,
                 perf_post32_bht_alias_switch_cnt,
                 perf_post32_bht_alias_opposite_cnt,
                 perf_win_btb_update_index_collision_cnt);
        $display("MYCPU_POST32_ATTR_END");
    end
end
`endif

always @(posedge clk) begin
    if (reset) begin
        perf_cycle_cnt               <= 32'b0;
        perf_commit_cnt              <= 32'b0;
        perf_if_wait_data_cnt        <= 32'b0;
        perf_if_backpressure_cnt     <= 32'b0;
        perf_id_stall_total_cnt      <= 32'b0;
        perf_id_stall_load_use_cnt   <= 32'b0;
        perf_id_stall_ex_forward_cnt <= 32'b0;
        perf_id_stall_csr_cnt        <= 32'b0;
        perf_id_stall_tlb_cnt        <= 32'b0;
        perf_ex_wait_addr_ok_cnt     <= 32'b0;
        perf_ex_wait_md_cnt          <= 32'b0;
        perf_mem_wait_data_ok_cnt    <= 32'b0;
        perf_branch_count_cnt        <= 32'b0;
        perf_branch_mispredict_cnt   <= 32'b0;
        perf_icache_miss_cnt         <= 32'b0;
        perf_dcache_load_miss_cnt    <= 32'b0;
        perf_dcache_store_miss_cnt   <= 32'b0;
        perf_branch_flush_cnt        <= 32'b0;
        perf_wb_redirect_cnt         <= 32'b0;
        perf_inst_req_fire_cnt       <= 32'b0;
        perf_data_req_fire_cnt       <= 32'b0;
        perf_fetchq_push_cnt         <= 32'b0;
        perf_fetchq_pop_cnt          <= 32'b0;
        perf_fetchq_full_cycle_cnt   <= 32'b0;
        perf_fetchq_empty_cycle_cnt  <= 32'b0;
        perf_fetchq_flush_cnt        <= 32'b0;
        perf_fetchq_old_resp_drop_cnt <= 32'b0;
        perf_pair_total_cnt          <= 32'b0;
        perf_pair_dual_eligible_cnt  <= 32'b0;
        perf_pair_block_by_raw_cnt   <= 32'b0;
        perf_pair_block_by_waw_cnt   <= 32'b0;
        perf_pair_block_by_branch_cnt <= 32'b0;
        perf_pair_block_by_mem_cnt   <= 32'b0;
        perf_pair_block_by_csr_tlb_cnt <= 32'b0;
        perf_pair_block_by_muldiv_cnt <= 32'b0;
        perf_pair_block_by_exception_like_cnt <= 32'b0;
        perf_pair_block_by_slot1_type_cnt <= 32'b0;
        perf_pair_block_by_other_cnt <= 32'b0;
        perf_lsu_req_total_cnt       <= 32'b0;
        perf_lsu_load_req_cnt        <= 32'b0;
        perf_lsu_store_req_cnt       <= 32'b0;
        perf_lsu_cached_load_req_cnt <= 32'b0;
        perf_lsu_cached_store_req_cnt <= 32'b0;
        perf_lsu_uncached_load_req_cnt <= 32'b0;
        perf_lsu_uncached_store_req_cnt <= 32'b0;
        perf_lsu_cacop_req_cnt       <= 32'b0;
        perf_lsu_ll_req_cnt          <= 32'b0;
        perf_lsu_sc_req_cnt          <= 32'b0;
        perf_dcache_load_hit_wait_cnt <= 32'b0;
        perf_dcache_load_miss_wait_cnt <= 32'b0;
        perf_dcache_store_hit_wait_cnt <= 32'b0;
        perf_dcache_store_miss_wait_cnt <= 32'b0;
        perf_dcache_uncached_load_wait_cnt <= 32'b0;
        perf_dcache_uncached_store_wait_cnt <= 32'b0;
        perf_dcache_cacop_wait_cnt   <= 32'b0;
        perf_dcache_refill_wait_cnt  <= 32'b0;
        perf_dcache_writeback_wait_cnt <= 32'b0;
        perf_dcache_replace_wait_cnt <= 32'b0;
        perf_data_req_wait_addr_ok_cnt <= 32'b0;
        perf_data_req_wait_data_ok_cnt <= 32'b0;
        perf_load_wait_addr_ok_cnt   <= 32'b0;
        perf_load_wait_data_ok_cnt   <= 32'b0;
        perf_store_wait_addr_ok_cnt  <= 32'b0;
        perf_store_wait_data_ok_cnt  <= 32'b0;
        perf_uncached_wait_addr_ok_cnt <= 32'b0;
        perf_uncached_wait_data_ok_cnt <= 32'b0;
        perf_load_use_total_cnt      <= 32'b0;
        perf_load_use_from_ex_cnt    <= 32'b0;
        perf_load_use_from_mem_waiting_data_cnt <= 32'b0;
        perf_load_use_from_mem_data_ready_cnt <= 32'b0;
        perf_load_use_from_wb_cnt    <= 32'b0;
        perf_load_use_cached_hit_cnt <= 32'b0;
        perf_load_use_cached_miss_cnt <= 32'b0;
        perf_load_use_uncached_cnt   <= 32'b0;
        perf_store_wait_total_cnt    <= 32'b0;
        perf_store_cached_hit_wait_cnt <= 32'b0;
        perf_store_cached_miss_wait_cnt <= 32'b0;
        perf_store_uncached_wait_cnt <= 32'b0;
        perf_store_blocked_by_cache_busy_cnt <= 32'b0;
        perf_store_blocked_by_writeback_cnt <= 32'b0;
        perf_load_uncached_direct_cnt <= 32'b0;
        perf_load_uncached_dmw_cnt    <= 32'b0;
        perf_load_uncached_tlb_cnt    <= 32'b0;
        perf_load_uncached_other_cnt  <= 32'b0;
        perf_load_cached_direct_cnt   <= 32'b0;
        perf_load_cached_dmw_cnt      <= 32'b0;
        perf_load_cached_tlb_cnt      <= 32'b0;
        perf_window_active            <= 1'b0;
`ifndef SYNTHESIS
        perf_rdcnt_window_active      <= 1'b0;
`endif
        perf_win_cycle_cnt            <= 32'b0;
        perf_win_commit_cnt           <= 32'b0;
        perf_win_branch_count_cnt     <= 32'b0;
        perf_win_branch_mispredict_cnt <= 32'b0;
        perf_win_fetchq_empty_cycle_cnt <= 32'b0;
        perf_win_fetchq_full_cycle_cnt <= 32'b0;
        perf_win_icache_miss_cnt      <= 32'b0;
        perf_win_dcache_load_miss_cnt <= 32'b0;
        perf_win_dcache_store_miss_cnt <= 32'b0;
        perf_win_lsu_req_total_cnt    <= 32'b0;
        perf_win_lsu_load_req_cnt     <= 32'b0;
        perf_win_lsu_store_req_cnt    <= 32'b0;
        perf_win_lsu_cached_load_req_cnt <= 32'b0;
        perf_win_lsu_uncached_load_req_cnt <= 32'b0;
        perf_win_lsu_cached_store_req_cnt <= 32'b0;
        perf_win_lsu_uncached_store_req_cnt <= 32'b0;
        perf_win_mem_wait_data_ok_cnt <= 32'b0;
        perf_win_load_wait_data_ok_cnt <= 32'b0;
        perf_win_store_wait_data_ok_cnt <= 32'b0;
        perf_win_load_use_total_cnt   <= 32'b0;
        perf_win_load_use_from_ex_cnt <= 32'b0;
        perf_win_load_use_from_mem_waiting_data_cnt <= 32'b0;
        perf_win_load_use_cached_hit_cnt <= 32'b0;
        perf_win_load_use_cached_miss_cnt <= 32'b0;
        perf_win_load_use_uncached_cnt <= 32'b0;
        perf_win_pair_total_cnt       <= 32'b0;
        perf_win_pair_dual_eligible_cnt <= 32'b0;
        perf_win_branch_cond_cnt      <= 32'b0;
        perf_win_branch_uncond_cnt    <= 32'b0;
        perf_win_branch_call_cnt      <= 32'b0;
        perf_win_branch_ret_cnt       <= 32'b0;
        perf_win_branch_jirl_cnt      <= 32'b0;
        perf_win_branch_mispredict_cond_cnt <= 32'b0;
        perf_win_branch_mispredict_uncond_cnt <= 32'b0;
        perf_win_branch_mispredict_call_cnt <= 32'b0;
        perf_win_branch_mispredict_ret_cnt <= 32'b0;
        perf_win_branch_mispredict_jirl_cnt <= 32'b0;
        perf_win_branch_direction_wrong_cnt <= 32'b0;
        perf_win_branch_target_wrong_cnt <= 32'b0;
        perf_win_branch_btb_miss_on_taken_cnt <= 32'b0;
        perf_win_branch_btb_hit_target_wrong_cnt <= 32'b0;
        perf_win_branch_ras_wrong_cnt <= 32'b0;
        perf_win_branch_slot1_or_second_word_wrong_cnt <= 32'b0;
        perf_win_btb_lookup_cnt       <= 32'b0;
        perf_win_btb_hit_cnt          <= 32'b0;
        perf_win_btb_miss_cnt         <= 32'b0;
        perf_win_bht_lookup_cnt       <= 32'b0;
        perf_win_bht_taken_pred_cnt   <= 32'b0;
        perf_win_bht_not_taken_pred_cnt <= 32'b0;
        perf_win_ras_push_cnt         <= 32'b0;
        perf_win_ras_pop_cnt          <= 32'b0;
        perf_win_ras_empty_pop_cnt    <= 32'b0;
        perf_win_ras_overflow_cnt     <= 32'b0;
        perf_win_fetchq_empty_by_icache_wait_cnt <= 32'b0;
        perf_win_fetchq_empty_by_icache_miss_cnt <= 32'b0;
        perf_win_fetchq_empty_by_branch_redirect_cnt <= 32'b0;
        perf_win_fetchq_empty_by_old_resp_drop_cnt <= 32'b0;
        perf_win_fetchq_empty_by_no_inst_req_cnt <= 32'b0;
        perf_win_fetchq_empty_by_if_cancel_or_refetch_cnt <= 32'b0;
        perf_win_fetchq_empty_by_other_cnt <= 32'b0;
        perf_win_inst_req_fire_cnt    <= 32'b0;
        perf_win_inst_addr_ok_wait_cnt <= 32'b0;
        perf_win_inst_data_ok_wait_cnt <= 32'b0;
        perf_win_icache_hit_return_cnt <= 32'b0;
        perf_win_icache_refill_wait_cycle_cnt <= 32'b0;
        perf_win_icache_old_resp_drop_cnt <= 32'b0;
        perf_win_same_line_slot1_valid_cnt <= 32'b0;
        perf_win_same_line_slot1_pushed_cnt <= 32'b0;
        perf_win_same_line_slot1_blocked_by_queue_space_cnt <= 32'b0;
        perf_win_same_line_slot1_blocked_by_pred_taken_cnt <= 32'b0;
        perf_win_same_line_slot1_blocked_by_not_simple_cnt <= 32'b0;
        perf_win_same_line_slot1_blocked_by_line_cross_cnt <= 32'b0;
        perf_win_same_line_slot1_blocked_by_exception_cnt <= 32'b0;
        perf_win_resolved_branch_total_cnt <= 32'b0;
        perf_win_resolved_taken_branch_total_cnt <= 32'b0;
        perf_win_resolved_not_taken_branch_total_cnt <= 32'b0;
        perf_win_resolved_taken_btb_hit_cnt <= 32'b0;
        perf_win_resolved_taken_btb_miss_cnt <= 32'b0;
        perf_win_resolved_cond_taken_total_cnt <= 32'b0;
        perf_win_resolved_cond_taken_btb_hit_cnt <= 32'b0;
        perf_win_resolved_cond_taken_btb_miss_cnt <= 32'b0;
        perf_win_resolved_uncond_taken_total_cnt <= 32'b0;
        perf_win_resolved_uncond_taken_btb_hit_cnt <= 32'b0;
        perf_win_resolved_uncond_taken_btb_miss_cnt <= 32'b0;
        perf_win_resolved_call_taken_total_cnt <= 32'b0;
        perf_win_resolved_call_btb_hit_cnt <= 32'b0;
        perf_win_resolved_call_btb_miss_cnt <= 32'b0;
        perf_win_resolved_jirl_taken_total_cnt <= 32'b0;
        perf_win_resolved_jirl_btb_hit_cnt <= 32'b0;
        perf_win_resolved_jirl_btb_miss_cnt <= 32'b0;
        perf_win_resolved_ret_total_cnt <= 32'b0;
        perf_win_resolved_ret_ras_hit_cnt <= 32'b0;
        perf_win_resolved_ret_ras_miss_cnt <= 32'b0;
        perf_win_taken_btb_miss_pc_bit2_0_cnt <= 32'b0;
        perf_win_taken_btb_miss_pc_bit2_1_cnt <= 32'b0;
        perf_win_taken_btb_hit_pc_bit2_0_cnt <= 32'b0;
        perf_win_taken_btb_hit_pc_bit2_1_cnt <= 32'b0;
        perf_win_branch_mispredict_pc_bit2_0_cnt <= 32'b0;
        perf_win_branch_mispredict_pc_bit2_1_cnt <= 32'b0;
        perf_win_btb_update_total_cnt <= 32'b0;
        perf_win_btb_update_cond_taken_cnt <= 32'b0;
        perf_win_btb_update_cond_not_taken_cnt <= 32'b0;
        perf_win_btb_update_uncond_cnt <= 32'b0;
        perf_win_btb_update_call_cnt <= 32'b0;
        perf_win_btb_update_jirl_cnt <= 32'b0;
        perf_win_btb_update_ret_cnt <= 32'b0;
        perf_win_btb_update_pc_bit2_0_cnt <= 32'b0;
        perf_win_btb_update_pc_bit2_1_cnt <= 32'b0;
        perf_win_btb_replace_valid_entry_cnt <= 32'b0;
        perf_win_btb_replace_invalid_entry_cnt <= 32'b0;
        perf_win_btb_replace_same_tag_cnt <= 32'b0;
        perf_win_btb_replace_different_tag_cnt <= 32'b0;
        perf_win_btb_update_index_collision_cnt <= 32'b0;
        perf_win_fetchq_empty_other_after_pop_cnt <= 32'b0;
        perf_win_fetchq_empty_other_wait_first_resp_cnt <= 32'b0;
        perf_win_fetchq_empty_other_single_outstanding_gap_cnt <= 32'b0;
        perf_win_fetchq_empty_other_after_redirect_gap_cnt <= 32'b0;
        perf_win_fetchq_empty_other_no_queue_supply_cnt <= 32'b0;
        perf_win_fetchq_empty_other_id_consumes_faster_than_fetch_cnt <= 32'b0;
        perf_win_fetchq_empty_other_slot1_not_pushed_cnt <= 32'b0;
        perf_win_fetchq_empty_other_unknown_cnt <= 32'b0;
        perf_win_slot1_not_simple_branch_cnt <= 32'b0;
        perf_win_slot1_not_simple_load_cnt <= 32'b0;
        perf_win_slot1_not_simple_store_cnt <= 32'b0;
        perf_win_slot1_not_simple_csr_tlb_cnt <= 32'b0;
        perf_win_slot1_not_simple_muldiv_cnt <= 32'b0;
        perf_win_slot1_not_simple_exception_like_cnt <= 32'b0;
        perf_win_slot1_not_simple_other_cnt <= 32'b0;
        perf_io_confreg_load_cnt      <= 32'b0;
        perf_io_confreg_store_cnt     <= 32'b0;
        perf_io_timer_load_cnt        <= 32'b0;
        perf_io_timer_store_cnt       <= 32'b0;
        perf_io_uart_load_cnt         <= 32'b0;
        perf_io_uart_store_cnt        <= 32'b0;
        perf_io_other_load_cnt        <= 32'b0;
        perf_io_other_store_cnt       <= 32'b0;
        perf_io_confreg_wait_cnt      <= 32'b0;
        perf_io_timer_wait_cnt        <= 32'b0;
        perf_io_uart_wait_cnt         <= 32'b0;
        perf_io_other_wait_cnt        <= 32'b0;
        for (perf_bucket_i = 0; perf_bucket_i < 16; perf_bucket_i = perf_bucket_i + 1) begin
            perf_load_cached_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_load_uncached_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_store_cached_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_store_uncached_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_win_btb_miss_index_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_win_btb_hit_index_bucket_cnt[perf_bucket_i] <= 32'b0;
            perf_win_btb_update_index_bucket_cnt[perf_bucket_i] <= 32'b0;
        end
    end
    else begin
        perf_cycle_cnt <= perf_cycle_cnt + 32'b1;

        if (perf_commit_valid)             perf_commit_cnt              <= perf_commit_cnt + 32'b1;
        if (perf_if_wait_data)             perf_if_wait_data_cnt        <= perf_if_wait_data_cnt + 32'b1;
        if (perf_if_backpressure)          perf_if_backpressure_cnt     <= perf_if_backpressure_cnt + 32'b1;
        if (perf_id_stall_total)           perf_id_stall_total_cnt      <= perf_id_stall_total_cnt + 32'b1;
        if (perf_id_stall_load_use)        perf_id_stall_load_use_cnt   <= perf_id_stall_load_use_cnt + 32'b1;
        if (perf_id_stall_ex_forward)      perf_id_stall_ex_forward_cnt <= perf_id_stall_ex_forward_cnt + 32'b1;
        if (perf_id_stall_csr)             perf_id_stall_csr_cnt        <= perf_id_stall_csr_cnt + 32'b1;
        if (perf_id_stall_tlb)             perf_id_stall_tlb_cnt        <= perf_id_stall_tlb_cnt + 32'b1;
        if (perf_ex_wait_addr_ok)          perf_ex_wait_addr_ok_cnt     <= perf_ex_wait_addr_ok_cnt + 32'b1;
        if (perf_ex_wait_md)               perf_ex_wait_md_cnt          <= perf_ex_wait_md_cnt + 32'b1;
        if (perf_mem_wait_data_ok)         perf_mem_wait_data_ok_cnt    <= perf_mem_wait_data_ok_cnt + 32'b1;
        if (bpu_update.valid && bpu_update.is_branch) perf_branch_count_cnt <= perf_branch_count_cnt + 32'b1;
        if (es_br_flush)                   perf_branch_mispredict_cnt   <= perf_branch_mispredict_cnt + 32'b1;
        if (perf_icache_miss)              perf_icache_miss_cnt         <= perf_icache_miss_cnt + 32'b1;
        if (perf_dcache_load_miss)         perf_dcache_load_miss_cnt    <= perf_dcache_load_miss_cnt + 32'b1;
        if (perf_dcache_store_miss)        perf_dcache_store_miss_cnt   <= perf_dcache_store_miss_cnt + 32'b1;
        if (es_br_flush)                   perf_branch_flush_cnt        <= perf_branch_flush_cnt + 32'b1;
        if (wb_redirect_req)               perf_wb_redirect_cnt         <= perf_wb_redirect_cnt + 32'b1;
        if (perf_inst_req_fire)            perf_inst_req_fire_cnt       <= perf_inst_req_fire_cnt + 32'b1;
        if (perf_data_req_fire)            perf_data_req_fire_cnt       <= perf_data_req_fire_cnt + 32'b1;
        if (perf_fetchq_push != 2'b00)     perf_fetchq_push_cnt         <= perf_fetchq_push_cnt + {30'b0, perf_fetchq_push};
        if (perf_fetchq_pop)               perf_fetchq_pop_cnt          <= perf_fetchq_pop_cnt + 32'b1;
        if (perf_fetchq_full_cycle)         perf_fetchq_full_cycle_cnt   <= perf_fetchq_full_cycle_cnt + 32'b1;
        if (perf_fetchq_empty_cycle)        perf_fetchq_empty_cycle_cnt  <= perf_fetchq_empty_cycle_cnt + 32'b1;
        if (perf_fetchq_flush)              perf_fetchq_flush_cnt        <= perf_fetchq_flush_cnt + 32'b1;
        if (perf_fetchq_old_resp_drop)      perf_fetchq_old_resp_drop_cnt <= perf_fetchq_old_resp_drop_cnt + 32'b1;
        if (perf_pair_total)                perf_pair_total_cnt          <= perf_pair_total_cnt + 32'b1;
        if (perf_pair_dual_eligible)        perf_pair_dual_eligible_cnt  <= perf_pair_dual_eligible_cnt + 32'b1;
        if (perf_pair_block_by_raw)         perf_pair_block_by_raw_cnt   <= perf_pair_block_by_raw_cnt + 32'b1;
        if (perf_pair_block_by_waw)         perf_pair_block_by_waw_cnt   <= perf_pair_block_by_waw_cnt + 32'b1;
        if (perf_pair_block_by_branch)      perf_pair_block_by_branch_cnt <= perf_pair_block_by_branch_cnt + 32'b1;
        if (perf_pair_block_by_mem)         perf_pair_block_by_mem_cnt   <= perf_pair_block_by_mem_cnt + 32'b1;
        if (perf_pair_block_by_csr_tlb)     perf_pair_block_by_csr_tlb_cnt <= perf_pair_block_by_csr_tlb_cnt + 32'b1;
        if (perf_pair_block_by_muldiv)      perf_pair_block_by_muldiv_cnt <= perf_pair_block_by_muldiv_cnt + 32'b1;
        if (perf_pair_block_by_exception_like) perf_pair_block_by_exception_like_cnt <= perf_pair_block_by_exception_like_cnt + 32'b1;
        if (perf_pair_block_by_slot1_type)  perf_pair_block_by_slot1_type_cnt <= perf_pair_block_by_slot1_type_cnt + 32'b1;
        if (perf_pair_block_by_other)       perf_pair_block_by_other_cnt <= perf_pair_block_by_other_cnt + 32'b1;
        if (perf_lsu_req_total)             perf_lsu_req_total_cnt       <= perf_lsu_req_total_cnt + 32'b1;
        if (perf_lsu_load_req)              perf_lsu_load_req_cnt        <= perf_lsu_load_req_cnt + 32'b1;
        if (perf_lsu_store_req)             perf_lsu_store_req_cnt       <= perf_lsu_store_req_cnt + 32'b1;
        if (perf_lsu_cached_load_req)       perf_lsu_cached_load_req_cnt <= perf_lsu_cached_load_req_cnt + 32'b1;
        if (perf_lsu_cached_store_req)      perf_lsu_cached_store_req_cnt <= perf_lsu_cached_store_req_cnt + 32'b1;
        if (perf_lsu_uncached_load_req)     perf_lsu_uncached_load_req_cnt <= perf_lsu_uncached_load_req_cnt + 32'b1;
        if (perf_lsu_uncached_store_req)    perf_lsu_uncached_store_req_cnt <= perf_lsu_uncached_store_req_cnt + 32'b1;
        if (perf_lsu_cacop_req)             perf_lsu_cacop_req_cnt       <= perf_lsu_cacop_req_cnt + 32'b1;
        if (perf_lsu_ll_req)                perf_lsu_ll_req_cnt          <= perf_lsu_ll_req_cnt + 32'b1;
        if (perf_lsu_sc_req)                perf_lsu_sc_req_cnt          <= perf_lsu_sc_req_cnt + 32'b1;
        if (perf_dcache_load_hit_wait)      perf_dcache_load_hit_wait_cnt <= perf_dcache_load_hit_wait_cnt + 32'b1;
        if (perf_dcache_load_miss_wait)     perf_dcache_load_miss_wait_cnt <= perf_dcache_load_miss_wait_cnt + 32'b1;
        if (perf_dcache_store_hit_wait)     perf_dcache_store_hit_wait_cnt <= perf_dcache_store_hit_wait_cnt + 32'b1;
        if (perf_dcache_store_miss_wait)    perf_dcache_store_miss_wait_cnt <= perf_dcache_store_miss_wait_cnt + 32'b1;
        if (perf_dcache_uncached_load_wait) perf_dcache_uncached_load_wait_cnt <= perf_dcache_uncached_load_wait_cnt + 32'b1;
        if (perf_dcache_uncached_store_wait) perf_dcache_uncached_store_wait_cnt <= perf_dcache_uncached_store_wait_cnt + 32'b1;
        if (perf_dcache_cacop_wait)         perf_dcache_cacop_wait_cnt   <= perf_dcache_cacop_wait_cnt + 32'b1;
        if (perf_dcache_refill_wait)        perf_dcache_refill_wait_cnt  <= perf_dcache_refill_wait_cnt + 32'b1;
        if (perf_dcache_writeback_wait)     perf_dcache_writeback_wait_cnt <= perf_dcache_writeback_wait_cnt + 32'b1;
        if (perf_dcache_replace_wait)       perf_dcache_replace_wait_cnt <= perf_dcache_replace_wait_cnt + 32'b1;
        if (perf_data_req_wait_addr_ok)     perf_data_req_wait_addr_ok_cnt <= perf_data_req_wait_addr_ok_cnt + 32'b1;
        if (perf_data_req_wait_data_ok)     perf_data_req_wait_data_ok_cnt <= perf_data_req_wait_data_ok_cnt + 32'b1;
        if (perf_load_wait_addr_ok)         perf_load_wait_addr_ok_cnt   <= perf_load_wait_addr_ok_cnt + 32'b1;
        if (perf_load_wait_data_ok)         perf_load_wait_data_ok_cnt   <= perf_load_wait_data_ok_cnt + 32'b1;
        if (perf_store_wait_addr_ok)        perf_store_wait_addr_ok_cnt  <= perf_store_wait_addr_ok_cnt + 32'b1;
        if (perf_store_wait_data_ok)        perf_store_wait_data_ok_cnt  <= perf_store_wait_data_ok_cnt + 32'b1;
        if (perf_uncached_wait_addr_ok)     perf_uncached_wait_addr_ok_cnt <= perf_uncached_wait_addr_ok_cnt + 32'b1;
        if (perf_uncached_wait_data_ok)     perf_uncached_wait_data_ok_cnt <= perf_uncached_wait_data_ok_cnt + 32'b1;
        if (perf_load_use_total)            perf_load_use_total_cnt      <= perf_load_use_total_cnt + 32'b1;
        if (perf_load_use_from_ex)          perf_load_use_from_ex_cnt    <= perf_load_use_from_ex_cnt + 32'b1;
        if (perf_load_use_from_mem_waiting_data) perf_load_use_from_mem_waiting_data_cnt <= perf_load_use_from_mem_waiting_data_cnt + 32'b1;
        if (perf_load_use_from_mem_data_ready) perf_load_use_from_mem_data_ready_cnt <= perf_load_use_from_mem_data_ready_cnt + 32'b1;
        if (perf_load_use_from_wb)          perf_load_use_from_wb_cnt    <= perf_load_use_from_wb_cnt + 32'b1;
        if (perf_load_use_cached_hit)       perf_load_use_cached_hit_cnt <= perf_load_use_cached_hit_cnt + 32'b1;
        if (perf_load_use_cached_miss)      perf_load_use_cached_miss_cnt <= perf_load_use_cached_miss_cnt + 32'b1;
        if (perf_load_use_uncached)         perf_load_use_uncached_cnt   <= perf_load_use_uncached_cnt + 32'b1;
        if (perf_store_wait_total)          perf_store_wait_total_cnt    <= perf_store_wait_total_cnt + 32'b1;
        if (perf_dcache_store_hit_wait)     perf_store_cached_hit_wait_cnt <= perf_store_cached_hit_wait_cnt + 32'b1;
        if (perf_dcache_store_miss_wait)    perf_store_cached_miss_wait_cnt <= perf_store_cached_miss_wait_cnt + 32'b1;
        if (perf_dcache_uncached_store_wait) perf_store_uncached_wait_cnt <= perf_store_uncached_wait_cnt + 32'b1;
        if (perf_store_blocked_by_cache_busy) perf_store_blocked_by_cache_busy_cnt <= perf_store_blocked_by_cache_busy_cnt + 32'b1;
        if (perf_store_blocked_by_writeback) perf_store_blocked_by_writeback_cnt <= perf_store_blocked_by_writeback_cnt + 32'b1;
        if (perf_load_uncached_direct)     perf_load_uncached_direct_cnt <= perf_load_uncached_direct_cnt + 32'b1;
        if (perf_load_uncached_dmw)        perf_load_uncached_dmw_cnt    <= perf_load_uncached_dmw_cnt + 32'b1;
        if (perf_load_uncached_tlb)        perf_load_uncached_tlb_cnt    <= perf_load_uncached_tlb_cnt + 32'b1;
        if (perf_load_uncached_other)      perf_load_uncached_other_cnt  <= perf_load_uncached_other_cnt + 32'b1;
        if (perf_load_cached_direct)       perf_load_cached_direct_cnt   <= perf_load_cached_direct_cnt + 32'b1;
        if (perf_load_cached_dmw)          perf_load_cached_dmw_cnt      <= perf_load_cached_dmw_cnt + 32'b1;
        if (perf_load_cached_tlb)          perf_load_cached_tlb_cnt      <= perf_load_cached_tlb_cnt + 32'b1;
        if (perf_timer_load_req) begin
            if (perf_window_active) begin
                perf_window_active <= 1'b0;
            end
            else begin
                perf_window_active <= 1'b1;
            end
        end
`ifndef SYNTHESIS
        if (perf_rdcnt_window_mode && perf_ws_rdcntvl_valid)
            perf_rdcnt_window_active <= ~perf_rdcnt_window_active;
`endif
        if (perf_window_count_en)                         perf_win_cycle_cnt <= perf_win_cycle_cnt + 32'b1;
        if (perf_window_count_en && perf_commit_valid)    perf_win_commit_cnt <= perf_win_commit_cnt + 32'b1;
        if (perf_window_count_en && bpu_update.valid && bpu_update.is_branch) perf_win_branch_count_cnt <= perf_win_branch_count_cnt + 32'b1;
        if (perf_window_count_en && es_br_flush)          perf_win_branch_mispredict_cnt <= perf_win_branch_mispredict_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_cycle) perf_win_fetchq_empty_cycle_cnt <= perf_win_fetchq_empty_cycle_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_full_cycle) perf_win_fetchq_full_cycle_cnt <= perf_win_fetchq_full_cycle_cnt + 32'b1;
        if (perf_window_count_en && perf_icache_miss)     perf_win_icache_miss_cnt <= perf_win_icache_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_dcache_load_miss) perf_win_dcache_load_miss_cnt <= perf_win_dcache_load_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_dcache_store_miss) perf_win_dcache_store_miss_cnt <= perf_win_dcache_store_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_req_total)   perf_win_lsu_req_total_cnt <= perf_win_lsu_req_total_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_load_req)    perf_win_lsu_load_req_cnt <= perf_win_lsu_load_req_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_store_req)   perf_win_lsu_store_req_cnt <= perf_win_lsu_store_req_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_cached_load_req) perf_win_lsu_cached_load_req_cnt <= perf_win_lsu_cached_load_req_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_uncached_load_req) perf_win_lsu_uncached_load_req_cnt <= perf_win_lsu_uncached_load_req_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_cached_store_req) perf_win_lsu_cached_store_req_cnt <= perf_win_lsu_cached_store_req_cnt + 32'b1;
        if (perf_window_count_en && perf_lsu_uncached_store_req) perf_win_lsu_uncached_store_req_cnt <= perf_win_lsu_uncached_store_req_cnt + 32'b1;
        if (perf_window_count_en && perf_mem_wait_data_ok) perf_win_mem_wait_data_ok_cnt <= perf_win_mem_wait_data_ok_cnt + 32'b1;
        if (perf_window_count_en && perf_load_wait_data_ok) perf_win_load_wait_data_ok_cnt <= perf_win_load_wait_data_ok_cnt + 32'b1;
        if (perf_window_count_en && perf_store_wait_data_ok) perf_win_store_wait_data_ok_cnt <= perf_win_store_wait_data_ok_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_total)  perf_win_load_use_total_cnt <= perf_win_load_use_total_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_from_ex) perf_win_load_use_from_ex_cnt <= perf_win_load_use_from_ex_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_from_mem_waiting_data) perf_win_load_use_from_mem_waiting_data_cnt <= perf_win_load_use_from_mem_waiting_data_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_cached_hit) perf_win_load_use_cached_hit_cnt <= perf_win_load_use_cached_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_cached_miss) perf_win_load_use_cached_miss_cnt <= perf_win_load_use_cached_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_load_use_uncached) perf_win_load_use_uncached_cnt <= perf_win_load_use_uncached_cnt + 32'b1;
        if (perf_window_count_en && perf_pair_total)      perf_win_pair_total_cnt <= perf_win_pair_total_cnt + 32'b1;
        if (perf_window_count_en && perf_pair_dual_eligible) perf_win_pair_dual_eligible_cnt <= perf_win_pair_dual_eligible_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_cond)     perf_win_branch_cond_cnt <= perf_win_branch_cond_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_uncond)   perf_win_branch_uncond_cnt <= perf_win_branch_uncond_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_call)     perf_win_branch_call_cnt <= perf_win_branch_call_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_ret)      perf_win_branch_ret_cnt <= perf_win_branch_ret_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_jirl)     perf_win_branch_jirl_cnt <= perf_win_branch_jirl_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_cond) perf_win_branch_mispredict_cond_cnt <= perf_win_branch_mispredict_cond_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_uncond) perf_win_branch_mispredict_uncond_cnt <= perf_win_branch_mispredict_uncond_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_call) perf_win_branch_mispredict_call_cnt <= perf_win_branch_mispredict_call_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_ret) perf_win_branch_mispredict_ret_cnt <= perf_win_branch_mispredict_ret_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_jirl) perf_win_branch_mispredict_jirl_cnt <= perf_win_branch_mispredict_jirl_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_direction_wrong) perf_win_branch_direction_wrong_cnt <= perf_win_branch_direction_wrong_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_target_wrong) perf_win_branch_target_wrong_cnt <= perf_win_branch_target_wrong_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_btb_miss_on_taken) perf_win_branch_btb_miss_on_taken_cnt <= perf_win_branch_btb_miss_on_taken_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_btb_hit_target_wrong) perf_win_branch_btb_hit_target_wrong_cnt <= perf_win_branch_btb_hit_target_wrong_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_ras_wrong) perf_win_branch_ras_wrong_cnt <= perf_win_branch_ras_wrong_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_slot1_or_second_word_wrong) perf_win_branch_slot1_or_second_word_wrong_cnt <= perf_win_branch_slot1_or_second_word_wrong_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_lookup)      perf_win_btb_lookup_cnt <= perf_win_btb_lookup_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_hit)         perf_win_btb_hit_cnt <= perf_win_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_miss)        perf_win_btb_miss_cnt <= perf_win_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_bht_lookup)      perf_win_bht_lookup_cnt <= perf_win_bht_lookup_cnt + 32'b1;
        if (perf_window_count_en && perf_bht_taken_pred)  perf_win_bht_taken_pred_cnt <= perf_win_bht_taken_pred_cnt + 32'b1;
        if (perf_window_count_en && perf_bht_not_taken_pred) perf_win_bht_not_taken_pred_cnt <= perf_win_bht_not_taken_pred_cnt + 32'b1;
        if (perf_window_count_en && perf_ras_push)        perf_win_ras_push_cnt <= perf_win_ras_push_cnt + 32'b1;
        if (perf_window_count_en && perf_ras_pop)         perf_win_ras_pop_cnt <= perf_win_ras_pop_cnt + 32'b1;
        if (perf_window_count_en && perf_ras_empty_pop)   perf_win_ras_empty_pop_cnt <= perf_win_ras_empty_pop_cnt + 32'b1;
        if (perf_window_count_en && perf_ras_overflow)    perf_win_ras_overflow_cnt <= perf_win_ras_overflow_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_icache_wait)      perf_win_fetchq_empty_by_icache_wait_cnt <= perf_win_fetchq_empty_by_icache_wait_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_icache_miss)      perf_win_fetchq_empty_by_icache_miss_cnt <= perf_win_fetchq_empty_by_icache_miss_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_branch)           perf_win_fetchq_empty_by_branch_redirect_cnt <= perf_win_fetchq_empty_by_branch_redirect_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_old_resp)         perf_win_fetchq_empty_by_old_resp_drop_cnt <= perf_win_fetchq_empty_by_old_resp_drop_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_no_req)           perf_win_fetchq_empty_by_no_inst_req_cnt <= perf_win_fetchq_empty_by_no_inst_req_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_cancel)           perf_win_fetchq_empty_by_if_cancel_or_refetch_cnt <= perf_win_fetchq_empty_by_if_cancel_or_refetch_cnt + 32'b1;
        if (perf_win_fetchq_empty_class_other)            perf_win_fetchq_empty_by_other_cnt <= perf_win_fetchq_empty_by_other_cnt + 32'b1;
        if (perf_window_count_en && perf_inst_req_fire)   perf_win_inst_req_fire_cnt <= perf_win_inst_req_fire_cnt + 32'b1;
        if (perf_window_count_en && perf_inst_addr_ok_wait) perf_win_inst_addr_ok_wait_cnt <= perf_win_inst_addr_ok_wait_cnt + 32'b1;
        if (perf_window_count_en && perf_inst_data_ok_wait) perf_win_inst_data_ok_wait_cnt <= perf_win_inst_data_ok_wait_cnt + 32'b1;
        if (perf_window_count_en && perf_inst_data_ok_valid && !perf_icache_refill_wait) perf_win_icache_hit_return_cnt <= perf_win_icache_hit_return_cnt + 32'b1;
        if (perf_window_count_en && perf_icache_refill_wait) perf_win_icache_refill_wait_cycle_cnt <= perf_win_icache_refill_wait_cycle_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_old_resp_drop) perf_win_icache_old_resp_drop_cnt <= perf_win_icache_old_resp_drop_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_valid) perf_win_same_line_slot1_valid_cnt <= perf_win_same_line_slot1_valid_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_pushed) perf_win_same_line_slot1_pushed_cnt <= perf_win_same_line_slot1_pushed_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_blocked_by_queue_space) perf_win_same_line_slot1_blocked_by_queue_space_cnt <= perf_win_same_line_slot1_blocked_by_queue_space_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_blocked_by_pred_taken) perf_win_same_line_slot1_blocked_by_pred_taken_cnt <= perf_win_same_line_slot1_blocked_by_pred_taken_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_blocked_by_not_simple) perf_win_same_line_slot1_blocked_by_not_simple_cnt <= perf_win_same_line_slot1_blocked_by_not_simple_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_blocked_by_line_cross) perf_win_same_line_slot1_blocked_by_line_cross_cnt <= perf_win_same_line_slot1_blocked_by_line_cross_cnt + 32'b1;
        if (perf_window_count_en && perf_same_line_slot1_blocked_by_exception) perf_win_same_line_slot1_blocked_by_exception_cnt <= perf_win_same_line_slot1_blocked_by_exception_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_branch_total) perf_win_resolved_branch_total_cnt <= perf_win_resolved_branch_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_taken_branch_total) perf_win_resolved_taken_branch_total_cnt <= perf_win_resolved_taken_branch_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_not_taken_branch_total) perf_win_resolved_not_taken_branch_total_cnt <= perf_win_resolved_not_taken_branch_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_taken_btb_hit) perf_win_resolved_taken_btb_hit_cnt <= perf_win_resolved_taken_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_taken_btb_miss) perf_win_resolved_taken_btb_miss_cnt <= perf_win_resolved_taken_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_cond_taken_total) perf_win_resolved_cond_taken_total_cnt <= perf_win_resolved_cond_taken_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_cond_taken_btb_hit) perf_win_resolved_cond_taken_btb_hit_cnt <= perf_win_resolved_cond_taken_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_cond_taken_btb_miss) perf_win_resolved_cond_taken_btb_miss_cnt <= perf_win_resolved_cond_taken_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_uncond_taken_total) perf_win_resolved_uncond_taken_total_cnt <= perf_win_resolved_uncond_taken_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_uncond_taken_btb_hit) perf_win_resolved_uncond_taken_btb_hit_cnt <= perf_win_resolved_uncond_taken_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_uncond_taken_btb_miss) perf_win_resolved_uncond_taken_btb_miss_cnt <= perf_win_resolved_uncond_taken_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_call_taken_total) perf_win_resolved_call_taken_total_cnt <= perf_win_resolved_call_taken_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_call_btb_hit) perf_win_resolved_call_btb_hit_cnt <= perf_win_resolved_call_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_call_btb_miss) perf_win_resolved_call_btb_miss_cnt <= perf_win_resolved_call_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_jirl_taken_total) perf_win_resolved_jirl_taken_total_cnt <= perf_win_resolved_jirl_taken_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_jirl_btb_hit) perf_win_resolved_jirl_btb_hit_cnt <= perf_win_resolved_jirl_btb_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_jirl_btb_miss) perf_win_resolved_jirl_btb_miss_cnt <= perf_win_resolved_jirl_btb_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_ret_total) perf_win_resolved_ret_total_cnt <= perf_win_resolved_ret_total_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_ret_ras_hit) perf_win_resolved_ret_ras_hit_cnt <= perf_win_resolved_ret_ras_hit_cnt + 32'b1;
        if (perf_window_count_en && perf_resolved_ret_ras_miss) perf_win_resolved_ret_ras_miss_cnt <= perf_win_resolved_ret_ras_miss_cnt + 32'b1;
        if (perf_window_count_en && perf_taken_btb_miss_pc_bit2_0) perf_win_taken_btb_miss_pc_bit2_0_cnt <= perf_win_taken_btb_miss_pc_bit2_0_cnt + 32'b1;
        if (perf_window_count_en && perf_taken_btb_miss_pc_bit2_1) perf_win_taken_btb_miss_pc_bit2_1_cnt <= perf_win_taken_btb_miss_pc_bit2_1_cnt + 32'b1;
        if (perf_window_count_en && perf_taken_btb_hit_pc_bit2_0) perf_win_taken_btb_hit_pc_bit2_0_cnt <= perf_win_taken_btb_hit_pc_bit2_0_cnt + 32'b1;
        if (perf_window_count_en && perf_taken_btb_hit_pc_bit2_1) perf_win_taken_btb_hit_pc_bit2_1_cnt <= perf_win_taken_btb_hit_pc_bit2_1_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_pc_bit2_0) perf_win_branch_mispredict_pc_bit2_0_cnt <= perf_win_branch_mispredict_pc_bit2_0_cnt + 32'b1;
        if (perf_window_count_en && perf_branch_mispredict_pc_bit2_1) perf_win_branch_mispredict_pc_bit2_1_cnt <= perf_win_branch_mispredict_pc_bit2_1_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_total) perf_win_btb_update_total_cnt <= perf_win_btb_update_total_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_cond_taken) perf_win_btb_update_cond_taken_cnt <= perf_win_btb_update_cond_taken_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_cond_not_taken) perf_win_btb_update_cond_not_taken_cnt <= perf_win_btb_update_cond_not_taken_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_uncond) perf_win_btb_update_uncond_cnt <= perf_win_btb_update_uncond_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_call) perf_win_btb_update_call_cnt <= perf_win_btb_update_call_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_jirl) perf_win_btb_update_jirl_cnt <= perf_win_btb_update_jirl_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_ret) perf_win_btb_update_ret_cnt <= perf_win_btb_update_ret_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_pc_bit2_0) perf_win_btb_update_pc_bit2_0_cnt <= perf_win_btb_update_pc_bit2_0_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_pc_bit2_1) perf_win_btb_update_pc_bit2_1_cnt <= perf_win_btb_update_pc_bit2_1_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_replace_valid_entry) perf_win_btb_replace_valid_entry_cnt <= perf_win_btb_replace_valid_entry_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_replace_invalid_entry) perf_win_btb_replace_invalid_entry_cnt <= perf_win_btb_replace_invalid_entry_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_replace_same_tag) perf_win_btb_replace_same_tag_cnt <= perf_win_btb_replace_same_tag_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_replace_different_tag) perf_win_btb_replace_different_tag_cnt <= perf_win_btb_replace_different_tag_cnt + 32'b1;
        if (perf_window_count_en && perf_btb_update_index_collision) perf_win_btb_update_index_collision_cnt <= perf_win_btb_update_index_collision_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_after_pop) perf_win_fetchq_empty_other_after_pop_cnt <= perf_win_fetchq_empty_other_after_pop_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_wait_first_resp) perf_win_fetchq_empty_other_wait_first_resp_cnt <= perf_win_fetchq_empty_other_wait_first_resp_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_single_outstanding_gap) perf_win_fetchq_empty_other_single_outstanding_gap_cnt <= perf_win_fetchq_empty_other_single_outstanding_gap_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_after_redirect_gap) perf_win_fetchq_empty_other_after_redirect_gap_cnt <= perf_win_fetchq_empty_other_after_redirect_gap_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_no_queue_supply) perf_win_fetchq_empty_other_no_queue_supply_cnt <= perf_win_fetchq_empty_other_no_queue_supply_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_id_consumes_faster_than_fetch) perf_win_fetchq_empty_other_id_consumes_faster_than_fetch_cnt <= perf_win_fetchq_empty_other_id_consumes_faster_than_fetch_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_slot1_not_pushed) perf_win_fetchq_empty_other_slot1_not_pushed_cnt <= perf_win_fetchq_empty_other_slot1_not_pushed_cnt + 32'b1;
        if (perf_window_count_en && perf_fetchq_empty_other_unknown) perf_win_fetchq_empty_other_unknown_cnt <= perf_win_fetchq_empty_other_unknown_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_branch) perf_win_slot1_not_simple_branch_cnt <= perf_win_slot1_not_simple_branch_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_load) perf_win_slot1_not_simple_load_cnt <= perf_win_slot1_not_simple_load_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_store) perf_win_slot1_not_simple_store_cnt <= perf_win_slot1_not_simple_store_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_csr_tlb) perf_win_slot1_not_simple_csr_tlb_cnt <= perf_win_slot1_not_simple_csr_tlb_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_muldiv) perf_win_slot1_not_simple_muldiv_cnt <= perf_win_slot1_not_simple_muldiv_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_exception_like) perf_win_slot1_not_simple_exception_like_cnt <= perf_win_slot1_not_simple_exception_like_cnt + 32'b1;
        if (perf_window_count_en && perf_slot1_not_simple_other) perf_win_slot1_not_simple_other_cnt <= perf_win_slot1_not_simple_other_cnt + 32'b1;
        if (perf_io_confreg_load_req)    perf_io_confreg_load_cnt <= perf_io_confreg_load_cnt + 32'b1;
        if (perf_io_confreg_store_req)   perf_io_confreg_store_cnt <= perf_io_confreg_store_cnt + 32'b1;
        if (perf_io_timer_load_req)      perf_io_timer_load_cnt <= perf_io_timer_load_cnt + 32'b1;
        if (perf_io_timer_store_req)     perf_io_timer_store_cnt <= perf_io_timer_store_cnt + 32'b1;
        if (perf_io_uart_load_req)       perf_io_uart_load_cnt <= perf_io_uart_load_cnt + 32'b1;
        if (perf_io_uart_store_req)      perf_io_uart_store_cnt <= perf_io_uart_store_cnt + 32'b1;
        if (perf_io_other_load_req)      perf_io_other_load_cnt <= perf_io_other_load_cnt + 32'b1;
        if (perf_io_other_store_req)     perf_io_other_store_cnt <= perf_io_other_store_cnt + 32'b1;
        if (perf_io_confreg_wait)        perf_io_confreg_wait_cnt <= perf_io_confreg_wait_cnt + 32'b1;
        if (perf_io_timer_wait)          perf_io_timer_wait_cnt <= perf_io_timer_wait_cnt + 32'b1;
        if (perf_io_uart_wait)           perf_io_uart_wait_cnt <= perf_io_uart_wait_cnt + 32'b1;
        if (perf_io_other_wait)          perf_io_other_wait_cnt <= perf_io_other_wait_cnt + 32'b1;
        for (perf_bucket_i = 0; perf_bucket_i < 16; perf_bucket_i = perf_bucket_i + 1) begin
            if (perf_load_cached_bucket[perf_bucket_i]) begin
                perf_load_cached_bucket_cnt[perf_bucket_i] <= perf_load_cached_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_load_uncached_bucket[perf_bucket_i]) begin
                perf_load_uncached_bucket_cnt[perf_bucket_i] <= perf_load_uncached_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_store_cached_bucket[perf_bucket_i]) begin
                perf_store_cached_bucket_cnt[perf_bucket_i] <= perf_store_cached_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_store_uncached_bucket[perf_bucket_i]) begin
                perf_store_uncached_bucket_cnt[perf_bucket_i] <= perf_store_uncached_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_window_count_en && perf_btb_miss_index_bucket[perf_bucket_i]) begin
                perf_win_btb_miss_index_bucket_cnt[perf_bucket_i] <= perf_win_btb_miss_index_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_window_count_en && perf_btb_hit_index_bucket[perf_bucket_i]) begin
                perf_win_btb_hit_index_bucket_cnt[perf_bucket_i] <= perf_win_btb_hit_index_bucket_cnt[perf_bucket_i] + 32'b1;
            end
            if (perf_window_count_en && perf_btb_update_index_bucket[perf_bucket_i]) begin
                perf_win_btb_update_index_bucket_cnt[perf_bucket_i] <= perf_win_btb_update_index_bucket_cnt[perf_bucket_i] + 32'b1;
            end
        end
    end
end

// perf_debug_bus按32位切片从低到高排列：
// [ 31:  0] cycle，[63:32] commit，后续依次为IF/ID/EX/MEM/branch/cache/flush/请求/Fetch Queue/pair事件。
assign perf_debug_bus = {
    perf_store_blocked_by_writeback_cnt,
    perf_store_blocked_by_cache_busy_cnt,
    perf_store_uncached_wait_cnt,
    perf_store_cached_miss_wait_cnt,
    perf_store_cached_hit_wait_cnt,
    perf_store_wait_total_cnt,
    perf_load_use_uncached_cnt,
    perf_load_use_cached_miss_cnt,
    perf_load_use_cached_hit_cnt,
    perf_load_use_from_wb_cnt,
    perf_load_use_from_mem_data_ready_cnt,
    perf_load_use_from_mem_waiting_data_cnt,
    perf_load_use_from_ex_cnt,
    perf_load_use_total_cnt,
    perf_uncached_wait_data_ok_cnt,
    perf_uncached_wait_addr_ok_cnt,
    perf_store_wait_data_ok_cnt,
    perf_store_wait_addr_ok_cnt,
    perf_load_wait_data_ok_cnt,
    perf_load_wait_addr_ok_cnt,
    perf_data_req_wait_data_ok_cnt,
    perf_data_req_wait_addr_ok_cnt,
    perf_dcache_replace_wait_cnt,
    perf_dcache_writeback_wait_cnt,
    perf_dcache_refill_wait_cnt,
    perf_dcache_cacop_wait_cnt,
    perf_dcache_uncached_store_wait_cnt,
    perf_dcache_uncached_load_wait_cnt,
    perf_dcache_store_miss_wait_cnt,
    perf_dcache_store_hit_wait_cnt,
    perf_dcache_load_miss_wait_cnt,
    perf_dcache_load_hit_wait_cnt,
    perf_lsu_sc_req_cnt,
    perf_lsu_ll_req_cnt,
    perf_lsu_cacop_req_cnt,
    perf_lsu_uncached_store_req_cnt,
    perf_lsu_uncached_load_req_cnt,
    perf_lsu_cached_store_req_cnt,
    perf_lsu_cached_load_req_cnt,
    perf_lsu_store_req_cnt,
    perf_lsu_load_req_cnt,
    perf_lsu_req_total_cnt,
    perf_pair_block_by_other_cnt,
    perf_pair_block_by_slot1_type_cnt,
    perf_pair_block_by_exception_like_cnt,
    perf_pair_block_by_muldiv_cnt,
    perf_pair_block_by_csr_tlb_cnt,
    perf_pair_block_by_mem_cnt,
    perf_pair_block_by_branch_cnt,
    perf_pair_block_by_waw_cnt,
    perf_pair_block_by_raw_cnt,
    perf_pair_dual_eligible_cnt,
    perf_pair_total_cnt,
    perf_fetchq_old_resp_drop_cnt,
    perf_fetchq_flush_cnt,
    perf_fetchq_empty_cycle_cnt,
    perf_fetchq_full_cycle_cnt,
    perf_fetchq_pop_cnt,
    perf_fetchq_push_cnt,
    perf_data_req_fire_cnt,
    perf_inst_req_fire_cnt,
    perf_wb_redirect_cnt,
    perf_branch_flush_cnt,
    perf_dcache_store_miss_cnt,
    perf_dcache_load_miss_cnt,
    perf_icache_miss_cnt,
    perf_branch_mispredict_cnt,
    perf_branch_count_cnt,
    perf_mem_wait_data_ok_cnt,
    perf_ex_wait_md_cnt,
    perf_ex_wait_addr_ok_cnt,
    perf_id_stall_tlb_cnt,
    perf_id_stall_csr_cnt,
    perf_id_stall_ex_forward_cnt,
    perf_id_stall_load_use_cnt,
    perf_id_stall_total_cnt,
    perf_if_backpressure_cnt,
    perf_if_wait_data_cnt,
    perf_commit_cnt,
    perf_cycle_cnt
};

`ifndef SYNTHESIS
reg perf_dump_enabled;
initial begin
    perf_dump_enabled = $test$plusargs("MYCPU_DUMP_PERF");
    perf_rdcnt_window_mode = $test$plusargs("MYCPU_PERF_RDCNT_WINDOW");
end

// M3只做仿真归因，不进入综合。延迟从EX请求被接受算到MEM看到data_ok。
reg [31:0] perf_m3_cached_load_hit_wait_cnt;
reg [31:0] perf_m3_cached_load_miss_wait_cnt;
reg [31:0] perf_m3_uncached_load_wait_cnt;
reg [31:0] perf_m3_refill_wait_cnt;
reg [31:0] perf_m3_addr_ok_wait_cnt;
reg [31:0] perf_m3_data_ok_wait_cnt;
reg [31:0] perf_m3_memory_wait_cycle_cnt;
reg [31:0] perf_m3_complete_backpressure_cnt;
reg [31:0] perf_m3_load_use_ex_cnt;
reg [31:0] perf_m3_load_use_mem_wait_cnt;
reg [31:0] perf_m3_load_use_mem_ready_cnt;
reg [31:0] perf_m3_load_use_wb_cnt;
reg [31:0] perf_m3_store_wait_cnt;
reg [31:0] perf_m3_cacop_wait_cnt;
reg [31:0] perf_m3_tlb_wait_cnt;
reg [31:0] perf_m3_handshake_bubble_savable_cnt;
reg [31:0] perf_m3_store_wait_actionable_cnt;
reg [31:0] perf_m3_latency_1_cnt;
reg [31:0] perf_m3_latency_2_cnt;
reg [31:0] perf_m3_latency_3_cnt;
reg [31:0] perf_m3_latency_4_7_cnt;
reg [31:0] perf_m3_latency_8_15_cnt;
reg [31:0] perf_m3_latency_16_31_cnt;
reg [31:0] perf_m3_latency_32_plus_cnt;
reg [31:0] perf_m3_latency_complete_cnt;
reg [63:0] perf_m3_latency_sum_cnt;
reg [31:0] perf_m3_cached_load_complete_cnt;
reg [63:0] perf_m3_cached_load_latency_sum_cnt;
reg [31:0] perf_m3_uncached_load_complete_cnt;
reg [63:0] perf_m3_uncached_load_latency_sum_cnt;
reg        perf_m3_req_active;
reg        perf_m3_req_is_load;
reg        perf_m3_req_is_cached;
reg [31:0] perf_m3_req_age;
wire [32:0] perf_m3_completed_latency = {1'b0, perf_m3_req_age} + 33'd1;

always @(posedge clk) begin
    if (reset) begin
        perf_m3_cached_load_hit_wait_cnt <= 0;
        perf_m3_cached_load_miss_wait_cnt <= 0;
        perf_m3_uncached_load_wait_cnt <= 0;
        perf_m3_refill_wait_cnt <= 0;
        perf_m3_addr_ok_wait_cnt <= 0;
        perf_m3_data_ok_wait_cnt <= 0;
        perf_m3_memory_wait_cycle_cnt <= 0;
        perf_m3_complete_backpressure_cnt <= 0;
        perf_m3_load_use_ex_cnt <= 0;
        perf_m3_load_use_mem_wait_cnt <= 0;
        perf_m3_load_use_mem_ready_cnt <= 0;
        perf_m3_load_use_wb_cnt <= 0;
        perf_m3_store_wait_cnt <= 0;
        perf_m3_cacop_wait_cnt <= 0;
        perf_m3_tlb_wait_cnt <= 0;
        perf_m3_handshake_bubble_savable_cnt <= 0;
        perf_m3_store_wait_actionable_cnt <= 0;
        perf_m3_latency_1_cnt <= 0;
        perf_m3_latency_2_cnt <= 0;
        perf_m3_latency_3_cnt <= 0;
        perf_m3_latency_4_7_cnt <= 0;
        perf_m3_latency_8_15_cnt <= 0;
        perf_m3_latency_16_31_cnt <= 0;
        perf_m3_latency_32_plus_cnt <= 0;
        perf_m3_latency_complete_cnt <= 0;
        perf_m3_latency_sum_cnt <= 0;
        perf_m3_cached_load_complete_cnt <= 0;
        perf_m3_cached_load_latency_sum_cnt <= 0;
        perf_m3_uncached_load_complete_cnt <= 0;
        perf_m3_uncached_load_latency_sum_cnt <= 0;
        perf_m3_req_active <= 1'b0;
        perf_m3_req_is_load <= 1'b0;
        perf_m3_req_is_cached <= 1'b0;
        perf_m3_req_age <= 0;
    end else begin
        if (perf_window_count_en) begin
            if (perf_dcache_load_hit_wait) perf_m3_cached_load_hit_wait_cnt <= perf_m3_cached_load_hit_wait_cnt + 1;
            if (perf_dcache_load_miss_wait) perf_m3_cached_load_miss_wait_cnt <= perf_m3_cached_load_miss_wait_cnt + 1;
            if (perf_dcache_uncached_load_wait) perf_m3_uncached_load_wait_cnt <= perf_m3_uncached_load_wait_cnt + 1;
            if (perf_dcache_refill_wait) perf_m3_refill_wait_cnt <= perf_m3_refill_wait_cnt + 1;
            if (perf_data_req_wait_addr_ok) perf_m3_addr_ok_wait_cnt <= perf_m3_addr_ok_wait_cnt + 1;
            if (perf_data_req_wait_data_ok) perf_m3_data_ok_wait_cnt <= perf_m3_data_ok_wait_cnt + 1;
            if (perf_ex_wait_addr_ok || perf_mem_wait_data_ok)
                perf_m3_memory_wait_cycle_cnt <= perf_m3_memory_wait_cycle_cnt + 1;
            if (perf_mem_complete_backpressure) perf_m3_complete_backpressure_cnt <= perf_m3_complete_backpressure_cnt + 1;
            if (perf_load_use_from_ex) perf_m3_load_use_ex_cnt <= perf_m3_load_use_ex_cnt + 1;
            if (perf_load_use_from_mem_waiting_data) perf_m3_load_use_mem_wait_cnt <= perf_m3_load_use_mem_wait_cnt + 1;
            if (perf_load_use_from_mem_data_ready) perf_m3_load_use_mem_ready_cnt <= perf_m3_load_use_mem_ready_cnt + 1;
            if (perf_load_use_from_wb) perf_m3_load_use_wb_cnt <= perf_m3_load_use_wb_cnt + 1;
            if (perf_store_wait_total) perf_m3_store_wait_cnt <= perf_m3_store_wait_cnt + 1;
            if (perf_dcache_cacop_wait) perf_m3_cacop_wait_cnt <= perf_m3_cacop_wait_cnt + 1;
            if (perf_id_stall_tlb) perf_m3_tlb_wait_cnt <= perf_m3_tlb_wait_cnt + 1;
            if (perf_ex_wait_addr_ok) perf_m3_handshake_bubble_savable_cnt <= perf_m3_handshake_bubble_savable_cnt + 1;
            if (perf_store_wait_total || perf_store_blocked_by_cache_busy)
                perf_m3_store_wait_actionable_cnt <= perf_m3_store_wait_actionable_cnt + 1;
        end

        if (perf_m3_req_active) begin
            if (data_sram_data_ok) begin
                if (perf_window_count_en) begin
                    perf_m3_latency_complete_cnt <= perf_m3_latency_complete_cnt + 1;
                    perf_m3_latency_sum_cnt <= perf_m3_latency_sum_cnt + perf_m3_completed_latency;
                    if (perf_m3_completed_latency == 1) perf_m3_latency_1_cnt <= perf_m3_latency_1_cnt + 1;
                    else if (perf_m3_completed_latency == 2) perf_m3_latency_2_cnt <= perf_m3_latency_2_cnt + 1;
                    else if (perf_m3_completed_latency == 3) perf_m3_latency_3_cnt <= perf_m3_latency_3_cnt + 1;
                    else if (perf_m3_completed_latency <= 7) perf_m3_latency_4_7_cnt <= perf_m3_latency_4_7_cnt + 1;
                    else if (perf_m3_completed_latency <= 15) perf_m3_latency_8_15_cnt <= perf_m3_latency_8_15_cnt + 1;
                    else if (perf_m3_completed_latency <= 31) perf_m3_latency_16_31_cnt <= perf_m3_latency_16_31_cnt + 1;
                    else perf_m3_latency_32_plus_cnt <= perf_m3_latency_32_plus_cnt + 1;
                    if (perf_m3_req_is_load && perf_m3_req_is_cached) begin
                        perf_m3_cached_load_complete_cnt <= perf_m3_cached_load_complete_cnt + 1;
                        perf_m3_cached_load_latency_sum_cnt <= perf_m3_cached_load_latency_sum_cnt + perf_m3_completed_latency;
                    end
                    if (perf_m3_req_is_load && !perf_m3_req_is_cached) begin
                        perf_m3_uncached_load_complete_cnt <= perf_m3_uncached_load_complete_cnt + 1;
                        perf_m3_uncached_load_latency_sum_cnt <= perf_m3_uncached_load_latency_sum_cnt + perf_m3_completed_latency;
                    end
                end
                perf_m3_req_active <= perf_window_count_en && perf_lsu_req_total;
                perf_m3_req_is_load <= perf_lsu_load_req;
                perf_m3_req_is_cached <= perf_lsu_cached_load_req || perf_lsu_cached_store_req;
                perf_m3_req_age <= 0;
            end else begin
                perf_m3_req_age <= perf_m3_req_age + 1;
            end
        end else if (perf_window_count_en && perf_lsu_req_total) begin
            perf_m3_req_active <= 1'b1;
            perf_m3_req_is_load <= perf_lsu_load_req;
            perf_m3_req_is_cached <= perf_lsu_cached_load_req || perf_lsu_cached_store_req;
            perf_m3_req_age <= 0;
        end
        if (!perf_window_count_en && !perf_rdcnt_window_active)
            perf_m3_req_active <= 1'b0;
    end
end

final begin
    if (perf_dump_enabled) begin
        $display("MYCPU_PERF_M3 cached_load_hit_wait=%0d", perf_m3_cached_load_hit_wait_cnt);
        $display("MYCPU_PERF_M3 cached_load_miss_wait=%0d", perf_m3_cached_load_miss_wait_cnt);
        $display("MYCPU_PERF_M3 uncached_load_wait=%0d", perf_m3_uncached_load_wait_cnt);
        $display("MYCPU_PERF_M3 refill_wait=%0d", perf_m3_refill_wait_cnt);
        $display("MYCPU_PERF_M3 addr_ok_wait=%0d", perf_m3_addr_ok_wait_cnt);
        $display("MYCPU_PERF_M3 data_ok_wait=%0d", perf_m3_data_ok_wait_cnt);
        $display("MYCPU_PERF_M3 memory_wait_cycle=%0d", perf_m3_memory_wait_cycle_cnt);
        $display("MYCPU_PERF_M3 memory_complete_backpressure=%0d", perf_m3_complete_backpressure_cnt);
        $display("MYCPU_PERF_M3 load_use_ex_data_not_returned=%0d", perf_m3_load_use_ex_cnt);
        $display("MYCPU_PERF_M3 load_use_mem_data_not_returned=%0d", perf_m3_load_use_mem_wait_cnt);
        $display("MYCPU_PERF_M3 load_use_mem_data_forwarded=%0d", perf_m3_load_use_mem_ready_cnt);
        $display("MYCPU_PERF_M3 load_use_wb_dependency=%0d", perf_m3_load_use_wb_cnt);
        $display("MYCPU_PERF_M3 store_wait=%0d", perf_m3_store_wait_cnt);
        $display("MYCPU_PERF_M3 cacop_wait=%0d", perf_m3_cacop_wait_cnt);
        $display("MYCPU_PERF_M3 tlb_wait=%0d", perf_m3_tlb_wait_cnt);
        $display("MYCPU_PERF_M3 load_hit_early_return_savable=%0d", perf_m3_cached_load_hit_wait_cnt);
        // MEM数据有效时现有ID前递不会产生load-use stall，因此严格可节省项为0。
        $display("MYCPU_PERF_M3 load_forward_early_savable=0");
        $display("MYCPU_PERF_M3 handshake_bubble_savable=%0d", perf_m3_handshake_bubble_savable_cnt);
        $display("MYCPU_PERF_M3 store_wait_actionable=%0d", perf_m3_store_wait_actionable_cnt);
        $display("MYCPU_PERF_M3 latency_1=%0d", perf_m3_latency_1_cnt);
        $display("MYCPU_PERF_M3 latency_2=%0d", perf_m3_latency_2_cnt);
        $display("MYCPU_PERF_M3 latency_3=%0d", perf_m3_latency_3_cnt);
        $display("MYCPU_PERF_M3 latency_4_7=%0d", perf_m3_latency_4_7_cnt);
        $display("MYCPU_PERF_M3 latency_8_15=%0d", perf_m3_latency_8_15_cnt);
        $display("MYCPU_PERF_M3 latency_16_31=%0d", perf_m3_latency_16_31_cnt);
        $display("MYCPU_PERF_M3 latency_32_plus=%0d", perf_m3_latency_32_plus_cnt);
        $display("MYCPU_PERF_M3 latency_complete=%0d", perf_m3_latency_complete_cnt);
        $display("MYCPU_PERF_M3 latency_sum=%0d", perf_m3_latency_sum_cnt);
        $display("MYCPU_PERF_M3 cached_load_complete=%0d", perf_m3_cached_load_complete_cnt);
        $display("MYCPU_PERF_M3 cached_load_latency_sum=%0d", perf_m3_cached_load_latency_sum_cnt);
        $display("MYCPU_PERF_M3 uncached_load_complete=%0d", perf_m3_uncached_load_complete_cnt);
        $display("MYCPU_PERF_M3 uncached_load_latency_sum=%0d", perf_m3_uncached_load_latency_sum_cnt);
    end
end

final begin
    if (perf_dump_enabled) begin
        $display("MYCPU_PERF_BEGIN");
        $display("MYCPU_PERF cycle=%0d", perf_cycle_cnt);
        $display("MYCPU_PERF commit=%0d", perf_commit_cnt);
        $display("MYCPU_PERF if_wait_data=%0d", perf_if_wait_data_cnt);
        $display("MYCPU_PERF if_backpressure=%0d", perf_if_backpressure_cnt);
        $display("MYCPU_PERF id_stall_total=%0d", perf_id_stall_total_cnt);
        $display("MYCPU_PERF id_stall_load_use=%0d", perf_id_stall_load_use_cnt);
        $display("MYCPU_PERF id_stall_ex_forward=%0d", perf_id_stall_ex_forward_cnt);
        $display("MYCPU_PERF id_stall_csr=%0d", perf_id_stall_csr_cnt);
        $display("MYCPU_PERF id_stall_tlb=%0d", perf_id_stall_tlb_cnt);
        $display("MYCPU_PERF ex_wait_addr_ok=%0d", perf_ex_wait_addr_ok_cnt);
        $display("MYCPU_PERF ex_wait_md=%0d", perf_ex_wait_md_cnt);
        $display("MYCPU_PERF mem_wait_data_ok=%0d", perf_mem_wait_data_ok_cnt);
        $display("MYCPU_PERF branch_count=%0d", perf_branch_count_cnt);
        $display("MYCPU_PERF branch_mispredict_count=%0d", perf_branch_mispredict_cnt);
        $display("MYCPU_PERF icache_miss=%0d", perf_icache_miss_cnt);
        $display("MYCPU_PERF dcache_load_miss=%0d", perf_dcache_load_miss_cnt);
        $display("MYCPU_PERF dcache_store_miss=%0d", perf_dcache_store_miss_cnt);
        $display("MYCPU_PERF branch_flush=%0d", perf_branch_flush_cnt);
        $display("MYCPU_PERF wb_redirect=%0d", perf_wb_redirect_cnt);
        $display("MYCPU_PERF inst_req_fire=%0d", perf_inst_req_fire_cnt);
        $display("MYCPU_PERF data_req_fire=%0d", perf_data_req_fire_cnt);
        $display("MYCPU_PERF fetchq_push=%0d", perf_fetchq_push_cnt);
        $display("MYCPU_PERF fetchq_pop=%0d", perf_fetchq_pop_cnt);
        $display("MYCPU_PERF fetchq_full_cycle=%0d", perf_fetchq_full_cycle_cnt);
        $display("MYCPU_PERF fetchq_empty_cycle=%0d", perf_fetchq_empty_cycle_cnt);
        $display("MYCPU_PERF fetchq_flush=%0d", perf_fetchq_flush_cnt);
        $display("MYCPU_PERF fetchq_old_resp_drop=%0d", perf_fetchq_old_resp_drop_cnt);
        $display("MYCPU_PERF pair_total=%0d", perf_pair_total_cnt);
        $display("MYCPU_PERF pair_dual_eligible=%0d", perf_pair_dual_eligible_cnt);
        $display("MYCPU_PERF pair_block_by_raw=%0d", perf_pair_block_by_raw_cnt);
        $display("MYCPU_PERF pair_block_by_waw=%0d", perf_pair_block_by_waw_cnt);
        $display("MYCPU_PERF pair_block_by_branch=%0d", perf_pair_block_by_branch_cnt);
        $display("MYCPU_PERF pair_block_by_mem=%0d", perf_pair_block_by_mem_cnt);
        $display("MYCPU_PERF pair_block_by_csr_tlb=%0d", perf_pair_block_by_csr_tlb_cnt);
        $display("MYCPU_PERF pair_block_by_muldiv=%0d", perf_pair_block_by_muldiv_cnt);
        $display("MYCPU_PERF pair_block_by_exception_like=%0d", perf_pair_block_by_exception_like_cnt);
        $display("MYCPU_PERF pair_block_by_slot1_type=%0d", perf_pair_block_by_slot1_type_cnt);
        $display("MYCPU_PERF pair_block_by_other=%0d", perf_pair_block_by_other_cnt);
        $display("MYCPU_PERF lsu_req_total=%0d", perf_lsu_req_total_cnt);
        $display("MYCPU_PERF lsu_load_req=%0d", perf_lsu_load_req_cnt);
        $display("MYCPU_PERF lsu_store_req=%0d", perf_lsu_store_req_cnt);
        $display("MYCPU_PERF lsu_cached_load_req=%0d", perf_lsu_cached_load_req_cnt);
        $display("MYCPU_PERF lsu_cached_store_req=%0d", perf_lsu_cached_store_req_cnt);
        $display("MYCPU_PERF lsu_uncached_load_req=%0d", perf_lsu_uncached_load_req_cnt);
        $display("MYCPU_PERF lsu_uncached_store_req=%0d", perf_lsu_uncached_store_req_cnt);
        $display("MYCPU_PERF lsu_cacop_req=%0d", perf_lsu_cacop_req_cnt);
        $display("MYCPU_PERF lsu_ll_req=%0d", perf_lsu_ll_req_cnt);
        $display("MYCPU_PERF lsu_sc_req=%0d", perf_lsu_sc_req_cnt);
        $display("MYCPU_PERF dcache_load_hit_wait_cycle=%0d", perf_dcache_load_hit_wait_cnt);
        $display("MYCPU_PERF dcache_load_miss_wait_cycle=%0d", perf_dcache_load_miss_wait_cnt);
        $display("MYCPU_PERF dcache_store_hit_wait_cycle=%0d", perf_dcache_store_hit_wait_cnt);
        $display("MYCPU_PERF dcache_store_miss_wait_cycle=%0d", perf_dcache_store_miss_wait_cnt);
        $display("MYCPU_PERF dcache_uncached_load_wait_cycle=%0d", perf_dcache_uncached_load_wait_cnt);
        $display("MYCPU_PERF dcache_uncached_store_wait_cycle=%0d", perf_dcache_uncached_store_wait_cnt);
        $display("MYCPU_PERF dcache_cacop_wait_cycle=%0d", perf_dcache_cacop_wait_cnt);
        $display("MYCPU_PERF dcache_refill_wait_cycle=%0d", perf_dcache_refill_wait_cnt);
        $display("MYCPU_PERF dcache_writeback_wait_cycle=%0d", perf_dcache_writeback_wait_cnt);
        $display("MYCPU_PERF dcache_replace_wait_cycle=%0d", perf_dcache_replace_wait_cnt);
        $display("MYCPU_PERF data_req_wait_addr_ok_cycle=%0d", perf_data_req_wait_addr_ok_cnt);
        $display("MYCPU_PERF data_req_wait_data_ok_cycle=%0d", perf_data_req_wait_data_ok_cnt);
        $display("MYCPU_PERF load_wait_addr_ok_cycle=%0d", perf_load_wait_addr_ok_cnt);
        $display("MYCPU_PERF load_wait_data_ok_cycle=%0d", perf_load_wait_data_ok_cnt);
        $display("MYCPU_PERF store_wait_addr_ok_cycle=%0d", perf_store_wait_addr_ok_cnt);
        $display("MYCPU_PERF store_wait_data_ok_cycle=%0d", perf_store_wait_data_ok_cnt);
        $display("MYCPU_PERF uncached_wait_addr_ok_cycle=%0d", perf_uncached_wait_addr_ok_cnt);
        $display("MYCPU_PERF uncached_wait_data_ok_cycle=%0d", perf_uncached_wait_data_ok_cnt);
        $display("MYCPU_PERF load_use_total=%0d", perf_load_use_total_cnt);
        $display("MYCPU_PERF load_use_from_ex=%0d", perf_load_use_from_ex_cnt);
        $display("MYCPU_PERF load_use_from_mem_waiting_data=%0d", perf_load_use_from_mem_waiting_data_cnt);
        $display("MYCPU_PERF load_use_from_mem_data_ready=%0d", perf_load_use_from_mem_data_ready_cnt);
        $display("MYCPU_PERF load_use_from_wb=%0d", perf_load_use_from_wb_cnt);
        $display("MYCPU_PERF load_use_cached_hit=%0d", perf_load_use_cached_hit_cnt);
        $display("MYCPU_PERF load_use_cached_miss=%0d", perf_load_use_cached_miss_cnt);
        $display("MYCPU_PERF load_use_uncached=%0d", perf_load_use_uncached_cnt);
        $display("MYCPU_PERF store_wait_total=%0d", perf_store_wait_total_cnt);
        $display("MYCPU_PERF store_cached_hit_wait=%0d", perf_store_cached_hit_wait_cnt);
        $display("MYCPU_PERF store_cached_miss_wait=%0d", perf_store_cached_miss_wait_cnt);
        $display("MYCPU_PERF store_uncached_wait=%0d", perf_store_uncached_wait_cnt);
        $display("MYCPU_PERF store_blocked_by_cache_busy=%0d", perf_store_blocked_by_cache_busy_cnt);
        $display("MYCPU_PERF store_blocked_by_writeback=%0d", perf_store_blocked_by_writeback_cnt);
        $display("MYCPU_PERF load_cached_count=%0d", perf_lsu_cached_load_req_cnt);
        $display("MYCPU_PERF load_uncached_count=%0d", perf_lsu_uncached_load_req_cnt);
        $display("MYCPU_PERF store_cached_count=%0d", perf_lsu_cached_store_req_cnt);
        $display("MYCPU_PERF store_uncached_count=%0d", perf_lsu_uncached_store_req_cnt);
        $display("MYCPU_PERF load_uncached_kseg_or_direct_count=%0d", perf_load_uncached_direct_cnt);
        $display("MYCPU_PERF load_uncached_dmw_count=%0d", perf_load_uncached_dmw_cnt);
        $display("MYCPU_PERF load_uncached_tlb_count=%0d", perf_load_uncached_tlb_cnt);
        $display("MYCPU_PERF load_uncached_other_count=%0d", perf_load_uncached_other_cnt);
        $display("MYCPU_PERF load_cached_direct_count=%0d", perf_load_cached_direct_cnt);
        $display("MYCPU_PERF load_cached_dmw_count=%0d", perf_load_cached_dmw_cnt);
        $display("MYCPU_PERF load_cached_tlb_count=%0d", perf_load_cached_tlb_cnt);
        $display("MYCPU_PERF uncached_load_addr_high_0=%0d", perf_load_uncached_bucket_cnt[0]);
        $display("MYCPU_PERF uncached_load_addr_high_1=%0d", perf_load_uncached_bucket_cnt[1]);
        $display("MYCPU_PERF uncached_load_addr_high_2=%0d", perf_load_uncached_bucket_cnt[2]);
        $display("MYCPU_PERF uncached_load_addr_high_3=%0d", perf_load_uncached_bucket_cnt[3]);
        for (perf_bucket_i = 0; perf_bucket_i < 16; perf_bucket_i = perf_bucket_i + 1) begin
            $display("MYCPU_PERF load_cached_bucket_%0d=%0d", perf_bucket_i, perf_load_cached_bucket_cnt[perf_bucket_i]);
            $display("MYCPU_PERF load_uncached_bucket_%0d=%0d", perf_bucket_i, perf_load_uncached_bucket_cnt[perf_bucket_i]);
            $display("MYCPU_PERF store_cached_bucket_%0d=%0d", perf_bucket_i, perf_store_cached_bucket_cnt[perf_bucket_i]);
            $display("MYCPU_PERF store_uncached_bucket_%0d=%0d", perf_bucket_i, perf_store_uncached_bucket_cnt[perf_bucket_i]);
        end
        $display("MYCPU_PERF win_cycle=%0d", perf_win_cycle_cnt);
        $display("MYCPU_PERF win_commit=%0d", perf_win_commit_cnt);
        $display("MYCPU_PERF win_ipc_x1000=%0d", (perf_win_cycle_cnt == 32'b0) ? 64'b0 : (({32'b0, perf_win_commit_cnt} * 64'd1000) / {32'b0, perf_win_cycle_cnt}));
        $display("MYCPU_PERF win_branch_count=%0d", perf_win_branch_count_cnt);
        $display("MYCPU_PERF win_branch_mispredict_count=%0d", perf_win_branch_mispredict_cnt);
        $display("MYCPU_PERF win_fetchq_empty_cycle=%0d", perf_win_fetchq_empty_cycle_cnt);
        $display("MYCPU_PERF win_fetchq_full_cycle=%0d", perf_win_fetchq_full_cycle_cnt);
        $display("MYCPU_PERF win_icache_miss=%0d", perf_win_icache_miss_cnt);
        $display("MYCPU_PERF win_dcache_load_miss=%0d", perf_win_dcache_load_miss_cnt);
        $display("MYCPU_PERF win_dcache_store_miss=%0d", perf_win_dcache_store_miss_cnt);
        $display("MYCPU_PERF win_lsu_req_total=%0d", perf_win_lsu_req_total_cnt);
        $display("MYCPU_PERF win_lsu_load_req=%0d", perf_win_lsu_load_req_cnt);
        $display("MYCPU_PERF win_lsu_store_req=%0d", perf_win_lsu_store_req_cnt);
        $display("MYCPU_PERF win_lsu_cached_load_req=%0d", perf_win_lsu_cached_load_req_cnt);
        $display("MYCPU_PERF win_lsu_uncached_load_req=%0d", perf_win_lsu_uncached_load_req_cnt);
        $display("MYCPU_PERF win_lsu_cached_store_req=%0d", perf_win_lsu_cached_store_req_cnt);
        $display("MYCPU_PERF win_lsu_uncached_store_req=%0d", perf_win_lsu_uncached_store_req_cnt);
        $display("MYCPU_PERF win_mem_wait_data_ok=%0d", perf_win_mem_wait_data_ok_cnt);
        $display("MYCPU_PERF win_load_wait_data_ok=%0d", perf_win_load_wait_data_ok_cnt);
        $display("MYCPU_PERF win_store_wait_data_ok=%0d", perf_win_store_wait_data_ok_cnt);
        $display("MYCPU_PERF win_load_use_total=%0d", perf_win_load_use_total_cnt);
        $display("MYCPU_PERF win_load_use_from_ex=%0d", perf_win_load_use_from_ex_cnt);
        $display("MYCPU_PERF win_load_use_from_mem_waiting_data=%0d", perf_win_load_use_from_mem_waiting_data_cnt);
        $display("MYCPU_PERF win_load_use_cached_hit=%0d", perf_win_load_use_cached_hit_cnt);
        $display("MYCPU_PERF win_load_use_cached_miss=%0d", perf_win_load_use_cached_miss_cnt);
        $display("MYCPU_PERF win_load_use_uncached=%0d", perf_win_load_use_uncached_cnt);
        $display("MYCPU_PERF win_pair_total=%0d", perf_win_pair_total_cnt);
        $display("MYCPU_PERF win_pair_dual_eligible=%0d", perf_win_pair_dual_eligible_cnt);
        $display("MYCPU_PERF win_pair_dual_eligible_rate_x1000=%0d", (perf_win_pair_total_cnt == 32'b0) ? 64'b0 : (({32'b0, perf_win_pair_dual_eligible_cnt} * 64'd1000) / {32'b0, perf_win_pair_total_cnt}));
        $display("MYCPU_PERF win_branch_cond_count=%0d", perf_win_branch_cond_cnt);
        $display("MYCPU_PERF win_branch_uncond_count=%0d", perf_win_branch_uncond_cnt);
        $display("MYCPU_PERF win_branch_call_count=%0d", perf_win_branch_call_cnt);
        $display("MYCPU_PERF win_branch_ret_count=%0d", perf_win_branch_ret_cnt);
        $display("MYCPU_PERF win_branch_jirl_count=%0d", perf_win_branch_jirl_cnt);
        $display("MYCPU_PERF win_branch_mispredict_cond=%0d", perf_win_branch_mispredict_cond_cnt);
        $display("MYCPU_PERF win_branch_mispredict_uncond=%0d", perf_win_branch_mispredict_uncond_cnt);
        $display("MYCPU_PERF win_branch_mispredict_call=%0d", perf_win_branch_mispredict_call_cnt);
        $display("MYCPU_PERF win_branch_mispredict_ret=%0d", perf_win_branch_mispredict_ret_cnt);
        $display("MYCPU_PERF win_branch_mispredict_jirl=%0d", perf_win_branch_mispredict_jirl_cnt);
        $display("MYCPU_PERF win_branch_direction_wrong=%0d", perf_win_branch_direction_wrong_cnt);
        $display("MYCPU_PERF win_branch_target_wrong=%0d", perf_win_branch_target_wrong_cnt);
        $display("MYCPU_PERF win_branch_btb_miss_on_taken=%0d", perf_win_branch_btb_miss_on_taken_cnt);
        $display("MYCPU_PERF win_branch_btb_hit_target_wrong=%0d", perf_win_branch_btb_hit_target_wrong_cnt);
        $display("MYCPU_PERF win_branch_ras_wrong=%0d", perf_win_branch_ras_wrong_cnt);
        $display("MYCPU_PERF win_branch_slot1_or_second_word_wrong=%0d", perf_win_branch_slot1_or_second_word_wrong_cnt);
        $display("MYCPU_PERF win_btb_lookup=%0d", perf_win_btb_lookup_cnt);
        $display("MYCPU_PERF win_btb_hit=%0d", perf_win_btb_hit_cnt);
        $display("MYCPU_PERF win_btb_miss=%0d", perf_win_btb_miss_cnt);
        $display("MYCPU_PERF win_btb_hit_rate_x1000=%0d", (perf_win_btb_lookup_cnt == 32'b0) ? 64'b0 : (({32'b0, perf_win_btb_hit_cnt} * 64'd1000) / {32'b0, perf_win_btb_lookup_cnt}));
        $display("MYCPU_PERF win_bht_lookup=%0d", perf_win_bht_lookup_cnt);
        $display("MYCPU_PERF win_bht_taken_pred=%0d", perf_win_bht_taken_pred_cnt);
        $display("MYCPU_PERF win_bht_not_taken_pred=%0d", perf_win_bht_not_taken_pred_cnt);
        $display("MYCPU_PERF win_ras_push=%0d", perf_win_ras_push_cnt);
        $display("MYCPU_PERF win_ras_pop=%0d", perf_win_ras_pop_cnt);
        $display("MYCPU_PERF win_ras_empty_pop=%0d", perf_win_ras_empty_pop_cnt);
        $display("MYCPU_PERF win_ras_overflow=%0d", perf_win_ras_overflow_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_icache_wait=%0d", perf_win_fetchq_empty_by_icache_wait_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_icache_miss=%0d", perf_win_fetchq_empty_by_icache_miss_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_branch_redirect=%0d", perf_win_fetchq_empty_by_branch_redirect_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_old_resp_drop=%0d", perf_win_fetchq_empty_by_old_resp_drop_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_no_inst_req=%0d", perf_win_fetchq_empty_by_no_inst_req_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_if_cancel_or_refetch=%0d", perf_win_fetchq_empty_by_if_cancel_or_refetch_cnt);
        $display("MYCPU_PERF win_fetchq_empty_by_other=%0d", perf_win_fetchq_empty_by_other_cnt);
        $display("MYCPU_PERF win_inst_req_fire=%0d", perf_win_inst_req_fire_cnt);
        $display("MYCPU_PERF win_inst_addr_ok_wait=%0d", perf_win_inst_addr_ok_wait_cnt);
        $display("MYCPU_PERF win_inst_data_ok_wait=%0d", perf_win_inst_data_ok_wait_cnt);
        $display("MYCPU_PERF win_icache_hit_return=%0d", perf_win_icache_hit_return_cnt);
        $display("MYCPU_PERF win_icache_refill_wait_cycle=%0d", perf_win_icache_refill_wait_cycle_cnt);
        $display("MYCPU_PERF win_icache_old_resp_drop=%0d", perf_win_icache_old_resp_drop_cnt);
        $display("MYCPU_PERF win_same_line_slot1_valid=%0d", perf_win_same_line_slot1_valid_cnt);
        $display("MYCPU_PERF win_same_line_slot1_pushed=%0d", perf_win_same_line_slot1_pushed_cnt);
        $display("MYCPU_PERF win_same_line_slot1_blocked_by_queue_space=%0d", perf_win_same_line_slot1_blocked_by_queue_space_cnt);
        $display("MYCPU_PERF win_same_line_slot1_blocked_by_pred_taken=%0d", perf_win_same_line_slot1_blocked_by_pred_taken_cnt);
        $display("MYCPU_PERF win_same_line_slot1_blocked_by_not_simple=%0d", perf_win_same_line_slot1_blocked_by_not_simple_cnt);
        $display("MYCPU_PERF win_same_line_slot1_blocked_by_line_cross=%0d", perf_win_same_line_slot1_blocked_by_line_cross_cnt);
        $display("MYCPU_PERF win_same_line_slot1_blocked_by_exception=%0d", perf_win_same_line_slot1_blocked_by_exception_cnt);
        $display("MYCPU_PERF win_resolved_branch_total=%0d", perf_win_resolved_branch_total_cnt);
        $display("MYCPU_PERF win_resolved_taken_branch_total=%0d", perf_win_resolved_taken_branch_total_cnt);
        $display("MYCPU_PERF win_resolved_not_taken_branch_total=%0d", perf_win_resolved_not_taken_branch_total_cnt);
        $display("MYCPU_PERF win_resolved_taken_btb_hit=%0d", perf_win_resolved_taken_btb_hit_cnt);
        $display("MYCPU_PERF win_resolved_taken_btb_miss=%0d", perf_win_resolved_taken_btb_miss_cnt);
        $display("MYCPU_PERF win_resolved_taken_btb_hit_rate_x1000=%0d", (perf_win_resolved_taken_branch_total_cnt == 32'b0) ? 64'b0 : (({32'b0, perf_win_resolved_taken_btb_hit_cnt} * 64'd1000) / {32'b0, perf_win_resolved_taken_branch_total_cnt}));
        $display("MYCPU_PERF win_resolved_cond_taken_total=%0d", perf_win_resolved_cond_taken_total_cnt);
        $display("MYCPU_PERF win_resolved_cond_taken_btb_hit=%0d", perf_win_resolved_cond_taken_btb_hit_cnt);
        $display("MYCPU_PERF win_resolved_cond_taken_btb_miss=%0d", perf_win_resolved_cond_taken_btb_miss_cnt);
        $display("MYCPU_PERF win_resolved_uncond_taken_total=%0d", perf_win_resolved_uncond_taken_total_cnt);
        $display("MYCPU_PERF win_resolved_uncond_taken_btb_hit=%0d", perf_win_resolved_uncond_taken_btb_hit_cnt);
        $display("MYCPU_PERF win_resolved_uncond_taken_btb_miss=%0d", perf_win_resolved_uncond_taken_btb_miss_cnt);
        $display("MYCPU_PERF win_resolved_call_taken_total=%0d", perf_win_resolved_call_taken_total_cnt);
        $display("MYCPU_PERF win_resolved_call_btb_hit=%0d", perf_win_resolved_call_btb_hit_cnt);
        $display("MYCPU_PERF win_resolved_call_btb_miss=%0d", perf_win_resolved_call_btb_miss_cnt);
        $display("MYCPU_PERF win_resolved_jirl_taken_total=%0d", perf_win_resolved_jirl_taken_total_cnt);
        $display("MYCPU_PERF win_resolved_jirl_btb_hit=%0d", perf_win_resolved_jirl_btb_hit_cnt);
        $display("MYCPU_PERF win_resolved_jirl_btb_miss=%0d", perf_win_resolved_jirl_btb_miss_cnt);
        $display("MYCPU_PERF win_resolved_ret_total=%0d", perf_win_resolved_ret_total_cnt);
        $display("MYCPU_PERF win_resolved_ret_ras_hit=%0d", perf_win_resolved_ret_ras_hit_cnt);
        $display("MYCPU_PERF win_resolved_ret_ras_miss=%0d", perf_win_resolved_ret_ras_miss_cnt);
        $display("MYCPU_PERF win_taken_btb_miss_pc_bit2_0=%0d", perf_win_taken_btb_miss_pc_bit2_0_cnt);
        $display("MYCPU_PERF win_taken_btb_miss_pc_bit2_1=%0d", perf_win_taken_btb_miss_pc_bit2_1_cnt);
        $display("MYCPU_PERF win_taken_btb_hit_pc_bit2_0=%0d", perf_win_taken_btb_hit_pc_bit2_0_cnt);
        $display("MYCPU_PERF win_taken_btb_hit_pc_bit2_1=%0d", perf_win_taken_btb_hit_pc_bit2_1_cnt);
        $display("MYCPU_PERF win_branch_mispredict_pc_bit2_0=%0d", perf_win_branch_mispredict_pc_bit2_0_cnt);
        $display("MYCPU_PERF win_branch_mispredict_pc_bit2_1=%0d", perf_win_branch_mispredict_pc_bit2_1_cnt);
        $display("MYCPU_PERF win_btb_update_total=%0d", perf_win_btb_update_total_cnt);
        $display("MYCPU_PERF win_btb_update_cond_taken=%0d", perf_win_btb_update_cond_taken_cnt);
        $display("MYCPU_PERF win_btb_update_cond_not_taken=%0d", perf_win_btb_update_cond_not_taken_cnt);
        $display("MYCPU_PERF win_btb_update_uncond=%0d", perf_win_btb_update_uncond_cnt);
        $display("MYCPU_PERF win_btb_update_call=%0d", perf_win_btb_update_call_cnt);
        $display("MYCPU_PERF win_btb_update_jirl=%0d", perf_win_btb_update_jirl_cnt);
        $display("MYCPU_PERF win_btb_update_ret=%0d", perf_win_btb_update_ret_cnt);
        $display("MYCPU_PERF win_btb_update_pc_bit2_0=%0d", perf_win_btb_update_pc_bit2_0_cnt);
        $display("MYCPU_PERF win_btb_update_pc_bit2_1=%0d", perf_win_btb_update_pc_bit2_1_cnt);
        $display("MYCPU_PERF win_btb_replace_valid_entry=%0d", perf_win_btb_replace_valid_entry_cnt);
        $display("MYCPU_PERF win_btb_replace_invalid_entry=%0d", perf_win_btb_replace_invalid_entry_cnt);
        $display("MYCPU_PERF win_btb_replace_same_tag=%0d", perf_win_btb_replace_same_tag_cnt);
        $display("MYCPU_PERF win_btb_replace_different_tag=%0d", perf_win_btb_replace_different_tag_cnt);
        $display("MYCPU_PERF win_btb_update_index_collision=%0d", perf_win_btb_update_index_collision_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_after_pop=%0d", perf_win_fetchq_empty_other_after_pop_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_wait_first_resp=%0d", perf_win_fetchq_empty_other_wait_first_resp_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_single_outstanding_gap=%0d", perf_win_fetchq_empty_other_single_outstanding_gap_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_after_redirect_gap=%0d", perf_win_fetchq_empty_other_after_redirect_gap_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_no_queue_supply=%0d", perf_win_fetchq_empty_other_no_queue_supply_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_id_consumes_faster_than_fetch=%0d", perf_win_fetchq_empty_other_id_consumes_faster_than_fetch_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_slot1_not_pushed=%0d", perf_win_fetchq_empty_other_slot1_not_pushed_cnt);
        $display("MYCPU_PERF win_fetchq_empty_other_unknown=%0d", perf_win_fetchq_empty_other_unknown_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_branch=%0d", perf_win_slot1_not_simple_branch_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_load=%0d", perf_win_slot1_not_simple_load_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_store=%0d", perf_win_slot1_not_simple_store_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_csr_tlb=%0d", perf_win_slot1_not_simple_csr_tlb_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_muldiv=%0d", perf_win_slot1_not_simple_muldiv_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_exception_like=%0d", perf_win_slot1_not_simple_exception_like_cnt);
        $display("MYCPU_PERF win_slot1_not_simple_other=%0d", perf_win_slot1_not_simple_other_cnt);
        for (perf_bucket_i = 0; perf_bucket_i < 16; perf_bucket_i = perf_bucket_i + 1) begin
            $display("MYCPU_PERF win_btb_miss_index_bucket_%0d=%0d", perf_bucket_i, perf_win_btb_miss_index_bucket_cnt[perf_bucket_i]);
            $display("MYCPU_PERF win_btb_hit_index_bucket_%0d=%0d", perf_bucket_i, perf_win_btb_hit_index_bucket_cnt[perf_bucket_i]);
            $display("MYCPU_PERF win_btb_update_index_bucket_%0d=%0d", perf_bucket_i, perf_win_btb_update_index_bucket_cnt[perf_bucket_i]);
        end
        $display("MYCPU_PERF io_confreg_load_count=%0d", perf_io_confreg_load_cnt);
        $display("MYCPU_PERF io_confreg_store_count=%0d", perf_io_confreg_store_cnt);
        $display("MYCPU_PERF io_timer_load_count=%0d", perf_io_timer_load_cnt);
        $display("MYCPU_PERF io_timer_store_count=%0d", perf_io_timer_store_cnt);
        $display("MYCPU_PERF io_uart_load_count=%0d", perf_io_uart_load_cnt);
        $display("MYCPU_PERF io_uart_store_count=%0d", perf_io_uart_store_cnt);
        $display("MYCPU_PERF io_other_load_count=%0d", perf_io_other_load_cnt);
        $display("MYCPU_PERF io_other_store_count=%0d", perf_io_other_store_cnt);
        $display("MYCPU_PERF io_confreg_wait_cycle=%0d", perf_io_confreg_wait_cnt);
        $display("MYCPU_PERF io_timer_wait_cycle=%0d", perf_io_timer_wait_cnt);
        $display("MYCPU_PERF io_uart_wait_cycle=%0d", perf_io_uart_wait_cnt);
        $display("MYCPU_PERF io_other_wait_cycle=%0d", perf_io_other_wait_cnt);
        $display("MYCPU_PERF_END");
    end
end
`endif
`endif

wire         ds_allowin;
wire         es_allowin;
wire         ms_allowin;
wire         ws_allowin;
wire         fs_to_ds_valid;
wire         ds_to_es_valid;
wire         es_to_ms_valid;
	wire         ms_to_ws_valid;
`ifdef MYCPU_ENABLE_PERF_COUNTER
wire         perf_if_wait_data;
wire         perf_if_backpressure;
wire         perf_inst_req_fire;
wire [ 1:0] perf_fetchq_push;
wire         perf_fetchq_pop;
wire         perf_fetchq_full_cycle;
wire         perf_fetchq_empty_cycle;
wire         perf_fetchq_flush;
wire         perf_fetchq_old_resp_drop;
wire         perf_btb_lookup;
wire         perf_btb_hit;
wire         perf_btb_miss;
wire         perf_bht_lookup;
wire         perf_bht_taken_pred;
wire         perf_bht_not_taken_pred;
wire         perf_ras_push;
wire         perf_ras_pop;
wire         perf_ras_empty_pop;
wire         perf_ras_overflow;
wire         perf_fetchq_empty_by_icache_wait;
wire         perf_fetchq_empty_by_old_resp_drop;
wire         perf_fetchq_empty_by_no_inst_req;
wire         perf_fetchq_empty_by_if_cancel_or_refetch;
wire         perf_fetchq_empty_by_other;
wire         perf_inst_addr_ok_wait;
wire         perf_inst_data_ok_wait;
wire         perf_inst_data_ok_valid;
wire         perf_same_line_slot1_valid;
wire         perf_same_line_slot1_pushed;
wire         perf_same_line_slot1_blocked_by_queue_space;
wire         perf_same_line_slot1_blocked_by_pred_taken;
wire         perf_same_line_slot1_blocked_by_not_simple;
wire         perf_same_line_slot1_blocked_by_line_cross;
wire         perf_same_line_slot1_blocked_by_exception;
wire         perf_btb_update_total;
wire         perf_btb_update_cond_taken;
wire         perf_btb_update_cond_not_taken;
wire         perf_btb_update_uncond;
wire         perf_btb_update_call;
wire         perf_btb_update_jirl;
wire         perf_btb_update_ret;
wire         perf_btb_update_pc_bit2_0;
wire         perf_btb_update_pc_bit2_1;
wire         perf_btb_replace_valid_entry;
wire         perf_btb_replace_invalid_entry;
wire         perf_btb_replace_same_tag;
wire         perf_btb_replace_different_tag;
wire         perf_btb_update_index_collision;
wire [15:0]  perf_btb_miss_index_bucket;
wire [15:0]  perf_btb_hit_index_bucket;
wire [15:0]  perf_btb_update_index_bucket;
wire         perf_fetchq_empty_other_after_pop;
wire         perf_fetchq_empty_other_wait_first_resp;
wire         perf_fetchq_empty_other_single_outstanding_gap;
wire         perf_fetchq_empty_other_after_redirect_gap;
wire         perf_fetchq_empty_other_no_queue_supply;
wire         perf_fetchq_empty_other_id_consumes_faster_than_fetch;
wire         perf_fetchq_empty_other_slot1_not_pushed;
wire         perf_fetchq_empty_other_unknown;
wire         perf_slot1_not_simple_branch;
wire         perf_slot1_not_simple_load;
wire         perf_slot1_not_simple_store;
wire         perf_slot1_not_simple_csr_tlb;
wire         perf_slot1_not_simple_muldiv;
wire         perf_slot1_not_simple_exception_like;
wire         perf_slot1_not_simple_other;
wire         perf_pair_total;
wire         perf_pair_dual_eligible;
wire         perf_pair_block_by_raw;
wire         perf_pair_block_by_waw;
wire         perf_pair_block_by_branch;
wire         perf_pair_block_by_mem;
wire         perf_pair_block_by_csr_tlb;
wire         perf_pair_block_by_muldiv;
wire         perf_pair_block_by_exception_like;
wire         perf_pair_block_by_slot1_type;
wire         perf_pair_block_by_other;
wire         perf_id_stall_total;
wire         perf_id_stall_load_use;
wire         perf_id_stall_ex_forward;
wire         perf_id_stall_csr;
wire         perf_id_stall_tlb;
wire         perf_ex_wait_addr_ok;
wire         perf_ex_wait_md;
wire         perf_mem_wait_data_ok;
wire         perf_mem_complete_backpressure;
wire         perf_commit_valid;
wire         perf_ws_rdcntvl_valid;
wire         perf_lsu_req_total;
wire         perf_lsu_load_req;
wire         perf_lsu_store_req;
wire         perf_lsu_cached_load_req;
wire         perf_lsu_cached_store_req;
wire         perf_lsu_uncached_load_req;
wire         perf_lsu_uncached_store_req;
wire         perf_lsu_cacop_req;
wire         perf_lsu_ll_req;
wire         perf_lsu_sc_req;
wire         perf_data_req_wait_addr_ok;
wire         perf_data_req_wait_data_ok;
wire         perf_load_wait_addr_ok;
wire         perf_load_wait_data_ok;
wire         perf_store_wait_addr_ok;
wire         perf_store_wait_data_ok;
wire         perf_uncached_wait_addr_ok;
wire         perf_uncached_wait_data_ok;
wire         perf_store_wait_total;
wire         perf_ms_load_cached;
wire         perf_ms_load_uncached;
wire         perf_ws_load_valid;
wire         perf_ws_load_cached;
wire         perf_ws_load_uncached;
wire         perf_load_use_total;
wire         perf_load_use_from_ex;
wire         perf_load_use_from_mem_waiting_data;
wire         perf_load_use_from_mem_data_ready;
wire         perf_load_use_from_wb;
wire         perf_load_use_cached_hit;
wire         perf_load_use_cached_miss;
wire         perf_load_use_uncached;
wire [15:0]  perf_load_cached_bucket;
wire [15:0]  perf_load_uncached_bucket;
wire [15:0]  perf_store_cached_bucket;
wire [15:0]  perf_store_uncached_bucket;
wire         perf_load_uncached_direct;
wire         perf_load_uncached_dmw;
wire         perf_load_uncached_tlb;
wire         perf_load_uncached_other;
wire         perf_load_cached_direct;
wire         perf_load_cached_dmw;
wire         perf_load_cached_tlb;
wire         perf_timer_load_req;
wire         perf_io_confreg_load_req;
wire         perf_io_confreg_store_req;
wire         perf_io_timer_load_req;
wire         perf_io_timer_store_req;
wire         perf_io_uart_load_req;
wire         perf_io_uart_store_req;
wire         perf_io_other_load_req;
wire         perf_io_other_store_req;
wire         perf_io_confreg_wait;
wire         perf_io_timer_wait;
wire         perf_io_uart_wait;
wire         perf_io_other_wait;
wire         perf_branch_cond;
wire         perf_branch_uncond;
wire         perf_branch_call;
wire         perf_branch_ret;
wire         perf_branch_jirl;
wire         perf_branch_mispredict_cond;
wire         perf_branch_mispredict_uncond;
wire         perf_branch_mispredict_call;
wire         perf_branch_mispredict_ret;
wire         perf_branch_mispredict_jirl;
wire         perf_branch_direction_wrong;
wire         perf_branch_target_wrong;
wire         perf_branch_btb_miss_on_taken;
wire         perf_branch_btb_hit_target_wrong;
wire         perf_branch_ras_wrong;
wire         perf_branch_slot1_or_second_word_wrong;
wire         perf_resolved_branch_total;
wire         perf_resolved_taken_branch_total;
wire         perf_resolved_not_taken_branch_total;
wire         perf_resolved_taken_btb_hit;
wire         perf_resolved_taken_btb_miss;
wire         perf_resolved_cond_taken_total;
wire         perf_resolved_cond_taken_btb_hit;
wire         perf_resolved_cond_taken_btb_miss;
wire         perf_resolved_uncond_taken_total;
wire         perf_resolved_uncond_taken_btb_hit;
wire         perf_resolved_uncond_taken_btb_miss;
wire         perf_resolved_call_taken_total;
wire         perf_resolved_call_btb_hit;
wire         perf_resolved_call_btb_miss;
wire         perf_resolved_jirl_taken_total;
wire         perf_resolved_jirl_btb_hit;
wire         perf_resolved_jirl_btb_miss;
wire         perf_resolved_ret_total;
wire         perf_resolved_ret_ras_hit;
wire         perf_resolved_ret_ras_miss;
wire         perf_taken_btb_miss_pc_bit2_0;
wire         perf_taken_btb_miss_pc_bit2_1;
wire         perf_taken_btb_hit_pc_bit2_0;
wire         perf_taken_btb_hit_pc_bit2_1;
wire         perf_branch_mispredict_pc_bit2_0;
wire         perf_branch_mispredict_pc_bit2_1;
`endif
	wire fs_to_ds_bus_t fs_to_ds_bus;
wire fs_to_ds_bus_t fs_to_ds_slot1_bus;
wire        fs_to_ds_slot1_valid;
wire        ds_pop_two;
`ifdef MYCPU_ENABLE_PERF_COUNTER
wire [3:0]  perf_frontend_supply_reason;
`endif
wire ds_to_es_bus_t ds_to_es_bus;
wire es_to_ms_bus_t es_to_ms_bus;
wire ms_to_ws_bus_t ms_to_ws_bus;
wire ws_to_rf_bus_t ws_to_rf_bus;
wire ws_to_rf_bus_t ws_to_rf_bus1;
wire ws_to_rf_bus_t wb_ws_to_rf_bus;
wire ws_to_rf_bus_t wb_ws_to_rf_bus1;
wire [ 4:0] rf_raddr1;
wire [31:0] rf_rdata1;
wire [ 4:0] rf_raddr2;
wire [31:0] rf_rdata2;
wire [ 4:0] rf_raddr3;
wire [31:0] rf_rdata3;
wire [ 4:0] rf_raddr4;
wire [31:0] rf_rdata4;
slot1_commit_entry_t slot1_commit_entry;
slot1_commit_status_t slot1_commit_status;
wire slot0_issue_fire;
wire slot1_replay_fire;
wire [31:0] wb_debug_wb_pc;
wire [ 3:0] wb_debug_wb_rf_we;
wire [ 4:0] wb_debug_wb_rf_wnum;
wire [31:0] wb_debug_wb_rf_wdata;
wire [31:0] wb_debug1_wb_pc;
wire        wb_debug1_wb_rf_we;
wire [ 4:0] wb_debug1_wb_rf_wnum;
wire [31:0] wb_debug1_wb_rf_wdata;
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] wb_difftest_commit_bus;
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] wb_difftest_commit1_bus;

// ============================================================================
// 双发流水包、4R2W寄存器堆和双提交连线
// ============================================================================
// slot1只携带simple ALU结果，但在EX/MEM/WB驻留期间仍是独立producer，
// ID相关性判断不能用级间handoff valid替代resident valid。
// ID级前递和数据冒险判断用的目的寄存器/结果值。
wire [ 4:0] es_to_ds_dest;
wire [ 4:0] ms_to_ds_dest;
wire [ 4:0] ws_to_ds_dest;
wire [31:0] es_to_ds_value;
wire [31:0] ms_to_ds_value;
wire [31:0] ws_to_ds_value;
wire es_slot1_rf_we;
wire [4:0] es_slot1_rf_waddr;
wire [31:0] es_slot1_rf_wdata;
wire ms_slot1_rf_we;
wire [4:0] ms_slot1_rf_waddr;
wire [31:0] ms_slot1_rf_wdata;
wire ws_slot1_rf_we = wb_ws_to_rf_bus1.rf_we;
wire [4:0] ws_slot1_rf_waddr = wb_ws_to_rf_bus1.rf_waddr;
wire [31:0] ws_slot1_rf_wdata = wb_ws_to_rf_bus1.rf_wdata;
`ifdef SIMULATION
wire        verify_commit1_valid;
wire [31:0] verify_commit1_id;
wire [15:0] verify_commit1_generation;
wire        verify_slot1_ex_kill;
wire [31:0] verify_slot1_ex_kill_id;
wire [15:0] verify_slot1_ex_kill_generation;
wire        verify_slot1_mem_kill;
wire [31:0] verify_slot1_mem_kill_id;
wire [15:0] verify_slot1_mem_kill_generation;
`endif
wire        mem_data;
wire        ms_ld_valid;

// CSR读口和EX级CSR写载荷。
wire [15:0] csr_rnum;
wire [31:0] csr_rdata;
wire        csr_we;
wire [15:0] csr_wnum;
wire [31:0] csr_wdata;
// WB级CSR精确提交写口。
wire        ws_csr_we;
wire [15:0] ws_csr_wnum;
wire [31:0] ws_csr_wdata;
wire        ws_is_cnt_inst;
wire        ws_is_csr_rstat;
wire        ws_idle_op;
wire        idle_lock;
wire [31:0] idle_entry;
// IDLE被中断唤醒后应从IDLE后一条指令恢复取指。不要在IF看到has_int时
// 直接跳ex_entry：ERA/ESTAT/CRMD等异常现场仍然要等异常载体到WB才更新。
// 只有确认CSR异常现场可以可靠前递或提前提交时，这种捷径才安全。
assign idle_entry = ws_pc + 32'h4;
`ifndef MYCPU_DISABLE_TLB_MMU
wire        ws_is_tlbfill;
wire [`TLB_IDX_W -1:0] ws_tlbfill_index;
`endif
// EX/MEM中尚未提交的TLB管理操作标记，ID用来串行化后续TLB管理指令。
`ifdef MYCPU_DISABLE_TLB_MMU
wire        es_has_tlb_op = 1'b0;
wire        ms_has_tlb_op = 1'b0;
`else
wire        es_has_tlb_op;
wire        ms_has_tlb_op;
`endif
// MEM级CSR写载荷，ID用来做CSR RAW冒险判断。
wire        ms_csr_we;
wire [15:0] ms_csr_wnum;
// WB提交级重定向请求：异常、ERTN、TLB/CSR管理指令refetch都会冲刷流水线并改PC。
wire        wb_redirect_req;
wire [31:0] wb_redirect_target;
wire        fetch_redirect_req;
wire [31:0] fetch_redirect_target;
wire        fetch_cancel_req;
wire        fetch_hold_req;
// IF专用结构化接口。core内部仍保留CSR/TLB/redirect的标量线给其他级复用，
// 这里把IF需要的一组控制/翻译/TLB线打包后送进IF，字段含义见mycpu_bus_types.svh。
wire fetch_front_ctrl_t fetch_ctrl;
wire fetch_trans_csr_t  fetch_trans_csr;
wire tlb_search_req_t   fetch_tlb_req;
wire tlb_search_resp_t  fetch_tlb_resp;
wire        ws_ex;
 (* MAX_FANOUT = "8" *) wire        es_is_ex;
wire        ms_is_ex;
wire        ertn_flush;
wire        has_int;
wire [ 5:0] ecode;
wire [ 8:0] esubcode;
wire [31:0] ws_pc;
wire [31:0] csr_redirect_target;
wire [31:0] wb_refetch_target;
wire        ws_refetch_flush;
wire [31:0] ws_badv;
wire        vaddr_ex;
wire        error_addr;
//cnt
wire[31:0] cntid;
wire[31:0] cntvl;
wire[31:0] cntvh;

assign wb_refetch_target  = ws_pc + 32'h4;
assign wb_redirect_req    = ws_ex | ertn_flush | ws_refetch_flush;
assign wb_redirect_target = ws_refetch_flush ? wb_refetch_target : csr_redirect_target;

// LLbit register for ll.w/sc.w atomic operations
wire ws_inst_ll_w;
wire ws_inst_sc_w;
wire llbctl_klo;
wire llbctl_wcllb;
reg  LLbit;
always @(posedge clk) begin
    if (reset) begin
        LLbit <= 1'b0;
    end else if (ertn_flush && !llbctl_klo) begin
        LLbit <= 1'b0;
    end else if (llbctl_wcllb) begin
        LLbit <= 1'b0;
    end else if (ws_inst_ll_w) begin
        LLbit <= 1'b1;
    end else if (ws_inst_sc_w) begin
        LLbit <= 1'b0;
    end
end


// Forward LLbit from WB to EXE: when ll.w is committing at WB this cycle,
// LLbit will be 1 next cycle. Any sc.w currently at EXE should see it as 1.
// (If wb_redirect_req is also set, EXE is being flushed, so the forwarded value is harmless.)
wire LLbit_fwd = ws_inst_ll_w || LLbit;

//tlb
// search port 0
wire [18:0] s0_vppn;
wire        s0_va_bit12;
wire [9 :0] s0_asid;
wire        s0_found;
wire [$clog2(TLBNUM)-1:0]s0_index;
wire [19:0] s0_ppn;
wire [5 :0] s0_ps;
wire [1 :0] s0_plv;
wire [1 :0] s0_mat;
wire        s0_d;
wire        s0_v;
`ifndef MYCPU_DISABLE_TLB_MMU
// search port 1
wire [18:0] s1_vppn;
wire [9 :0] s1_asid;
wire        s1_found;
wire [$clog2(TLBNUM)-1:0] s1_index;
// search port 2
wire [18:0] s2_vppn;
wire        s2_va_bit12;
wire [9 :0] s2_asid;
wire        s2_found;
wire [$clog2(TLBNUM)-1:0] s2_index;
wire [19:0] s2_ppn;
wire [5 :0] s2_ps;
wire [1 :0] s2_plv;
wire [1 :0] s2_mat;
wire        s2_d;
wire        s2_v;
wire        wb_invtlb_valid;
wire [4 :0] wb_invtlb_op;
wire [9 :0] wb_invtlb_asid;
wire [18:0] wb_invtlb_vppn;
// write port
wire        ws_is_tlbwr;
wire [$clog2(TLBNUM)-1:0] w_index;
wire        w_e;
wire [18:0] w_vppn;
wire [5 :0] w_ps  ;
wire [9 :0] w_asid;
wire        w_g;
wire [19:0] w_ppn0;
wire [1 :0] w_plv0;
wire [1 :0] w_mat0;
wire        w_d0;
wire        w_v0;
wire [19:0] w_ppn1;
wire [1 :0] w_plv1;
wire [1 :0] w_mat1;
wire        w_d1;
wire        w_v1;
wire [`TLB_IDX_W -1:0] tlbfill_commit_index;
wire        tlb_commit_we;
wire        tlb_commit_tlbwr;
wire        tlb_commit_tlbfill;
// read port
wire [$clog2(TLBNUM)-1:0] r_index;
wire        tlbrd_entry_valid;
wire [18:0] r_vppn;
wire [5 :0] r_ps;
wire [9 :0] r_asid;
wire        r_g;
wire [19:0] r_ppn0;
wire [1 :0] r_plv0;
wire [1 :0] r_mat0;
wire        r_d0;
wire        r_v0;
wire [19:0] r_ppn1;
wire [1 :0] r_plv1;
wire [1 :0] r_mat1;
wire        r_d1;
wire        r_v1;
`endif

// tlb csr
wire [31:0] csr_asid;
wire [31:0] csr_tlbehi;
wire [31:0] csr_tlbelo0;
wire [31:0] csr_tlbelo1;
wire [31:0] csr_tlbidx;
wire [31:0] csr_estate;
wire        wb_we_tlbidx;
wire        wb_we_tlbehi;
wire        wb_we_tlbelo0;
wire        wb_we_tlbelo1;
wire        wb_we_asid;
wire [31:0] wd_tlbidx;
wire [31:0] wd_tlbehi;
wire [31:0] wd_tlbelo0;
wire [31:0] wd_tlbelo1;
wire [31:0] wd_asid;

// vaddr csr
wire        crmd_da  ;
wire        crmd_pg  ;
wire [ 1:0] crmd_plv ;
wire [ 1:0] crmd_datm ;
wire [ 9:0] va_asid  ;
wire        dmw0_plv0;
wire        dmw0_plv3;
wire [ 1:0] dmw0_mat ;
wire        dmw1_plv0;
wire        dmw1_plv3;
wire [ 1:0] dmw1_mat ;
wire [ 2:0] dmw0_vseg;
wire [ 2:0] dmw0_pseg;
wire [ 2:0] dmw1_vseg;
wire [ 2:0] dmw1_pseg;

// 地址翻译状态改变后，EX要求前端从下一条重新取指
wire        addr_trans_refetch_req;
wire [31:0] addr_trans_refetch_pc;
// EX级分支重定向结果
wire        es_br_flush;
wire [31:0] es_br_target;
wire bpu_update_t bpu_update;

assign va_asid = csr_asid[9:0];
// IF前端只关心“是否改PC/丢旧取指/暂停取指”，具体原因在core内先仲裁好。
// IDLE被中断唤醒时提前解除fetch_hold，让IF早一拍取IDLE+4；中断异常仍由ID打标并在WB精确提交。
// 重定向原因说明：
//   wb_redirect_req：WB精确提交点产生的异常/ERTN/TLB-refetch，最老且会更新CSR状态，优先级最高。
//   ws_idle_op：IDLE在WB提交，要求冲掉年轻指令并把前端PC放到IDLE+4恢复点。
//   addr_trans_refetch_req：EX执行修改地址翻译状态的CSR/IBAR，旧取指可能按旧翻译得到，需从EX下一条重新取。
//   es_br_flush：EX最终确认分支预测错误或未预测跳转，冲掉按旧PC取到的年轻指令。
// 优先级按“更老的提交级事件优先于更年轻的EX级修正”排列；addr_trans_refetch_req和es_br_flush同属EX，
// 正常不会由同一条指令同时产生，保留addr_trans_refetch_req在前只是让地址翻译状态改变的refetch更保守。
assign fetch_redirect_req    = wb_redirect_req | ws_idle_op | addr_trans_refetch_req | es_br_flush;
assign fetch_redirect_target = wb_redirect_req ? wb_redirect_target
                             : ws_idle_op      ? idle_entry
                             : addr_trans_refetch_req ? addr_trans_refetch_pc
                                                       : es_br_target;
// fetch_cancel_req表示“当前前端路径已经作废”这个事件。
// IF内部会据此分别做三件事：冲掉已有IF级指令、挡住本拍旧方向请求、
// 若旧取指请求已经发出且未返回，则等待data_ok回来后丢弃。
assign fetch_cancel_req      = fetch_redirect_req;
assign fetch_hold_req        = idle_lock && !has_int;

// core内部分散产生的前端控制信号，在这里统一装成IF端口包。 TODO:用struct
assign fetch_ctrl.redirect_req    = fetch_redirect_req;
assign fetch_ctrl.redirect_target = fetch_redirect_target;
assign fetch_ctrl.cancel_req      = fetch_cancel_req;
assign fetch_ctrl.hold_req        = fetch_hold_req;

// CSR/DMW状态在core里仍以标量形式连接CSR模块；这里只整理出IF取指翻译需要的子集。
`ifdef MYCPU_DISABLE_TLB_MMU
assign fetch_trans_csr.crmd_da   = 1'b1;
assign fetch_trans_csr.crmd_pg   = 1'b0;
`else
assign fetch_trans_csr.crmd_da   = crmd_da;
assign fetch_trans_csr.crmd_pg   = crmd_pg;
`endif
assign fetch_trans_csr.crmd_plv  = crmd_plv;
assign fetch_trans_csr.asid      = va_asid;
assign fetch_trans_csr.dmw0_plv0 = dmw0_plv0;
assign fetch_trans_csr.dmw0_plv3 = dmw0_plv3;
assign fetch_trans_csr.dmw1_plv0 = dmw1_plv0;
assign fetch_trans_csr.dmw1_plv3 = dmw1_plv3;
assign fetch_trans_csr.dmw0_vseg = dmw0_vseg;
assign fetch_trans_csr.dmw0_pseg = dmw0_pseg;
assign fetch_trans_csr.dmw1_vseg = dmw1_vseg;
assign fetch_trans_csr.dmw1_pseg = dmw1_pseg;

// TLB search port 0仍是顶层标量端口；core边界负责和IF的结构化端口互相转换。
assign s0_vppn     = fetch_tlb_req.vppn;
assign s0_va_bit12 = fetch_tlb_req.va_bit12;
assign s0_asid     = fetch_tlb_req.asid;

assign fetch_tlb_resp.found = s0_found;
assign fetch_tlb_resp.ppn   = s0_ppn;
assign fetch_tlb_resp.ps    = s0_ps;
assign fetch_tlb_resp.plv   = s0_plv;
assign fetch_tlb_resp.mat   = s0_mat;
assign fetch_tlb_resp.d     = s0_d;
assign fetch_tlb_resp.v     = s0_v;

wire slot1_flush_pending = wb_redirect_req | ws_idle_op
                         | addr_trans_refetch_req | es_br_flush;

// ============================================================================
// slot1提交模式选择
// ============================================================================
// 默认走真双提交；MYCPU_USE_SERIAL_SLOT1_REPLAY仅保留旧行为作A/B对照。
`ifdef MYCPU_USE_SERIAL_SLOT1_REPLAY
slot1_commit_queue u_slot1_commit_queue(
    .clk                         (clk),
    .reset                       (reset),
    .slot1_issue_entry           (slot1_commit_entry),
    .slot0_issue_fire            (slot0_issue_fire),
    .slot1_replay_fire           (slot1_replay_fire),
    .slot1_flush_req             (slot1_flush_pending),
    .wb_ws_to_rf_bus             (wb_ws_to_rf_bus),
    .wb_debug_wb_pc              (wb_debug_wb_pc),
    .wb_debug_wb_rf_we           (wb_debug_wb_rf_we),
    .wb_debug_wb_rf_wnum         (wb_debug_wb_rf_wnum),
    .wb_debug_wb_rf_wdata        (wb_debug_wb_rf_wdata),
    .wb_difftest_commit_bus      (wb_difftest_commit_bus),
    .difftest_timer_64           ({cntvh, cntvl}),
    .slot1_commit_status         (slot1_commit_status),
    .commit_ws_to_rf_bus         (ws_to_rf_bus),
    .commit_debug_wb_pc          (debug_wb_pc),
    .commit_debug_wb_rf_we       (debug_wb_rf_we),
    .commit_debug_wb_rf_wnum     (debug_wb_rf_wnum),
    .commit_debug_wb_rf_wdata    (debug_wb_rf_wdata),
    .commit_difftest_commit_bus  (difftest_commit_bus)
);
assign ws_to_rf_bus1       = '0;
assign debug1_wb_pc        = 32'b0;
assign debug1_wb_rf_we     = 1'b0;
assign debug1_wb_rf_wnum   = 5'b0;
assign debug1_wb_rf_wdata  = 32'b0;
assign difftest_commit1_bus = '0;
`else
assign slot1_commit_status = '0;
assign ws_to_rf_bus         = wb_ws_to_rf_bus;
assign ws_to_rf_bus1        = wb_ws_to_rf_bus1;
assign debug_wb_pc          = wb_debug_wb_pc;
assign debug_wb_rf_we       = wb_debug_wb_rf_we;
assign debug_wb_rf_wnum     = wb_debug_wb_rf_wnum;
assign debug_wb_rf_wdata    = wb_debug_wb_rf_wdata;
assign debug1_wb_pc         = wb_debug1_wb_pc;
assign debug1_wb_rf_we      = wb_debug1_wb_rf_we;
assign debug1_wb_rf_wnum    = wb_debug1_wb_rf_wnum;
assign debug1_wb_rf_wdata   = wb_debug1_wb_rf_wdata;
assign difftest_commit_bus  = wb_difftest_commit_bus;
assign difftest_commit1_bus = wb_difftest_commit1_bus;
`endif

// IF级
if_stage if_stage(
    .clk            (clk            ),
    .reset          (reset          ),
    // 流水线握手
    .ds_allowin     (ds_allowin     ),
    .ds_pop_two     (ds_pop_two     ),
    // 输出到ID
    .fs_to_ds_valid (fs_to_ds_valid ),
    .fs_to_ds_bus   (fs_to_ds_bus   ),
    .fs_to_ds_slot1_valid(fs_to_ds_slot1_valid),
    .fs_to_ds_slot1_bus  (fs_to_ds_slot1_bus  ),
    // 指令SRAM/cache接口
    .inst_sram_req  (inst_sram_req  ),
    .inst_sram_addr (inst_sram_addr ),
    .inst_request_vaddr(inst_request_vaddr),
    .inst_sram_rdata(inst_sram_rdata),
    .inst_sram_rdata_next(inst_sram_rdata_next),
    .inst_sram_rdata_next_valid(inst_sram_rdata_next_valid),
    .inst_sram_addr_ok(inst_sram_addr_ok),
    .inst_sram_data_ok(inst_sram_data_ok),
    // IF前端控制、取指地址翻译上下文、TLB search port 0
	    .fetch_ctrl      (fetch_ctrl      ),
	    .fetch_trans_csr (fetch_trans_csr ),
	    .fetch_tlb_req   (fetch_tlb_req   ),
	    .fetch_tlb_resp  (fetch_tlb_resp  ),
	    .bpu_update      (bpu_update      )
`ifdef MYCPU_ENABLE_PERF_COUNTER
	        ,
		    .perf_window_count_en(perf_window_count_en),
		    .perf_frontend_supply_reason(perf_frontend_supply_reason),
		    .perf_if_wait_data   (perf_if_wait_data   ),
	    .perf_if_backpressure(perf_if_backpressure),
	    .perf_inst_req_fire  (perf_inst_req_fire  ),
	    .perf_fetchq_push    (perf_fetchq_push    ),
	    .perf_fetchq_pop     (perf_fetchq_pop     ),
	    .perf_fetchq_full_cycle(perf_fetchq_full_cycle),
	    .perf_fetchq_empty_cycle(perf_fetchq_empty_cycle),
	    .perf_fetchq_flush   (perf_fetchq_flush   ),
	    .perf_fetchq_old_resp_drop(perf_fetchq_old_resp_drop),
	    .perf_btb_lookup(perf_btb_lookup),
	    .perf_btb_hit(perf_btb_hit),
	    .perf_btb_miss(perf_btb_miss),
	    .perf_bht_lookup(perf_bht_lookup),
	    .perf_bht_taken_pred(perf_bht_taken_pred),
	    .perf_bht_not_taken_pred(perf_bht_not_taken_pred),
	    .perf_ras_push(perf_ras_push),
	    .perf_ras_pop(perf_ras_pop),
	    .perf_ras_empty_pop(perf_ras_empty_pop),
	    .perf_ras_overflow(perf_ras_overflow),
	    .perf_fetchq_empty_by_icache_wait(perf_fetchq_empty_by_icache_wait),
	    .perf_fetchq_empty_by_old_resp_drop(perf_fetchq_empty_by_old_resp_drop),
	    .perf_fetchq_empty_by_no_inst_req(perf_fetchq_empty_by_no_inst_req),
	    .perf_fetchq_empty_by_if_cancel_or_refetch(perf_fetchq_empty_by_if_cancel_or_refetch),
	    .perf_fetchq_empty_by_other(perf_fetchq_empty_by_other),
	    .perf_inst_addr_ok_wait(perf_inst_addr_ok_wait),
	    .perf_inst_data_ok_wait(perf_inst_data_ok_wait),
	    .perf_inst_data_ok_valid(perf_inst_data_ok_valid),
	    .perf_same_line_slot1_valid(perf_same_line_slot1_valid),
	    .perf_same_line_slot1_pushed(perf_same_line_slot1_pushed),
	    .perf_same_line_slot1_blocked_by_queue_space(perf_same_line_slot1_blocked_by_queue_space),
	    .perf_same_line_slot1_blocked_by_pred_taken(perf_same_line_slot1_blocked_by_pred_taken),
	    .perf_same_line_slot1_blocked_by_not_simple(perf_same_line_slot1_blocked_by_not_simple),
	    .perf_same_line_slot1_blocked_by_line_cross(perf_same_line_slot1_blocked_by_line_cross),
	    .perf_same_line_slot1_blocked_by_exception(perf_same_line_slot1_blocked_by_exception),
	    .perf_btb_update_total(perf_btb_update_total),
	    .perf_btb_update_cond_taken(perf_btb_update_cond_taken),
	    .perf_btb_update_cond_not_taken(perf_btb_update_cond_not_taken),
	    .perf_btb_update_uncond(perf_btb_update_uncond),
	    .perf_btb_update_call(perf_btb_update_call),
	    .perf_btb_update_jirl(perf_btb_update_jirl),
	    .perf_btb_update_ret(perf_btb_update_ret),
	    .perf_btb_update_pc_bit2_0(perf_btb_update_pc_bit2_0),
	    .perf_btb_update_pc_bit2_1(perf_btb_update_pc_bit2_1),
	    .perf_btb_replace_valid_entry(perf_btb_replace_valid_entry),
	    .perf_btb_replace_invalid_entry(perf_btb_replace_invalid_entry),
	    .perf_btb_replace_same_tag(perf_btb_replace_same_tag),
	    .perf_btb_replace_different_tag(perf_btb_replace_different_tag),
	    .perf_btb_update_index_collision(perf_btb_update_index_collision),
	    .perf_btb_miss_index_bucket(perf_btb_miss_index_bucket),
	    .perf_btb_hit_index_bucket(perf_btb_hit_index_bucket),
	    .perf_btb_update_index_bucket(perf_btb_update_index_bucket),
	    .perf_fetchq_empty_other_after_pop(perf_fetchq_empty_other_after_pop),
	    .perf_fetchq_empty_other_wait_first_resp(perf_fetchq_empty_other_wait_first_resp),
	    .perf_fetchq_empty_other_single_outstanding_gap(perf_fetchq_empty_other_single_outstanding_gap),
	    .perf_fetchq_empty_other_after_redirect_gap(perf_fetchq_empty_other_after_redirect_gap),
	    .perf_fetchq_empty_other_no_queue_supply(perf_fetchq_empty_other_no_queue_supply),
	    .perf_fetchq_empty_other_id_consumes_faster_than_fetch(perf_fetchq_empty_other_id_consumes_faster_than_fetch),
	    .perf_fetchq_empty_other_slot1_not_pushed(perf_fetchq_empty_other_slot1_not_pushed),
	    .perf_fetchq_empty_other_unknown(perf_fetchq_empty_other_unknown),
	    .perf_slot1_not_simple_branch(perf_slot1_not_simple_branch),
	    .perf_slot1_not_simple_load(perf_slot1_not_simple_load),
	    .perf_slot1_not_simple_store(perf_slot1_not_simple_store),
	    .perf_slot1_not_simple_csr_tlb(perf_slot1_not_simple_csr_tlb),
	    .perf_slot1_not_simple_muldiv(perf_slot1_not_simple_muldiv),
	    .perf_slot1_not_simple_exception_like(perf_slot1_not_simple_exception_like),
	    .perf_slot1_not_simple_other(perf_slot1_not_simple_other)
`endif
	    // 其他重定向/冲刷原因已经在core内合成为IF front-end control
	);
id_stage #(.TLBNUM(TLBNUM)) id_stage(
    .clk            (clk            ),
    .reset          (reset          ),
    //allowin
    .es_allowin     (es_allowin     ),
    .ds_allowin     (ds_allowin     ),
    //from fs
    .fs_to_ds_valid (fs_to_ds_valid ),
    .fs_to_ds_bus   (fs_to_ds_bus   ),
    .fs_to_ds_slot1_valid(fs_to_ds_slot1_valid),
    .fs_to_ds_slot1_bus  (fs_to_ds_slot1_bus  ),
    .ds_pop_two     (ds_pop_two     ),
    //to es
    .ds_to_es_valid (ds_to_es_valid ),
    .ds_to_es_bus   (ds_to_es_bus   ),
    // GPR读口；写口在core顶层由WB统一接入regfile
    .rf_raddr1       (rf_raddr1      ),
    .rf_rdata1       (rf_rdata1      ),
    .rf_raddr2       (rf_raddr2      ),
    .rf_rdata2       (rf_rdata2      ),
    .rf_raddr3       (rf_raddr3      ),
    .rf_rdata3       (rf_rdata3      ),
    .rf_raddr4       (rf_raddr4      ),
    .rf_rdata4       (rf_rdata4      ),
    .slot1_commit_status(slot1_commit_status),
    .slot1_commit_entry(slot1_commit_entry),
    .slot0_issue_fire (slot0_issue_fire),
    .es_to_ds_dest   (es_to_ds_dest  ),
    .ms_to_ds_dest   (ms_to_ds_dest  ),
    .ws_to_ds_dest   (ws_to_ds_dest  ),
    .es_to_ds_value  (es_to_ds_value ),
    .ms_to_ds_value  (ms_to_ds_value ),
    .ws_to_ds_value  (ws_to_ds_value ),
    .es_slot1_rf_we   (es_slot1_rf_we),
    .es_slot1_rf_waddr(es_slot1_rf_waddr),
    .es_slot1_rf_wdata(es_slot1_rf_wdata),
    .ms_slot1_rf_we   (ms_slot1_rf_we),
    .ms_slot1_rf_waddr(ms_slot1_rf_waddr),
    .ms_slot1_rf_wdata(ms_slot1_rf_wdata),
    .ws_slot1_rf_we   (ws_slot1_rf_we),
    .ws_slot1_rf_waddr(ws_slot1_rf_waddr),
    .ws_slot1_rf_wdata(ws_slot1_rf_wdata),
    .mem_data        (mem_data       ),
    .ms_ld_valid     (ms_ld_valid    ),
    //about cnt & exception
    .cntid           (cntid          ),
    .cntvl           (cntvl          ),
    .cntvh           (cntvh          ),
    .has_int         (has_int        ),
    .wb_redirect_req(wb_redirect_req),
    .ws_idle_op      (ws_idle_op     ),
    .es_is_ex        (es_is_ex       ),
    .ms_is_ex        (ms_is_ex       ),
    //about csr
    .ds_csr_num      (csr_rnum       ),
    .ds_csr_out_rdata(csr_rdata      ),
    .es_csr_we       (csr_we         ),
    .es_csr_wnum     (csr_wnum       ),
    .ms_csr_we       (ms_csr_we      ),
    .ms_csr_wnum     (ms_csr_wnum    ),
    .ws_csr_we       (ws_csr_we      ),
    .ws_csr_wnum     (ws_csr_wnum    ),
`ifndef MYCPU_DISABLE_TLB_MMU
    // TLB管理指令在ID发起TLBSRCH/TLBRD，并把副作用载荷送到WB精确提交。
    .csr_asid        (csr_asid       ),
    .csr_tlbehi      (csr_tlbehi     ),
    .csr_tlbidx      (csr_tlbidx     ),
    .wb_we_tlbidx    (wb_we_tlbidx   ),
    .wb_we_tlbehi    (wb_we_tlbehi   ),
    .wb_we_tlbelo0   (wb_we_tlbelo0  ),
    .wb_we_tlbelo1   (wb_we_tlbelo1  ),
    .wb_we_asid      (wb_we_asid     ),
    // TLB search port 1：只服务TLBSRCH，ID只需要查询key、命中位和索引。
    .s1_vppn     (s1_vppn    ),
    .s1_asid     (s1_asid    ),
    .s1_found    (s1_found   ),
    .s1_index    (s1_index   ),
    // TLB read port：TLBRD按CSR.TLBIDX读整项，ID整理后沿流水线带到WB写CSR。
    .r_index     (r_index    ),
    .tlbrd_entry_valid(tlbrd_entry_valid),
    .r_vppn      (r_vppn     ),
    .r_ps        (r_ps       ),
    .r_asid      (r_asid     ),
    .r_g         (r_g        ),
    .r_ppn0      (r_ppn0     ),
    .r_plv0      (r_plv0     ),
    .r_mat0      (r_mat0     ),
    .r_d0        (r_d0       ),
    .r_v0        (r_v0       ),
    .r_ppn1      (r_ppn1     ),
    .r_plv1      (r_plv1     ),
    .r_mat1      (r_mat1     ),
    .r_d1        (r_d1       ),
    .r_v1        (r_v1       ),
    // WB提交侧副作用反馈，用于ID串行化后续TLB管理指令。
    .wb_tlb_side_effect(tlb_commit_we | wb_invtlb_valid),
    .es_has_tlb_op  (es_has_tlb_op  ),
    .ms_has_tlb_op  (ms_has_tlb_op  ),
`endif
    // ID只用PLV判断特权指令权限；完整地址翻译状态在IF/EX使用。
    .crmd_plv       (crmd_plv       ),
	    // 地址翻译refetch
	    .addr_trans_refetch_req      (addr_trans_refetch_req      ),
	    .es_br_flush    (es_br_flush    )
`ifdef MYCPU_ENABLE_PERF_COUNTER
	        ,
		    .perf_window_count_en(perf_window_count_en),
		    .perf_frontend_supply_reason(perf_frontend_supply_reason),
		    .perf_id_stall_total     (perf_id_stall_total     ),
	    .perf_id_stall_load_use  (perf_id_stall_load_use  ),
	    .perf_id_stall_ex_forward(perf_id_stall_ex_forward),
	    .perf_id_stall_csr       (perf_id_stall_csr       ),
	    .perf_id_stall_tlb       (perf_id_stall_tlb       ),
	    .perf_pair_total         (perf_pair_total         ),
	    .perf_pair_dual_eligible (perf_pair_dual_eligible ),
	    .perf_pair_block_by_raw  (perf_pair_block_by_raw  ),
	    .perf_pair_block_by_waw  (perf_pair_block_by_waw  ),
	    .perf_pair_block_by_branch(perf_pair_block_by_branch),
	    .perf_pair_block_by_mem  (perf_pair_block_by_mem  ),
	    .perf_pair_block_by_csr_tlb(perf_pair_block_by_csr_tlb),
	    .perf_pair_block_by_muldiv(perf_pair_block_by_muldiv),
	    .perf_pair_block_by_exception_like(perf_pair_block_by_exception_like),
	    .perf_pair_block_by_slot1_type(perf_pair_block_by_slot1_type),
	    .perf_pair_block_by_other(perf_pair_block_by_other),
	    .perf_es_load_cached(mem_data && data_mem_type),
	    .perf_es_load_uncached(mem_data && !data_mem_type),
	    .perf_ms_load_cached(perf_ms_load_cached),
	    .perf_ms_load_uncached(perf_ms_load_uncached),
	    .perf_ws_load_valid(perf_ws_load_valid),
	    .perf_ws_load_cached(perf_ws_load_cached),
	    .perf_ws_load_uncached(perf_ws_load_uncached),
	    .perf_load_use_total(perf_load_use_total),
	    .perf_load_use_from_ex(perf_load_use_from_ex),
	    .perf_load_use_from_mem_waiting_data(perf_load_use_from_mem_waiting_data),
	    .perf_load_use_from_mem_data_ready(perf_load_use_from_mem_data_ready),
	    .perf_load_use_from_wb(perf_load_use_from_wb),
	    .perf_load_use_cached_hit(perf_load_use_cached_hit),
	    .perf_load_use_cached_miss(perf_load_use_cached_miss),
	    .perf_load_use_uncached(perf_load_use_uncached)
`endif
	);
// EX级
exe_stage #(.TLBNUM(TLBNUM)) exe_stage(
    .clk            (clk            ),
    .reset          (reset          ),
    // 流水线握手
    .ms_allowin     (ms_allowin     ),
    .es_allowin     (es_allowin     ),
    // 来自ID
    .ds_to_es_valid (ds_to_es_valid ),
    .ds_to_es_bus   (ds_to_es_bus   ),
    // 送往MEM
    .es_to_ms_valid (es_to_ms_valid ),
    .es_to_ms_bus   (es_to_ms_bus   ),
    // 数据SRAM/cache接口
    .data_sram_req  (data_sram_req  ),
    .data_sram_wr   (data_sram_wr   ),
    .data_sram_size (data_sram_size ),
    .data_sram_wstrb(data_sram_wstrb),
    .data_sram_addr (data_sram_addr ),
    .data_sram_wdata(data_sram_wdata),
	    .data_sram_addr_ok(data_sram_addr_ok),
	    .data_request_generation(data_request_generation),
    .es_mem_type    (data_mem_type  ),
    
    .es_to_ds_dest  (es_to_ds_dest  ),
    .es_to_ds_value (es_to_ds_value ),
    .es_slot1_rf_we   (es_slot1_rf_we),
    .es_slot1_rf_waddr(es_slot1_rf_waddr),
    .es_slot1_rf_wdata(es_slot1_rf_wdata),
    .mem_data       (mem_data       ),
    .es_csr_we      (csr_we         ),
    .es_csr_wnum    (csr_wnum       ),
    .es_csr_wdata   (csr_wdata      ),
    .es_is_ex       (es_is_ex       ),
    .wb_redirect_req(wb_redirect_req),
    .ms_is_ex       (ms_is_ex       ),
    .ws_idle_op      (ws_idle_op     ),
    .has_int         (has_int        ),
    .es_has_tlb_op  (es_has_tlb_op  ),
    .csr_asid       (csr_asid       ),
`ifdef MYCPU_DISABLE_TLB_MMU
    .crmd_da        (1'b1           ),
    .crmd_pg        (1'b0           ),
`else
    .crmd_da        (crmd_da        ),
    .crmd_pg        (crmd_pg        ),
`endif
    .crmd_plv       (crmd_plv       ),
    .crmd_datm      (crmd_datm      ),
    .dmw0_plv0      (dmw0_plv0      ),
    .dmw0_plv3      (dmw0_plv3      ),
    .dmw0_mat       (dmw0_mat       ),
    .dmw1_plv0      (dmw1_plv0      ),
    .dmw1_plv3      (dmw1_plv3      ),
    .dmw1_mat       (dmw1_mat       ),
    .dmw0_vseg      (dmw0_vseg      ),
    .dmw0_pseg      (dmw0_pseg      ),
    .dmw1_vseg      (dmw1_vseg      ),
    .dmw1_pseg      (dmw1_pseg      ),
`ifndef MYCPU_DISABLE_TLB_MMU
    .s2_vppn        (s2_vppn        ),
    .s2_va_bit12    (s2_va_bit12    ),
    .s2_asid        (s2_asid        ),
    .s2_found       (s2_found       ),
    .s2_ppn         (s2_ppn         ),
    .s2_ps          (s2_ps          ),
    .s2_plv         (s2_plv         ),
    .s2_mat         (s2_mat         ),
    .s2_d           (s2_d           ),
    .s2_v           (s2_v           ),
`endif
    // CACOP/IBAR
    .cacop_valid (cacop_valid),
    .cacop_code  (cacop_code ),
    .ibar_flush  (ibar_flush ),
    // 地址翻译refetch
    .addr_trans_refetch_req(addr_trans_refetch_req),
	    .addr_trans_refetch_pc (addr_trans_refetch_pc ),
	    .es_br_flush    (es_br_flush    ),
	    .es_br_target   (es_br_target   ),
		    .bpu_update     (bpu_update     ),
		    .LLbit          (LLbit_fwd      )
`ifdef SIMULATION
        ,
        .verify_slot1_kill_valid     (verify_slot1_ex_kill),
        .verify_slot1_kill_id        (verify_slot1_ex_kill_id),
        .verify_slot1_kill_generation(verify_slot1_ex_kill_generation)
`endif
`ifdef MYCPU_ENABLE_PERF_COUNTER
        ,
	    .perf_ex_wait_addr_ok(perf_ex_wait_addr_ok),
	    .perf_ex_wait_md     (perf_ex_wait_md     ),
	    .perf_lsu_req_total(perf_lsu_req_total),
	    .perf_lsu_load_req(perf_lsu_load_req),
	    .perf_lsu_store_req(perf_lsu_store_req),
	    .perf_lsu_cached_load_req(perf_lsu_cached_load_req),
	    .perf_lsu_cached_store_req(perf_lsu_cached_store_req),
	    .perf_lsu_uncached_load_req(perf_lsu_uncached_load_req),
	    .perf_lsu_uncached_store_req(perf_lsu_uncached_store_req),
	    .perf_lsu_cacop_req(perf_lsu_cacop_req),
	    .perf_lsu_ll_req(perf_lsu_ll_req),
	    .perf_lsu_sc_req(perf_lsu_sc_req),
	    .perf_data_req_wait_addr_ok(perf_data_req_wait_addr_ok),
	    .perf_load_wait_addr_ok(perf_load_wait_addr_ok),
	    .perf_store_wait_addr_ok(perf_store_wait_addr_ok),
	    .perf_uncached_wait_addr_ok(perf_uncached_wait_addr_ok),
	    .perf_load_cached_bucket(perf_load_cached_bucket),
	    .perf_load_uncached_bucket(perf_load_uncached_bucket),
	    .perf_store_cached_bucket(perf_store_cached_bucket),
	    .perf_store_uncached_bucket(perf_store_uncached_bucket),
	    .perf_load_uncached_direct(perf_load_uncached_direct),
	    .perf_load_uncached_dmw(perf_load_uncached_dmw),
	    .perf_load_uncached_tlb(perf_load_uncached_tlb),
	    .perf_load_uncached_other(perf_load_uncached_other),
	    .perf_load_cached_direct(perf_load_cached_direct),
	    .perf_load_cached_dmw(perf_load_cached_dmw),
	    .perf_load_cached_tlb(perf_load_cached_tlb),
	    .perf_timer_load_req(perf_timer_load_req),
	    .perf_io_confreg_load_req(perf_io_confreg_load_req),
	    .perf_io_confreg_store_req(perf_io_confreg_store_req),
	    .perf_io_timer_load_req(perf_io_timer_load_req),
	    .perf_io_timer_store_req(perf_io_timer_store_req),
	    .perf_io_uart_load_req(perf_io_uart_load_req),
	    .perf_io_uart_store_req(perf_io_uart_store_req),
	    .perf_io_other_load_req(perf_io_other_load_req),
	    .perf_io_other_store_req(perf_io_other_store_req),
	    .perf_branch_cond(perf_branch_cond),
	    .perf_branch_uncond(perf_branch_uncond),
	    .perf_branch_call(perf_branch_call),
	    .perf_branch_ret(perf_branch_ret),
	    .perf_branch_jirl(perf_branch_jirl),
	    .perf_branch_mispredict_cond(perf_branch_mispredict_cond),
	    .perf_branch_mispredict_uncond(perf_branch_mispredict_uncond),
	    .perf_branch_mispredict_call(perf_branch_mispredict_call),
	    .perf_branch_mispredict_ret(perf_branch_mispredict_ret),
	    .perf_branch_mispredict_jirl(perf_branch_mispredict_jirl),
	    .perf_branch_direction_wrong(perf_branch_direction_wrong),
	    .perf_branch_target_wrong(perf_branch_target_wrong),
	    .perf_branch_btb_miss_on_taken(perf_branch_btb_miss_on_taken),
	    .perf_branch_btb_hit_target_wrong(perf_branch_btb_hit_target_wrong),
	    .perf_branch_ras_wrong(perf_branch_ras_wrong),
	    .perf_branch_slot1_or_second_word_wrong(perf_branch_slot1_or_second_word_wrong),
	    .perf_resolved_branch_total(perf_resolved_branch_total),
	    .perf_resolved_taken_branch_total(perf_resolved_taken_branch_total),
	    .perf_resolved_not_taken_branch_total(perf_resolved_not_taken_branch_total),
	    .perf_resolved_taken_btb_hit(perf_resolved_taken_btb_hit),
	    .perf_resolved_taken_btb_miss(perf_resolved_taken_btb_miss),
	    .perf_resolved_cond_taken_total(perf_resolved_cond_taken_total),
	    .perf_resolved_cond_taken_btb_hit(perf_resolved_cond_taken_btb_hit),
	    .perf_resolved_cond_taken_btb_miss(perf_resolved_cond_taken_btb_miss),
	    .perf_resolved_uncond_taken_total(perf_resolved_uncond_taken_total),
	    .perf_resolved_uncond_taken_btb_hit(perf_resolved_uncond_taken_btb_hit),
	    .perf_resolved_uncond_taken_btb_miss(perf_resolved_uncond_taken_btb_miss),
	    .perf_resolved_call_taken_total(perf_resolved_call_taken_total),
	    .perf_resolved_call_btb_hit(perf_resolved_call_btb_hit),
	    .perf_resolved_call_btb_miss(perf_resolved_call_btb_miss),
	    .perf_resolved_jirl_taken_total(perf_resolved_jirl_taken_total),
	    .perf_resolved_jirl_btb_hit(perf_resolved_jirl_btb_hit),
	    .perf_resolved_jirl_btb_miss(perf_resolved_jirl_btb_miss),
	    .perf_resolved_ret_total(perf_resolved_ret_total),
	    .perf_resolved_ret_ras_hit(perf_resolved_ret_ras_hit),
	    .perf_resolved_ret_ras_miss(perf_resolved_ret_ras_miss),
	    .perf_taken_btb_miss_pc_bit2_0(perf_taken_btb_miss_pc_bit2_0),
	    .perf_taken_btb_miss_pc_bit2_1(perf_taken_btb_miss_pc_bit2_1),
	    .perf_taken_btb_hit_pc_bit2_0(perf_taken_btb_hit_pc_bit2_0),
	    .perf_taken_btb_hit_pc_bit2_1(perf_taken_btb_hit_pc_bit2_1),
	    .perf_branch_mispredict_pc_bit2_0(perf_branch_mispredict_pc_bit2_0),
	    .perf_branch_mispredict_pc_bit2_1(perf_branch_mispredict_pc_bit2_1)
`endif
	);
// MEM级
mem_stage mem_stage(
    .clk            (clk            ),
    .reset          (reset          ),
    // 流水线握手
    .ws_allowin     (ws_allowin     ),
    .ms_allowin     (ms_allowin     ),
    // 来自EX
    .es_to_ms_valid (es_to_ms_valid ),
    .es_to_ms_bus   (es_to_ms_bus   ),
    // 送往WB
    .ms_to_ws_valid (ms_to_ws_valid ),
    .ms_to_ws_bus   (ms_to_ws_bus   ),
    // 数据SRAM/cache返回
    .data_sram_rdata(data_sram_rdata),
    .data_sram_data_ok(data_sram_data_ok),
    
    .ms_to_ds_dest  (ms_to_ds_dest  ),
    .ms_to_ds_value (ms_to_ds_value ),
    .ms_slot1_rf_we   (ms_slot1_rf_we),
    .ms_slot1_rf_waddr(ms_slot1_rf_waddr),
    .ms_slot1_rf_wdata(ms_slot1_rf_wdata),
    .ms_ld_valid    (ms_ld_valid    ),
    .wb_redirect_req(wb_redirect_req),
    .ms_is_ex       (ms_is_ex       ),
	    .ws_idle_op      (ws_idle_op     ),
	    .ms_csr_we      (ms_csr_we      ),
		    .ms_csr_wnum    (ms_csr_wnum    ),
		    .ms_has_tlb_op  (ms_has_tlb_op  )
`ifdef SIMULATION
        ,
        .verify_slot1_kill_valid     (verify_slot1_mem_kill),
        .verify_slot1_kill_id        (verify_slot1_mem_kill_id),
        .verify_slot1_kill_generation(verify_slot1_mem_kill_generation)
`endif
`ifdef MYCPU_ENABLE_PERF_COUNTER
        ,
	    .perf_mem_wait_data_ok(perf_mem_wait_data_ok),
	    .perf_data_req_wait_data_ok(perf_data_req_wait_data_ok),
	    .perf_load_wait_data_ok(perf_load_wait_data_ok),
	    .perf_store_wait_data_ok(perf_store_wait_data_ok),
	    .perf_uncached_wait_data_ok(perf_uncached_wait_data_ok),
	    .perf_store_wait_total(perf_store_wait_total),
	    .perf_mem_complete_backpressure(perf_mem_complete_backpressure),
	    .perf_ms_load_cached(perf_ms_load_cached),
	    .perf_ms_load_uncached(perf_ms_load_uncached),
	    .perf_io_confreg_wait(perf_io_confreg_wait),
	    .perf_io_timer_wait(perf_io_timer_wait),
	    .perf_io_uart_wait(perf_io_uart_wait),
	    .perf_io_other_wait(perf_io_other_wait)
`endif
	);
// WB级
wb_stage wb_stage(
    .clk            (clk            ),
    .reset          (reset          ),
    // 流水线握手
    .ws_allowin     (ws_allowin     ),
    // 来自MEM
    .ms_to_ws_valid (ms_to_ws_valid ),
    .ms_to_ws_bus   (ms_to_ws_bus   ),
    // 写回寄存器堆
    .ws_to_rf_bus   (wb_ws_to_rf_bus),
    .ws_to_rf_bus1  (wb_ws_to_rf_bus1),
    // trace debug接口
    .debug_wb_pc      (wb_debug_wb_pc      ),
    .debug_wb_rf_we   (wb_debug_wb_rf_we   ),
    .debug_wb_rf_wnum (wb_debug_wb_rf_wnum ),
    .debug_wb_rf_wdata(wb_debug_wb_rf_wdata),
    .debug1_wb_pc      (wb_debug1_wb_pc      ),
    .debug1_wb_rf_we   (wb_debug1_wb_rf_we   ),
    .debug1_wb_rf_wnum (wb_debug1_wb_rf_wnum ),
    .debug1_wb_rf_wdata(wb_debug1_wb_rf_wdata),
    .slot1_replay_fire(slot1_replay_fire),
    .ws_to_ds_dest    (ws_to_ds_dest    ),
    .ws_to_ds_value   (ws_to_ds_value   ),
    // 冲刷/IDLE控制
    .wb_redirect_req  (wb_redirect_req  ),
    .has_int          (has_int          ),
    .idle_lock        (idle_lock        ),
    // 提交到CSR的异常/ERTN信息
    .ws_ertn_flush    (ertn_flush       ),
    .ws_ex            (ws_ex            ),
    .ws_pc            (ws_pc            ),
    .ws_ecode         (ecode            ),
    .ws_esubcode      (esubcode         ),
    .ws_badv          (ws_badv          ),
    .vaddr_ex         (vaddr_ex         ),
    .error_addr       (error_addr       ),
    .ws_inst_ll_w     (ws_inst_ll_w     ),
    .ws_inst_sc_w     (ws_inst_sc_w     ),
    .ws_csr_we        (ws_csr_we        ),
    .ws_csr_wnum      (ws_csr_wnum      ),
    .ws_csr_wdata     (ws_csr_wdata     ),
    .ws_is_cnt_inst   (ws_is_cnt_inst   ),
    .ws_is_csr_rstat  (ws_is_csr_rstat  ),
    .ws_idle_op       (ws_idle_op       ),
    .ws_refetch_flush (ws_refetch_flush  ),
`ifndef MYCPU_DISABLE_TLB_MMU
    .ws_is_tlbfill    (ws_is_tlbfill    ),
    .ws_tlbfill_index (ws_tlbfill_index ),
    .tlbfill_commit_index(tlbfill_commit_index),
    .ws_invtlb_valid  (wb_invtlb_valid  ),
    .ws_invtlb_op     (wb_invtlb_op     ),
    .ws_invtlb_asid   (wb_invtlb_asid   ),
    .ws_invtlb_vppn   (wb_invtlb_vppn   ),
    // WB提交后的TLB管理副作用输出
    .ws_is_tlbwr      (ws_is_tlbwr     ),
    .ws_we_tlbidx     (wb_we_tlbidx    ),
    .ws_we_tlbehi     (wb_we_tlbehi    ),
    .ws_we_tlbelo0    (wb_we_tlbelo0   ),
    .ws_we_tlbelo1    (wb_we_tlbelo1   ),
    .ws_we_asid       (wb_we_asid      ),
    .ws_wd_tlbidx     (wd_tlbidx       ),
    .ws_wd_tlbehi     (wd_tlbehi       ),
    .ws_wd_tlbelo0    (wd_tlbelo0      ),
    .ws_wd_tlbelo1    (wd_tlbelo1      ),
    .ws_wd_asid       (wd_asid         ),
`endif
			    .difftest_timer_64({cntvh, cntvl}   ),
			    .difftest_commit_bus(wb_difftest_commit_bus),
			    .difftest_commit1_bus(wb_difftest_commit1_bus)
`ifdef SIMULATION
            ,
            .verify_commit1_valid     (verify_commit1_valid),
            .verify_commit1_id        (verify_commit1_id),
            .verify_commit1_generation(verify_commit1_generation)
`endif
`ifdef MYCPU_ENABLE_PERF_COUNTER
            ,
			    .perf_window_count_en(perf_window_count_en),
			    .perf_commit_valid(perf_commit_valid),
		    .perf_ws_rdcntvl_valid(perf_ws_rdcntvl_valid),
		    .perf_ws_load_valid(perf_ws_load_valid),
		    .perf_ws_load_cached(perf_ws_load_cached),
		    .perf_ws_load_uncached(perf_ws_load_uncached)
`endif
		);

`ifdef SIMULATION
`ifndef MYCPU_USE_SERIAL_SLOT1_REPLAY
wire verify_slot1_issue = ds_to_es_valid && es_allowin
                        && ds_to_es_bus.slot1_valid;

dual_commit_verify_monitor u_dual_commit_verify_monitor(
    .clk                (clk),
    .reset              (reset),
    .issue_valid        (verify_slot1_issue),
    .issue_id           (ds_to_es_bus.slot1_verify_id),
    .issue_generation   (ds_to_es_bus.slot1_verify_generation),
    .ex_kill_valid      (verify_slot1_ex_kill),
    .ex_kill_id         (verify_slot1_ex_kill_id),
    .ex_kill_generation (verify_slot1_ex_kill_generation),
    .mem_kill_valid     (verify_slot1_mem_kill),
    .mem_kill_id        (verify_slot1_mem_kill_id),
    .mem_kill_generation(verify_slot1_mem_kill_generation),
    .global_flush       (wb_redirect_req | ws_idle_op),
    .commit_valid       (verify_commit1_valid),
    .commit_id          (verify_commit1_id),
    .commit_generation  (verify_commit1_generation)
);
`endif
`endif

// GPR regfile
regfile u_regfile(
    .clk    (clk      ),
    .raddr1 (rf_raddr1),
    .rdata1 (rf_rdata1),
    .raddr2 (rf_raddr2),
    .rdata2 (rf_rdata2),
    .raddr3 (rf_raddr3),
    .rdata3 (rf_rdata3),
    .raddr4 (rf_raddr4),
    .rdata4 (rf_rdata4),
    .we0    (ws_to_rf_bus.rf_we   ),
    .waddr0 (ws_to_rf_bus.rf_waddr),
    .wdata0 (ws_to_rf_bus.rf_wdata),
    .we1    (ws_to_rf_bus1.rf_we   ),
    .waddr1 (ws_to_rf_bus1.rf_waddr),
    .wdata1 (ws_to_rf_bus1.rf_wdata),
    .difftest_gpr_bus(difftest_gpr_bus)
);

	//CSR regfile
	CSR_regfile u_csr(
    //wr
    .clk    (clk             ),
    .reset  (reset           ),
    .rnum   (csr_rnum        ),
    .rdata  (csr_rdata       ),
    .we     (ws_csr_we       ),
    .wnum   (ws_csr_wnum     ),
    .wdata  (ws_csr_wdata    ),
    //ex
    .ertn_flush (ertn_flush ),
    .wb_ex      (ws_ex      ),
    .wb_pc      (ws_pc      ),
    .wb_ecode   (ecode      ),
    .wb_esubcode(esubcode   ),
    .ex_entry   (csr_redirect_target),
    .has_int    (has_int    ),
    .wb_badv    (ws_badv    ),
    .vaddr_ex   (vaddr_ex   ),
    .error_addr (error_addr ),
    .cntid      (cntid      ),
    //tlb_inst
    .csr_asid        (csr_asid       ),
    .csr_tlbehi      (csr_tlbehi     ),
    .csr_tlbelo0     (csr_tlbelo0    ),
    .csr_tlbelo1     (csr_tlbelo1    ),
    .csr_tlbidx      (csr_tlbidx     ),
    .csr_estate      (csr_estate     ),
    .we_tlbidx       (wb_we_tlbidx   ),
    .we_tlbehi       (wb_we_tlbehi   ),
    .we_tlbelo0      (wb_we_tlbelo0  ),
    .we_tlbelo1      (wb_we_tlbelo1  ),
    .we_asid         (wb_we_asid     ),
    .wd_tlbidx       (wd_tlbidx      ),
    .wd_tlbehi       (wd_tlbehi      ),
    .wd_tlbelo0      (wd_tlbelo0     ),
    .wd_tlbelo1      (wd_tlbelo1     ),
    .wd_asid         (wd_asid        ),
    .crmd_da         (crmd_da        ),
    .crmd_pg         (crmd_pg        ),
    .crmd_plv        (crmd_plv       ),
    .crmd_datm       (crmd_datm      ),
    .dmw0_plv0       (dmw0_plv0      ),
    .dmw0_plv3       (dmw0_plv3      ),
    .dmw0_mat        (dmw0_mat       ),
    .dmw1_plv0       (dmw1_plv0      ),
    .dmw1_plv3       (dmw1_plv3      ),
    .dmw1_mat        (dmw1_mat       ),
    .dmw0_vseg       (dmw0_vseg      ),
    .dmw0_pseg       (dmw0_pseg      ),
    .dmw1_vseg       (dmw1_vseg      ),
    .dmw1_pseg       (dmw1_pseg      ),
    .LLbit           (LLbit_fwd      ),
    .llbctl_wcllb    (llbctl_wcllb   ),
    .llbctl_klo      (llbctl_klo     ),
    .hw_int          (hw_int         ),
    .difftest_csr_bus(difftest_csr_bus)
    );
//cnt
timer time_cnt_0(
    .reset      (reset      ),
    .clk        (clk        ),
    .cntvh      (cntvh      ),
    .cntvl      (cntvl      )
);

// ============================================================================
// core级TLB实体与提交写口集中裁剪边界
// ============================================================================
`ifndef MYCPU_DISABLE_TLB_MMU
assign tlb_commit_tlbfill = ws_is_tlbfill;
assign tlb_commit_tlbwr   = ws_is_tlbwr;

random_index #(.WIDTH(`TLB_IDX_W),
               .LFSR_WIDTH(8)
) tlbfill_commit_index_gen(
    .clk          (clk                 ),
    .reset        (reset               ),
    .en           (tlb_commit_tlbfill  ),
    .random_index (tlbfill_commit_index)
);

// TLB写端口载荷由WB提交点的CSR快照组合生成，避免额外helper module影响Vivado源文件绑定。
wire tlb_commit_is_refill = (csr_estate[21:16] == 6'h3f);
assign tlb_commit_we = tlb_commit_tlbwr | tlb_commit_tlbfill;
assign w_index       = tlb_commit_tlbfill ? tlbfill_commit_index : csr_tlbidx[`TLB_IDX_W-1:0];
assign w_e           = tlb_commit_we && (tlb_commit_is_refill || !csr_tlbidx[31]);
assign w_vppn        = csr_tlbehi[31:13];
assign w_ps          = csr_tlbidx[29:24];
assign w_asid        = csr_asid[9:0];
assign w_g           = csr_tlbelo0[6] & csr_tlbelo1[6];
assign w_ppn0        = csr_tlbelo0[27:8];
assign w_plv0        = csr_tlbelo0[3:2];
assign w_mat0        = csr_tlbelo0[5:4];
assign w_d0          = csr_tlbelo0[1];
assign w_v0          = csr_tlbelo0[0];
assign w_ppn1        = csr_tlbelo1[27:8];
assign w_plv1        = csr_tlbelo1[3:2];
assign w_mat1        = csr_tlbelo1[5:4];
assign w_d1          = csr_tlbelo1[1];
assign w_v1          = csr_tlbelo1[0];
`endif

`ifdef MYCPU_DISABLE_TLB_MMU
assign s0_found = 1'b0;
assign s0_index = {$clog2(TLBNUM){1'b0}};
assign s0_ppn   = 20'b0;
assign s0_ps    = 6'b0;
assign s0_plv   = 2'b0;
assign s0_mat   = 2'b0;
assign s0_d     = 1'b0;
assign s0_v     = 1'b0;
`else
tlb #(.TLBNUM(TLBNUM)) tlb (
    .clk         (clk        ),
    // srch 0
    .s0_vppn     (s0_vppn    ),
    .s0_va_bit12 (s0_va_bit12),
    .s0_asid     (s0_asid    ),
    .s0_found    (s0_found   ),
    .s0_index    (s0_index   ),
    .s0_ppn      (s0_ppn     ),
    .s0_ps       (s0_ps      ),
    .s0_plv      (s0_plv     ),
    .s0_mat      (s0_mat     ),
    .s0_d        (s0_d       ),
    .s0_v        (s0_v       ),
    // srch 1
    .s1_vppn     (s1_vppn    ),
    .s1_asid     (s1_asid    ),
    .s1_found    (s1_found   ),
    .s1_index    (s1_index   ),
    // srch 2
    .s2_vppn     (s2_vppn    ),
    .s2_va_bit12 (s2_va_bit12),
    .s2_asid     (s2_asid    ),
    .s2_found    (s2_found   ),
    .s2_index    (s2_index   ),
    .s2_ppn      (s2_ppn     ),
    .s2_ps       (s2_ps      ),
    .s2_plv      (s2_plv     ),
    .s2_mat      (s2_mat     ),
    .s2_d        (s2_d       ),
    .s2_v        (s2_v       ),
    // inv
    .invtlb_valid(wb_invtlb_valid),
    .invtlb_op   (wb_invtlb_op   ),
    .invtlb_asid (wb_invtlb_asid ),
    .invtlb_vppn (wb_invtlb_vppn ),
    // wr
    .we          (tlb_commit_we),
    .w_index     (w_index    ),
    .w_e         (w_e        ),
    .w_vppn      (w_vppn     ),
    .w_ps        (w_ps       ),
    .w_asid      (w_asid     ),
    .w_g         (w_g        ),
    .w_ppn0      (w_ppn0     ),
    .w_plv0      (w_plv0     ),
    .w_mat0      (w_mat0     ),
    .w_d0        (w_d0       ),
    .w_v0        (w_v0       ),
    .w_ppn1      (w_ppn1     ),
    .w_plv1      (w_plv1     ),
    .w_mat1      (w_mat1     ),
    .w_d1        (w_d1       ),
    .w_v1        (w_v1       ),
    // rd
    .r_index     (r_index    ),
    .r_e         (tlbrd_entry_valid),
    .r_vppn      (r_vppn     ),
    .r_ps        (r_ps       ),
    .r_asid      (r_asid     ),
    .r_g         (r_g        ),
    .r_ppn0      (r_ppn0     ),
    .r_plv0      (r_plv0     ),
    .r_mat0      (r_mat0     ),
    .r_d0        (r_d0       ),
    .r_v0        (r_v0       ),
    .r_ppn1      (r_ppn1     ),
    .r_plv1      (r_plv1     ),
    .r_mat1      (r_mat1     ),
    .r_d1        (r_d1       ),
    .r_v1        (r_v1       )
);
`endif

endmodule

`ifdef SIMULATION
// Simulation-only liveness/order scoreboard. IDs are monotonic issue tokens,
// never PCs; generation changes identify instructions accepted after a flush.
module dual_commit_verify_monitor(
    input wire        clk,
    input wire        reset,
    input wire        issue_valid,
    input wire [31:0] issue_id,
    input wire [15:0] issue_generation,
    input wire        ex_kill_valid,
    input wire [31:0] ex_kill_id,
    input wire [15:0] ex_kill_generation,
    input wire        mem_kill_valid,
    input wire [31:0] mem_kill_id,
    input wire [15:0] mem_kill_generation,
    input wire        global_flush,
    input wire        commit_valid,
    input wire [31:0] commit_id,
    input wire [15:0] commit_generation
);

localparam integer DEPTH = 16;
localparam integer MAX_WAIT_CYCLES = 5_000_000;
reg [31:0] entry_id [0:DEPTH-1];
reg [15:0] entry_generation [0:DEPTH-1];
reg [31:0] entry_wait [0:DEPTH-1];
reg        entry_killed [0:DEPTH-1];
integer count;
integer i;
integer found;
reg [31:0] last_issued_id;
reg [31:0] last_resolved_id;

task automatic pop_front;
    integer j;
    begin
        last_resolved_id = entry_id[0];
        for (j = 0; j < DEPTH-1; j = j + 1) begin
            entry_id[j]         = entry_id[j+1];
            entry_generation[j] = entry_generation[j+1];
            entry_wait[j]       = entry_wait[j+1];
            entry_killed[j]     = entry_killed[j+1];
        end
        entry_id[DEPTH-1]         = 32'd0;
        entry_generation[DEPTH-1] = 16'd0;
        entry_wait[DEPTH-1]       = 32'd0;
        entry_killed[DEPTH-1]     = 1'b0;
        count = count - 1;
    end
endtask

task automatic mark_killed;
    input [31:0] kill_id;
    input [15:0] kill_generation;
    input integer kill_source;
    integer j;
    begin
        found = 0;
        for (j = 0; j < DEPTH; j = j + 1) begin
            if ((j < count) && (entry_id[j] == kill_id)) begin
                if (entry_generation[j] != kill_generation)
                    $fatal(1, "slot1 kill generation mismatch id=%0d", kill_id);
                entry_killed[j] = 1'b1;
                found = 1;
            end
        end
        if (!found)
            $fatal(1, "slot1 legal-flush token not outstanding source=%0d id=%0d gen=%0d count=%0d head=%0d/%0d",
                   kill_source, kill_id, kill_generation, count,
                   entry_id[0], entry_generation[0]);
    end
endtask

always @(negedge clk) begin
    if (reset) begin
        count = 0;
        last_issued_id = 32'd0;
        last_resolved_id = 32'd0;
        for (i = 0; i < DEPTH; i = i + 1) begin
            entry_id[i] = 32'd0;
            entry_generation[i] = 16'd0;
            entry_wait[i] = 32'd0;
            entry_killed[i] = 1'b0;
        end
    end else begin
        for (i = 0; i < DEPTH; i = i + 1) begin
            if (i < count) begin
                entry_wait[i] = entry_wait[i] + 32'd1;
                if (entry_wait[i] > MAX_WAIT_CYCLES)
                    $fatal(1, "slot1 neither committed nor legally flushed id=%0d gen=%0d",
                           entry_id[i], entry_generation[i]);
            end
        end

        if (global_flush) begin
            count = 0;
            last_resolved_id = last_issued_id;
            for (i = 0; i < DEPTH; i = i + 1) begin
                entry_id[i] = 32'd0;
                entry_generation[i] = 16'd0;
                entry_wait[i] = 32'd0;
                entry_killed[i] = 1'b0;
            end
        end else begin
            if (commit_valid) begin
                if ((count == 0) || entry_killed[0]
                    || (entry_id[0] != commit_id)
                    || (entry_generation[0] != commit_generation))
                    $fatal(1, "slot1 duplicate/out-of-order/old-generation commit id=%0d gen=%0d",
                           commit_id, commit_generation);
                pop_front();
            end

            if (ex_kill_valid)
                mark_killed(ex_kill_id, ex_kill_generation, 1);
            if (mem_kill_valid)
                mark_killed(mem_kill_id, mem_kill_generation, 2);
            while ((count > 0) && entry_killed[0])
                pop_front();

            if (issue_valid) begin
                if ((issue_id == 32'd0) || (issue_id <= last_issued_id)
                    || (issue_id <= last_resolved_id) || (count >= DEPTH))
                    $fatal(1, "slot1 duplicate/non-monotonic issue id=%0d", issue_id);
                entry_id[count] = issue_id;
                entry_generation[count] = issue_generation;
                entry_wait[count] = 32'd0;
                entry_killed[count] = 1'b0;
                count = count + 1;
                last_issued_id = issue_id;
            end
        end
    end
end

endmodule
`endif
