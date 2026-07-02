`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module if_stage(
    input  wire                        clk            ,
    input  wire                        reset          ,
    // 与ID级的流水线握手：ID能接收新指令时拉高
    input  wire                        ds_allowin     ,
    // IF -> ID流水线寄存总线：包含取回指令、PC和取指异常信息
    output wire                        fs_to_ds_valid ,
    output wire fs_to_ds_bus_t         fs_to_ds_bus   ,
    // 只读取指口：req/addr发请求，addr_ok表示请求被接收，data_ok表示rdata有效
    output wire       inst_sram_req  ,
    output wire[31:0] inst_sram_addr ,
    input  wire[31:0] inst_sram_rdata,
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
    // 性能计数事件：只提供组合脉冲，真正计数器集中在core里。
    output wire       perf_if_wait_data,
    output wire       perf_if_backpressure,
    output wire       perf_inst_req_fire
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
// 1.1 BPU v5: BTB + multi-table TAGE + small SC + loop predictor + RAS
// ============================================================================
localparam BTB_ENTRIES = 64;
localparam BTB_IDX_W   = 6;
localparam BTB_TAG_W   = 32 - BTB_IDX_W - 2;
localparam BPU_HISTORY_W = `MYCPU_BPU_HISTORY_W;
localparam BIMODAL_ENTRIES = 64;
localparam BIMODAL_IDX_W   = 6;
localparam PHT_ENTRIES = 64;
localparam PHT_IDX_W   = 6;
localparam CHOICE_ENTRIES = 64;
localparam CHOICE_IDX_W   = 6;
localparam TAGE_ENTRIES = 32;
localparam TAGE_IDX_W   = 5;
localparam TAGE_TAG_W   = 7;
localparam SC_ENTRIES = 64;
localparam SC_IDX_W   = 6;
localparam LOOP_ENTRIES = 16;
localparam LOOP_IDX_W   = 4;
localparam LOOP_TAG_W   = 12;
localparam RAS_ENTRIES = 8;
localparam RAS_IDX_W   = 3;
localparam [RAS_IDX_W:0] RAS_DEPTH = RAS_ENTRIES;

reg                  btb_valid     [0:BTB_ENTRIES-1];
reg [BTB_TAG_W-1:0] btb_tag       [0:BTB_ENTRIES-1];
reg [31:0]          btb_target    [0:BTB_ENTRIES-1];
reg                  btb_is_cond   [0:BTB_ENTRIES-1];
reg                  btb_is_return [0:BTB_ENTRIES-1];
reg [1:0]            bimodal_counter [0:BIMODAL_ENTRIES-1];
reg [1:0]            pht_counter   [0:PHT_ENTRIES-1];
reg [1:0]            choice_counter [0:CHOICE_ENTRIES-1];
reg                  tage0_valid   [0:TAGE_ENTRIES-1];
reg                  tage1_valid   [0:TAGE_ENTRIES-1];
reg                  tage2_valid   [0:TAGE_ENTRIES-1];
reg                  tage3_valid   [0:TAGE_ENTRIES-1];
reg [TAGE_TAG_W-1:0] tage0_tag     [0:TAGE_ENTRIES-1];
reg [TAGE_TAG_W-1:0] tage1_tag     [0:TAGE_ENTRIES-1];
reg [TAGE_TAG_W-1:0] tage2_tag     [0:TAGE_ENTRIES-1];
reg [TAGE_TAG_W-1:0] tage3_tag     [0:TAGE_ENTRIES-1];
reg [1:0]            tage0_ctr     [0:TAGE_ENTRIES-1];
reg [1:0]            tage1_ctr     [0:TAGE_ENTRIES-1];
reg [1:0]            tage2_ctr     [0:TAGE_ENTRIES-1];
reg [1:0]            tage3_ctr     [0:TAGE_ENTRIES-1];
reg [1:0]            tage0_useful  [0:TAGE_ENTRIES-1];
reg [1:0]            tage1_useful  [0:TAGE_ENTRIES-1];
reg [1:0]            tage2_useful  [0:TAGE_ENTRIES-1];
reg [1:0]            tage3_useful  [0:TAGE_ENTRIES-1];
reg [1:0]            sc_counter    [0:SC_ENTRIES-1];
reg                  loop_valid    [0:LOOP_ENTRIES-1];
reg [LOOP_TAG_W-1:0] loop_tag      [0:LOOP_ENTRIES-1];
reg [7:0]            loop_iter     [0:LOOP_ENTRIES-1];
reg [7:0]            loop_curr     [0:LOOP_ENTRIES-1];
reg [1:0]            loop_conf     [0:LOOP_ENTRIES-1];
reg [BPU_HISTORY_W-1:0] global_history;
reg [31:0]           ras_stack     [0:RAS_ENTRIES-1];
reg [RAS_IDX_W:0]    ras_sp;

