// 取指级：完成PC选择、分支预测、地址翻译和Fetch Queue管理。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module if_stage(                                                                                    // 定义 if_stage 模块。
    input  wire                        clk            ,                                             // 声明模块端口 clk。
    input  wire                        reset          ,                                             // 声明模块端口 reset。
    // 与ID级的流水线握手：ID能接收新指令时拉高
    input  wire                        ds_allowin     ,                                             // 声明模块端口 ds_allowin。
    input  wire                        ds_pop_two     ,                                             // 声明模块端口 ds_pop_two。
    // IF -> ID流水线寄存总线：包含取回指令、PC和取指异常信息
    output wire                        fs_to_ds_valid ,                                             // 声明模块端口 fs_to_ds_valid。
    output wire fs_to_ds_bus_t         fs_to_ds_bus   ,                                             // 声明模块端口 fs_to_ds_bus_t、fs_to_ds_bus。
    output wire                        fs_to_ds_slot1_valid,                                        // 声明模块端口 fs_to_ds_slot1_valid。
    output wire fs_to_ds_bus_t         fs_to_ds_slot1_bus,                                          // 声明模块端口 fs_to_ds_bus_t、fs_to_ds_slot1_bus。
    // 只读取指口：req/addr发请求，addr_ok表示请求被接收，data_ok表示rdata有效
    output wire       inst_sram_req  ,                                                              // 声明模块端口 inst_sram_req。
    output wire[31:0] inst_sram_addr ,                                                              // 声明模块端口 inst_sram_addr。
    output wire[31:0] inst_request_vaddr,                                                           // 声明模块端口 inst_request_vaddr。
    input  wire[31:0] inst_sram_rdata,                                                              // 声明模块端口 inst_sram_rdata。
    input  wire[31:0] inst_sram_rdata_next,                                                         // 声明模块端口 inst_sram_rdata_next。
    input  wire       inst_sram_rdata_next_valid,                                                   // 声明模块端口 inst_sram_rdata_next_valid。
    input  wire       inst_sram_addr_ok,                                                            // 声明模块端口 inst_sram_addr_ok。
    input  wire       inst_sram_data_ok,                                                            // 声明模块端口 inst_sram_data_ok。
    // 前端统一控制：异常/ERTN/refetch/IDLE/EX分支等原因已在core内仲裁好，字段含义见mycpu_bus_types.svh
    input  wire fetch_front_ctrl_t  fetch_ctrl      ,                                               // 声明模块端口 fetch_front_ctrl_t、fetch_ctrl。
    // 取指地址翻译使用的CSR/DMW状态，字段含义见mycpu_bus_types.svh
    input  wire fetch_trans_csr_t   fetch_trans_csr ,                                               // 声明模块端口 fetch_trans_csr_t、fetch_trans_csr。
    // TLB查询端口0：IF给出查询key，TLB返回命中项属性，字段含义见mycpu_bus_types.svh
    output wire tlb_search_req_t    fetch_tlb_req   ,                                               // 声明模块端口 tlb_search_req_t、fetch_tlb_req。
    input  wire tlb_search_resp_t   fetch_tlb_resp  ,                                               // 声明模块端口 tlb_search_resp_t、fetch_tlb_resp。
    // EX级回传的BPU训练信息：只在IF内部更新BTB/BHT/RAS，不参与异常/CSR重定向仲裁
    input  wire bpu_update_t        bpu_update                                                      // 声明模块端口 bpu_update_t、bpu_update。
    // 其他冲刷/重定向原因不要直接接进IF；请先在core内合成上面的前端控制信号
);

// 结构化端口不再拆成一堆同名wire；主体逻辑直接使用fetch_ctrl.xxx/fetch_trans_csr.xxx。
// 这样字段来源更明显，也避免迁移接口时把字段注释丢在旧散线旁边。

// ============================================================================
// 1. IF流水线握手和PC状态
// ============================================================================
wire        to_fs_valid;                                                                            // 声明内部信号 to_fs_valid。
wire        pre_ready_go;                                                                           // 声明内部信号 pre_ready_go。
reg         fs_valid;                                                                               // 声明内部信号 fs_valid。
wire        fs_ready_go;                                                                            // 声明内部信号 fs_ready_go。
wire        fs_allowin;                                                                             // 声明内部信号 fs_allowin。

wire [31:0] nextpc;                                                                                 // 声明内部信号 nextpc。
wire [31:0] next_paddr;                                                                             // 声明内部信号 next_paddr。

wire [31:0] fs_inst;                                                                                // 声明内部信号 fs_inst。
reg  [31:0] fs_pc;                                                                                  // 声明内部信号 fs_pc。

