`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module if_stage(
    input  wire                        clk            ,
    input  wire                        reset          ,
    // 与ID级的流水线握手：ID能接收新指令时拉高
    input  wire                        ds_allowin     ,
    input  wire                        ds_pop_two     ,
    // IF -> ID流水线寄存总线：包含取回指令、PC和取指异常信息
    output wire                        fs_to_ds_valid ,
    output wire fs_to_ds_bus_t         fs_to_ds_bus   ,
    output wire                        fs_to_ds_slot1_valid,
    output wire fs_to_ds_bus_t         fs_to_ds_slot1_bus,
    // 只读取指口：req/addr发请求，addr_ok表示请求被接收，data_ok表示rdata有效
    output wire       inst_sram_req  ,
    output wire[31:0] inst_sram_addr ,
    output wire[31:0] inst_request_vaddr,
    input  wire[31:0] inst_sram_rdata,
    input  wire[31:0] inst_sram_rdata_next,
    input  wire       inst_sram_rdata_next_valid,
    input  wire       inst_sram_addr_ok,
    input  wire       inst_sram_data_ok,
    // 前端统一控制：异常/ERTN/refetch/IDLE/EX分支等原因已在core内仲裁好，字段含义见mycpu_bus_types.svh
    input  wire fetch_front_ctrl_t  fetch_ctrl      ,
    // 取指地址翻译使用的CSR/DMW状态，字段含义见mycpu_bus_types.svh
    input  wire fetch_trans_csr_t   fetch_trans_csr ,
    // TLB查询端口0：IF给出查询key，TLB返回命中项属性，字段含义见mycpu_bus_types.svh
    output wire tlb_search_req_t    fetch_tlb_req   ,
    input  wire tlb_search_resp_t   fetch_tlb_resp  ,
    // EX级回传的BPU训练信息：只在IF内部更新BTB/BHT/RAS，不参与异常/CSR重定向仲裁
    input  wire bpu_update_t        bpu_update
`ifdef MYCPU_ENABLE_PERF_COUNTER
    ,
    input  wire       perf_window_count_en,
    output wire[ 3:0] perf_frontend_supply_reason,
    // 性能计数事件：只提供组合脉冲，真正计数器集中在core里。
    output wire       perf_if_wait_data,
    output wire       perf_if_backpressure,
    output wire       perf_inst_req_fire,
    output wire[ 1:0] perf_fetchq_push,
    output wire       perf_fetchq_pop,
    output wire       perf_fetchq_full_cycle,
    output wire       perf_fetchq_empty_cycle,
    output wire       perf_fetchq_flush,
    output wire       perf_fetchq_old_resp_drop,
    output wire       perf_btb_lookup,
    output wire       perf_btb_hit,
    output wire       perf_btb_miss,
    output wire       perf_bht_lookup,
    output wire       perf_bht_taken_pred,
    output wire       perf_bht_not_taken_pred,
    output wire       perf_ras_push,
    output wire       perf_ras_pop,
    output wire       perf_ras_empty_pop,
    output wire       perf_ras_overflow,
    output wire       perf_fetchq_empty_by_icache_wait,
    output wire       perf_fetchq_empty_by_old_resp_drop,
    output wire       perf_fetchq_empty_by_no_inst_req,
    output wire       perf_fetchq_empty_by_if_cancel_or_refetch,
    output wire       perf_fetchq_empty_by_other,
    output wire       perf_inst_addr_ok_wait,
    output wire       perf_inst_data_ok_wait,
    output wire       perf_inst_data_ok_valid,
    output wire       perf_same_line_slot1_valid,
    output wire       perf_same_line_slot1_pushed,
    output wire       perf_same_line_slot1_blocked_by_queue_space,
    output wire       perf_same_line_slot1_blocked_by_pred_taken,
    output wire       perf_same_line_slot1_blocked_by_not_simple,
    output wire       perf_same_line_slot1_blocked_by_line_cross,
    output wire       perf_same_line_slot1_blocked_by_exception,
    output wire       perf_btb_update_total,
    output wire       perf_btb_update_cond_taken,
    output wire       perf_btb_update_cond_not_taken,
    output wire       perf_btb_update_uncond,
    output wire       perf_btb_update_call,
    output wire       perf_btb_update_jirl,
    output wire       perf_btb_update_ret,
    output wire       perf_btb_update_pc_bit2_0,
    output wire       perf_btb_update_pc_bit2_1,
    output wire       perf_btb_replace_valid_entry,
    output wire       perf_btb_replace_invalid_entry,
    output wire       perf_btb_replace_same_tag,
    output wire       perf_btb_replace_different_tag,
    output wire       perf_btb_update_index_collision,
    output wire[15:0] perf_btb_miss_index_bucket,
    output wire[15:0] perf_btb_hit_index_bucket,
    output wire[15:0] perf_btb_update_index_bucket,
    output wire       perf_fetchq_empty_other_after_pop,
    output wire       perf_fetchq_empty_other_wait_first_resp,
    output wire       perf_fetchq_empty_other_single_outstanding_gap,
    output wire       perf_fetchq_empty_other_after_redirect_gap,
    output wire       perf_fetchq_empty_other_no_queue_supply,
    output wire       perf_fetchq_empty_other_id_consumes_faster_than_fetch,
    output wire       perf_fetchq_empty_other_slot1_not_pushed,
    output wire       perf_fetchq_empty_other_unknown,
    output wire       perf_slot1_not_simple_branch,
    output wire       perf_slot1_not_simple_load,
    output wire       perf_slot1_not_simple_store,
    output wire       perf_slot1_not_simple_csr_tlb,
    output wire       perf_slot1_not_simple_muldiv,
    output wire       perf_slot1_not_simple_exception_like,
    output wire       perf_slot1_not_simple_other