wire                   ras_has_entry  = (ras_sp != {RAS_IDX_W+1{1'b0}});
wire [RAS_IDX_W-1:0]   ras_top_idx    = ras_sp[RAS_IDX_W-1:0] - {{RAS_IDX_W-1{1'b0}}, 1'b1};

wire [BTB_IDX_W-1:0]   bpu_fetch_idx = nextpc[BTB_IDX_W+1:2];
wire [BTB_TAG_W-1:0]   bpu_fetch_tag = nextpc[31:BTB_IDX_W+2];
wire [BIMODAL_IDX_W-1:0] bpu_fetch_bimodal_idx = nextpc[BIMODAL_IDX_W+1:2];
wire [PHT_IDX_W-1:0]   bpu_fetch_pht_idx = nextpc[PHT_IDX_W+1:2] ^ global_history[PHT_IDX_W-1:0];
wire [CHOICE_IDX_W-1:0] bpu_fetch_choice_idx = global_history[CHOICE_IDX_W-1:0];
wire [TAGE_IDX_W-1:0]  bpu_fetch_tage0_idx = nextpc[TAGE_IDX_W+1:2]
                                           ^ global_history[TAGE_IDX_W-1:0];
wire [TAGE_IDX_W-1:0]  bpu_fetch_tage1_idx = nextpc[TAGE_IDX_W+1:2]
                                           ^ global_history[TAGE_IDX_W-1:0]
                                           ^ global_history[2*TAGE_IDX_W-1:TAGE_IDX_W];
wire [TAGE_IDX_W-1:0]  bpu_fetch_tage2_idx = nextpc[TAGE_IDX_W+1:2]
                                           ^ global_history[TAGE_IDX_W-1:0]
                                           ^ global_history[2*TAGE_IDX_W-1:TAGE_IDX_W]
                                           ^ {3'b0, global_history[BPU_HISTORY_W-1:2*TAGE_IDX_W]};
wire [TAGE_IDX_W-1:0]  bpu_fetch_tage3_idx = nextpc[TAGE_IDX_W+1:2]
                                           ^ global_history[TAGE_IDX_W-1:0]
                                           ^ global_history[2*TAGE_IDX_W-1:TAGE_IDX_W]
                                           ^ global_history[3*TAGE_IDX_W-1:2*TAGE_IDX_W];
wire [TAGE_TAG_W-1:0]  bpu_fetch_tage0_tag = nextpc[TAGE_TAG_W+6:7]
                                           ^ {{TAGE_TAG_W-4{1'b0}}, global_history[3:0]};
wire [TAGE_TAG_W-1:0]  bpu_fetch_tage1_tag = nextpc[TAGE_TAG_W+6:7]
                                           ^ global_history[TAGE_TAG_W-1:0];
wire [TAGE_TAG_W-1:0]  bpu_fetch_tage2_tag = nextpc[TAGE_TAG_W+6:7]
                                           ^ global_history[TAGE_TAG_W-1:0]
                                           ^ global_history[BPU_HISTORY_W-1:BPU_HISTORY_W-TAGE_TAG_W];
wire [TAGE_TAG_W-1:0]  bpu_fetch_tage3_tag = nextpc[TAGE_TAG_W+6:7]
                                           ^ global_history[TAGE_TAG_W-1:0]
                                           ^ global_history[BPU_HISTORY_W-1:BPU_HISTORY_W-TAGE_TAG_W]
                                           ^ {global_history[2:0], global_history[6:3]};
wire [SC_IDX_W-1:0]    bpu_fetch_sc_idx = nextpc[SC_IDX_W+1:2]
                                           ^ global_history[SC_IDX_W-1:0]
                                           ^ global_history[2*SC_IDX_W-1:SC_IDX_W]
                                           ^ {{SC_IDX_W-4{1'b0}}, global_history[BPU_HISTORY_W-1:2*SC_IDX_W]};
wire [LOOP_IDX_W-1:0]  bpu_fetch_loop_idx = nextpc[LOOP_IDX_W+1:2];
wire [LOOP_TAG_W-1:0]  bpu_fetch_loop_tag = nextpc[LOOP_TAG_W+5:6];
wire                   bpu_fetch_btb_hit = btb_valid[bpu_fetch_idx]
                                         && (btb_tag[bpu_fetch_idx] == bpu_fetch_tag);
wire                   bpu_fetch_bimodal_taken = bimodal_counter[bpu_fetch_bimodal_idx][1];
wire                   bpu_fetch_pht_taken = pht_counter[bpu_fetch_pht_idx][1];
wire                   bpu_fetch_use_gshare = choice_counter[bpu_fetch_choice_idx][1];
wire                   bpu_fetch_cond_taken = bpu_fetch_use_gshare ? bpu_fetch_pht_taken
                                                                   : bpu_fetch_bimodal_taken;
wire                   bpu_fetch_tage0_hit = tage0_valid[bpu_fetch_tage0_idx]
                                           && (tage0_tag[bpu_fetch_tage0_idx] == bpu_fetch_tage0_tag);
wire                   bpu_fetch_tage1_hit = tage1_valid[bpu_fetch_tage1_idx]
                                           && (tage1_tag[bpu_fetch_tage1_idx] == bpu_fetch_tage1_tag);
wire                   bpu_fetch_tage2_hit = tage2_valid[bpu_fetch_tage2_idx]
                                           && (tage2_tag[bpu_fetch_tage2_idx] == bpu_fetch_tage2_tag);
wire                   bpu_fetch_tage3_hit = tage3_valid[bpu_fetch_tage3_idx]
                                           && (tage3_tag[bpu_fetch_tage3_idx] == bpu_fetch_tage3_tag);
wire [1:0]             bpu_fetch_tage_ctr = bpu_fetch_tage3_hit ? tage3_ctr[bpu_fetch_tage3_idx]
                                           : bpu_fetch_tage2_hit ? tage2_ctr[bpu_fetch_tage2_idx]
                                           : bpu_fetch_tage1_hit ? tage1_ctr[bpu_fetch_tage1_idx]
                                           : bpu_fetch_tage0_hit ? tage0_ctr[bpu_fetch_tage0_idx]
                                                                 : (bpu_fetch_cond_taken ? 2'b10 : 2'b01);
wire                   bpu_fetch_tage_taken = bpu_fetch_tage3_hit ? tage3_ctr[bpu_fetch_tage3_idx][1]
                                           : bpu_fetch_tage2_hit ? tage2_ctr[bpu_fetch_tage2_idx][1]
                                           : bpu_fetch_tage1_hit ? tage1_ctr[bpu_fetch_tage1_idx][1]
                                           : bpu_fetch_tage0_hit ? tage0_ctr[bpu_fetch_tage0_idx][1]
                                                                 : bpu_fetch_cond_taken;
wire                   bpu_fetch_tage_weak = (bpu_fetch_tage_ctr == 2'b01)
                                           || (bpu_fetch_tage_ctr == 2'b10);
wire                   bpu_fetch_sc_taken = sc_counter[bpu_fetch_sc_idx][1];
wire                   bpu_fetch_sc_strong = (sc_counter[bpu_fetch_sc_idx] == 2'b00)
                                           || (sc_counter[bpu_fetch_sc_idx] == 2'b11);
wire                   bpu_fetch_sc_override = bpu_fetch_sc_strong
                                            && bpu_fetch_tage_weak
                                            && (bpu_fetch_sc_taken != bpu_fetch_tage_taken);
wire                   bpu_fetch_sc_corrected_taken = bpu_fetch_sc_override
                                                   ? bpu_fetch_sc_taken
                                                   : bpu_fetch_tage_taken;
wire                   bpu_fetch_loop_hit = loop_valid[bpu_fetch_loop_idx]
                                         && (loop_tag[bpu_fetch_loop_idx] == bpu_fetch_loop_tag);
wire                   bpu_fetch_loop_confident = bpu_fetch_loop_hit
                                               && loop_conf[bpu_fetch_loop_idx][1]
                                               && (loop_iter[bpu_fetch_loop_idx] != 8'b0);
wire                   bpu_fetch_loop_taken = (loop_curr[bpu_fetch_loop_idx] + 8'd1)
                                           != loop_iter[bpu_fetch_loop_idx];
wire                   bpu_fetch_final_cond_taken = bpu_fetch_loop_confident
                                                 ? bpu_fetch_loop_taken
                                                 : bpu_fetch_sc_corrected_taken;
wire [31:0]            bpu_fetch_ras_top = ras_has_entry ? ras_stack[ras_top_idx]
                                                          : btb_target[bpu_fetch_idx];
wire                   bpu_fetch_pred_taken = bpu_fetch_btb_hit
                                            && (!btb_is_cond[bpu_fetch_idx] || bpu_fetch_final_cond_taken);
wire [31:0]            bpu_fetch_pred_target = (btb_is_return[bpu_fetch_idx] && ras_has_entry)
                                             ? bpu_fetch_ras_top
                                             : btb_target[bpu_fetch_idx];

wire [BTB_IDX_W-1:0] bpu_update_btb_idx = bpu_update.pc[BTB_IDX_W+1:2];
wire [BTB_TAG_W-1:0] bpu_update_tag     = bpu_update.pc[31:BTB_IDX_W+2];
wire [BIMODAL_IDX_W-1:0] bpu_update_bimodal_idx = bpu_update.pc[BIMODAL_IDX_W+1:2];
wire [PHT_IDX_W-1:0] bpu_update_pht_idx = bpu_update.pc[PHT_IDX_W+1:2]
                                        ^ bpu_update.history[PHT_IDX_W-1:0];
wire [CHOICE_IDX_W-1:0] bpu_update_choice_idx = bpu_update.history[CHOICE_IDX_W-1:0];
wire [TAGE_IDX_W-1:0] bpu_update_tage0_idx = bpu_update.pc[TAGE_IDX_W+1:2]
                                           ^ bpu_update.history[TAGE_IDX_W-1:0];
wire [TAGE_IDX_W-1:0] bpu_update_tage1_idx = bpu_update.pc[TAGE_IDX_W+1:2]
                                           ^ bpu_update.history[TAGE_IDX_W-1:0]
                                           ^ bpu_update.history[2*TAGE_IDX_W-1:TAGE_IDX_W];
wire [TAGE_IDX_W-1:0] bpu_update_tage2_idx = bpu_update.pc[TAGE_IDX_W+1:2]
                                           ^ bpu_update.history[TAGE_IDX_W-1:0]
                                           ^ bpu_update.history[2*TAGE_IDX_W-1:TAGE_IDX_W]
                                           ^ {3'b0, bpu_update.history[BPU_HISTORY_W-1:2*TAGE_IDX_W]};
wire [TAGE_IDX_W-1:0] bpu_update_tage3_idx = bpu_update.pc[TAGE_IDX_W+1:2]
                                           ^ bpu_update.history[TAGE_IDX_W-1:0]
                                           ^ bpu_update.history[2*TAGE_IDX_W-1:TAGE_IDX_W]
                                           ^ bpu_update.history[3*TAGE_IDX_W-1:2*TAGE_IDX_W];
wire [TAGE_TAG_W-1:0] bpu_update_tage0_tag = bpu_update.pc[TAGE_TAG_W+6:7]
                                           ^ {{TAGE_TAG_W-4{1'b0}}, bpu_update.history[3:0]};
wire [TAGE_TAG_W-1:0] bpu_update_tage1_tag = bpu_update.pc[TAGE_TAG_W+6:7]
                                           ^ bpu_update.history[TAGE_TAG_W-1:0];
wire [TAGE_TAG_W-1:0] bpu_update_tage2_tag = bpu_update.pc[TAGE_TAG_W+6:7]
                                           ^ bpu_update.history[TAGE_TAG_W-1:0]
                                           ^ bpu_update.history[BPU_HISTORY_W-1:BPU_HISTORY_W-TAGE_TAG_W];
wire [TAGE_TAG_W-1:0] bpu_update_tage3_tag = bpu_update.pc[TAGE_TAG_W+6:7]
                                           ^ bpu_update.history[TAGE_TAG_W-1:0]
                                           ^ bpu_update.history[BPU_HISTORY_W-1:BPU_HISTORY_W-TAGE_TAG_W]
                                           ^ {bpu_update.history[2:0], bpu_update.history[6:3]};
wire [SC_IDX_W-1:0] bpu_update_sc_idx = bpu_update.pc[SC_IDX_W+1:2]
                                      ^ bpu_update.history[SC_IDX_W-1:0]
                                      ^ bpu_update.history[2*SC_IDX_W-1:SC_IDX_W]
                                      ^ {{SC_IDX_W-4{1'b0}}, bpu_update.history[BPU_HISTORY_W-1:2*SC_IDX_W]};
wire [LOOP_IDX_W-1:0] bpu_update_loop_idx = bpu_update.pc[LOOP_IDX_W+1:2];
wire [LOOP_TAG_W-1:0] bpu_update_loop_tag = bpu_update.pc[LOOP_TAG_W+5:6];
wire bpu_update_bimodal_pred = bimodal_counter[bpu_update_bimodal_idx][1];
wire bpu_update_gshare_pred  = pht_counter[bpu_update_pht_idx][1];
wire bpu_update_base_pred = choice_counter[bpu_update_choice_idx][1]
                          ? bpu_update_gshare_pred
                          : bpu_update_bimodal_pred;
wire bpu_update_tage0_hit = tage0_valid[bpu_update_tage0_idx]
                          && (tage0_tag[bpu_update_tage0_idx] == bpu_update_tage0_tag);
wire bpu_update_tage1_hit = tage1_valid[bpu_update_tage1_idx]
                          && (tage1_tag[bpu_update_tage1_idx] == bpu_update_tage1_tag);
wire bpu_update_tage2_hit = tage2_valid[bpu_update_tage2_idx]
                          && (tage2_tag[bpu_update_tage2_idx] == bpu_update_tage2_tag);
wire bpu_update_tage3_hit = tage3_valid[bpu_update_tage3_idx]
                          && (tage3_tag[bpu_update_tage3_idx] == bpu_update_tage3_tag);
wire bpu_update_tage0_pred = tage0_ctr[bpu_update_tage0_idx][1];
wire bpu_update_tage1_pred = tage1_ctr[bpu_update_tage1_idx][1];
wire bpu_update_tage2_pred = tage2_ctr[bpu_update_tage2_idx][1];
wire bpu_update_tage3_pred = tage3_ctr[bpu_update_tage3_idx][1];
wire bpu_update_tage_pred = bpu_update_tage3_hit ? bpu_update_tage3_pred
                          : bpu_update_tage2_hit ? bpu_update_tage2_pred
                          : bpu_update_tage1_hit ? bpu_update_tage1_pred
                          : bpu_update_tage0_hit ? bpu_update_tage0_pred
                                                 : bpu_update_base_pred;
wire bpu_update_tage_alt_pred = bpu_update_tage3_hit ? (bpu_update_tage2_hit ? bpu_update_tage2_pred
                                                      : bpu_update_tage1_hit ? bpu_update_tage1_pred
                                                      : bpu_update_tage0_hit ? bpu_update_tage0_pred
                                                                             : bpu_update_base_pred)
                              : bpu_update_tage2_hit ? (bpu_update_tage1_hit ? bpu_update_tage1_pred
                                                      : bpu_update_tage0_hit ? bpu_update_tage0_pred
                                                                             : bpu_update_base_pred)
                              : bpu_update_tage1_hit ? (bpu_update_tage0_hit ? bpu_update_tage0_pred
                                                                             : bpu_update_base_pred)
                                                     : bpu_update_base_pred;
wire bpu_update_loop_hit = loop_valid[bpu_update_loop_idx]
                        && (loop_tag[bpu_update_loop_idx] == bpu_update_loop_tag);
wire bpu_update_backward_cond = bpu_update.is_cond
                             && (bpu_update.target[31:2] < bpu_update.pc[31:2]);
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
reg         fs_br_pred_taken;
reg  [31:0] fs_br_pred_target;
reg  [BPU_HISTORY_W-1:0] fs_br_pred_history;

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
reg  inst_req_pending;
reg  stale_fetch_pending;       // 已取消旧取指，但旧data_ok还没回来；回来后只丢弃不用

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
wire       inst_req_unreturned = inst_req_pending; // 已发出取指请求，但data_ok还没回来
wire       cancel_wait_data    = fetch_ctrl.cancel_req && inst_req_unreturned; // 旧请求已发出，接口无cancel，只能等返回后丢
wire       inst_data_ok_valid  = inst_sram_data_ok && !stale_fetch_pending //数据有效当且仅当数据返回且没有被声明过期（stale）
                               && !cancel_wait_data;//且没有正好在返回的时候被取消（因为此时stale状态还未被更新）
wire       fetch_redirect_active = redirect_pending | fetch_ctrl.redirect_req;//有待执行的重定向：本拍新请求，或过去锁存的pending
wire[31:0] fetch_redirect_pc   = fetch_ctrl.redirect_req ? fetch_ctrl.redirect_target//新重定向请求优先
                                                    : redirect_target_r;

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
    else if(fetch_ctrl.redirect_req && ~pre_ready_go) begin
        // 前端暂时发不出去时，锁存core已经仲裁好的重定向目标PC。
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
        global_history <= {BPU_HISTORY_W{1'b0}};
        for (bpu_i = 0; bpu_i < BTB_ENTRIES; bpu_i = bpu_i + 1) begin
            btb_valid[bpu_i]     <= 1'b0;
            btb_tag[bpu_i]       <= {BTB_TAG_W{1'b0}};
            btb_target[bpu_i]    <= 32'b0;
            btb_is_cond[bpu_i]   <= 1'b0;
            btb_is_return[bpu_i] <= 1'b0;
        end
        for (bpu_i = 0; bpu_i < BIMODAL_ENTRIES; bpu_i = bpu_i + 1) begin
            bimodal_counter[bpu_i] <= 2'b10;
        end
        for (bpu_i = 0; bpu_i < PHT_ENTRIES; bpu_i = bpu_i + 1) begin
            pht_counter[bpu_i] <= 2'b10;
        end
        for (bpu_i = 0; bpu_i < CHOICE_ENTRIES; bpu_i = bpu_i + 1) begin
            choice_counter[bpu_i] <= 2'b01;
        end
        for (bpu_i = 0; bpu_i < TAGE_ENTRIES; bpu_i = bpu_i + 1) begin
            tage0_valid[bpu_i]  <= 1'b0;
            tage1_valid[bpu_i]  <= 1'b0;
            tage2_valid[bpu_i]  <= 1'b0;
            tage3_valid[bpu_i]  <= 1'b0;
            tage0_tag[bpu_i]    <= {TAGE_TAG_W{1'b0}};
            tage1_tag[bpu_i]    <= {TAGE_TAG_W{1'b0}};
            tage2_tag[bpu_i]    <= {TAGE_TAG_W{1'b0}};
            tage3_tag[bpu_i]    <= {TAGE_TAG_W{1'b0}};
            tage0_ctr[bpu_i]    <= 2'b10;
            tage1_ctr[bpu_i]    <= 2'b10;
            tage2_ctr[bpu_i]    <= 2'b10;
            tage3_ctr[bpu_i]    <= 2'b10;
            tage0_useful[bpu_i] <= 2'b00;
            tage1_useful[bpu_i] <= 2'b00;
            tage2_useful[bpu_i] <= 2'b00;
            tage3_useful[bpu_i] <= 2'b00;
        end
        for (bpu_i = 0; bpu_i < SC_ENTRIES; bpu_i = bpu_i + 1) begin
            sc_counter[bpu_i] <= 2'b10;
        end
        for (bpu_i = 0; bpu_i < LOOP_ENTRIES; bpu_i = bpu_i + 1) begin
            loop_valid[bpu_i] <= 1'b0;
            loop_tag[bpu_i]   <= {LOOP_TAG_W{1'b0}};
            loop_iter[bpu_i]  <= 8'b0;
            loop_curr[bpu_i]  <= 8'b0;
            loop_conf[bpu_i]  <= 2'b00;
        end
        for (bpu_i = 0; bpu_i < RAS_ENTRIES; bpu_i = bpu_i + 1) begin
            ras_stack[bpu_i] <= 32'b0;
        end
    end
    else if (bpu_update.valid) begin
        if (bpu_update.is_branch) begin
            btb_valid[bpu_update_btb_idx]     <= 1'b1;
            btb_tag[bpu_update_btb_idx]       <= bpu_update_tag;
            btb_target[bpu_update_btb_idx]    <= bpu_update.target;
            btb_is_cond[bpu_update_btb_idx]   <= bpu_update.is_cond;
            btb_is_return[bpu_update_btb_idx] <= bpu_update.is_return;

            if (bpu_update.is_cond) begin
                if (bpu_update.taken && (bimodal_counter[bpu_update_bimodal_idx] != 2'b11)) begin
                    bimodal_counter[bpu_update_bimodal_idx] <= bimodal_counter[bpu_update_bimodal_idx] + 2'b01;
                end
                else if (!bpu_update.taken && (bimodal_counter[bpu_update_bimodal_idx] != 2'b00)) begin
                    bimodal_counter[bpu_update_bimodal_idx] <= bimodal_counter[bpu_update_bimodal_idx] - 2'b01;
                end

                if (bpu_update.taken && (pht_counter[bpu_update_pht_idx] != 2'b11)) begin
                    pht_counter[bpu_update_pht_idx] <= pht_counter[bpu_update_pht_idx] + 2'b01;
                end
                else if (!bpu_update.taken && (pht_counter[bpu_update_pht_idx] != 2'b00)) begin
                    pht_counter[bpu_update_pht_idx] <= pht_counter[bpu_update_pht_idx] - 2'b01;
                end

                if (bpu_update_bimodal_pred != bpu_update_gshare_pred) begin
                    if ((bpu_update_gshare_pred == bpu_update.taken)
                     && (choice_counter[bpu_update_choice_idx] != 2'b11)) begin
                        choice_counter[bpu_update_choice_idx] <= choice_counter[bpu_update_choice_idx] + 2'b01;
                    end
                    else if ((bpu_update_bimodal_pred == bpu_update.taken)
                          && (choice_counter[bpu_update_choice_idx] != 2'b00)) begin
                        choice_counter[bpu_update_choice_idx] <= choice_counter[bpu_update_choice_idx] - 2'b01;
                    end
                end

                if (bpu_update.taken && (sc_counter[bpu_update_sc_idx] != 2'b11)) begin
                    sc_counter[bpu_update_sc_idx] <= sc_counter[bpu_update_sc_idx] + 2'b01;
                end
                else if (!bpu_update.taken && (sc_counter[bpu_update_sc_idx] != 2'b00)) begin
                    sc_counter[bpu_update_sc_idx] <= sc_counter[bpu_update_sc_idx] - 2'b01;
                end

                if (bpu_update_tage3_hit) begin
                    if (bpu_update.taken && (tage3_ctr[bpu_update_tage3_idx] != 2'b11)) begin
                        tage3_ctr[bpu_update_tage3_idx] <= tage3_ctr[bpu_update_tage3_idx] + 2'b01;
                    end
                    else if (!bpu_update.taken && (tage3_ctr[bpu_update_tage3_idx] != 2'b00)) begin
                        tage3_ctr[bpu_update_tage3_idx] <= tage3_ctr[bpu_update_tage3_idx] - 2'b01;
                    end

                    if (bpu_update_tage_pred != bpu_update_tage_alt_pred) begin
                        if ((bpu_update_tage_pred == bpu_update.taken) && (tage3_useful[bpu_update_tage3_idx] != 2'b11)) begin
                            tage3_useful[bpu_update_tage3_idx] <= tage3_useful[bpu_update_tage3_idx] + 2'b01;
                        end
                        else if ((bpu_update_tage_alt_pred == bpu_update.taken) && (tage3_useful[bpu_update_tage3_idx] != 2'b00)) begin
                            tage3_useful[bpu_update_tage3_idx] <= tage3_useful[bpu_update_tage3_idx] - 2'b01;
                        end
                    end
                end
                else if (bpu_update_tage2_hit) begin
                    if (bpu_update.taken && (tage2_ctr[bpu_update_tage2_idx] != 2'b11)) begin
                        tage2_ctr[bpu_update_tage2_idx] <= tage2_ctr[bpu_update_tage2_idx] + 2'b01;
                    end
                    else if (!bpu_update.taken && (tage2_ctr[bpu_update_tage2_idx] != 2'b00)) begin
                        tage2_ctr[bpu_update_tage2_idx] <= tage2_ctr[bpu_update_tage2_idx] - 2'b01;
                    end

                    if (bpu_update_tage_pred != bpu_update_tage_alt_pred) begin
                        if ((bpu_update_tage_pred == bpu_update.taken) && (tage2_useful[bpu_update_tage2_idx] != 2'b11)) begin
                            tage2_useful[bpu_update_tage2_idx] <= tage2_useful[bpu_update_tage2_idx] + 2'b01;
                        end
                        else if ((bpu_update_tage_alt_pred == bpu_update.taken) && (tage2_useful[bpu_update_tage2_idx] != 2'b00)) begin
                            tage2_useful[bpu_update_tage2_idx] <= tage2_useful[bpu_update_tage2_idx] - 2'b01;
                        end
                    end
                end
                else if (bpu_update_tage1_hit) begin
                    if (bpu_update.taken && (tage1_ctr[bpu_update_tage1_idx] != 2'b11)) begin
                        tage1_ctr[bpu_update_tage1_idx] <= tage1_ctr[bpu_update_tage1_idx] + 2'b01;
                    end
                    else if (!bpu_update.taken && (tage1_ctr[bpu_update_tage1_idx] != 2'b00)) begin
                        tage1_ctr[bpu_update_tage1_idx] <= tage1_ctr[bpu_update_tage1_idx] - 2'b01;
                    end

                    if (bpu_update_tage_pred != bpu_update_tage_alt_pred) begin
                        if ((bpu_update_tage_pred == bpu_update.taken) && (tage1_useful[bpu_update_tage1_idx] != 2'b11)) begin
                            tage1_useful[bpu_update_tage1_idx] <= tage1_useful[bpu_update_tage1_idx] + 2'b01;
                        end
                        else if ((bpu_update_tage_alt_pred == bpu_update.taken) && (tage1_useful[bpu_update_tage1_idx] != 2'b00)) begin
                            tage1_useful[bpu_update_tage1_idx] <= tage1_useful[bpu_update_tage1_idx] - 2'b01;
                        end
                    end
                end
                else if (bpu_update_tage0_hit) begin
                    if (bpu_update.taken && (tage0_ctr[bpu_update_tage0_idx] != 2'b11)) begin
                        tage0_ctr[bpu_update_tage0_idx] <= tage0_ctr[bpu_update_tage0_idx] + 2'b01;
                    end
                    else if (!bpu_update.taken && (tage0_ctr[bpu_update_tage0_idx] != 2'b00)) begin
                        tage0_ctr[bpu_update_tage0_idx] <= tage0_ctr[bpu_update_tage0_idx] - 2'b01;
                    end

                    if (bpu_update_tage_pred != bpu_update_tage_alt_pred) begin
                        if ((bpu_update_tage_pred == bpu_update.taken) && (tage0_useful[bpu_update_tage0_idx] != 2'b11)) begin
                            tage0_useful[bpu_update_tage0_idx] <= tage0_useful[bpu_update_tage0_idx] + 2'b01;
                        end
                        else if ((bpu_update_tage_alt_pred == bpu_update.taken) && (tage0_useful[bpu_update_tage0_idx] != 2'b00)) begin
                            tage0_useful[bpu_update_tage0_idx] <= tage0_useful[bpu_update_tage0_idx] - 2'b01;
                        end
                    end
                end

                if (bpu_update_tage_pred != bpu_update.taken) begin
                    if (!bpu_update_tage0_hit || (tage0_useful[bpu_update_tage0_idx] == 2'b00)) begin
                        tage0_valid[bpu_update_tage0_idx]  <= 1'b1;
                        tage0_tag[bpu_update_tage0_idx]    <= bpu_update_tage0_tag;
                        tage0_ctr[bpu_update_tage0_idx]    <= bpu_update.taken ? 2'b10 : 2'b01;
                        tage0_useful[bpu_update_tage0_idx] <= 2'b00;
                    end
                    else if (!bpu_update_tage1_hit || (tage1_useful[bpu_update_tage1_idx] == 2'b00)) begin
                        tage1_valid[bpu_update_tage1_idx]  <= 1'b1;
                        tage1_tag[bpu_update_tage1_idx]    <= bpu_update_tage1_tag;
                        tage1_ctr[bpu_update_tage1_idx]    <= bpu_update.taken ? 2'b10 : 2'b01;
                        tage1_useful[bpu_update_tage1_idx] <= 2'b00;
                    end
                    else if (!bpu_update_tage2_hit || (tage2_useful[bpu_update_tage2_idx] == 2'b00)) begin
                        tage2_valid[bpu_update_tage2_idx]  <= 1'b1;
                        tage2_tag[bpu_update_tage2_idx]    <= bpu_update_tage2_tag;
                        tage2_ctr[bpu_update_tage2_idx]    <= bpu_update.taken ? 2'b10 : 2'b01;
                        tage2_useful[bpu_update_tage2_idx] <= 2'b00;
                    end
                    else if (!bpu_update_tage3_hit || (tage3_useful[bpu_update_tage3_idx] == 2'b00)) begin
                        tage3_valid[bpu_update_tage3_idx]  <= 1'b1;
                        tage3_tag[bpu_update_tage3_idx]    <= bpu_update_tage3_tag;
                        tage3_ctr[bpu_update_tage3_idx]    <= bpu_update.taken ? 2'b10 : 2'b01;
                        tage3_useful[bpu_update_tage3_idx] <= 2'b00;
                    end
                    else begin
                        tage0_useful[bpu_update_tage0_idx] <= tage0_useful[bpu_update_tage0_idx] - 2'b01;
                        tage1_useful[bpu_update_tage1_idx] <= tage1_useful[bpu_update_tage1_idx] - 2'b01;
                        tage2_useful[bpu_update_tage2_idx] <= tage2_useful[bpu_update_tage2_idx] - 2'b01;
                        tage3_useful[bpu_update_tage3_idx] <= tage3_useful[bpu_update_tage3_idx] - 2'b01;
                    end
                end

                if (bpu_update_backward_cond) begin
                    if (bpu_update_loop_hit) begin
                        if (bpu_update.taken) begin
                            if (loop_curr[bpu_update_loop_idx] != 8'hff) begin
                                loop_curr[bpu_update_loop_idx] <= loop_curr[bpu_update_loop_idx] + 8'd1;
                            end
                        end
                        else begin
                            if (loop_iter[bpu_update_loop_idx] == (loop_curr[bpu_update_loop_idx] + 8'd1)) begin
                                if (loop_conf[bpu_update_loop_idx] != 2'b11) begin
                                    loop_conf[bpu_update_loop_idx] <= loop_conf[bpu_update_loop_idx] + 2'b01;
                                end
                            end
                            else begin
                                loop_iter[bpu_update_loop_idx] <= loop_curr[bpu_update_loop_idx] + 8'd1;
                                if (loop_conf[bpu_update_loop_idx] != 2'b00) begin
                                    loop_conf[bpu_update_loop_idx] <= loop_conf[bpu_update_loop_idx] - 2'b01;
                                end
                            end
                            loop_curr[bpu_update_loop_idx] <= 8'b0;
                        end
                    end
                    else begin
                        loop_valid[bpu_update_loop_idx] <= 1'b1;
                        loop_tag[bpu_update_loop_idx]   <= bpu_update_loop_tag;
                        loop_iter[bpu_update_loop_idx]  <= 8'b0;
                        loop_curr[bpu_update_loop_idx]  <= bpu_update.taken ? 8'd1 : 8'b0;
                        loop_conf[bpu_update_loop_idx]  <= 2'b00;
                    end
                end

                global_history <= {global_history[BPU_HISTORY_W-2:0], bpu_update.taken};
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

// ============================================================================
// 4. IF->ID暂存
// ============================================================================
// IF->ID总线暂存：IF取到指令但ID暂时不能接收时使用
wire fs_to_ds_bus_t fs_to_ds_bus_pack = '{
    vaddr_ex    : fs_vaddr_ex,
    ecode       : fs_ecode,
    badv        : fs_badv,
    error_faddr : fs_error_faddr,
    inst        : fs_inst,
    pc          : fs_pc,
    br_pred_taken  : fs_br_pred_taken,
    br_pred_target : fs_br_pred_target,
    br_pred_history: fs_br_pred_history
};
fs_to_ds_bus_t fs_to_ds_bus_r;
reg            fs_to_ds_bus_r_valid;//记录bus里是否有未被取走的数据，应该和bus_r同生共死

	always @(posedge clk) begin
	    if(reset | fetch_redirect_active | stale_fetch_pending) begin
	        // SV assignment pattern：对struct每个字段按自身宽度填0，避免再手写总线宽度宏。
	        fs_to_ds_bus_r <= '{default: '0};
	        fs_to_ds_bus_r_valid <= 1'b0;
	    end
    else if(fs_ready_go && ~ds_allowin) begin//只存有用的数据
        fs_to_ds_bus_r <= fs_to_ds_bus;
        fs_to_ds_bus_r_valid <= 1'b1;
    end
    else if(ds_allowin) begin
        fs_to_ds_bus_r_valid <= 1'b0;
    end
end

assign fs_to_ds_bus = fs_to_ds_bus_r_valid ? fs_to_ds_bus_r
                                            : fs_to_ds_bus_pack;

// IF流水线握手输出。放在IF->ID暂存之后，因为fs_ready_go依赖fs_to_ds_bus_r_valid。
assign fs_ready_go    = inst_data_ok_valid | fs_to_ds_bus_r_valid;
assign fs_allowin     = (!fs_valid || fs_ready_go & ds_allowin) && ~stale_fetch_pending;//等待陈旧指令返回以后丢掉
assign fs_to_ds_valid =  fs_valid & fs_ready_go;

// ============================================================================
// 5. pre-IF：nextpc选择和取指地址异常预判
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        fetch_fault_pending <=  1'b0;
        fetch_fault_pc_r <= 32'b0;
    end
    else begin
        fetch_fault_pending <= fetch_addr_adef | fetch_trans_ex;//adef:addr error on fetch
        fetch_fault_pc_r <= nextpc;
    end
end

assign to_fs_valid  = ~reset & pre_ready_go;
assign pre_ready_go = ~cancel_wait_data && inst_fetch_accept;//

// nextpc优先级：
//   1. fetch_redirect_active：异常/ERTN/IDLE/EX分支修正等会取消旧取指的强制重定向。
//   2. fetch_fault_pending：上一拍算出的取指地址异常，需要重试并把异常信息锁进IF。
//   3. BPU v5预测taken：使用当前IF指令已经锁存的预测快照，保证EX校验的预测和实际取路一致。
//   4. fs_pc + 4：普通顺序取指。
assign nextpc = fetch_redirect_active ? fetch_redirect_pc
              : fetch_fault_pending ? fetch_fault_pc_r
              : fs_br_pred_taken    ? fs_br_pred_target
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
        fs_br_pred_taken  <= 1'b0;
        fs_br_pred_target <= 32'b0;
        fs_br_pred_history <= {BPU_HISTORY_W{1'b0}};
    end
    else if (to_fs_valid & fs_allowin) begin
        fs_vaddr_ex     <= fetch_trans_ex;
        fs_ecode        <= fetch_trans_ecode;
        fs_error_faddr  <= fetch_addr_adef;
        // BADV只在fs_error_faddr/fs_vaddr_ex置位时才有意义。
        // 这里无条件保存nextpc，可以避免“异常 ? nextpc : 0”的长组合逻辑被映射到该寄存器复位端。
        fs_badv         <= nextpc;
        fs_br_pred_taken  <= bpu_fetch_pred_taken;
        fs_br_pred_target <= bpu_fetch_pred_taken
                           ? bpu_fetch_pred_target
                           : (nextpc + 32'h4);
        fs_br_pred_history <= global_history;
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
    else if (fs_allowin) begin
        fs_valid <= to_fs_valid;
    end

    if (reset) begin
        fs_pc <= 32'h1bfffffc;  // 复位后顺序+4得到启动PC 0x1c000000
    end
    else if (to_fs_valid & fs_allowin) begin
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
assign perf_if_wait_data    = fs_valid && !fs_ready_go && !fetch_ctrl.cancel_req;
assign perf_if_backpressure = fs_valid && fs_ready_go && !ds_allowin;
assign perf_inst_req_fire   = inst_fetch_accept;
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
    .ex_plv       (trans_priv_fault   ),
    .ex_v         (trans_page_invalid ),
    .ex_d         (          ),
    .miss         (trans_tlb_miss     )
);
`endif

endmodule