// ============================================================================
// 1.1 BPU v1: BTB + 2-bit BHT + RAS
// ============================================================================
localparam BTB_ENTRIES = 128;                                                                       // 定义本模块使用的常量或状态编码。
localparam BTB_IDX_W   = 7;                                                                         // 定义本模块使用的常量或状态编码。
localparam BTB_TAG_W   = 32 - BTB_IDX_W - 2;                                                        // 定义本模块使用的常量或状态编码。
localparam BHT_ENTRIES = 128;                                                                       // 定义本模块使用的常量或状态编码。
localparam BHT_IDX_W   = 7;                                                                         // 定义本模块使用的常量或状态编码。
localparam FETCHQ_ENTRIES = 4;                                                                      // 定义本模块使用的常量或状态编码。
localparam FETCHQ_IDX_W   = 2;                                                                      // 定义本模块使用的常量或状态编码。
localparam [FETCHQ_IDX_W:0] FETCHQ_DEPTH = FETCHQ_ENTRIES;                                          // 定义本模块使用的常量或状态编码。
localparam [FETCHQ_IDX_W:0] FETCHQ_TWO_FREE_LIMIT =                                                 // 定义本模块使用的常量或状态编码。
    FETCHQ_DEPTH - {{FETCHQ_IDX_W{1'b0}}, 1'b1} - {{FETCHQ_IDX_W{1'b0}}, 1'b1};
localparam RAS_ENTRIES = 8;                                                                         // 定义本模块使用的常量或状态编码。
localparam RAS_IDX_W   = 3;                                                                         // 定义本模块使用的常量或状态编码。
localparam [RAS_IDX_W:0] RAS_DEPTH = RAS_ENTRIES;                                                   // 定义本模块使用的常量或状态编码。

reg                  btb_valid     [0:BTB_ENTRIES-1];                                               // 声明内部信号 btb_valid。
reg [BTB_TAG_W-1:0] btb_tag       [0:BTB_ENTRIES-1];                                                // 声明内部信号 btb_tag。
reg [31:0]          btb_target    [0:BTB_ENTRIES-1];                                                // 声明内部信号 btb_target。
reg                  btb_is_cond   [0:BTB_ENTRIES-1];                                               // 声明内部信号 btb_is_cond。
reg                  btb_is_return [0:BTB_ENTRIES-1];                                               // 声明内部信号 btb_is_return。
reg [1:0]            bht_counter   [0:BHT_ENTRIES-1];                                               // 声明内部信号 bht_counter。
reg                    fs_pred_ready_r;                                                             // 声明内部信号 fs_pred_ready_r。
reg                    fs_pred_taken_r;                                                             // 声明内部信号 fs_pred_taken_r。
reg [31:0]             fs_pred_target_r;                                                            // 声明内部信号 fs_pred_target_r。
reg [31:0]           ras_stack     [0:RAS_ENTRIES-1];                                               // 声明内部信号 ras_stack。
reg [RAS_IDX_W:0]    ras_sp;                                                                        // 声明内部信号 ras_sp。

wire [BTB_IDX_W-1:0]   bpu_lookup_idx = fs_pc[BTB_IDX_W+1:2];                                       // 声明内部信号 bpu_lookup_idx、fs_pc。
wire [BTB_TAG_W-1:0]   bpu_lookup_tag = fs_pc[31:BTB_IDX_W+2];                                      // 声明内部信号 bpu_lookup_tag、fs_pc。
wire [BHT_IDX_W-1:0]   bpu_bht_idx    = fs_pc[BHT_IDX_W+1:2];                                       // 声明内部信号 bpu_bht_idx、fs_pc。
wire                   bpu_btb_hit    = btb_valid[bpu_lookup_idx]                                   // 声明内部信号 bpu_btb_hit、btb_valid。
                                      && (btb_tag[bpu_lookup_idx] == bpu_lookup_tag);
wire                   bpu_bht_positive = bht_counter[bpu_bht_idx][1];                              // 声明内部信号 bpu_bht_positive、bht_counter。
wire                   bpu_bht_taken  = bpu_bht_positive;                                           // 声明内部信号 bpu_bht_taken、bpu_bht_positive。
wire                   bpu_cond_dir_taken = bpu_bht_taken;                                          // 声明内部信号 bpu_cond_dir_taken、bpu_bht_taken。
wire                   ras_has_entry  = (ras_sp != {RAS_IDX_W+1{1'b0}});                            // 声明内部信号 ras_sp、RAS_IDX_W、b0。
wire [RAS_IDX_W-1:0]   ras_top_idx    = ras_sp[RAS_IDX_W-1:0] - {{RAS_IDX_W-1{1'b0}}, 1'b1};        // 声明内部信号 RAS_IDX_W、b0、b1。
wire [31:0]            ras_top        = ras_has_entry ? ras_stack[ras_top_idx] : btb_target[bpu_lookup_idx]; // 声明内部信号 ras_has_entry、ras_stack、btb_target。
wire                   bpu_pred_taken = bpu_btb_hit                                                 // 声明内部信号 bpu_pred_taken、bpu_btb_hit。
                                      && (!btb_is_cond[bpu_lookup_idx] || bpu_cond_dir_taken);
wire [31:0]            bpu_pred_target = (btb_is_return[bpu_lookup_idx] && ras_has_entry)           // 声明内部信号 bpu_pred_target、btb_is_return、ras_has_entry。
                                       ? ras_top
                                       : btb_target[bpu_lookup_idx];
wire                   fs_pred_taken = fs_pred_ready_r ? fs_pred_taken_r : bpu_pred_taken;          // 声明内部信号 fs_pred_ready_r、fs_pred_taken_r、bpu_pred_taken。
wire [31:0]            fs_pred_target = fs_pred_ready_r                                             // 声明内部信号 fs_pred_target、fs_pred_ready_r。
                                      ? fs_pred_target_r
                                      : (bpu_pred_taken ? bpu_pred_target : (fs_pc + 32'h4));
wire                   fetch_result_pred_taken;                                                     // 声明内部信号 fetch_result_pred_taken。
wire [31:0]            fetch_result_pred_target;                                                    // 声明内部信号 fetch_result_pred_target。

wire [BTB_IDX_W-1:0] bpu_update_btb_idx = bpu_update.pc[BTB_IDX_W+1:2];                             // 声明内部信号 bpu_update_btb_idx、bpu_update、pc。
wire [BTB_TAG_W-1:0] bpu_update_tag     = bpu_update.pc[31:BTB_IDX_W+2];                            // 声明内部信号 bpu_update_tag、bpu_update、pc。
wire [BHT_IDX_W-1:0] bpu_update_bht_idx = bpu_update.pc[BHT_IDX_W+1:2];                             // 声明内部信号 bpu_update_bht_idx、bpu_update、pc。
wire bpu_update_bht_positive = bpu_update.taken;                                                    // 声明内部信号 bpu_update_bht_positive、bpu_update、taken。
integer bpu_i;                                                                                      // 声明内部信号 integer、bpu_i。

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
reg         fs_vaddr_ex;                                                                            // 声明内部信号 fs_vaddr_ex。
reg  [ 5:0] fs_ecode;                                                                               // 声明内部信号 fs_ecode。
reg         fs_error_faddr;                                                                         // 声明内部信号 fs_error_faddr。
reg  [31:0] fs_badv;                                                                                // 声明内部信号 fs_badv。

// 上一拍发现取指地址异常时，下一拍用这个PC重新进入IF流水级并携带异常信息。
// pending已经说明这是状态寄存器；PC值本身保留_r后缀，强调它保存了上一拍的nextpc。
reg         fetch_fault_pending;                                                                    // 声明内部信号 fetch_fault_pending。
reg  [31:0] fetch_fault_pc_r;                                                                       // 声明内部信号 fetch_fault_pc_r。

// ============================================================================
// 3. 前端redirect和取指请求返回状态
// ============================================================================
// redirect_pending：已经收到前端重定向，但pre-IF当前发不出新请求时，暂存目标PC。
// inst_req_pending：已经向指令SRAM发出请求，但对应data_ok还没回来。
reg        redirect_pending;                                                                        // 声明内部信号 redirect_pending。
reg [31:0] redirect_target_r;                                                                       // 声明内部信号 redirect_target_r。
reg        seq_override_pending;      // 双取已把pc+4入队后，下一次顺序取指强制从pc+8开始
reg [31:0] seq_override_pc_r;                                                                       // 声明内部信号 seq_override_pc_r。
reg  inst_req_pending;                                                                              // 声明内部信号 inst_req_pending。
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
wire       inst_fetch_accept   = inst_sram_req && inst_sram_addr_ok;                                // 声明内部信号 inst_fetch_accept、inst_sram_req、inst_sram_addr_ok。
assign inst_request_vaddr = nextpc;                                                                 // 组合生成 inst_request_vaddr。
wire       inst_req_unreturned = inst_req_pending; // 已发出取指请求，但data_ok还没回来
wire       cancel_wait_data    = fetch_ctrl.cancel_req && inst_req_unreturned; // 旧请求已发出，接口无cancel，只能等返回后丢
wire       inst_data_ok_valid  = inst_sram_data_ok && !stale_fetch_pending //数据有效当且仅当数据返回且没有被声明过期（stale）
                               && !cancel_wait_data;//且没有正好在返回的时候被取消（因为此时stale状态还未被更新）
wire       fetchq_old_resp_drop = inst_sram_data_ok && (stale_fetch_pending || cancel_wait_data);   // 声明内部信号 inst_sram_data_ok、stale_fetch_pending、cancel_wait_data。
// redirect/cancel仍然同拍冲掉旧路径，但redirect目标先进入IF本地pending寄存器。
// 这样EX分支/地址翻译重定向不会同拍穿过nextpc、TLB翻译和ICache地址路径。
wire       fetch_redirect_active = redirect_pending;                                                // 声明内部信号 fetch_redirect_active、redirect_pending。
wire[31:0] fetch_redirect_pc     = redirect_target_r;                                               // 声明内部信号 fetch_redirect_pc、redirect_target_r。

// ============================================================================
// 3.1 取指未返回状态跟踪
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        inst_req_pending <= 1'b0;                                                                   // 时钟沿更新 inst_req_pending。
    end
    else if(inst_fetch_accept) begin                                                                // 条件成立时执行该分支。
        // 命中续发时 data_ok 与下一次 addr_ok 同拍发生；新请求必须继续保持 pending。
        inst_req_pending <= 1'b1;                                                                   // 时钟沿更新 inst_req_pending。
    end
    else if(inst_sram_data_ok) begin                                                                // 条件成立时执行该分支。
        inst_req_pending <= 1'b0;                                                                   // 时钟沿更新 inst_req_pending。
    end
end

// ============================================================================
// 3.2 redirect目标暂存
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        redirect_pending <= 1'b0;                                                                   // 时钟沿更新 redirect_pending。
        redirect_target_r <= 32'b0;                                                                 // 时钟沿更新 redirect_target_r。
    end
    else if(fetch_ctrl.redirect_req) begin                                                          // 条件成立时执行该分支。
        // 先锁存core已经仲裁好的重定向目标PC，下一拍再送入取指地址路径。
        redirect_pending <= 1'b1;                                                                   // 时钟沿更新 redirect_pending。
        redirect_target_r <= fetch_ctrl.redirect_target;                                            // 时钟沿更新 redirect_target_r。
    end
    else if(redirect_pending && pre_ready_go) begin                                                 // 条件成立时执行该分支。
        redirect_pending <= 1'b0;                                                                   // 时钟沿更新 redirect_pending。
    end
end

// ============================================================================
// 3.3 取消旧取指后的返回丢弃
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        stale_fetch_pending <= 1'b0;                                                                // 时钟沿更新 stale_fetch_pending。
    end
    else if(cancel_wait_data) begin                                                                 // 条件成立时执行该分支。
        // 取消旧取指后，如果旧data_ok还没回来，就保持等待并在回来时丢弃。
        stale_fetch_pending <= ~inst_sram_data_ok;                                                  // 时钟沿更新 stale_fetch_pending。
    end
    else if(inst_sram_data_ok) begin                                                                // 条件成立时执行该分支。
        stale_fetch_pending <= 1'b0;                                                                // 时钟沿更新 stale_fetch_pending。
    end
end

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        ras_sp <= {RAS_IDX_W+1{1'b0}};                                                              // 时钟沿更新 ras_sp。
        fs_pred_ready_r <= 1'b0;                                                                    // 时钟沿更新 fs_pred_ready_r。
        fs_pred_taken_r <= 1'b0;                                                                    // 时钟沿更新 fs_pred_taken_r。
        fs_pred_target_r <= 32'b0;                                                                  // 时钟沿更新 fs_pred_target_r。
        for (bpu_i = 0; bpu_i < BTB_ENTRIES; bpu_i = bpu_i + 1) begin
            btb_valid[bpu_i]     <= 1'b0;                                                           // 时钟沿更新 btb_valid[bpu_i]。
            btb_tag[bpu_i]       <= {BTB_TAG_W{1'b0}};                                              // 时钟沿更新 btb_tag[bpu_i]。
            btb_target[bpu_i]    <= 32'b0;                                                          // 时钟沿更新 btb_target[bpu_i]。
            btb_is_cond[bpu_i]   <= 1'b0;                                                           // 时钟沿更新 btb_is_cond[bpu_i]。
            btb_is_return[bpu_i] <= 1'b0;                                                           // 时钟沿更新 btb_is_return[bpu_i]。
        end
        for (bpu_i = 0; bpu_i < BHT_ENTRIES; bpu_i = bpu_i + 1) begin
            bht_counter[bpu_i] <= 2'b10;                                                            // 时钟沿更新 bht_counter[bpu_i]。
        end
        for (bpu_i = 0; bpu_i < RAS_ENTRIES; bpu_i = bpu_i + 1) begin
            ras_stack[bpu_i] <= 32'b0;                                                              // 时钟沿更新 ras_stack[bpu_i]。
        end
    end
    else begin
        if (fetch_ctrl.cancel_req || inst_fetch_accept) begin                                       // 条件成立时执行该分支。
            fs_pred_ready_r <= 1'b0;                                                                // 时钟沿更新 fs_pred_ready_r。
        end
        else if (inst_data_ok_valid) begin                                                          // 条件成立时执行该分支。
            fs_pred_ready_r <= 1'b1;                                                                // 时钟沿更新 fs_pred_ready_r。
            fs_pred_taken_r <= fetch_result_pred_taken;                                             // 时钟沿更新 fs_pred_taken_r。
            fs_pred_target_r <= fetch_result_pred_target;                                           // 时钟沿更新 fs_pred_target_r。
        end

        if (bpu_update.valid) begin                                                                 // 条件成立时执行该分支。
            if (bpu_update.is_branch) begin                                                         // 条件成立时执行该分支。
                btb_valid[bpu_update_btb_idx]     <= 1'b1;                                          // 时钟沿更新 btb_valid[bpu_update_btb_idx]。
                btb_tag[bpu_update_btb_idx]       <= bpu_update_tag;                                // 时钟沿更新 btb_tag[bpu_update_btb_idx]。
                btb_target[bpu_update_btb_idx]    <= bpu_update.target;                             // 时钟沿更新 btb_target[bpu_update_btb_idx]。
                btb_is_cond[bpu_update_btb_idx]   <= bpu_update.is_cond;                            // 时钟沿更新 btb_is_cond[bpu_update_btb_idx]。
                btb_is_return[bpu_update_btb_idx] <= bpu_update.is_return;                          // 时钟沿更新 btb_is_return[bpu_update_btb_idx]。

                if (bpu_update.is_cond) begin                                                       // 条件成立时执行该分支。
                    if (bpu_update_bht_positive && (bht_counter[bpu_update_bht_idx] != 2'b11)) begin // 条件成立时执行该分支。
                        bht_counter[bpu_update_bht_idx] <= bht_counter[bpu_update_bht_idx] + 2'b01; // 时钟沿更新 bht_counter[bpu_update_bht_idx]。
                    end
                    else if (!bpu_update_bht_positive && (bht_counter[bpu_update_bht_idx] != 2'b00)) begin // 条件成立时执行该分支。
                        bht_counter[bpu_update_bht_idx] <= bht_counter[bpu_update_bht_idx] - 2'b01; // 时钟沿更新 bht_counter[bpu_update_bht_idx]。
                    end
                end

                if (bpu_update.taken && bpu_update.is_return && ras_has_entry) begin                // 条件成立时执行该分支。
                    ras_sp <= ras_sp - 1'b1;                                                        // 时钟沿更新 ras_sp。
                end
                else if (bpu_update.taken && bpu_update.is_call) begin                              // 条件成立时执行该分支。
                    if (ras_sp < RAS_DEPTH) begin                                                   // 条件成立时执行该分支。
                        ras_stack[ras_sp[RAS_IDX_W-1:0]] <= bpu_update.pc + 32'h4;
                        ras_sp <= ras_sp + 1'b1;                                                    // 时钟沿更新 ras_sp。
                    end
                    else begin
                        ras_stack[RAS_ENTRIES-1] <= bpu_update.pc + 32'h4;
                    end
                end
            end
            else if (btb_valid[bpu_update_btb_idx] && (btb_tag[bpu_update_btb_idx] == bpu_update_tag)) begin // 条件成立时执行该分支。
                btb_valid[bpu_update_btb_idx] <= 1'b0;                                              // 时钟沿更新 btb_valid[bpu_update_btb_idx]。
            end
        end
    end
end

// ============================================================================
// 4. IF->ID暂存
// ============================================================================
// Fetch Queue entry直接复用IF->ID总线包，方向预测固定使用已验证的BHT。
wire fs_to_ds_bus_t fs_to_ds_bus_slot0 = '{                                                         // 声明内部信号 fs_to_ds_bus_t、fs_to_ds_bus_slot0。
    vaddr_ex    : fs_vaddr_ex,
    ecode       : fs_ecode,
    badv        : fs_badv,
    error_faddr : fs_error_faddr,
    inst        : fs_inst,
    pc          : fs_pc,
    br_pred_taken  : fetch_result_pred_taken,
    br_pred_target : fetch_result_pred_target
};
wire fs_to_ds_bus_t fs_to_ds_bus_slot1 = '{                                                         // 声明内部信号 fs_to_ds_bus_t、fs_to_ds_bus_slot1。
    vaddr_ex    : 1'b0,
    ecode       : 6'b0,
    badv        : 32'b0,
    error_faddr : 1'b0,
    inst        : inst_sram_rdata_next,
    pc          : fs_pc + 32'h4,
    br_pred_taken  : 1'b0,
    br_pred_target : fs_pc + 32'h8
};
decode_fields_t if_slot0_fields_unused;                                                             // 声明内部信号 decode_fields_t、if_slot0_fields_unused。
decode_inst_t   if_slot0_inst_dec;                                                                  // 声明内部信号 decode_inst_t、if_slot0_inst_dec。
decode_ctrl_t   if_slot0_ctrl_unused;                                                               // 声明内部信号 decode_ctrl_t、if_slot0_ctrl_unused。
decode_info_t   if_slot0_dec;                                                                       // 声明内部信号 decode_info_t、if_slot0_dec。
decode_fields_t if_slot1_fields_unused;                                                             // 声明内部信号 decode_fields_t、if_slot1_fields_unused。
decode_inst_t   if_slot1_inst_dec;                                                                  // 声明内部信号 decode_inst_t、if_slot1_inst_dec。
decode_ctrl_t   if_slot1_ctrl_unused;                                                               // 声明内部信号 decode_ctrl_t、if_slot1_ctrl_unused。
decode_info_t   if_slot1_dec;                                                                       // 声明内部信号 decode_info_t、if_slot1_dec。

decode_unit u_fetch_slot0_decode(                                                                   // 实例化 decode_unit 子模块。
    .inst      (inst_sram_rdata),
    .fields    (if_slot0_fields_unused),
    .inst_dec  (if_slot0_inst_dec),
    .ctrl      (if_slot0_ctrl_unused),
    .dec       (if_slot0_dec)
);

decode_unit u_fetch_slot1_decode(                                                                   // 实例化 decode_unit 子模块。
    .inst      (inst_sram_rdata_next),
    .fields    (if_slot1_fields_unused),
    .inst_dec  (if_slot1_inst_dec),
    .ctrl      (if_slot1_ctrl_unused),
    .dec       (if_slot1_dec)
);

wire if_slot0_muldiv = if_slot0_inst_dec.mul_w                                                      // 声明内部信号 if_slot0_muldiv、if_slot0_inst_dec、mul_w。
                     | if_slot0_inst_dec.mulh_w
                     | if_slot0_inst_dec.mulh_wu
                     | if_slot0_inst_dec.div_w
                     | if_slot0_inst_dec.div_wu
                     | if_slot0_inst_dec.mod_w
                     | if_slot0_inst_dec.mod_wu;
wire if_slot0_dual_fetch_safe = if_slot0_dec.valid_inst                                             // 声明内部信号 if_slot0_dual_fetch_safe、if_slot0_dec、valid_inst。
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
wire if_slot1_muldiv = if_slot1_inst_dec.mul_w                                                      // 声明内部信号 if_slot1_muldiv、if_slot1_inst_dec、mul_w。
                     | if_slot1_inst_dec.mulh_w
                     | if_slot1_inst_dec.mulh_wu
                     | if_slot1_inst_dec.div_w
                     | if_slot1_inst_dec.div_wu
                     | if_slot1_inst_dec.mod_w
                     | if_slot1_inst_dec.mod_wu;
wire if_slot1_dual_fetch_safe = if_slot1_dec.valid_inst                                             // 声明内部信号 if_slot1_dual_fetch_safe、if_slot1_dec、valid_inst。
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
wire if_slot1_plain_load_fetch_safe = if_slot1_dec.valid_inst                                       // 声明内部信号 if_slot1_plain_load_fetch_safe、if_slot1_dec、valid_inst。
                                    && (if_slot1_inst_dec.ld_b
                                     || if_slot1_inst_dec.ld_h
                                     || if_slot1_inst_dec.ld_w
                                     || if_slot1_inst_dec.ld_bu
                                     || if_slot1_inst_dec.ld_hu);
wire if_slot1_plain_store_fetch_safe = if_slot1_dec.valid_inst                                      // 声明内部信号 if_slot1_plain_store_fetch_safe、if_slot1_dec、valid_inst。
                                     && (if_slot1_inst_dec.st_b
                                      || if_slot1_inst_dec.st_h
                                      || if_slot1_inst_dec.st_w);
wire if_slot1_fetch_queue_safe = if_slot1_dual_fetch_safe                                           // 声明内部信号 if_slot1_fetch_queue_safe、if_slot1_dual_fetch_safe。
                              || if_slot1_plain_load_fetch_safe
                              || if_slot1_plain_store_fetch_safe
                              ;
fs_to_ds_bus_t fetchq_mem [0:FETCHQ_ENTRIES-1];                                                     // 声明内部信号 fs_to_ds_bus_t、fetchq_mem。
reg [FETCHQ_IDX_W-1:0] fetchq_head;                                                                 // 声明内部信号 fetchq_head。
reg [FETCHQ_IDX_W-1:0] fetchq_tail;                                                                 // 声明内部信号 fetchq_tail。
reg [FETCHQ_IDX_W:0]   fetchq_count;                                                                // 声明内部信号 fetchq_count。

wire                   fetchq_empty = (fetchq_count == {FETCHQ_IDX_W+1{1'b0}});                     // 声明内部信号 fetchq_count、FETCHQ_IDX_W、b0。
wire                   fetchq_full  = (fetchq_count == FETCHQ_DEPTH);                               // 声明内部信号 fetchq_full、fetchq_count、FETCHQ_DEPTH。
wire                   fetchq_pop   = ds_allowin && !fetchq_empty && !fetch_ctrl.cancel_req;        // 声明内部信号 fetchq_empty、fetch_ctrl、cancel_req。
wire                   fetchq_can_pop2 = fetchq_pop                                                 // 声明内部信号 fetchq_can_pop2、fetchq_pop。
                                      && ds_pop_two
                                      && (fetchq_count >= {{FETCHQ_IDX_W{1'b0}}, 1'b1} + {{FETCHQ_IDX_W{1'b0}}, 1'b1});
wire [FETCHQ_IDX_W:0]  fetchq_pop_count = fetchq_can_pop2                                           // 声明内部信号 fetchq_pop_count、fetchq_can_pop2。
                                      ? ({{FETCHQ_IDX_W{1'b0}}, 1'b1} + {{FETCHQ_IDX_W{1'b0}}, 1'b1})
                                      : {{FETCHQ_IDX_W{1'b0}}, fetchq_pop};
wire [FETCHQ_IDX_W:0]  fetchq_count_after_pop = fetchq_count - fetchq_pop_count;                    // 声明内部信号 fetchq_count_after_pop、fetchq_count、fetchq_pop_count。
// Request/response capacity is intentionally derived only from registered FQ
// occupancy.  Do not borrow entries that ds_pop_two may free on this edge:
// ds_pop_two depends on the complete MEM/EX/ID allowin chain, and feeding that
// value back into inst_sram_req formed the routed DCache-to-ICache critical
// path.  The conservative rule can defer a request or the adjacent word for
// one cycle when the queue is nearly full, but it cannot overflow the queue.
wire [FETCHQ_IDX_W:0]  fetchq_reserved_count = fetchq_count                                         // 声明内部信号 fetchq_reserved_count、fetchq_count。
                                             + {{FETCHQ_IDX_W{1'b0}}, inst_req_pending};
wire                   fetchq_has_req_slot = (fetchq_reserved_count < FETCHQ_DEPTH);                // 声明内部信号 fetchq_has_req_slot、fetchq_reserved_count、FETCHQ_DEPTH。
wire                   fetchq_has_two_slots = (fetchq_count <= FETCHQ_TWO_FREE_LIMIT);              // 声明内部信号 fetchq_has_two_slots、fetchq_count、FETCHQ_TWO_FREE_LIMIT。
wire                   slot0_fetch_ex = fs_vaddr_ex | fs_error_faddr;                               // 声明内部信号 slot0_fetch_ex、fs_vaddr_ex、fs_error_faddr。
wire                   if_slot0_late_uncond = if_slot0_inst_dec.b | if_slot0_inst_dec.bl;           // 声明内部信号 b、if_slot0_inst_dec、bl。
wire                   if_slot0_late_bht_taken = bpu_bht_taken;                                     // 声明内部信号 if_slot0_late_bht_taken、bpu_bht_taken。
wire                   if_slot0_late_cond = if_slot0_dec.branch_cmp                                 // 声明内部信号 if_slot0_late_cond、if_slot0_dec、branch_cmp。
                                          && if_slot0_late_bht_taken
                                          && (inst_sram_rdata[25]
                                           || bht_counter[bpu_bht_idx][0]);
wire                   if_slot0_late_taken = !bpu_btb_hit                                           // 声明内部信号 if_slot0_late_taken、bpu_btb_hit。
                                           && !slot0_fetch_ex
                                           && if_slot0_dec.valid_inst
                                           && (if_slot0_late_uncond || if_slot0_late_cond);
wire [31:0]            if_slot0_late_target = if_slot0_late_uncond                                  // 声明内部信号 if_slot0_late_target、if_slot0_late_uncond。
                                             ? fs_pc + {{4{inst_sram_rdata[9]}}, inst_sram_rdata[9:0],
                                                       inst_sram_rdata[25:10], 2'b0}
                                             : fs_pc + {{14{inst_sram_rdata[25]}}, inst_sram_rdata[25:10], 2'b0};
assign fetch_result_pred_taken = bpu_pred_taken | if_slot0_late_taken;                              // 组合生成 fetch_result_pred_taken。
assign fetch_result_pred_target = bpu_pred_taken ? bpu_pred_target                                  // 组合生成 fetch_result_pred_target。
                                : if_slot0_late_taken ? if_slot0_late_target
                                : fs_pc + 32'h4;
// The wide FQ payload RAM is written directly by data_ok.  A stale/cancelled
// response may overwrite an uncommitted slot, but the metadata below is not
// advanced, so that payload remains architecturally invisible.  This keeps the
// payload write-enable off the late cancel/decode cone.
wire                   fetchq_payload_write0 = inst_sram_data_ok;                                   // 声明内部信号 fetchq_payload_write0、inst_sram_data_ok。
wire                   fetchq_payload_write1 = inst_sram_data_ok && fetchq_has_two_slots;           // 声明内部信号 fetchq_payload_write1、inst_sram_data_ok、fetchq_has_two_slots。
wire                   fetchq_response_valid = inst_data_ok_valid;                                  // 声明内部信号 fetchq_response_valid、inst_data_ok_valid。
wire                   fetchq_push0 = fetchq_response_valid;                                        // 声明内部信号 fetchq_push0、fetchq_response_valid。
wire                   fetchq_push1_normal = fetchq_response_valid                                  // 声明内部信号 fetchq_push1_normal、fetchq_response_valid。
                                   && inst_sram_rdata_next_valid
                                   && fetchq_has_two_slots
                                   && if_slot0_dual_fetch_safe
                                   && if_slot1_fetch_queue_safe
                                   && !slot0_fetch_ex
                                   && !fetch_result_pred_taken;
wire                   fetchq_push1 = fetchq_push1_normal;                                          // 声明内部信号 fetchq_push1、fetchq_push1_normal。
// ICache 命中返回 data_ok 的同一拍，若正在返回的请求已经占住
// inst_req_pending，就在这一拍接受下一地址；原实现要先清 pending，下一拍才能再发请求。
// 只对 ICache hit 有效：miss/refill 状态没有 addr_ok，因此不会产生第二个外部
// outstanding。下一地址必须取当前返回指令已经确定的下一 PC（双取 +8、预测/晚分支
// 目标或顺序 +4），不能复用旧的 fs_pred 寄存器；所有取消、异常和 FQ 信用条件仍保留。
wire fetch_same_cycle_req = inst_req_pending && inst_data_ok_valid
                          && !stale_fetch_pending
                          && !fetch_ctrl.cancel_req && !fetch_ctrl.hold_req
                          && !fetch_ctrl.redirect_req && !redirect_pending
                          && !fetch_fault_pending
                          && !fs_vaddr_ex && !fs_error_faddr
                          && !seq_override_pending
                          && (fetchq_count + 3 <= FETCHQ_DEPTH);                                     // FQ 至少还能容纳本拍入队和下一次响应。
wire [31:0] fetch_same_cycle_nextpc = fetchq_push1_normal
                                      ? (fs_pc + 32'h8)
                                      : fetch_result_pred_taken
                                        ? fetch_result_pred_target
                                        : (fs_pc + 32'h4);                                          // 使用当前返回指令决定下一 PC。
wire [FETCHQ_IDX_W:0]  fetchq_push_count = {{FETCHQ_IDX_W{1'b0}}, fetchq_push0}                     // 声明内部信号 FETCHQ_IDX_W、b0、fetchq_push0。
                                              + {{FETCHQ_IDX_W{1'b0}}, fetchq_push1};
wire [FETCHQ_IDX_W-1:0] fetchq_tail_next = fetchq_tail + fetchq_push_count[FETCHQ_IDX_W-1:0];       // 声明内部信号 fetchq_tail_next、fetchq_tail、fetchq_push_count。
wire [FETCHQ_IDX_W-1:0] fetchq_tail_plus1 = fetchq_tail + {{FETCHQ_IDX_W-1{1'b0}}, 1'b1};           // 声明内部信号 FETCHQ_IDX_W、b0、b1。
wire [FETCHQ_IDX_W-1:0] fetchq_head_plus1 = fetchq_head + {{FETCHQ_IDX_W-1{1'b0}}, 1'b1};           // 声明内部信号 FETCHQ_IDX_W、b0、b1。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (fetchq_payload_write0)                                                                      // 条件成立时执行该分支。
        fetchq_mem[fetchq_tail] <= fs_to_ds_bus_slot0;                                              // 时钟沿更新 fetchq_mem[fetchq_tail]。
    if (fetchq_payload_write1)                                                                      // 条件成立时执行该分支。
        fetchq_mem[fetchq_tail_plus1] <= fs_to_ds_bus_slot1;                                        // 时钟沿更新 fetchq_mem[fetchq_tail_plus1]。

    if (reset || fetch_ctrl.cancel_req) begin                                                       // 条件成立时执行该分支。
        fetchq_head  <= {FETCHQ_IDX_W{1'b0}};                                                       // 时钟沿更新 fetchq_head。
        fetchq_tail  <= {FETCHQ_IDX_W{1'b0}};                                                       // 时钟沿更新 fetchq_tail。
        fetchq_count <= {FETCHQ_IDX_W+1{1'b0}};                                                     // 时钟沿更新 fetchq_count。
    end
    else begin
        if (fetchq_push0) begin                                                                     // 条件成立时执行该分支。
        end
        if (fetchq_push1) begin                                                                     // 条件成立时执行该分支。
        end
        if (fetchq_push0 || fetchq_push1) begin                                                     // 条件成立时执行该分支。
            fetchq_tail <= fetchq_tail_next;                                                        // 时钟沿更新 fetchq_tail。
        end

        if (fetchq_pop) begin                                                                       // 条件成立时执行该分支。
            fetchq_head <= fetchq_head + fetchq_pop_count[FETCHQ_IDX_W-1:0];                        // 时钟沿更新 fetchq_head。
        end

        fetchq_count <= fetchq_count_after_pop + fetchq_push_count;                                 // 时钟沿更新 fetchq_count。
    end
end




assign fs_to_ds_bus   = fetchq_mem[fetchq_head];                                                    // 组合生成 fs_to_ds_bus。
assign fs_to_ds_slot1_bus = fetchq_mem[fetchq_head_plus1];                                          // 组合生成 fs_to_ds_slot1_bus。
assign fs_to_ds_slot1_valid = !fetch_ctrl.cancel_req                                                // 组合生成 fs_to_ds_slot1_valid。
                            && (fetchq_count >= ({{FETCHQ_IDX_W{1'b0}}, 1'b1}
                                               + {{FETCHQ_IDX_W{1'b0}}, 1'b1}));
assign fs_ready_go    = inst_data_ok_valid;                                                         // 组合生成 fs_ready_go。
assign fs_allowin     = fetchq_has_req_slot && ~stale_fetch_pending;                                // 组合生成 fs_allowin。
assign fs_to_ds_valid = !fetchq_empty && !fetch_ctrl.cancel_req;                                    // 组合生成 fs_to_ds_valid。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset || fetch_ctrl.cancel_req || fetch_ctrl.redirect_req) begin                            // 条件成立时执行该分支。
        seq_override_pending <= 1'b0;                                                               // 时钟沿更新 seq_override_pending。
    end
    else if (fetchq_push1_normal) begin                                                             // 条件成立时执行该分支。
        // 如果双取完成的同时已经接受了 pc+8 的下一请求，则 pc+8 已经消费，
        // 不能再把 seq_override_pending 留给下一拍。
        seq_override_pending <= ~inst_fetch_accept;                                                 // 时钟沿更新 seq_override_pending。
    end
    else if (seq_override_pending && inst_fetch_accept) begin                                       // 条件成立时执行该分支。
        seq_override_pending <= 1'b0;                                                               // 时钟沿更新 seq_override_pending。
    end

    // seq_override_pending is the sole validity bit for this payload.  Keep
    // the 32-bit PC precomputed from the registered fetch PC instead of using
    // fetchq_push1_normal as its clock enable: that enable contains ICache tag
    // hit, returned-instruction decode and adjacent-word legality, and formed
    // the four 80 MHz failing paths to seq_override_pc_r[22:25]/CE.  The value
    // is architecturally invisible while pending is clear.
    seq_override_pc_r <= fs_pc + 32'h8;                                                             // 时钟沿更新 seq_override_pc_r。
end

// ============================================================================
// 5. pre-IF：nextpc选择和取指地址异常预判
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        fetch_fault_pending <=  1'b0;                                                               // 时钟沿更新 fetch_fault_pending。
        fetch_fault_pc_r <= 32'b0;                                                                  // 时钟沿更新 fetch_fault_pc_r。
    end
    else if (inst_fetch_accept) begin                                                               // 条件成立时执行该分支。
        fetch_fault_pending <= fetch_addr_adef | fetch_trans_ex;//adef:addr error on fetch
        fetch_fault_pc_r <= nextpc;                                                                 // 时钟沿更新 fetch_fault_pc_r。
    end
end

assign to_fs_valid  = ~reset & pre_ready_go;                                                        // 组合生成 to_fs_valid。
assign pre_ready_go = ~cancel_wait_data && inst_fetch_accept;//

// nextpc优先级：
//   1. fetch_redirect_active：异常/ERTN/IDLE/EX分支修正等会取消旧取指的强制重定向。
//   2. fetch_fault_pending：上一拍算出的取指地址异常，需要重试并把异常信息锁进IF。
//   3. seq_override_pending：双取已经消费pc+4，下一次顺序取指从pc+8开始。
//   4. fetch_same_cycle_req：命中返回同拍续发时采用当前返回数据确定的下一PC。
//   5. BPU v1预测taken：BTB/RAS给出目标。
//   6. fs_pc + 4：普通顺序取指。
assign nextpc = fetch_redirect_active ? fetch_redirect_pc                                           // 组合生成 nextpc。
              : fetch_fault_pending ? fetch_fault_pc_r
              : seq_override_pending ? seq_override_pc_r
              : fetch_same_cycle_req ? fetch_same_cycle_nextpc
              : fs_pred_taken       ? fs_pred_target
                                     : fs_pc + 32'h4;
// LA32R r1p04已取消“非PLV0访问高半地址触发地址错误”的指令集限制。
// 因此ADEF只处理取指PC非4字节对齐；高地址能否访问交给TLB/DMW/直接地址翻译规则决定。
assign fetch_addr_adef = |nextpc[1:0];                                                              // 组合生成 fetch_addr_adef。

// TLB类取指异常只在没有ADEF时才上报，保证异常优先级为：
//   ADEF > TLBR/PIF/PPI。
// 这些ecode来自LoongArch架构异常编码，不是本项目自定义值：
//   TLBR=0x3f，PIF=0x03，PPI=0x07。
// ADEF本身不在这里编码；IF把fetch_addr_adef单独送到ID，ID再选择ADEF ecode=0x08。
// TODO: 迁移到SystemVerilog struct时，把fetch_addr_adef/fetch_trans_ex/fetch_trans_ecode
//       合成统一的取指异常包，例如{valid, ecode, badv}，减少IF->ID手写bus字段。
assign fetch_trans_ex = (trans_tlb_miss | trans_page_invalid | trans_priv_fault) && ~fetch_addr_adef; // 组合生成 fetch_trans_ex。
assign fetch_trans_ecode = trans_tlb_miss     ? 6'h3f                                               // 组合生成 fetch_trans_ecode。
                         : trans_page_invalid ? 6'h03
                         : trans_priv_fault   ? 6'h07
                                              : 6'h00;

// ============================================================================
// 6. IF流水寄存器
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        fs_vaddr_ex     <= 1'b0;                                                                    // 时钟沿更新 fs_vaddr_ex。
        fs_ecode        <= 6'b0;                                                                    // 时钟沿更新 fs_ecode。
        fs_error_faddr  <= 1'b0;                                                                    // 时钟沿更新 fs_error_faddr。
        fs_badv         <= 32'b0;                                                                   // 时钟沿更新 fs_badv。
    end
    else if (inst_fetch_accept) begin                                                               // 条件成立时执行该分支。
        fs_vaddr_ex     <= fetch_trans_ex;                                                          // 时钟沿更新 fs_vaddr_ex。
        fs_ecode        <= fetch_trans_ecode;                                                       // 时钟沿更新 fs_ecode。
        fs_error_faddr  <= fetch_addr_adef;                                                         // 时钟沿更新 fs_error_faddr。
        // BADV只在fs_error_faddr/fs_vaddr_ex置位时才有意义。
        // 这里无条件保存nextpc，可以避免“异常 ? nextpc : 0”的长组合逻辑被映射到该寄存器复位端。
        fs_badv         <= nextpc;                                                                  // 时钟沿更新 fs_badv。
    end
end

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        fs_valid <= 1'b0;                                                                           // 时钟沿更新 fs_valid。
    end
    else if(fetch_ctrl.cancel_req) begin                                                            // 条件成立时执行该分支。
        // 前端路径被redirect/cancel判定作废，IF级已经持有的指令不能再流向ID。
        fs_valid <= 1'b0;                                                                           // 时钟沿更新 fs_valid。
    end
    else if (inst_fetch_accept) begin                                                               // 条件成立时执行该分支。
        fs_valid <= 1'b1;                                                                           // 时钟沿更新 fs_valid。
    end
    else if (inst_sram_data_ok) begin                                                               // 条件成立时执行该分支。
        fs_valid <= 1'b0;                                                                           // 时钟沿更新 fs_valid。
    end

    if (reset) begin                                                                                // 条件成立时执行该分支。
        fs_pc <= 32'h1bfffffc;  // 复位后顺序+4得到启动PC 0x1c000000
    end
    else if (inst_fetch_accept) begin                                                               // 条件成立时执行该分支。
        fs_pc <= nextpc;                                                                            // 时钟沿更新 fs_pc。
    end
end

// ============================================================================
// 7. 指令SRAM/cache请求输出
// ============================================================================
// fetch_ctrl.cancel_req本拍挡住新请求，避免刚收到redirect时还按旧nextpc发出取指。
// fetch_ctrl.hold_req用于IDLE等主动暂停；异常/IDLE期间还要避免CSR CRMD等状态未更新时误用旧翻译模式。
// 常规请求受 pending 限制；命中续发路径由 fetch_same_cycle_req 单独产生请求，
// 它与正在返回的旧请求同拍握手，不增加外部 outstanding 数。
assign inst_sram_req   = (fs_allowin && ~fetch_ctrl.cancel_req && ~fetch_ctrl.hold_req
                          && ~inst_req_pending)
                       || fetch_same_cycle_req;
assign inst_sram_addr  = next_paddr;                                                                // 组合生成 inst_sram_addr。


assign fs_inst         = inst_sram_rdata;                                                           // 组合生成 fs_inst。

// ============================================================================
// 8. 取指地址翻译/TLB裁剪边界
// ============================================================================
// 这一段集中处理IF级nextpc的VA->PA翻译、TLB查询端口0和DMW。
// 后续若按测试集裁掉MMU/TLB，优先从这里和上方fetch_trans_*异常生成逻辑一起包宏。
`ifdef MYCPU_DISABLE_TLB_MMU
assign next_paddr = nextpc;                                                                         // 组合生成 next_paddr。
assign trans_priv_fault   = 1'b0;                                                                   // 组合生成 trans_priv_fault。
assign trans_page_invalid = 1'b0;                                                                   // 组合生成 trans_page_invalid。
assign trans_tlb_miss     = 1'b0;                                                                   // 组合生成 trans_tlb_miss。
assign fetch_tlb_req.vppn     = 19'b0;                                                              // 组合生成 fetch_tlb_req.vppn。
assign fetch_tlb_req.va_bit12 = 1'b0;                                                               // 组合生成 fetch_tlb_req.va_bit12。
assign fetch_tlb_req.asid     = 10'b0;                                                              // 组合生成 fetch_tlb_req.asid。
`else
vaddr_trans inst_vaddr(                                                                             // 实例化 vaddr_trans 子模块。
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