`endif
    // 其他冲刷/重定向原因不要直接接进IF；请先在core内合成上面的前端控制信号
);

// 结构化端口不再拆成一堆同名wire；主体逻辑直接使用fetch_ctrl.xxx/fetch_trans_csr.xxx。
// 这样字段来源更明显，也避免迁移接口时把字段注释丢在旧散线旁边。

// ============================================================================
// 1. IF流水线握手和PC状态
// ============================================================================
wire        to_fs_valid;
wire        pre_ready_go;
reg         fs_valid;
wire        fs_ready_go;
wire        fs_allowin;

wire [31:0] nextpc;
wire [31:0] next_paddr;

wire [31:0] fs_inst;
reg  [31:0] fs_pc;

// ============================================================================
// 1.1 BPU v1: BTB + 2-bit BHT + RAS
// ============================================================================
`ifdef MYCPU_ENABLE_BTB_128
localparam BTB_ENTRIES = 128;
localparam BTB_IDX_W   = 7;
`else
localparam BTB_ENTRIES = 64;
localparam BTB_IDX_W   = 6;
`endif
localparam BTB_TAG_W   = 32 - BTB_IDX_W - 2;
`ifdef MYCPU_ENABLE_BHT_128
localparam BHT_ENTRIES = 128;
localparam BHT_IDX_W   = 7;
`else
localparam BHT_ENTRIES = 64;
localparam BHT_IDX_W   = 6;
`endif
localparam GSHARE_ENTRIES = 256;
localparam GSHARE_IDX_W   = 8;
`ifdef MYCPU_GSHARE_INIT_WEAK_TAKEN
localparam [1:0] GSHARE_INIT = 2'b10;
`else
localparam [1:0] GSHARE_INIT = 2'b01;
`endif
localparam FETCHQ_ENTRIES = 4;
localparam FETCHQ_IDX_W   = 2;
localparam [FETCHQ_IDX_W:0] FETCHQ_DEPTH = FETCHQ_ENTRIES;
localparam [FETCHQ_IDX_W:0] FETCHQ_TWO_FREE_LIMIT =
    FETCHQ_DEPTH - {{FETCHQ_IDX_W{1'b0}}, 1'b1} - {{FETCHQ_IDX_W{1'b0}}, 1'b1};
localparam RAS_ENTRIES = 8;
localparam RAS_IDX_W   = 3;
localparam [RAS_IDX_W:0] RAS_DEPTH = RAS_ENTRIES;

reg                  btb_valid     [0:BTB_ENTRIES-1];
reg [BTB_TAG_W-1:0] btb_tag       [0:BTB_ENTRIES-1];
reg [31:0]          btb_target    [0:BTB_ENTRIES-1];
reg                  btb_is_cond   [0:BTB_ENTRIES-1];
reg                  btb_is_return [0:BTB_ENTRIES-1];
// Valid-gated payload: every valid allocation writes it, so no reset is needed.
reg                  btb_bias_taken[0:BTB_ENTRIES-1];
reg [1:0]            bht_counter   [0:BHT_ENTRIES-1];
reg [1:0]            gshare_counter [0:GSHARE_ENTRIES-1];
reg [GSHARE_IDX_W-1:0] gshare_ghr;
reg                    fs_pred_ready_r;
reg                    fs_pred_taken_r;
reg [31:0]             fs_pred_target_r;
reg [GSHARE_IDX_W-1:0] fs_gshare_idx_r;
reg [GSHARE_IDX_W-1:0] fs_gshare_old_ghr_r;
reg                    fs_gshare_pred_taken_r;
reg                    fs_gshare_pred_valid_r;
`ifdef MYCPU_ENABLE_PERF_COUNTER
reg                    fs_pred_btb_hit_r;
`endif
reg [31:0]           ras_stack     [0:RAS_ENTRIES-1];
reg [RAS_IDX_W:0]    ras_sp;

wire [BTB_IDX_W-1:0]   bpu_lookup_idx = fs_pc[BTB_IDX_W+1:2];
wire [BTB_TAG_W-1:0]   bpu_lookup_tag = fs_pc[31:BTB_IDX_W+2];
`ifdef MYCPU_ENABLE_BHT_FOLDED_INDEX
wire [BHT_IDX_W-1:0]   bpu_bht_idx    = fs_pc[BHT_IDX_W+1:2] ^ fs_pc[(2*BHT_IDX_W)+1:BHT_IDX_W+2];
`else
wire [BHT_IDX_W-1:0]   bpu_bht_idx    = fs_pc[BHT_IDX_W+1:2];
`endif
wire [GSHARE_IDX_W-1:0] bpu_gshare_pc_idx = fs_pc[GSHARE_IDX_W+1:2];
wire [GSHARE_IDX_W-1:0] bpu_gshare_idx = bpu_gshare_pc_idx ^ gshare_ghr;
wire                   bpu_btb_hit    = btb_valid[bpu_lookup_idx]
                                      && (btb_tag[bpu_lookup_idx] == bpu_lookup_tag);
wire                   bpu_bht_positive = bht_counter[bpu_bht_idx][1];
`ifdef MYCPU_ENABLE_AGREE_BHT
// Agree-BHT让共享计数器预测“是否同意该分支的静态偏置”，而不是直接
// 预测taken。相反偏置的分支发生索引别名时，不再互相朝相反方向训练。
// 偏置位来自BTB，预测关键路径只增加一个XNOR，不引入目标地址比较器。
wire                   bpu_bht_taken  = bpu_bht_positive
                                      == btb_bias_taken[bpu_lookup_idx];
`else
wire                   bpu_bht_taken  = bpu_bht_positive;
`endif
wire                   bpu_gshare_taken = gshare_counter[bpu_gshare_idx][1];
wire                   bpu_gshare_pred_valid = bpu_btb_hit && btb_is_cond[bpu_lookup_idx];
`ifdef MYCPU_USE_GSHARE_DIRECTION
wire                   bpu_cond_dir_taken = bpu_gshare_taken;
`else
wire                   bpu_cond_dir_taken = bpu_bht_taken;
`endif
wire                   ras_has_entry  = (ras_sp != {RAS_IDX_W+1{1'b0}});
wire [RAS_IDX_W-1:0]   ras_top_idx    = ras_sp[RAS_IDX_W-1:0] - {{RAS_IDX_W-1{1'b0}}, 1'b1};
wire [31:0]            ras_top        = ras_has_entry ? ras_stack[ras_top_idx] : btb_target[bpu_lookup_idx];
wire                   bpu_pred_taken = bpu_btb_hit
                                      && (!btb_is_cond[bpu_lookup_idx] || bpu_cond_dir_taken);
wire [31:0]            bpu_pred_target = (btb_is_return[bpu_lookup_idx] && ras_has_entry)
                                       ? ras_top
                                       : btb_target[bpu_lookup_idx];
wire                   fs_pred_taken = fs_pred_ready_r ? fs_pred_taken_r : bpu_pred_taken;
wire [31:0]            fs_pred_target = fs_pred_ready_r
                                      ? fs_pred_target_r
                                      : (bpu_pred_taken ? bpu_pred_target : (fs_pc + 32'h4));
wire                   fetch_result_pred_taken;
wire [31:0]            fetch_result_pred_target;
wire [GSHARE_IDX_W-1:0] fs_gshare_idx = fs_pred_ready_r ? fs_gshare_idx_r : bpu_gshare_idx;
wire [GSHARE_IDX_W-1:0] fs_gshare_old_ghr = fs_pred_ready_r ? fs_gshare_old_ghr_r : gshare_ghr;
wire                   fs_gshare_pred_taken = fs_pred_ready_r
                                            ? fs_gshare_pred_taken_r
                                            : bpu_gshare_taken;
wire                   fs_gshare_pred_valid = fs_pred_ready_r
                                            ? fs_gshare_pred_valid_r
                                            : bpu_gshare_pred_valid;
`ifdef MYCPU_ENABLE_PERF_COUNTER
wire                   fs_pred_btb_hit = fs_pred_ready_r ? fs_pred_btb_hit_r : bpu_btb_hit;
`endif

wire [BTB_IDX_W-1:0] bpu_update_btb_idx = bpu_update.pc[BTB_IDX_W+1:2];
wire [BTB_TAG_W-1:0] bpu_update_tag     = bpu_update.pc[31:BTB_IDX_W+2];
`ifdef MYCPU_ENABLE_BHT_FOLDED_INDEX
wire [BHT_IDX_W-1:0] bpu_update_bht_idx = bpu_update.pc[BHT_IDX_W+1:2] ^ bpu_update.pc[(2*BHT_IDX_W)+1:BHT_IDX_W+2];
`else
wire [BHT_IDX_W-1:0] bpu_update_bht_idx = bpu_update.pc[BHT_IDX_W+1:2];
`endif
`ifdef MYCPU_ENABLE_AGREE_BHT
wire bpu_update_bht_positive = bpu_update.taken == bpu_update.bias_taken;
`else
wire bpu_update_bht_positive = bpu_update.taken;
`endif
wire [GSHARE_IDX_W-1:0] gshare_resolved_ghr =
    {bpu_update.gshare_old_ghr[GSHARE_IDX_W-2:0], bpu_update.taken};
wire gshare_restore_on_resolve = bpu_update.valid && bpu_update.is_branch
                              && bpu_update.is_cond
                              && (fetch_ctrl.cancel_req
                               || (bpu_update.gshare_pred_valid
                                && (bpu_update.gshare_pred_taken != bpu_update.taken)));
wire gshare_append_on_resolve = bpu_update.valid && bpu_update.is_branch
                             && bpu_update.is_cond
                             && !gshare_restore_on_resolve
                             && !bpu_update.gshare_pred_valid;
integer bpu_i;

// ============================================================================
// 2. 取指地址翻译和取指异常
// ============================================================================
wire        trans_priv_fault;    // 取指地址翻译：TLB命中但PLV权限不允许
//wire        trans_dirty_fault;  // IF不写内存，不需要TLB D位异常
wire        trans_page_invalid;  // 取指地址翻译：TLB命中但V位无效
wire        trans_tlb_miss;      // 取指地址翻译：TLB未命中
wire        fetch_trans_ex;     // 当前nextpc组合算出的取指地址翻译异常
wire [ 5:0] fetch_trans_ecode;  // 当前nextpc组合算出的取指异常ecode，稍后锁进fs_ecode

wire        fetch_addr_adef;     // 取指地址错误ADEF：LA32R r1p04下只检查PC非4字节对齐
reg         fs_vaddr_ex;
reg  [ 5:0] fs_ecode;
reg         fs_error_faddr;
reg  [31:0] fs_badv;

// 上一拍发现取指地址异常时，下一拍用这个PC重新进入IF流水级并携带异常信息。
// pending已经说明这是状态寄存器；PC值本身保留_r后缀，强调它保存了上一拍的nextpc。
reg         fetch_fault_pending;
reg  [31:0] fetch_fault_pc_r;

// ============================================================================
// 3. 前端redirect和取指请求返回状态
// ============================================================================
// redirect_pending：已经收到前端重定向，但pre-IF当前发不出新请求时，暂存目标PC。
// inst_req_pending：已经向指令SRAM发出请求，但对应data_ok还没回来。
reg        redirect_pending;
reg [31:0] redirect_target_r;
reg        seq_override_pending;      // 双取已把pc+4入队后，下一次顺序取指强制从pc+8开始
reg [31:0] seq_override_pc_r;
reg  inst_req_pending;
reg  stale_fetch_pending;       // 已取消旧取指，但旧data_ok还没回来；回来后只丢弃不用
`ifdef MYCPU_ENABLE_PERF_COUNTER
reg  perf_prev_pop_to_empty;
reg  perf_prev_redirect;
reg  perf_prev_req_accept_empty;
reg  perf_prev_slot1_not_pushed;
`endif

// 指令取指口是“地址握手”和“数据返回”分离的类SRAM协议：
//   inst_fetch_accept ：本拍req被addr_ok接收，之后需要等data_ok。
//   inst_req_pending  ：已经有一个地址请求被接收，但对应data_ok还没回来。
//   inst_data_ok_valid：本拍data_ok属于仍然有效的取指，可以交给IF流水级。
// 当前IF只支持单个未返回取指请求；若以后允许多个未返回请求，需要把这些1-bit状态扩展成请求队列。
// fetch_ctrl.cancel_req不是某个单一动作，而是“当前前端路径作废”的事件：
//   1. 对已经在IF级的指令：清fs_valid，冲掉它。
//   2. 对已经发出但还没返回的取指：置stale_fetch_pending，等data_ok回来后丢弃。
//   3. 对尚未发出的新请求：本拍挡住inst_sram_req，避免继续按旧PC取指。
wire       inst_fetch_accept   = inst_sram_req && inst_sram_addr_ok;
assign inst_request_vaddr = nextpc;
wire       inst_req_unreturned = inst_req_pending; // 已发出取指请求，但data_ok还没回来
wire       cancel_wait_data    = fetch_ctrl.cancel_req && inst_req_unreturned; // 旧请求已发出，接口无cancel，只能等返回后丢
wire       inst_data_ok_valid  = inst_sram_data_ok && !stale_fetch_pending //数据有效当且仅当数据返回且没有被声明过期（stale）
                               && !cancel_wait_data;//且没有正好在返回的时候被取消（因为此时stale状态还未被更新）
wire       fetchq_old_resp_drop = inst_sram_data_ok && (stale_fetch_pending || cancel_wait_data);
// redirect/cancel仍然同拍冲掉旧路径，但redirect目标先进入IF本地pending寄存器。
// 这样EX分支/地址翻译重定向不会同拍穿过nextpc、TLB翻译和ICache地址路径。
wire       fetch_redirect_active = redirect_pending;
wire[31:0] fetch_redirect_pc     = redirect_target_r;

// ============================================================================
// 3.1 取指未返回状态跟踪
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_sram_data_ok) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_fetch_accept) begin
        inst_req_pending <= 1'b1;
    end
end

// ============================================================================
// 3.2 redirect目标暂存
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        redirect_pending <= 1'b0;
        redirect_target_r <= 32'b0;
    end
    else if(fetch_ctrl.redirect_req) begin
        // 先锁存core已经仲裁好的重定向目标PC，下一拍再送入取指地址路径。
        redirect_pending <= 1'b1;
        redirect_target_r <= fetch_ctrl.redirect_target;
    end
    else if(redirect_pending && pre_ready_go) begin
        redirect_pending <= 1'b0;
    end
end

// ============================================================================
// 3.3 取消旧取指后的返回丢弃
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        stale_fetch_pending <= 1'b0;
    end
    else if(cancel_wait_data) begin
        // 取消旧取指后，如果旧data_ok还没回来，就保持等待并在回来时丢弃。
        stale_fetch_pending <= ~inst_sram_data_ok;
    end
    else if(inst_sram_data_ok) begin
        stale_fetch_pending <= 1'b0;
    end
end

always @(posedge clk) begin
    if (reset) begin
        ras_sp <= {RAS_IDX_W+1{1'b0}};
        gshare_ghr <= {GSHARE_IDX_W{1'b0}};
        fs_pred_ready_r <= 1'b0;
        fs_pred_taken_r <= 1'b0;
        fs_pred_target_r <= 32'b0;
        fs_gshare_idx_r <= {GSHARE_IDX_W{1'b0}};
        fs_gshare_old_ghr_r <= {GSHARE_IDX_W{1'b0}};
        fs_gshare_pred_taken_r <= 1'b0;
        fs_gshare_pred_valid_r <= 1'b0;
`ifdef MYCPU_ENABLE_PERF_COUNTER
        fs_pred_btb_hit_r <= 1'b0;
`endif
        for (bpu_i = 0; bpu_i < BTB_ENTRIES; bpu_i = bpu_i + 1) begin
            btb_valid[bpu_i]     <= 1'b0;
            btb_tag[bpu_i]       <= {BTB_TAG_W{1'b0}};
            btb_target[bpu_i]    <= 32'b0;
            btb_is_cond[bpu_i]   <= 1'b0;
            btb_is_return[bpu_i] <= 1'b0;
        end
        for (bpu_i = 0; bpu_i < BHT_ENTRIES; bpu_i = bpu_i + 1) begin
            bht_counter[bpu_i] <= 2'b10;
        end
        for (bpu_i = 0; bpu_i < GSHARE_ENTRIES; bpu_i = bpu_i + 1) begin
            gshare_counter[bpu_i] <= GSHARE_INIT;
        end
        for (bpu_i = 0; bpu_i < RAS_ENTRIES; bpu_i = bpu_i + 1) begin
            ras_stack[bpu_i] <= 32'b0;
        end
    end
    else begin
        if (fetch_ctrl.cancel_req || inst_fetch_accept) begin
            fs_pred_ready_r <= 1'b0;
        end
        else if (inst_data_ok_valid) begin
            fs_pred_ready_r <= 1'b1;
            fs_pred_taken_r <= fetch_result_pred_taken;
            fs_pred_target_r <= fetch_result_pred_target;
            fs_gshare_idx_r <= bpu_gshare_idx;
            fs_gshare_old_ghr_r <= gshare_ghr;
            fs_gshare_pred_taken_r <= bpu_gshare_taken;
            fs_gshare_pred_valid_r <= bpu_gshare_pred_valid;
`ifdef MYCPU_ENABLE_PERF_COUNTER
            fs_pred_btb_hit_r <= bpu_btb_hit;
`endif
        end

        if (gshare_restore_on_resolve) begin
            gshare_ghr <= gshare_resolved_ghr;
        end
        else if (gshare_append_on_resolve) begin
            gshare_ghr <= {gshare_ghr[GSHARE_IDX_W-2:0], bpu_update.taken};
        end
        else if (fetch_ctrl.cancel_req && !bpu_update.valid) begin
            gshare_ghr <= {GSHARE_IDX_W{1'b0}};
        end
        else if (inst_fetch_accept && fs_gshare_pred_valid) begin
            gshare_ghr <= {gshare_ghr[GSHARE_IDX_W-2:0], fs_gshare_pred_taken};
        end

        if (bpu_update.valid) begin
            if (bpu_update.is_branch) begin
                btb_valid[bpu_update_btb_idx]     <= 1'b1;
                btb_tag[bpu_update_btb_idx]       <= bpu_update_tag;
                btb_target[bpu_update_btb_idx]    <= bpu_update.target;
                btb_is_cond[bpu_update_btb_idx]   <= bpu_update.is_cond;
                btb_is_return[bpu_update_btb_idx] <= bpu_update.is_return;
                btb_bias_taken[bpu_update_btb_idx] <= bpu_update.bias_taken;

                if (bpu_update.is_cond) begin
                    if (bpu_update_bht_positive && (bht_counter[bpu_update_bht_idx] != 2'b11)) begin
                        bht_counter[bpu_update_bht_idx] <= bht_counter[bpu_update_bht_idx] + 2'b01;
                    end
                    else if (!bpu_update_bht_positive && (bht_counter[bpu_update_bht_idx] != 2'b00)) begin
                        bht_counter[bpu_update_bht_idx] <= bht_counter[bpu_update_bht_idx] - 2'b01;
                    end
                    if (bpu_update.taken && (gshare_counter[bpu_update.gshare_idx] != 2'b11)) begin
                        gshare_counter[bpu_update.gshare_idx] <= gshare_counter[bpu_update.gshare_idx] + 2'b01;
                    end
                    else if (!bpu_update.taken && (gshare_counter[bpu_update.gshare_idx] != 2'b00)) begin
                        gshare_counter[bpu_update.gshare_idx] <= gshare_counter[bpu_update.gshare_idx] - 2'b01;
                    end
                end

                if (bpu_update.taken && bpu_update.is_return && ras_has_entry) begin
                    ras_sp <= ras_sp - 1'b1;
                end
                else if (bpu_update.taken && bpu_update.is_call) begin
                    if (ras_sp < RAS_DEPTH) begin
                        ras_stack[ras_sp[RAS_IDX_W-1:0]] <= bpu_update.pc + 32'h4;
                        ras_sp <= ras_sp + 1'b1;
                    end
                    else begin
                        ras_stack[RAS_ENTRIES-1] <= bpu_update.pc + 32'h4;
                    end
                end
            end
            else if (btb_valid[bpu_update_btb_idx] && (btb_tag[bpu_update_btb_idx] == bpu_update_tag)) begin
                btb_valid[bpu_update_btb_idx] <= 1'b0;
            end
        end
    end
end

// ============================================================================
// 4. IF->ID暂存
// ============================================================================
// Fetch Queue entry直接复用IF->ID总线包。默认方向预测仍使用已验证BHT；
// MYCPU_USE_GSHARE_DIRECTION 只用于显式A/B实验。
wire fs_to_ds_bus_t fs_to_ds_bus_slot0 = '{
    vaddr_ex    : fs_vaddr_ex,
    ecode       : fs_ecode,
    badv        : fs_badv,
    error_faddr : fs_error_faddr,
    inst        : fs_inst,
    pc          : fs_pc,
    br_pred_taken  : fetch_result_pred_taken,
    br_gshare_idx  : fs_gshare_idx,
    br_gshare_old_ghr: fs_gshare_old_ghr,
    br_gshare_pred_taken: fs_gshare_pred_taken,
    br_gshare_pred_valid: fs_gshare_pred_valid,
`ifdef MYCPU_ENABLE_PERF_COUNTER
    br_pred_btb_hit: fs_pred_btb_hit,
`endif
    br_pred_target : fetch_result_pred_target
};
wire fs_to_ds_bus_t fs_to_ds_bus_slot1 = '{
    vaddr_ex    : 1'b0,
    ecode       : 6'b0,
    badv        : 32'b0,
    error_faddr : 1'b0,
    inst        : inst_sram_rdata_next,
    pc          : fs_pc + 32'h4,
    br_pred_taken  : 1'b0,
    br_gshare_idx  : {GSHARE_IDX_W{1'b0}},
    br_gshare_old_ghr: {GSHARE_IDX_W{1'b0}},
    br_gshare_pred_taken: 1'b0,
    br_gshare_pred_valid: 1'b0,
`ifdef MYCPU_ENABLE_PERF_COUNTER
    br_pred_btb_hit: 1'b0,
`endif
    br_pred_target : fs_pc + 32'h8
};
decode_fields_t if_slot0_fields_unused;
decode_inst_t   if_slot0_inst_dec;
decode_ctrl_t   if_slot0_ctrl_unused;
decode_info_t   if_slot0_dec;
decode_fields_t if_slot1_fields_unused;
decode_inst_t   if_slot1_inst_dec;
decode_ctrl_t   if_slot1_ctrl_unused;
decode_info_t   if_slot1_dec;

decode_unit u_fetch_slot0_decode(
    .inst      (inst_sram_rdata),
    .fields    (if_slot0_fields_unused),
    .inst_dec  (if_slot0_inst_dec),
    .ctrl      (if_slot0_ctrl_unused),
    .dec       (if_slot0_dec)
);

decode_unit u_fetch_slot1_decode(
    .inst      (inst_sram_rdata_next),
    .fields    (if_slot1_fields_unused),
    .inst_dec  (if_slot1_inst_dec),
    .ctrl      (if_slot1_ctrl_unused),
    .dec       (if_slot1_dec)
);

wire if_slot0_muldiv = if_slot0_inst_dec.mul_w
                     | if_slot0_inst_dec.mulh_w
                     | if_slot0_inst_dec.mulh_wu
                     | if_slot0_inst_dec.div_w
                     | if_slot0_inst_dec.div_wu
                     | if_slot0_inst_dec.mod_w
                     | if_slot0_inst_dec.mod_wu;
wire if_slot0_dual_fetch_safe = if_slot0_dec.valid_inst
                              && if_slot0_dec.alu
                              && !if_slot0_muldiv
                              && !if_slot0_dec.branch
                              && !if_slot0_dec.mem
                              && !if_slot0_dec.csr
                              && !if_slot0_dec.counter
                              && !if_slot0_dec.tlb
                              && !if_slot0_dec.exception
                              && !if_slot0_dec.cache
                              && !if_slot0_dec.barrier
                              && !if_slot0_dec.misc
                              && !if_slot0_inst_dec.cpucfg;
wire if_slot1_muldiv = if_slot1_inst_dec.mul_w
                     | if_slot1_inst_dec.mulh_w
                     | if_slot1_inst_dec.mulh_wu
                     | if_slot1_inst_dec.div_w
                     | if_slot1_inst_dec.div_wu
                     | if_slot1_inst_dec.mod_w
                     | if_slot1_inst_dec.mod_wu;
wire if_slot1_dual_fetch_safe = if_slot1_dec.valid_inst
                              && if_slot1_dec.alu
                              && !if_slot1_muldiv
                              && !if_slot1_dec.branch
                              && !if_slot1_dec.mem
                              && !if_slot1_dec.csr
                              && !if_slot1_dec.counter
                              && !if_slot1_dec.tlb
                              && !if_slot1_dec.exception
                              && !if_slot1_dec.cache
                              && !if_slot1_dec.barrier
                              && !if_slot1_dec.misc
                              && !if_slot1_inst_dec.cpucfg;
wire if_slot1_plain_load_fetch_safe = if_slot1_dec.valid_inst
                                    && (if_slot1_inst_dec.ld_b
                                     || if_slot1_inst_dec.ld_h
                                     || if_slot1_inst_dec.ld_w
                                     || if_slot1_inst_dec.ld_bu
                                     || if_slot1_inst_dec.ld_hu);
wire if_slot1_plain_store_fetch_safe = if_slot1_dec.valid_inst
                                     && (if_slot1_inst_dec.st_b
                                      || if_slot1_inst_dec.st_h
                                      || if_slot1_inst_dec.st_w);
wire if_slot1_fetch_queue_safe = if_slot1_dual_fetch_safe
`ifndef MYCPU_DISABLE_SLOT1_LOAD_FETCH
                              || if_slot1_plain_load_fetch_safe
`endif
`ifndef MYCPU_DISABLE_SLOT1_STORE_FETCH
                              || if_slot1_plain_store_fetch_safe
`endif
                              ;
fs_to_ds_bus_t fetchq_mem [0:FETCHQ_ENTRIES-1];
reg [FETCHQ_IDX_W-1:0] fetchq_head;
reg [FETCHQ_IDX_W-1:0] fetchq_tail;
reg [FETCHQ_IDX_W:0]   fetchq_count;
`ifdef MYCPU_ENABLE_PERF_COUNTER
`ifndef SYNTHESIS
localparam [3:0] PERF_SUPPLY_PAIR          = 4'd0;
localparam [3:0] PERF_SUPPLY_FQ_ONE        = 4'd1;
localparam [3:0] PERF_SUPPLY_ADJ_UNAVAIL   = 4'd2;
localparam [3:0] PERF_SUPPLY_ICACHE        = 4'd3;
localparam [3:0] PERF_SUPPLY_PRED_OR_EX    = 4'd4;
localparam [3:0] PERF_SUPPLY_QUEUE_SPACE   = 4'd5;
localparam [3:0] PERF_SUPPLY_REQUEST_GAP   = 4'd6;
localparam [3:0] PERF_SUPPLY_REDIRECT      = 4'd7;
localparam [3:0] PERF_SUPPLY_TYPE_DROP     = 4'd8;
localparam [3:0] PERF_SUPPLY_STALE_CANCEL  = 4'd9;
localparam [3:0] PERF_SUPPLY_OTHER         = 4'd10;
reg [3:0] perf_supply_reason_mem [0:FETCHQ_ENTRIES-1];
reg       perf_redirect_recovery;
reg       perf_adjacent_refetch_pending;
`endif
`endif

wire                   fetchq_empty = (fetchq_count == {FETCHQ_IDX_W+1{1'b0}});
wire                   fetchq_full  = (fetchq_count == FETCHQ_DEPTH);
wire                   fetchq_pop   = ds_allowin && !fetchq_empty && !fetch_ctrl.cancel_req;
wire                   fetchq_can_pop2 = fetchq_pop
                                      && ds_pop_two
                                      && (fetchq_count >= {{FETCHQ_IDX_W{1'b0}}, 1'b1} + {{FETCHQ_IDX_W{1'b0}}, 1'b1});
wire [FETCHQ_IDX_W:0]  fetchq_pop_count = fetchq_can_pop2
                                      ? ({{FETCHQ_IDX_W{1'b0}}, 1'b1} + {{FETCHQ_IDX_W{1'b0}}, 1'b1})
                                      : {{FETCHQ_IDX_W{1'b0}}, fetchq_pop};
wire [FETCHQ_IDX_W:0]  fetchq_count_after_pop = fetchq_count - fetchq_pop_count;
// Request/response capacity is intentionally derived only from registered FQ
// occupancy.  Do not borrow entries that ds_pop_two may free on this edge:
// ds_pop_two depends on the complete MEM/EX/ID allowin chain, and feeding that
// value back into inst_sram_req formed the routed DCache-to-ICache critical
// path.  The conservative rule can defer a request or the adjacent word for
// one cycle when the queue is nearly full, but it cannot overflow the queue.
wire [FETCHQ_IDX_W:0]  fetchq_reserved_count = fetchq_count
                                             + {{FETCHQ_IDX_W{1'b0}}, inst_req_pending};
wire                   fetchq_has_req_slot = (fetchq_reserved_count < FETCHQ_DEPTH);
wire                   fetchq_has_two_slots = (fetchq_count <= FETCHQ_TWO_FREE_LIMIT);
wire                   slot0_fetch_ex = fs_vaddr_ex | fs_error_faddr;
`ifdef MYCPU_ENABLE_LATE_STATIC_BTB_MISS
wire                   if_slot0_late_uncond = if_slot0_inst_dec.b | if_slot0_inst_dec.bl;
`ifdef MYCPU_ENABLE_AGREE_BHT
// BTB miss时没有可用的表内偏置，但指令已经返回，可直接使用条件分支
// 立即数符号位。对前向分支仍要求计数器处于强反偏置状态才做late
// taken预测；对当前2-bit编码，这对应00而不是01。
wire                   if_slot0_late_bht_taken = bpu_bht_positive
                                                   == inst_sram_rdata[25];
wire                   if_slot0_late_bht_strong = bht_counter[bpu_bht_idx][1]
                                                   == bht_counter[bpu_bht_idx][0];
`else
wire                   if_slot0_late_bht_taken = bpu_bht_taken;
`endif
wire                   if_slot0_late_cond = if_slot0_dec.branch_cmp
                                          && if_slot0_late_bht_taken
                                          && (inst_sram_rdata[25]
`ifdef MYCPU_ENABLE_AGREE_BHT
                                           || if_slot0_late_bht_strong);
`else
                                           || bht_counter[bpu_bht_idx][0]);
`endif
wire                   if_slot0_late_taken = !bpu_btb_hit
                                           && !slot0_fetch_ex
                                           && if_slot0_dec.valid_inst
                                           && (if_slot0_late_uncond || if_slot0_late_cond);
wire [31:0]            if_slot0_late_target = if_slot0_late_uncond
                                             ? fs_pc + {{4{inst_sram_rdata[9]}}, inst_sram_rdata[9:0],
                                                       inst_sram_rdata[25:10], 2'b0}
                                             : fs_pc + {{14{inst_sram_rdata[25]}}, inst_sram_rdata[25:10], 2'b0};
assign fetch_result_pred_taken = bpu_pred_taken | if_slot0_late_taken;
assign fetch_result_pred_target = bpu_pred_taken ? bpu_pred_target
                                : if_slot0_late_taken ? if_slot0_late_target
                                : fs_pc + 32'h4;
`else
assign fetch_result_pred_taken = bpu_pred_taken;
assign fetch_result_pred_target = bpu_pred_taken ? bpu_pred_target : fs_pc + 32'h4;
`endif
// The wide FQ payload RAM is written directly by data_ok.  A stale/cancelled
// response may overwrite an uncommitted slot, but the metadata below is not
// advanced, so that payload remains architecturally invisible.  This keeps the
// payload write-enable off the late cancel/decode cone.
wire                   fetchq_payload_write0 = inst_sram_data_ok;
wire                   fetchq_payload_write1 = inst_sram_data_ok && fetchq_has_two_slots;
wire                   fetchq_response_valid = inst_data_ok_valid;
wire                   fetchq_push0 = fetchq_response_valid;
wire                   fetchq_push1_normal = fetchq_response_valid
                                   && inst_sram_rdata_next_valid
                                   && fetchq_has_two_slots
                                   && if_slot0_dual_fetch_safe
                                   && if_slot1_fetch_queue_safe
                                   && !slot0_fetch_ex
                                   && !fetch_result_pred_taken;
wire                   fetchq_push1 = fetchq_push1_normal;
`ifdef MYCPU_ENABLE_PERF_COUNTER
wire                   perf_slot1_line_cross = fetchq_push0 && !inst_sram_rdata_next_valid;
wire                   perf_slot1_candidate = fetchq_push0 && inst_sram_rdata_next_valid;
wire                   perf_slot1_block_queue = perf_slot1_candidate && !fetchq_has_two_slots;
wire                   perf_slot1_block_pred_taken = perf_slot1_candidate
                                                   && fetchq_has_two_slots
                                                   && fs_pred_taken;
wire                   perf_slot1_block_exception = perf_slot1_candidate
                                                  && fetchq_has_two_slots
                                                  && !fs_pred_taken
                                                  && slot0_fetch_ex;
wire                   perf_slot1_block_not_simple = perf_slot1_candidate
                                                   && fetchq_has_two_slots
                                                   && !fs_pred_taken
                                                   && !slot0_fetch_ex
                                                   && !(if_slot0_dual_fetch_safe && if_slot1_fetch_queue_safe);
wire                   perf_slot1_not_simple_exception_like_w = perf_slot1_block_not_simple
                                                             && (!if_slot1_dec.valid_inst
                                                              || if_slot1_dec.exception
                                                              || if_slot1_dec.misc);
wire                   perf_slot1_not_simple_branch_w = perf_slot1_block_not_simple
                                                     && !perf_slot1_not_simple_exception_like_w
                                                     && if_slot1_dec.branch;
wire                   perf_slot1_not_simple_load_w = perf_slot1_block_not_simple
                                                   && !perf_slot1_not_simple_exception_like_w
                                                   && !perf_slot1_not_simple_branch_w
                                                   && if_slot1_dec.load;
wire                   perf_slot1_not_simple_store_w = perf_slot1_block_not_simple
                                                    && !perf_slot1_not_simple_exception_like_w
                                                    && !perf_slot1_not_simple_branch_w
                                                    && !perf_slot1_not_simple_load_w
                                                    && if_slot1_dec.store;
wire                   perf_slot1_not_simple_csr_tlb_w = perf_slot1_block_not_simple
                                                      && !perf_slot1_not_simple_exception_like_w
                                                      && !perf_slot1_not_simple_branch_w
                                                      && !perf_slot1_not_simple_load_w
                                                      && !perf_slot1_not_simple_store_w
                                                      && (if_slot1_dec.csr || if_slot1_dec.tlb
                                                       || if_slot1_dec.cache || if_slot1_dec.barrier
                                                       || if_slot1_dec.privileged);
wire                   perf_slot1_not_simple_muldiv_w = perf_slot1_block_not_simple
                                                     && !perf_slot1_not_simple_exception_like_w
                                                     && !perf_slot1_not_simple_branch_w
                                                     && !perf_slot1_not_simple_load_w
                                                     && !perf_slot1_not_simple_store_w
                                                     && !perf_slot1_not_simple_csr_tlb_w
                                                     && if_slot1_muldiv;
wire                   perf_slot1_not_simple_other_w = perf_slot1_block_not_simple
                                                    && !perf_slot1_not_simple_exception_like_w
                                                    && !perf_slot1_not_simple_branch_w
                                                    && !perf_slot1_not_simple_load_w
                                                    && !perf_slot1_not_simple_store_w
                                                    && !perf_slot1_not_simple_csr_tlb_w
                                                    && !perf_slot1_not_simple_muldiv_w;

`ifndef SYNTHESIS
// ID只能观察已经进入FQ的slot1。这里额外记录满足其余双word取指条件、
// 但因第二条指令类型被当前入队策略挡住的候选，作为扩展slot1类型的前端上界。
wire perf_v3_frontend_candidate_base = perf_window_count_en
                                      && perf_slot1_candidate
                                      && fetchq_has_two_slots
                                      && if_slot0_dual_fetch_safe
                                      && !slot0_fetch_ex
                                      && !fs_pred_taken;
wire perf_v3_frontend_cond_branch = perf_v3_frontend_candidate_base
                                   && if_slot1_dec.branch_cmp;
wire perf_v3_frontend_uncond_branch = perf_v3_frontend_candidate_base
                                     && (if_slot1_inst_dec.b
                                      || if_slot1_inst_dec.bl
                                      || if_slot1_inst_dec.jirl);
wire perf_v3_frontend_load = perf_v3_frontend_candidate_base
                            && if_slot1_plain_load_fetch_safe;
wire perf_v3_frontend_store = perf_v3_frontend_candidate_base
                             && if_slot1_plain_store_fetch_safe;
wire perf_v3_frontend_muldiv = perf_v3_frontend_candidate_base
                              && if_slot1_muldiv;

reg [31:0] perf_v3_frontend_cond_branch_cnt;
reg [31:0] perf_v3_frontend_uncond_branch_cnt;
reg [31:0] perf_v3_frontend_load_cnt;
reg [31:0] perf_v3_frontend_store_cnt;
reg [31:0] perf_v3_frontend_muldiv_cnt;
reg        perf_v3_frontend_dump_enabled;
reg [31:0] perf_m1_fq_occupancy_cnt [0:FETCHQ_ENTRIES];
reg [31:0] perf_m1_adjacent_available_cnt;
reg [31:0] perf_m1_adjacent_enqueued_cnt;
reg [31:0] perf_m1_adjacent_dropped_cnt;
reg [31:0] perf_m1_adjacent_refetched_cnt;
reg [31:0] perf_m1_frontend_single_issue_savable_cnt;
reg [31:0] perf_m1_redirect_supply_loss_cnt;
integer perf_m1_i;

initial begin
    perf_v3_frontend_dump_enabled = $test$plusargs("MYCPU_DUMP_PERF");
end

always @(posedge clk) begin
    if (reset) begin
        perf_v3_frontend_cond_branch_cnt   <= 32'b0;
        perf_v3_frontend_uncond_branch_cnt <= 32'b0;
        perf_v3_frontend_load_cnt          <= 32'b0;
        perf_v3_frontend_store_cnt         <= 32'b0;
        perf_v3_frontend_muldiv_cnt        <= 32'b0;
        for (perf_m1_i = 0; perf_m1_i <= FETCHQ_ENTRIES; perf_m1_i = perf_m1_i + 1)
            perf_m1_fq_occupancy_cnt[perf_m1_i] <= 32'b0;
        perf_m1_adjacent_available_cnt <= 32'b0;
        perf_m1_adjacent_enqueued_cnt <= 32'b0;
        perf_m1_adjacent_dropped_cnt <= 32'b0;
        perf_m1_adjacent_refetched_cnt <= 32'b0;
        perf_m1_frontend_single_issue_savable_cnt <= 32'b0;
        perf_m1_redirect_supply_loss_cnt <= 32'b0;
    end
    else begin
        if (perf_v3_frontend_cond_branch)
            perf_v3_frontend_cond_branch_cnt <= perf_v3_frontend_cond_branch_cnt + 32'b1;
        if (perf_v3_frontend_uncond_branch)
            perf_v3_frontend_uncond_branch_cnt <= perf_v3_frontend_uncond_branch_cnt + 32'b1;
        if (perf_v3_frontend_load)
            perf_v3_frontend_load_cnt <= perf_v3_frontend_load_cnt + 32'b1;
        if (perf_v3_frontend_store)
            perf_v3_frontend_store_cnt <= perf_v3_frontend_store_cnt + 32'b1;
        if (perf_v3_frontend_muldiv)
            perf_v3_frontend_muldiv_cnt <= perf_v3_frontend_muldiv_cnt + 32'b1;
        if (perf_window_count_en) begin
            perf_m1_fq_occupancy_cnt[fetchq_count] <= perf_m1_fq_occupancy_cnt[fetchq_count] + 32'b1;
            if (perf_slot1_candidate)
                perf_m1_adjacent_available_cnt <= perf_m1_adjacent_available_cnt + 32'b1;
            if (fetchq_push1)
                perf_m1_adjacent_enqueued_cnt <= perf_m1_adjacent_enqueued_cnt + 32'b1;
            if (perf_slot1_candidate && !fetchq_push1)
                perf_m1_adjacent_dropped_cnt <= perf_m1_adjacent_dropped_cnt + 32'b1;
            if (perf_adjacent_refetch_pending && inst_fetch_accept)
                perf_m1_adjacent_refetched_cnt <= perf_m1_adjacent_refetched_cnt + 32'b1;
            if (perf_slot1_block_not_simple && !fetchq_push1)
                perf_m1_frontend_single_issue_savable_cnt <= perf_m1_frontend_single_issue_savable_cnt + 32'b1;
            if (perf_redirect_recovery && fetchq_empty)
                perf_m1_redirect_supply_loss_cnt <= perf_m1_redirect_supply_loss_cnt + 32'b1;
        end
    end
end

final begin
    if (perf_v3_frontend_dump_enabled) begin
        $display("MYCPU_PERF_V3 frontend_candidate_conditional_branch=%0d", perf_v3_frontend_cond_branch_cnt);
        $display("MYCPU_PERF_V3 frontend_candidate_unconditional_branch=%0d", perf_v3_frontend_uncond_branch_cnt);
        $display("MYCPU_PERF_V3 frontend_candidate_load=%0d", perf_v3_frontend_load_cnt);
        $display("MYCPU_PERF_V3 frontend_candidate_store=%0d", perf_v3_frontend_store_cnt);
        $display("MYCPU_PERF_V3 frontend_candidate_muldiv=%0d", perf_v3_frontend_muldiv_cnt);
        for (perf_m1_i = 0; perf_m1_i <= FETCHQ_ENTRIES; perf_m1_i = perf_m1_i + 1)
            $display("MYCPU_PERF_M1 fq_occupancy_%0d=%0d", perf_m1_i, perf_m1_fq_occupancy_cnt[perf_m1_i]);
        $display("MYCPU_PERF_M1 adjacent_available=%0d", perf_m1_adjacent_available_cnt);
        $display("MYCPU_PERF_M1 adjacent_enqueued=%0d", perf_m1_adjacent_enqueued_cnt);
        $display("MYCPU_PERF_M1 adjacent_dropped=%0d", perf_m1_adjacent_dropped_cnt);
        $display("MYCPU_PERF_M1 adjacent_refetched=%0d", perf_m1_adjacent_refetched_cnt);
        $display("MYCPU_PERF_M1 frontend_single_issue_savable=%0d", perf_m1_frontend_single_issue_savable_cnt);
        $display("MYCPU_PERF_M1 redirect_supply_loss=%0d", perf_m1_redirect_supply_loss_cnt);
    end
end
`endif
`endif
wire [FETCHQ_IDX_W:0]  fetchq_push_count = {{FETCHQ_IDX_W{1'b0}}, fetchq_push0}
                                              + {{FETCHQ_IDX_W{1'b0}}, fetchq_push1};
wire [FETCHQ_IDX_W-1:0] fetchq_tail_next = fetchq_tail + fetchq_push_count[FETCHQ_IDX_W-1:0];
wire [FETCHQ_IDX_W-1:0] fetchq_tail_plus1 = fetchq_tail + {{FETCHQ_IDX_W-1{1'b0}}, 1'b1};
wire [FETCHQ_IDX_W-1:0] fetchq_head_plus1 = fetchq_head + {{FETCHQ_IDX_W-1{1'b0}}, 1'b1};

always @(posedge clk) begin
    if (fetchq_payload_write0)
        fetchq_mem[fetchq_tail] <= fs_to_ds_bus_slot0;
    if (fetchq_payload_write1)
        fetchq_mem[fetchq_tail_plus1] <= fs_to_ds_bus_slot1;

    if (reset || fetch_ctrl.cancel_req) begin
        fetchq_head  <= {FETCHQ_IDX_W{1'b0}};
        fetchq_tail  <= {FETCHQ_IDX_W{1'b0}};
        fetchq_count <= {FETCHQ_IDX_W+1{1'b0}};
    end
    else begin
        if (fetchq_push0) begin
`ifdef MYCPU_ENABLE_PERF_COUNTER
`ifndef SYNTHESIS
            perf_supply_reason_mem[fetchq_tail] <= fetchq_push1 ? PERF_SUPPLY_PAIR
                : !inst_sram_rdata_next_valid ? PERF_SUPPLY_ADJ_UNAVAIL
                : !fetchq_has_two_slots ? PERF_SUPPLY_QUEUE_SPACE
                : (fs_pred_taken || slot0_fetch_ex) ? PERF_SUPPLY_PRED_OR_EX
                : !(if_slot0_dual_fetch_safe && if_slot1_fetch_queue_safe) ? PERF_SUPPLY_TYPE_DROP
                : PERF_SUPPLY_OTHER;
`endif
`endif
        end
        if (fetchq_push1) begin
`ifdef MYCPU_ENABLE_PERF_COUNTER
`ifndef SYNTHESIS
            perf_supply_reason_mem[fetchq_tail_plus1] <= PERF_SUPPLY_REQUEST_GAP;
`endif
`endif
        end
        if (fetchq_push0 || fetchq_push1) begin
            fetchq_tail <= fetchq_tail_next;
        end

        if (fetchq_pop) begin
            fetchq_head <= fetchq_head + fetchq_pop_count[FETCHQ_IDX_W-1:0];
        end

        fetchq_count <= fetchq_count_after_pop + fetchq_push_count;
    end
end

`ifdef MYCPU_ENABLE_PERF_COUNTER
`ifndef SYNTHESIS
always @(posedge clk) begin
    if (reset) begin
        perf_redirect_recovery <= 1'b0;
        perf_adjacent_refetch_pending <= 1'b0;
    end
    else begin
        if (fetch_ctrl.cancel_req || fetch_ctrl.redirect_req) begin
            perf_redirect_recovery <= 1'b1;
            perf_adjacent_refetch_pending <= 1'b0;
        end
        else begin
            if (perf_redirect_recovery && !fetchq_empty)
                perf_redirect_recovery <= 1'b0;
            if (perf_slot1_block_not_simple && !fetchq_push1)
                perf_adjacent_refetch_pending <= 1'b1;
            else if (perf_adjacent_refetch_pending && inst_fetch_accept)
                perf_adjacent_refetch_pending <= 1'b0;
        end
    end
end

assign perf_frontend_supply_reason = (fetchq_count >= 2) ? PERF_SUPPLY_PAIR
                                   : perf_redirect_recovery ? PERF_SUPPLY_REDIRECT
                                   : (stale_fetch_pending || fetch_ctrl.cancel_req) ? PERF_SUPPLY_STALE_CANCEL
                                   : (inst_req_pending && !inst_sram_data_ok) ? PERF_SUPPLY_ICACHE
                                   : !fetchq_empty ? perf_supply_reason_mem[fetchq_head]
                                   : PERF_SUPPLY_FQ_ONE;
`else
assign perf_frontend_supply_reason = 4'd0;
`endif
`endif

`ifdef MYCPU_DEBUG_SLOT1_FETCH
always @(posedge clk) begin
    if (fetchq_push1) begin
        $display("MYCPU_SLOT1_PUSH pc=%08x inst=%08x slot0_pc=%08x slot0_inst=%08x load=%0d store=%0d alu=%0d cancel=%0d redirect=%0d slot0_ex=%0d stale=%0d head=%0d tail=%0d count=%0d",
                 fs_pc + 32'h4,
                 inst_sram_rdata_next,
                 fs_pc,
                 inst_sram_rdata,
                 if_slot1_plain_load_fetch_safe,
                 if_slot1_plain_store_fetch_safe,
                 if_slot1_dual_fetch_safe,
                 fetch_ctrl.cancel_req,
                 fetch_ctrl.redirect_req,
                 slot0_fetch_ex,
                 stale_fetch_pending,
                 fetchq_head,
                 fetchq_tail,
                 fetchq_count);
    end
end
`endif

`ifdef MYCPU_ENABLE_PERF_COUNTER
always @(posedge clk) begin
    if (reset || fetch_ctrl.cancel_req) begin
        perf_prev_pop_to_empty <= 1'b0;
        perf_prev_redirect <= 1'b0;
        perf_prev_req_accept_empty <= 1'b0;
        perf_prev_slot1_not_pushed <= 1'b0;
    end
    else begin
        perf_prev_pop_to_empty <= fetchq_pop && (fetchq_count_after_pop == {FETCHQ_IDX_W+1{1'b0}})
                               && (fetchq_push_count == {FETCHQ_IDX_W+1{1'b0}});
        perf_prev_redirect <= fetch_ctrl.redirect_req | redirect_pending;
        perf_prev_req_accept_empty <= inst_fetch_accept && fetchq_empty;
        perf_prev_slot1_not_pushed <= perf_slot1_candidate && !fetchq_push1;
    end
end
`endif

assign fs_to_ds_bus   = fetchq_mem[fetchq_head];
assign fs_to_ds_slot1_bus = fetchq_mem[fetchq_head_plus1];
assign fs_to_ds_slot1_valid = !fetch_ctrl.cancel_req
                            && (fetchq_count >= ({{FETCHQ_IDX_W{1'b0}}, 1'b1}
                                               + {{FETCHQ_IDX_W{1'b0}}, 1'b1}));
assign fs_ready_go    = inst_data_ok_valid;
assign fs_allowin     = fetchq_has_req_slot && ~stale_fetch_pending;
assign fs_to_ds_valid = !fetchq_empty && !fetch_ctrl.cancel_req;

always @(posedge clk) begin
    if (reset || fetch_ctrl.cancel_req || fetch_ctrl.redirect_req) begin
        seq_override_pending <= 1'b0;
    end
    else if (fetchq_push1_normal) begin
        seq_override_pending <= 1'b1;
    end
    else if (seq_override_pending && inst_fetch_accept) begin
        seq_override_pending <= 1'b0;
    end

    // seq_override_pending is the sole validity bit for this payload.  Keep
    // the 32-bit PC precomputed from the registered fetch PC instead of using
    // fetchq_push1_normal as its clock enable: that enable contains ICache tag
    // hit, returned-instruction decode and adjacent-word legality, and formed
    // the four 80 MHz failing paths to seq_override_pc_r[22:25]/CE.  The value
    // is architecturally invisible while pending is clear.
    seq_override_pc_r <= fs_pc + 32'h8;
end

// ============================================================================
// 5. pre-IF：nextpc选择和取指地址异常预判
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        fetch_fault_pending <=  1'b0;
        fetch_fault_pc_r <= 32'b0;
    end
    else if (inst_fetch_accept) begin
        fetch_fault_pending <= fetch_addr_adef | fetch_trans_ex;//adef:addr error on fetch
        fetch_fault_pc_r <= nextpc;
    end
end

assign to_fs_valid  = ~reset & pre_ready_go;
assign pre_ready_go = ~cancel_wait_data && inst_fetch_accept;//

// nextpc优先级：
//   1. fetch_redirect_active：异常/ERTN/IDLE/EX分支修正等会取消旧取指的强制重定向。
//   2. fetch_fault_pending：上一拍算出的取指地址异常，需要重试并把异常信息锁进IF。
//   3. BPU v1预测taken：BTB/RAS给出目标。
//   4. fs_pc + 4：普通顺序取指。
assign nextpc = fetch_redirect_active ? fetch_redirect_pc
              : fetch_fault_pending ? fetch_fault_pc_r
              : seq_override_pending ? seq_override_pc_r
              : fs_pred_taken       ? fs_pred_target
                                     : fs_pc + 32'h4;
// LA32R r1p04已取消“非PLV0访问高半地址触发地址错误”的指令集限制。
// 因此ADEF只处理取指PC非4字节对齐；高地址能否访问交给TLB/DMW/直接地址翻译规则决定。
assign fetch_addr_adef = |nextpc[1:0];

// TLB类取指异常只在没有ADEF时才上报，保证异常优先级为：
//   ADEF > TLBR/PIF/PPI。
// 这些ecode来自LoongArch架构异常编码，不是本项目自定义值：
//   TLBR=0x3f，PIF=0x03，PPI=0x07。
// ADEF本身不在这里编码；IF把fetch_addr_adef单独送到ID，ID再选择ADEF ecode=0x08。
// TODO: 迁移到SystemVerilog struct时，把fetch_addr_adef/fetch_trans_ex/fetch_trans_ecode
//       合成统一的取指异常包，例如{valid, ecode, badv}，减少IF->ID手写bus字段。
assign fetch_trans_ex = (trans_tlb_miss | trans_page_invalid | trans_priv_fault) && ~fetch_addr_adef;
assign fetch_trans_ecode = trans_tlb_miss     ? 6'h3f
                         : trans_page_invalid ? 6'h03
                         : trans_priv_fault   ? 6'h07
                                              : 6'h00;

// ============================================================================
// 6. IF流水寄存器
// ============================================================================
always @(posedge clk) begin
    if (reset) begin
        fs_vaddr_ex     <= 1'b0;
        fs_ecode        <= 6'b0;
        fs_error_faddr  <= 1'b0;
        fs_badv         <= 32'b0;
    end
    else if (inst_fetch_accept) begin
        fs_vaddr_ex     <= fetch_trans_ex;
        fs_ecode        <= fetch_trans_ecode;
        fs_error_faddr  <= fetch_addr_adef;
        // BADV只在fs_error_faddr/fs_vaddr_ex置位时才有意义。
        // 这里无条件保存nextpc，可以避免“异常 ? nextpc : 0”的长组合逻辑被映射到该寄存器复位端。
        fs_badv         <= nextpc;
    end
end

always @(posedge clk) begin
    if (reset) begin
        fs_valid <= 1'b0;
    end
    else if(fetch_ctrl.cancel_req) begin
        // 前端路径被redirect/cancel判定作废，IF级已经持有的指令不能再流向ID。
        fs_valid <= 1'b0;
    end
    else if (inst_sram_data_ok) begin
        fs_valid <= 1'b0;
    end
    else if (inst_fetch_accept) begin
        fs_valid <= 1'b1;
    end

    if (reset) begin
        fs_pc <= 32'h1bfffffc;  // 复位后顺序+4得到启动PC 0x1c000000
    end
    else if (inst_fetch_accept) begin
        fs_pc <= nextpc;
    end
end

// ============================================================================
// 7. 指令SRAM/cache请求输出
// ============================================================================
// fetch_ctrl.cancel_req本拍挡住新请求，避免刚收到redirect时还按旧nextpc发出取指。
// fetch_ctrl.hold_req用于IDLE等主动暂停；异常/IDLE期间还要避免CSR CRMD等状态未更新时误用旧翻译模式。
assign inst_sram_req   = fs_allowin && ~fetch_ctrl.cancel_req && ~fetch_ctrl.hold_req
                       && ~inst_req_pending;
assign inst_sram_addr  = next_paddr;

`ifdef MYCPU_ENABLE_PERF_COUNTER
wire perf_fetchq_empty_reason_old_resp = fetchq_empty && fetchq_old_resp_drop;
wire perf_fetchq_empty_reason_cancel = fetchq_empty
                                     && !perf_fetchq_empty_reason_old_resp
                                     && fetch_ctrl.cancel_req;
wire perf_fetchq_empty_reason_icache_wait = fetchq_empty
                                          && !perf_fetchq_empty_reason_old_resp
                                          && !perf_fetchq_empty_reason_cancel
                                          && inst_req_pending
                                          && !inst_sram_data_ok;
wire perf_fetchq_empty_reason_no_req = fetchq_empty
                                     && !perf_fetchq_empty_reason_old_resp
                                     && !perf_fetchq_empty_reason_cancel
                                     && !perf_fetchq_empty_reason_icache_wait
                                     && !inst_sram_req
                                     && !inst_req_pending;
wire perf_fetchq_empty_other_base = fetchq_empty
                                  && !perf_fetchq_empty_reason_old_resp
                                  && !perf_fetchq_empty_reason_cancel
                                  && !perf_fetchq_empty_reason_icache_wait
                                  && !perf_fetchq_empty_reason_no_req;
wire perf_fetchq_empty_other_wait_first_resp_w = perf_fetchq_empty_other_base
                                               && inst_sram_req
                                               && !inst_sram_addr_ok;
wire perf_fetchq_empty_other_single_outstanding_gap_w = perf_fetchq_empty_other_base
                                                     && !perf_fetchq_empty_other_wait_first_resp_w
                                                     && inst_fetch_accept;
wire perf_fetchq_empty_other_after_redirect_gap_w = perf_fetchq_empty_other_base
                                                 && !perf_fetchq_empty_other_wait_first_resp_w
                                                 && !perf_fetchq_empty_other_single_outstanding_gap_w
                                                 && (fetch_redirect_active || perf_prev_redirect);
wire perf_fetchq_empty_other_after_pop_w = perf_fetchq_empty_other_base
                                         && !perf_fetchq_empty_other_wait_first_resp_w
                                         && !perf_fetchq_empty_other_single_outstanding_gap_w
                                         && !perf_fetchq_empty_other_after_redirect_gap_w
                                         && perf_prev_pop_to_empty;
wire perf_fetchq_empty_other_id_faster_w = perf_fetchq_empty_other_base
                                         && !perf_fetchq_empty_other_wait_first_resp_w
                                         && !perf_fetchq_empty_other_single_outstanding_gap_w
                                         && !perf_fetchq_empty_other_after_redirect_gap_w
                                         && !perf_fetchq_empty_other_after_pop_w
                                         && ds_allowin
                                         && perf_prev_req_accept_empty;
wire perf_fetchq_empty_other_slot1_not_pushed_w = perf_fetchq_empty_other_base
                                                && !perf_fetchq_empty_other_wait_first_resp_w
                                                && !perf_fetchq_empty_other_single_outstanding_gap_w
                                                && !perf_fetchq_empty_other_after_redirect_gap_w
                                                && !perf_fetchq_empty_other_after_pop_w
                                                && !perf_fetchq_empty_other_id_faster_w
                                                && perf_prev_slot1_not_pushed;
wire perf_fetchq_empty_other_no_supply_w = perf_fetchq_empty_other_base
                                         && !perf_fetchq_empty_other_wait_first_resp_w
                                         && !perf_fetchq_empty_other_single_outstanding_gap_w
                                         && !perf_fetchq_empty_other_after_redirect_gap_w
                                         && !perf_fetchq_empty_other_after_pop_w
                                         && !perf_fetchq_empty_other_id_faster_w
                                         && !perf_fetchq_empty_other_slot1_not_pushed_w
                                         && !fetchq_push0;
wire perf_fetchq_empty_other_unknown_w = perf_fetchq_empty_other_base
                                       && !perf_fetchq_empty_other_wait_first_resp_w
                                       && !perf_fetchq_empty_other_single_outstanding_gap_w
                                       && !perf_fetchq_empty_other_after_redirect_gap_w
                                       && !perf_fetchq_empty_other_after_pop_w
                                       && !perf_fetchq_empty_other_id_faster_w
                                       && !perf_fetchq_empty_other_slot1_not_pushed_w
                                       && !perf_fetchq_empty_other_no_supply_w;
wire bpu_update_replaces_valid = bpu_update.valid && bpu_update.is_branch && btb_valid[bpu_update_btb_idx];
wire bpu_update_same_tag = bpu_update_replaces_valid && (btb_tag[bpu_update_btb_idx] == bpu_update_tag);
wire bpu_update_different_tag = bpu_update_replaces_valid && (btb_tag[bpu_update_btb_idx] != bpu_update_tag);
wire [3:0] bpu_lookup_bucket = bpu_lookup_idx[3:0];
wire [3:0] bpu_update_bucket = bpu_update_btb_idx[3:0];
genvar perf_btb_bucket_i;
generate
    for (perf_btb_bucket_i = 0; perf_btb_bucket_i < 16; perf_btb_bucket_i = perf_btb_bucket_i + 1) begin : gen_perf_btb_bucket
        assign perf_btb_hit_index_bucket[perf_btb_bucket_i] = perf_btb_hit && (bpu_lookup_bucket == perf_btb_bucket_i[3:0]);
        assign perf_btb_miss_index_bucket[perf_btb_bucket_i] = perf_btb_miss && (bpu_lookup_bucket == perf_btb_bucket_i[3:0]);
        assign perf_btb_update_index_bucket[perf_btb_bucket_i] = perf_btb_update_total && (bpu_update_bucket == perf_btb_bucket_i[3:0]);
    end
endgenerate
assign perf_if_wait_data          = fs_valid && !inst_sram_data_ok && !fetch_ctrl.cancel_req;
assign perf_if_backpressure       = fetchq_full && !fetchq_pop;
assign perf_inst_req_fire         = inst_fetch_accept;
assign perf_fetchq_push           = fetchq_push_count[1:0];
assign perf_fetchq_pop            = fetchq_pop;
assign perf_fetchq_full_cycle     = fetchq_full;
assign perf_fetchq_empty_cycle    = fetchq_empty;
assign perf_fetchq_flush          = fetch_ctrl.cancel_req;
assign perf_fetchq_old_resp_drop  = fetchq_old_resp_drop;
assign perf_btb_lookup            = inst_fetch_accept;
assign perf_btb_hit               = inst_fetch_accept && bpu_btb_hit;
assign perf_btb_miss              = inst_fetch_accept && !bpu_btb_hit;
assign perf_bht_lookup            = inst_fetch_accept && bpu_btb_hit && btb_is_cond[bpu_lookup_idx];
assign perf_bht_taken_pred        = perf_bht_lookup && bpu_bht_taken;
assign perf_bht_not_taken_pred    = perf_bht_lookup && !bpu_bht_taken;
assign perf_ras_push              = bpu_update.valid && bpu_update.is_branch
                                  && bpu_update.taken && bpu_update.is_call
                                  && (ras_sp < RAS_DEPTH);
assign perf_ras_pop               = bpu_update.valid && bpu_update.is_branch
                                  && bpu_update.taken && bpu_update.is_return
                                  && ras_has_entry;
assign perf_ras_empty_pop         = bpu_update.valid && bpu_update.is_branch
                                  && bpu_update.taken && bpu_update.is_return
                                  && !ras_has_entry;
assign perf_ras_overflow          = bpu_update.valid && bpu_update.is_branch
                                  && bpu_update.taken && bpu_update.is_call
                                  && !(ras_sp < RAS_DEPTH);
assign perf_fetchq_empty_by_icache_wait = perf_fetchq_empty_reason_icache_wait;
assign perf_fetchq_empty_by_old_resp_drop = perf_fetchq_empty_reason_old_resp;
assign perf_fetchq_empty_by_no_inst_req = perf_fetchq_empty_reason_no_req;
assign perf_fetchq_empty_by_if_cancel_or_refetch = perf_fetchq_empty_reason_cancel;
assign perf_fetchq_empty_by_other = perf_fetchq_empty_other_base;
assign perf_inst_addr_ok_wait     = inst_sram_req && !inst_sram_addr_ok;
assign perf_inst_data_ok_wait     = inst_req_pending && !inst_sram_data_ok;
assign perf_inst_data_ok_valid    = inst_data_ok_valid;
assign perf_same_line_slot1_valid = perf_slot1_candidate;
assign perf_same_line_slot1_pushed = fetchq_push1;
assign perf_same_line_slot1_blocked_by_queue_space = perf_slot1_block_queue;
assign perf_same_line_slot1_blocked_by_pred_taken = perf_slot1_block_pred_taken;
assign perf_same_line_slot1_blocked_by_not_simple = perf_slot1_block_not_simple;
assign perf_same_line_slot1_blocked_by_line_cross = perf_slot1_line_cross;
assign perf_same_line_slot1_blocked_by_exception = perf_slot1_block_exception;
assign perf_btb_update_total = bpu_update.valid && bpu_update.is_branch;
assign perf_btb_update_cond_taken = perf_btb_update_total && bpu_update.is_cond && bpu_update.taken;
assign perf_btb_update_cond_not_taken = perf_btb_update_total && bpu_update.is_cond && !bpu_update.taken;
assign perf_btb_update_uncond = perf_btb_update_total && !bpu_update.is_cond;
assign perf_btb_update_call = perf_btb_update_total && bpu_update.is_call;
assign perf_btb_update_jirl = perf_btb_update_total && bpu_update.is_jirl;
assign perf_btb_update_ret = perf_btb_update_total && bpu_update.is_return;
assign perf_btb_update_pc_bit2_0 = perf_btb_update_total && !bpu_update.pc[2];
assign perf_btb_update_pc_bit2_1 = perf_btb_update_total && bpu_update.pc[2];
assign perf_btb_replace_valid_entry = bpu_update_replaces_valid;
assign perf_btb_replace_invalid_entry = perf_btb_update_total && !btb_valid[bpu_update_btb_idx];
assign perf_btb_replace_same_tag = bpu_update_same_tag;
assign perf_btb_replace_different_tag = bpu_update_different_tag;
assign perf_btb_update_index_collision = bpu_update_different_tag;
assign perf_fetchq_empty_other_after_pop = perf_fetchq_empty_other_after_pop_w;
assign perf_fetchq_empty_other_wait_first_resp = perf_fetchq_empty_other_wait_first_resp_w;
assign perf_fetchq_empty_other_single_outstanding_gap = perf_fetchq_empty_other_single_outstanding_gap_w;
assign perf_fetchq_empty_other_after_redirect_gap = perf_fetchq_empty_other_after_redirect_gap_w;
assign perf_fetchq_empty_other_no_queue_supply = perf_fetchq_empty_other_no_supply_w;
assign perf_fetchq_empty_other_id_consumes_faster_than_fetch = perf_fetchq_empty_other_id_faster_w;
assign perf_fetchq_empty_other_slot1_not_pushed = perf_fetchq_empty_other_slot1_not_pushed_w;
assign perf_fetchq_empty_other_unknown = perf_fetchq_empty_other_unknown_w;
assign perf_slot1_not_simple_branch = perf_slot1_not_simple_branch_w;
assign perf_slot1_not_simple_load = perf_slot1_not_simple_load_w;
assign perf_slot1_not_simple_store = perf_slot1_not_simple_store_w;
assign perf_slot1_not_simple_csr_tlb = perf_slot1_not_simple_csr_tlb_w;
assign perf_slot1_not_simple_muldiv = perf_slot1_not_simple_muldiv_w;
assign perf_slot1_not_simple_exception_like = perf_slot1_not_simple_exception_like_w;
assign perf_slot1_not_simple_other = perf_slot1_not_simple_other_w;
`endif

assign fs_inst         = inst_sram_rdata;

// ============================================================================
// 8. 取指地址翻译/TLB裁剪边界
// ============================================================================
// 这一段集中处理IF级nextpc的VA->PA翻译、TLB查询端口0和DMW。
// 后续若按测试集裁掉MMU/TLB，优先从这里和上方fetch_trans_*异常生成逻辑一起包宏。
`ifdef MYCPU_DISABLE_TLB_MMU
assign next_paddr = nextpc;
assign trans_priv_fault   = 1'b0;
assign trans_page_invalid = 1'b0;
assign trans_tlb_miss     = 1'b0;
assign fetch_tlb_req.vppn     = 19'b0;
assign fetch_tlb_req.va_bit12 = 1'b0;
assign fetch_tlb_req.asid     = 10'b0;
`else
vaddr_trans inst_vaddr(
    .crmd_da      (fetch_trans_csr.crmd_da  ),
    .crmd_pg      (fetch_trans_csr.crmd_pg  ),
    .crmd_plv     (fetch_trans_csr.crmd_plv ),
    .crmd_datm    (2'b0      ),
    .asid         (fetch_trans_csr.asid     ),
    // 直接映射窗口
    .dmw0_plv0    (fetch_trans_csr.dmw0_plv0),
    .dmw0_plv3    (fetch_trans_csr.dmw0_plv3),
    .dmw0_mat     (2'b0      ),
    .dmw1_plv0    (fetch_trans_csr.dmw1_plv0),
    .dmw1_plv3    (fetch_trans_csr.dmw1_plv3),
    .dmw1_mat     (2'b0      ),
    .dmw0_vseg    (fetch_trans_csr.dmw0_vseg),
    .dmw0_pseg    (fetch_trans_csr.dmw0_pseg),
    .dmw1_vseg    (fetch_trans_csr.dmw1_vseg),
    .dmw1_pseg    (fetch_trans_csr.dmw1_pseg),
    // TLB查询key
    .s_vppn       (fetch_tlb_req.vppn    ),
    .s_va_bit12   (fetch_tlb_req.va_bit12),
    .s_asid       (fetch_tlb_req.asid     ),
    .s_found      (fetch_tlb_resp.found ),
    .s_ppn        (fetch_tlb_resp.ppn   ),
    .s_ps         (fetch_tlb_resp.ps    ),
    .s_plv        (fetch_tlb_resp.plv   ),
    .s_mat        (fetch_tlb_resp.mat   ),
    .s_d          (fetch_tlb_resp.d     ),
    .s_v          (fetch_tlb_resp.v     ),
    // 翻译结果
    .vaddr        (nextpc    ),
    .paddr        (next_paddr),
    .mem_type     (          ),
    .trans_direct (          ),
    .trans_dmw0   (          ),
    .trans_dmw1   (          ),
    .trans_tlb    (          ),
    .ex_plv       (trans_priv_fault   ),
    .ex_v         (trans_page_invalid ),
    .ex_d         (          ),
    .miss         (trans_tlb_miss     )
);
`endif

endmodule
