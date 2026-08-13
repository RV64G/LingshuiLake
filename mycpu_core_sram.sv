// 处理器核心顶层：连接五级流水、寄存器堆、CSR和TLB。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"

module mycpu_core #                                                                                 // 定义 mycpu_core 模块。
(
    parameter TLBNUM = 32                                                                           // 定义本模块使用的常量或状态编码。
)(
    input  wire       clk               ,                                                           // 声明模块端口 clk。
    input  wire       resetn            ,                                                           // 声明模块端口 resetn。
    
    // 指令SRAM/cache接口
    output wire        inst_sram_req    ,                                                           // 声明模块端口 inst_sram_req。
    output wire [31:0] inst_sram_addr   ,                                                           // 声明模块端口 inst_sram_addr。
    output wire [31:0] inst_request_vaddr,                                                          // 声明模块端口 inst_request_vaddr。
    output wire [15:0] inst_request_generation,                                                     // 声明模块端口 inst_request_generation。
    output wire        inst_request_kill_valid,                                                     // 声明模块端口 inst_request_kill_valid。
    output wire [15:0] inst_request_kill_generation,                                                // 声明模块端口 inst_request_kill_generation。
    output wire [15:0] cache_flush_generation,                                                      // 声明模块端口 cache_flush_generation。
    input  wire        inst_sram_addr_ok,                                                           // 声明模块端口 inst_sram_addr_ok。
    input  wire        inst_sram_data_ok,                                                           // 声明模块端口 inst_sram_data_ok。
    input  wire [31:0] inst_sram_rdata  ,                                                           // 声明模块端口 inst_sram_rdata。
    input  wire [31:0] inst_sram_rdata_next,                                                        // 声明模块端口 inst_sram_rdata_next。
    input  wire        inst_sram_rdata_next_valid,                                                  // 声明模块端口 inst_sram_rdata_next_valid。
    
    // 数据SRAM/cache接口
    output wire        data_sram_req    ,                                                           // 声明模块端口 data_sram_req。
    output wire        data_sram_wr     ,                                                           // 声明模块端口 data_sram_wr。
    output wire [ 1:0] data_sram_size   ,                                                           // 声明模块端口 data_sram_size。
    output wire [31:0] data_sram_addr   ,                                                           // 声明模块端口 data_sram_addr。
    output wire [ 3:0] data_sram_wstrb  ,                                                           // 声明模块端口 data_sram_wstrb。
    output wire [31:0] data_sram_wdata  ,                                                           // 声明模块端口 data_sram_wdata。
    input  wire        data_sram_addr_ok,                                                           // 声明模块端口 data_sram_addr_ok。
    input  wire        data_sram_data_ok,                                                           // 声明模块端口 data_sram_data_ok。
    input  wire [31:0] data_sram_rdata  ,                                                           // 声明模块端口 data_sram_rdata。
    output wire        data_mem_type    ,                                                           // 声明模块端口 data_mem_type。
    output wire [15:0] data_request_generation,                                                     // 声明模块端口 data_request_generation。
    output wire        data_request_kill_valid,                                                     // 声明模块端口 data_request_kill_valid。
    output wire [15:0] data_request_kill_generation,                                                // 声明模块端口 data_request_kill_generation。
    output wire [31:0] data_request_pc,                                                             // 声明模块端口 data_request_pc。
    output wire [31:0] data_request_vaddr,                                                          // 声明模块端口 data_request_vaddr。
    output wire        data_request_load_unsigned,                                                  // 声明模块端口 data_request_load_unsigned。
    output wire        data_request_is_llsc,                                                        // 声明模块端口 data_request_is_llsc。
    // Cache维护/屏障相关输出
    output wire        cacop_valid      ,                                                           // 声明模块端口 cacop_valid。
    output wire [ 4:0] cacop_code       ,                                                           // 声明模块端口 cacop_code。
    output wire        ibar_flush       ,                                                           // 声明模块端口 ibar_flush。
    // 硬件中断输入
    input  wire [ 7:0] hw_int           ,                                                           // 声明模块端口 hw_int。
    // trace/debug/difftest接口
    output wire [31:0] debug_wb_pc      ,                                                           // 声明模块端口 debug_wb_pc。
    output wire [ 3:0] debug_wb_rf_we   ,                                                           // 声明模块端口 debug_wb_rf_we。
    output wire [ 4:0] debug_wb_rf_wnum ,                                                           // 声明模块端口 debug_wb_rf_wnum。
    output wire [31:0] debug_wb_rf_wdata,                                                           // 声明模块端口 debug_wb_rf_wdata。
    output wire [31:0] debug1_wb_pc      ,                                                          // 声明模块端口 debug1_wb_pc。
    output wire        debug1_wb_rf_we   ,                                                          // 声明模块端口 debug1_wb_rf_we。
    output wire [ 4:0] debug1_wb_rf_wnum ,                                                          // 声明模块端口 debug1_wb_rf_wnum。
    output wire [31:0] debug1_wb_rf_wdata,                                                          // 声明模块端口 debug1_wb_rf_wdata。
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus,                                 // 声明模块端口 difftest_commit_bus。
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit1_bus,                                // 声明模块端口 difftest_commit1_bus。
    output wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus,                                    // 声明模块端口 difftest_csr_bus。
    output wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus                                     // 声明模块端口 difftest_gpr_bus。
);
reg         reset;                                                                                  // 声明内部信号 reset。
always @(posedge clk) reset <= ~resetn;                                                             // 在时钟沿更新本段流水状态。

reg [15:0] data_request_generation_next;                                                            // 声明内部信号 data_request_generation_next。
reg [15:0] data_request_pending_generation;                                                         // 声明内部信号 data_request_pending_generation。
reg        data_request_pending_valid;                                                              // 声明内部信号 data_request_pending_valid。
reg        data_request_pending_cached;                                                             // 声明内部信号 data_request_pending_cached。
reg [15:0] inst_request_generation_next;                                                            // 声明内部信号 inst_request_generation_next。
reg [15:0] inst_request_pending_generation;                                                         // 声明内部信号 inst_request_pending_generation。
reg        inst_request_pending_valid;                                                              // 声明内部信号 inst_request_pending_valid。
reg [15:0] cache_flush_generation_r;                                                                // 声明内部信号 cache_flush_generation_r。
wire       data_request_accept = data_sram_req && data_sram_addr_ok;                                // 声明内部信号 data_request_accept、data_sram_req、data_sram_addr_ok。
wire       data_request_flush = wb_redirect_req | ws_idle_op;                                       // 声明内部信号 data_request_flush、wb_redirect_req、ws_idle_op。

assign data_request_generation = data_request_generation_next;                                      // 组合生成 data_request_generation。
assign data_request_kill_valid = data_request_pending_valid                                         // 组合生成 data_request_kill_valid。
                               && data_request_pending_cached
                               && data_request_flush;
assign data_request_kill_generation = data_request_pending_generation;                              // 组合生成 data_request_kill_generation。
assign data_request_pc = es_to_ms_bus.pc;                                                           // 组合生成 data_request_pc。
assign data_request_vaddr = es_to_ms_bus.st_vaddr;                                                  // 组合生成 data_request_vaddr。
assign data_request_load_unsigned = es_to_ms_bus.mem_is_u;                                          // 组合生成 data_request_load_unsigned。
assign data_request_is_llsc = es_to_ms_bus.inst_ll_w | es_to_ms_bus.inst_sc_w;                      // 组合生成 data_request_is_llsc。
assign inst_request_generation = inst_request_generation_next;                                      // 组合生成 inst_request_generation。
assign inst_request_kill_valid = inst_request_pending_valid && fetch_cancel_req;                    // 组合生成 inst_request_kill_valid。
assign inst_request_kill_generation = inst_request_pending_generation;                              // 组合生成 inst_request_kill_generation。
assign cache_flush_generation = cache_flush_generation_r;                                           // 组合生成 cache_flush_generation。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        data_request_generation_next <= 16'b0;                                                      // 时钟沿更新 data_request_generation_next。
        data_request_pending_generation <= 16'b0;                                                   // 时钟沿更新 data_request_pending_generation。
        data_request_pending_valid <= 1'b0;                                                         // 时钟沿更新 data_request_pending_valid。
        data_request_pending_cached <= 1'b0;                                                        // 时钟沿更新 data_request_pending_cached。
        inst_request_generation_next <= 16'b0;                                                      // 时钟沿更新 inst_request_generation_next。
        inst_request_pending_generation <= 16'b0;                                                   // 时钟沿更新 inst_request_pending_generation。
        inst_request_pending_valid <= 1'b0;                                                         // 时钟沿更新 inst_request_pending_valid。
        cache_flush_generation_r <= 16'b0;                                                          // 时钟沿更新 cache_flush_generation_r。
    end
    else begin
        if (data_sram_data_ok || data_request_kill_valid)                                           // 条件成立时执行该分支。
            data_request_pending_valid <= 1'b0;                                                     // 时钟沿更新 data_request_pending_valid。
        if (data_request_accept) begin                                                              // 条件成立时执行该分支。
            data_request_generation_next <= data_request_generation_next + 16'b1;                   // 时钟沿更新 data_request_generation_next。
            data_request_pending_generation <= data_request_generation_next;                        // 时钟沿更新 data_request_pending_generation。
            data_request_pending_valid <= 1'b1;                                                     // 时钟沿更新 data_request_pending_valid。
            data_request_pending_cached <= data_mem_type;                                           // 时钟沿更新 data_request_pending_cached。
        end
        if (inst_sram_data_ok || inst_request_kill_valid)                                           // 条件成立时执行该分支。
            inst_request_pending_valid <= 1'b0;                                                     // 时钟沿更新 inst_request_pending_valid。
        if (inst_sram_req && inst_sram_addr_ok) begin                                               // 条件成立时执行该分支。
            inst_request_generation_next <= inst_request_generation_next + 16'b1;                   // 时钟沿更新 inst_request_generation_next。
            inst_request_pending_generation <= inst_request_generation_next;                        // 时钟沿更新 inst_request_pending_generation。
            inst_request_pending_valid <= 1'b1;                                                     // 时钟沿更新 inst_request_pending_valid。
        end
        if (fetch_cancel_req)                                                                       // 条件成立时执行该分支。
            cache_flush_generation_r <= cache_flush_generation_r + 16'b1;                           // 时钟沿更新 cache_flush_generation_r。
    end
end


wire         ds_allowin;                                                                            // 声明内部信号 ds_allowin。
wire         es_allowin;                                                                            // 声明内部信号 es_allowin。
wire         ms_allowin;                                                                            // 声明内部信号 ms_allowin。
wire         ws_allowin;                                                                            // 声明内部信号 ws_allowin。
wire         fs_to_ds_valid;                                                                        // 声明内部信号 fs_to_ds_valid。
wire         ds_to_es_valid;                                                                        // 声明内部信号 ds_to_es_valid。
wire         es_to_ms_valid;                                                                        // 声明内部信号 es_to_ms_valid。
	wire         ms_to_ws_valid;                                                                    // 声明内部信号 ms_to_ws_valid。
	wire fs_to_ds_bus_t fs_to_ds_bus;                                                               // 声明内部信号 fs_to_ds_bus_t、fs_to_ds_bus。
wire fs_to_ds_bus_t fs_to_ds_slot1_bus;                                                             // 声明内部信号 fs_to_ds_bus_t、fs_to_ds_slot1_bus。
wire        fs_to_ds_slot1_valid;                                                                   // 声明内部信号 fs_to_ds_slot1_valid。
wire        ds_pop_two;                                                                             // 声明内部信号 ds_pop_two。
wire ds_to_es_bus_t ds_to_es_bus;                                                                   // 声明内部信号 ds_to_es_bus_t、ds_to_es_bus。
wire es_to_ms_bus_t es_to_ms_bus;                                                                   // 声明内部信号 es_to_ms_bus_t、es_to_ms_bus。
wire ms_to_ws_bus_t ms_to_ws_bus;                                                                   // 声明内部信号 ms_to_ws_bus_t、ms_to_ws_bus。
wire ws_to_rf_bus_t ws_to_rf_bus;                                                                   // 声明内部信号 ws_to_rf_bus_t、ws_to_rf_bus。
wire ws_to_rf_bus_t ws_to_rf_bus1;                                                                  // 声明内部信号 ws_to_rf_bus_t、ws_to_rf_bus1。
wire ws_to_rf_bus_t wb_ws_to_rf_bus;                                                                // 声明内部信号 ws_to_rf_bus_t、wb_ws_to_rf_bus。
wire ws_to_rf_bus_t wb_ws_to_rf_bus1;                                                               // 声明内部信号 ws_to_rf_bus_t、wb_ws_to_rf_bus1。
wire [ 4:0] rf_raddr1;                                                                              // 声明内部信号 rf_raddr1。
wire [31:0] rf_rdata1;                                                                              // 声明内部信号 rf_rdata1。
wire [ 4:0] rf_raddr2;                                                                              // 声明内部信号 rf_raddr2。
wire [31:0] rf_rdata2;                                                                              // 声明内部信号 rf_rdata2。
wire [ 4:0] rf_raddr3;                                                                              // 声明内部信号 rf_raddr3。
wire [31:0] rf_rdata3;                                                                              // 声明内部信号 rf_rdata3。
wire [ 4:0] rf_raddr4;                                                                              // 声明内部信号 rf_raddr4。
wire [31:0] rf_rdata4;                                                                              // 声明内部信号 rf_rdata4。
wire [31:0] wb_debug_wb_pc;                                                                         // 声明内部信号 wb_debug_wb_pc。
wire [ 3:0] wb_debug_wb_rf_we;                                                                      // 声明内部信号 wb_debug_wb_rf_we。
wire [ 4:0] wb_debug_wb_rf_wnum;                                                                    // 声明内部信号 wb_debug_wb_rf_wnum。
wire [31:0] wb_debug_wb_rf_wdata;                                                                   // 声明内部信号 wb_debug_wb_rf_wdata。
wire [31:0] wb_debug1_wb_pc;                                                                        // 声明内部信号 wb_debug1_wb_pc。
wire        wb_debug1_wb_rf_we;                                                                     // 声明内部信号 wb_debug1_wb_rf_we。
wire [ 4:0] wb_debug1_wb_rf_wnum;                                                                   // 声明内部信号 wb_debug1_wb_rf_wnum。
wire [31:0] wb_debug1_wb_rf_wdata;                                                                  // 声明内部信号 wb_debug1_wb_rf_wdata。
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] wb_difftest_commit_bus;                                         // 声明内部信号 wb_difftest_commit_bus。
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] wb_difftest_commit1_bus;                                        // 声明内部信号 wb_difftest_commit1_bus。

// ============================================================================
// 双发流水包、4R2W寄存器堆和双提交连线
// ============================================================================
// slot1只携带simple ALU结果，但在EX/MEM/WB驻留期间仍是独立producer，
// ID相关性判断不能用级间handoff valid替代resident valid。
// ID级前递和数据冒险判断用的目的寄存器/结果值。
wire [ 4:0] es_to_ds_dest;                                                                          // 声明内部信号 es_to_ds_dest。
wire [ 4:0] ms_to_ds_dest;                                                                          // 声明内部信号 ms_to_ds_dest。
wire [ 4:0] ws_to_ds_dest;                                                                          // 声明内部信号 ws_to_ds_dest。
wire [31:0] es_to_ds_value;                                                                         // 声明内部信号 es_to_ds_value。
wire [31:0] ms_to_ds_value;                                                                         // 声明内部信号 ms_to_ds_value。
wire [31:0] ws_to_ds_value;                                                                         // 声明内部信号 ws_to_ds_value。
wire es_slot1_rf_we;                                                                                // 声明内部信号 es_slot1_rf_we。
wire [4:0] es_slot1_rf_waddr;                                                                       // 声明内部信号 es_slot1_rf_waddr。
wire [31:0] es_slot1_rf_wdata;                                                                      // 声明内部信号 es_slot1_rf_wdata。
wire ms_slot1_rf_we;                                                                                // 声明内部信号 ms_slot1_rf_we。
wire [4:0] ms_slot1_rf_waddr;                                                                       // 声明内部信号 ms_slot1_rf_waddr。
wire [31:0] ms_slot1_rf_wdata;                                                                      // 声明内部信号 ms_slot1_rf_wdata。
wire ws_slot1_rf_we = wb_ws_to_rf_bus1.rf_we;                                                       // 声明内部信号 ws_slot1_rf_we、wb_ws_to_rf_bus1、rf_we。
wire [4:0] ws_slot1_rf_waddr = wb_ws_to_rf_bus1.rf_waddr;                                           // 声明内部信号 ws_slot1_rf_waddr、wb_ws_to_rf_bus1、rf_waddr。
wire [31:0] ws_slot1_rf_wdata = wb_ws_to_rf_bus1.rf_wdata;                                          // 声明内部信号 ws_slot1_rf_wdata、wb_ws_to_rf_bus1、rf_wdata。
`ifdef SIMULATION
wire        verify_commit1_valid;                                                                   // 声明内部信号 verify_commit1_valid。
wire [31:0] verify_commit1_id;                                                                      // 声明内部信号 verify_commit1_id。
wire [15:0] verify_commit1_generation;                                                              // 声明内部信号 verify_commit1_generation。
wire        verify_slot1_ex_kill;                                                                   // 声明内部信号 verify_slot1_ex_kill。
wire [31:0] verify_slot1_ex_kill_id;                                                                // 声明内部信号 verify_slot1_ex_kill_id。
wire [15:0] verify_slot1_ex_kill_generation;                                                        // 声明内部信号 verify_slot1_ex_kill_generation。
wire        verify_slot1_mem_kill;                                                                  // 声明内部信号 verify_slot1_mem_kill。
wire [31:0] verify_slot1_mem_kill_id;                                                               // 声明内部信号 verify_slot1_mem_kill_id。
wire [15:0] verify_slot1_mem_kill_generation;                                                       // 声明内部信号 verify_slot1_mem_kill_generation。
`endif
wire        mem_data;                                                                               // 声明内部信号 mem_data。
wire        ms_ld_valid;                                                                            // 声明内部信号 ms_ld_valid。

// CSR读口和EX级CSR写载荷。
wire [15:0] csr_rnum;                                                                               // 声明内部信号 csr_rnum。
wire [31:0] csr_rdata;                                                                              // 声明内部信号 csr_rdata。
wire        csr_we;                                                                                 // 声明内部信号 csr_we。
wire [15:0] csr_wnum;                                                                               // 声明内部信号 csr_wnum。
wire [31:0] csr_wdata;                                                                              // 声明内部信号 csr_wdata。
// WB级CSR精确提交写口。
wire        ws_csr_we;                                                                              // 声明内部信号 ws_csr_we。
wire [15:0] ws_csr_wnum;                                                                            // 声明内部信号 ws_csr_wnum。
wire [31:0] ws_csr_wdata;                                                                           // 声明内部信号 ws_csr_wdata。
wire        ws_is_cnt_inst;                                                                         // 声明内部信号 ws_is_cnt_inst。
wire        ws_is_csr_rstat;                                                                        // 声明内部信号 ws_is_csr_rstat。
wire        ws_idle_op;                                                                             // 声明内部信号 ws_idle_op。
wire        idle_lock;                                                                              // 声明内部信号 idle_lock。
wire [31:0] idle_entry;                                                                             // 声明内部信号 idle_entry。
// IDLE被中断唤醒后应从IDLE后一条指令恢复取指。不要在IF看到has_int时
// 直接跳ex_entry：ERA/ESTAT/CRMD等异常现场仍然要等异常载体到WB才更新。
// 只有确认CSR异常现场可以可靠前递或提前提交时，这种捷径才安全。
assign idle_entry = ws_pc + 32'h4;                                                                  // 组合生成 idle_entry。
`ifndef MYCPU_DISABLE_TLB_MMU
wire        ws_is_tlbfill;                                                                          // 声明内部信号 ws_is_tlbfill。
wire [`TLB_IDX_W -1:0] ws_tlbfill_index;                                                            // 声明内部信号 ws_tlbfill_index。
`endif
// EX/MEM中尚未提交的TLB管理操作标记，ID用来串行化后续TLB管理指令。
`ifdef MYCPU_DISABLE_TLB_MMU
wire        es_has_tlb_op = 1'b0;                                                                   // 声明内部信号 es_has_tlb_op、b0。
wire        ms_has_tlb_op = 1'b0;                                                                   // 声明内部信号 ms_has_tlb_op、b0。
`else
wire        es_has_tlb_op;                                                                          // 声明内部信号 es_has_tlb_op。
wire        ms_has_tlb_op;                                                                          // 声明内部信号 ms_has_tlb_op。
`endif
// MEM级CSR写载荷，ID用来做CSR RAW冒险判断。
wire        ms_csr_we;                                                                              // 声明内部信号 ms_csr_we。
wire [15:0] ms_csr_wnum;                                                                            // 声明内部信号 ms_csr_wnum。
// WB提交级重定向请求：异常、ERTN、TLB/CSR管理指令refetch都会冲刷流水线并改PC。
wire        wb_redirect_req;                                                                        // 声明内部信号 wb_redirect_req。
wire [31:0] wb_redirect_target;                                                                     // 声明内部信号 wb_redirect_target。
wire        fetch_redirect_req;                                                                     // 声明内部信号 fetch_redirect_req。
wire [31:0] fetch_redirect_target;                                                                  // 声明内部信号 fetch_redirect_target。
wire        fetch_cancel_req;                                                                       // 声明内部信号 fetch_cancel_req。
wire        fetch_hold_req;                                                                         // 声明内部信号 fetch_hold_req。
// IF专用结构化接口。core内部仍保留CSR/TLB/redirect的标量线给其他级复用，
// 这里把IF需要的一组控制/翻译/TLB线打包后送进IF，字段含义见mycpu_bus_types.svh。
wire fetch_front_ctrl_t fetch_ctrl;                                                                 // 声明内部信号 fetch_front_ctrl_t、fetch_ctrl。
wire fetch_trans_csr_t  fetch_trans_csr;                                                            // 声明内部信号 fetch_trans_csr_t、fetch_trans_csr。
wire tlb_search_req_t   fetch_tlb_req;                                                              // 声明内部信号 tlb_search_req_t、fetch_tlb_req。
wire tlb_search_resp_t  fetch_tlb_resp;                                                             // 声明内部信号 tlb_search_resp_t、fetch_tlb_resp。
wire        ws_ex;                                                                                  // 声明内部信号 ws_ex。
 (* MAX_FANOUT = "8" *) wire        es_is_ex;
wire        ms_is_ex;                                                                               // 声明内部信号 ms_is_ex。
wire        ertn_flush;                                                                             // 声明内部信号 ertn_flush。
wire        has_int;                                                                                // 声明内部信号 has_int。
wire [ 5:0] ecode;                                                                                  // 声明内部信号 ecode。
wire [ 8:0] esubcode;                                                                               // 声明内部信号 esubcode。
wire [31:0] ws_pc;                                                                                  // 声明内部信号 ws_pc。
wire [31:0] csr_redirect_target;                                                                    // 声明内部信号 csr_redirect_target。
wire [31:0] wb_refetch_target;                                                                      // 声明内部信号 wb_refetch_target。
wire        ws_refetch_flush;                                                                       // 声明内部信号 ws_refetch_flush。
wire [31:0] ws_badv;                                                                                // 声明内部信号 ws_badv。
wire        vaddr_ex;                                                                               // 声明内部信号 vaddr_ex。
wire        error_addr;                                                                             // 声明内部信号 error_addr。
//cnt
wire[31:0] cntid;                                                                                   // 声明内部信号 cntid。
wire[31:0] cntvl;                                                                                   // 声明内部信号 cntvl。
wire[31:0] cntvh;                                                                                   // 声明内部信号 cntvh。

assign wb_refetch_target  = ws_pc + 32'h4;                                                          // 组合生成 wb_refetch_target。
assign wb_redirect_req    = ws_ex | ertn_flush | ws_refetch_flush;                                  // 组合生成 wb_redirect_req。
assign wb_redirect_target = ws_refetch_flush ? wb_refetch_target : csr_redirect_target;             // 组合生成 wb_redirect_target。

// LLbit register for ll.w/sc.w atomic operations
wire ws_inst_ll_w;                                                                                  // 声明内部信号 ws_inst_ll_w。
wire ws_inst_sc_w;                                                                                  // 声明内部信号 ws_inst_sc_w。
wire llbctl_klo;                                                                                    // 声明内部信号 llbctl_klo。
wire llbctl_wcllb;                                                                                  // 声明内部信号 llbctl_wcllb。
reg  LLbit;                                                                                         // 声明内部信号 LLbit。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        LLbit <= 1'b0;                                                                              // 时钟沿更新 LLbit。
    end else if (ertn_flush && !llbctl_klo) begin
        LLbit <= 1'b0;                                                                              // 时钟沿更新 LLbit。
    end else if (llbctl_wcllb) begin
        LLbit <= 1'b0;                                                                              // 时钟沿更新 LLbit。
    end else if (ws_inst_ll_w) begin
        LLbit <= 1'b1;                                                                              // 时钟沿更新 LLbit。
    end else if (ws_inst_sc_w) begin
        LLbit <= 1'b0;                                                                              // 时钟沿更新 LLbit。
    end
end


// Forward LLbit from WB to EXE: when ll.w is committing at WB this cycle,
// LLbit will be 1 next cycle. Any sc.w currently at EXE should see it as 1.
// (If wb_redirect_req is also set, EXE is being flushed, so the forwarded value is harmless.)
wire LLbit_fwd = ws_inst_ll_w || LLbit;                                                             // 声明内部信号 LLbit_fwd、ws_inst_ll_w、LLbit。

//tlb
// search port 0
wire [18:0] s0_vppn;                                                                                // 声明内部信号 s0_vppn。
wire        s0_va_bit12;                                                                            // 声明内部信号 s0_va_bit12。
wire [9 :0] s0_asid;                                                                                // 声明内部信号 s0_asid。
wire        s0_found;                                                                               // 声明内部信号 s0_found。
wire [$clog2(TLBNUM)-1:0]s0_index;                                                                  // 声明内部信号 s0_index。
wire [19:0] s0_ppn;                                                                                 // 声明内部信号 s0_ppn。
wire [5 :0] s0_ps;                                                                                  // 声明内部信号 s0_ps。
wire [1 :0] s0_plv;                                                                                 // 声明内部信号 s0_plv。
wire [1 :0] s0_mat;                                                                                 // 声明内部信号 s0_mat。
wire        s0_d;                                                                                   // 声明内部信号 s0_d。
wire        s0_v;                                                                                   // 声明内部信号 s0_v。
`ifndef MYCPU_DISABLE_TLB_MMU
// search port 1
wire [18:0] s1_vppn;                                                                                // 声明内部信号 s1_vppn。
wire [9 :0] s1_asid;                                                                                // 声明内部信号 s1_asid。
wire        s1_found;                                                                               // 声明内部信号 s1_found。
wire [$clog2(TLBNUM)-1:0] s1_index;                                                                 // 声明内部信号 s1_index。
// search port 2
wire [18:0] s2_vppn;                                                                                // 声明内部信号 s2_vppn。
wire        s2_va_bit12;                                                                            // 声明内部信号 s2_va_bit12。
wire [9 :0] s2_asid;                                                                                // 声明内部信号 s2_asid。
wire        s2_found;                                                                               // 声明内部信号 s2_found。
wire [$clog2(TLBNUM)-1:0] s2_index;                                                                 // 声明内部信号 s2_index。
wire [19:0] s2_ppn;                                                                                 // 声明内部信号 s2_ppn。
wire [5 :0] s2_ps;                                                                                  // 声明内部信号 s2_ps。
wire [1 :0] s2_plv;                                                                                 // 声明内部信号 s2_plv。
wire [1 :0] s2_mat;                                                                                 // 声明内部信号 s2_mat。
wire        s2_d;                                                                                   // 声明内部信号 s2_d。
wire        s2_v;                                                                                   // 声明内部信号 s2_v。
wire        wb_invtlb_valid;                                                                        // 声明内部信号 wb_invtlb_valid。
wire [4 :0] wb_invtlb_op;                                                                           // 声明内部信号 wb_invtlb_op。
wire [9 :0] wb_invtlb_asid;                                                                         // 声明内部信号 wb_invtlb_asid。
wire [18:0] wb_invtlb_vppn;                                                                         // 声明内部信号 wb_invtlb_vppn。
// write port
wire        ws_is_tlbwr;                                                                            // 声明内部信号 ws_is_tlbwr。
wire [$clog2(TLBNUM)-1:0] w_index;                                                                  // 声明内部信号 w_index。
wire        w_e;                                                                                    // 声明内部信号 w_e。
wire [18:0] w_vppn;                                                                                 // 声明内部信号 w_vppn。
wire [5 :0] w_ps  ;                                                                                 // 声明内部信号 w_ps。
wire [9 :0] w_asid;                                                                                 // 声明内部信号 w_asid。
wire        w_g;                                                                                    // 声明内部信号 w_g。
wire [19:0] w_ppn0;                                                                                 // 声明内部信号 w_ppn0。
wire [1 :0] w_plv0;                                                                                 // 声明内部信号 w_plv0。
wire [1 :0] w_mat0;                                                                                 // 声明内部信号 w_mat0。
wire        w_d0;                                                                                   // 声明内部信号 w_d0。
wire        w_v0;                                                                                   // 声明内部信号 w_v0。
wire [19:0] w_ppn1;                                                                                 // 声明内部信号 w_ppn1。
wire [1 :0] w_plv1;                                                                                 // 声明内部信号 w_plv1。
wire [1 :0] w_mat1;                                                                                 // 声明内部信号 w_mat1。
wire        w_d1;                                                                                   // 声明内部信号 w_d1。
wire        w_v1;                                                                                   // 声明内部信号 w_v1。
wire [`TLB_IDX_W -1:0] tlbfill_commit_index;                                                        // 声明内部信号 tlbfill_commit_index。
wire        tlb_commit_we;                                                                          // 声明内部信号 tlb_commit_we。
wire        tlb_commit_tlbwr;                                                                       // 声明内部信号 tlb_commit_tlbwr。
wire        tlb_commit_tlbfill;                                                                     // 声明内部信号 tlb_commit_tlbfill。
// read port
wire [$clog2(TLBNUM)-1:0] r_index;                                                                  // 声明内部信号 r_index。
wire        tlbrd_entry_valid;                                                                      // 声明内部信号 tlbrd_entry_valid。
wire [18:0] r_vppn;                                                                                 // 声明内部信号 r_vppn。
wire [5 :0] r_ps;                                                                                   // 声明内部信号 r_ps。
wire [9 :0] r_asid;                                                                                 // 声明内部信号 r_asid。
wire        r_g;                                                                                    // 声明内部信号 r_g。
wire [19:0] r_ppn0;                                                                                 // 声明内部信号 r_ppn0。
wire [1 :0] r_plv0;                                                                                 // 声明内部信号 r_plv0。
wire [1 :0] r_mat0;                                                                                 // 声明内部信号 r_mat0。
wire        r_d0;                                                                                   // 声明内部信号 r_d0。
wire        r_v0;                                                                                   // 声明内部信号 r_v0。
wire [19:0] r_ppn1;                                                                                 // 声明内部信号 r_ppn1。
wire [1 :0] r_plv1;                                                                                 // 声明内部信号 r_plv1。
wire [1 :0] r_mat1;                                                                                 // 声明内部信号 r_mat1。
wire        r_d1;                                                                                   // 声明内部信号 r_d1。
wire        r_v1;                                                                                   // 声明内部信号 r_v1。
`endif

// tlb csr
wire [31:0] csr_asid;                                                                               // 声明内部信号 csr_asid。
wire [31:0] csr_tlbehi;                                                                             // 声明内部信号 csr_tlbehi。
wire [31:0] csr_tlbelo0;                                                                            // 声明内部信号 csr_tlbelo0。
wire [31:0] csr_tlbelo1;                                                                            // 声明内部信号 csr_tlbelo1。
wire [31:0] csr_tlbidx;                                                                             // 声明内部信号 csr_tlbidx。
wire [31:0] csr_estate;                                                                             // 声明内部信号 csr_estate。
wire        wb_we_tlbidx;                                                                           // 声明内部信号 wb_we_tlbidx。
wire        wb_we_tlbehi;                                                                           // 声明内部信号 wb_we_tlbehi。
wire        wb_we_tlbelo0;                                                                          // 声明内部信号 wb_we_tlbelo0。
wire        wb_we_tlbelo1;                                                                          // 声明内部信号 wb_we_tlbelo1。
wire        wb_we_asid;                                                                             // 声明内部信号 wb_we_asid。
wire [31:0] wd_tlbidx;                                                                              // 声明内部信号 wd_tlbidx。
wire [31:0] wd_tlbehi;                                                                              // 声明内部信号 wd_tlbehi。
wire [31:0] wd_tlbelo0;                                                                             // 声明内部信号 wd_tlbelo0。
wire [31:0] wd_tlbelo1;                                                                             // 声明内部信号 wd_tlbelo1。
wire [31:0] wd_asid;                                                                                // 声明内部信号 wd_asid。

// vaddr csr
wire        crmd_da  ;                                                                              // 声明内部信号 crmd_da。
wire        crmd_pg  ;                                                                              // 声明内部信号 crmd_pg。
wire [ 1:0] crmd_plv ;                                                                              // 声明内部信号 crmd_plv。
wire [ 1:0] crmd_datm ;                                                                             // 声明内部信号 crmd_datm。
wire [ 9:0] va_asid  ;                                                                              // 声明内部信号 va_asid。
wire        dmw0_plv0;                                                                              // 声明内部信号 dmw0_plv0。
wire        dmw0_plv3;                                                                              // 声明内部信号 dmw0_plv3。
wire [ 1:0] dmw0_mat ;                                                                              // 声明内部信号 dmw0_mat。
wire        dmw1_plv0;                                                                              // 声明内部信号 dmw1_plv0。
wire        dmw1_plv3;                                                                              // 声明内部信号 dmw1_plv3。
wire [ 1:0] dmw1_mat ;                                                                              // 声明内部信号 dmw1_mat。
wire [ 2:0] dmw0_vseg;                                                                              // 声明内部信号 dmw0_vseg。
wire [ 2:0] dmw0_pseg;                                                                              // 声明内部信号 dmw0_pseg。
wire [ 2:0] dmw1_vseg;                                                                              // 声明内部信号 dmw1_vseg。
wire [ 2:0] dmw1_pseg;                                                                              // 声明内部信号 dmw1_pseg。

// 地址翻译状态改变后，EX要求前端从下一条重新取指
wire        addr_trans_refetch_req;                                                                 // 声明内部信号 addr_trans_refetch_req。
wire [31:0] addr_trans_refetch_pc;                                                                  // 声明内部信号 addr_trans_refetch_pc。
// EX级分支重定向结果
wire        es_br_flush;                                                                            // 声明内部信号 es_br_flush。
wire [31:0] es_br_target;                                                                           // 声明内部信号 es_br_target。
wire bpu_update_t bpu_update;                                                                       // 声明内部信号 bpu_update_t、bpu_update。

assign va_asid = csr_asid[9:0];                                                                     // 组合生成 va_asid。
// IF前端只关心“是否改PC/丢旧取指/暂停取指”，具体原因在core内先仲裁好。
// IDLE被中断唤醒时提前解除fetch_hold，让IF早一拍取IDLE+4；中断异常仍由ID打标并在WB精确提交。
// 重定向原因说明：
//   wb_redirect_req：WB精确提交点产生的异常/ERTN/TLB-refetch，最老且会更新CSR状态，优先级最高。
//   ws_idle_op：IDLE在WB提交，要求冲掉年轻指令并把前端PC放到IDLE+4恢复点。
//   addr_trans_refetch_req：EX执行修改地址翻译状态的CSR/IBAR，旧取指可能按旧翻译得到，需从EX下一条重新取。
//   es_br_flush：EX最终确认分支预测错误或未预测跳转，冲掉按旧PC取到的年轻指令。
// 优先级按“更老的提交级事件优先于更年轻的EX级修正”排列；addr_trans_refetch_req和es_br_flush同属EX，
// 正常不会由同一条指令同时产生，保留addr_trans_refetch_req在前只是让地址翻译状态改变的refetch更保守。
assign fetch_redirect_req    = wb_redirect_req | ws_idle_op | addr_trans_refetch_req | es_br_flush; // 组合生成 fetch_redirect_req。
assign fetch_redirect_target = wb_redirect_req ? wb_redirect_target                                 // 组合生成 fetch_redirect_target。
                             : ws_idle_op      ? idle_entry
                             : addr_trans_refetch_req ? addr_trans_refetch_pc
                                                       : es_br_target;
// fetch_cancel_req表示“当前前端路径已经作废”这个事件。
// IF内部会据此分别做三件事：冲掉已有IF级指令、挡住本拍旧方向请求、
// 若旧取指请求已经发出且未返回，则等待data_ok回来后丢弃。
assign fetch_cancel_req      = fetch_redirect_req;                                                  // 组合生成 fetch_cancel_req。
assign fetch_hold_req        = idle_lock && !has_int;                                               // 组合生成 fetch_hold_req。

// core内部分散产生的前端控制信号，在这里统一装成IF端口包。 TODO:用struct
assign fetch_ctrl.redirect_req    = fetch_redirect_req;                                             // 组合生成 fetch_ctrl.redirect_req。
assign fetch_ctrl.redirect_target = fetch_redirect_target;                                          // 组合生成 fetch_ctrl.redirect_target。
assign fetch_ctrl.cancel_req      = fetch_cancel_req;                                               // 组合生成 fetch_ctrl.cancel_req。
assign fetch_ctrl.hold_req        = fetch_hold_req;                                                 // 组合生成 fetch_ctrl.hold_req。

// CSR/DMW状态在core里仍以标量形式连接CSR模块；这里只整理出IF取指翻译需要的子集。
`ifdef MYCPU_DISABLE_TLB_MMU
assign fetch_trans_csr.crmd_da   = 1'b1;                                                            // 组合生成 fetch_trans_csr.crmd_da。
assign fetch_trans_csr.crmd_pg   = 1'b0;                                                            // 组合生成 fetch_trans_csr.crmd_pg。
`else
assign fetch_trans_csr.crmd_da   = crmd_da;                                                         // 组合生成 fetch_trans_csr.crmd_da。
assign fetch_trans_csr.crmd_pg   = crmd_pg;                                                         // 组合生成 fetch_trans_csr.crmd_pg。
`endif
assign fetch_trans_csr.crmd_plv  = crmd_plv;                                                        // 组合生成 fetch_trans_csr.crmd_plv。
assign fetch_trans_csr.asid      = va_asid;                                                         // 组合生成 fetch_trans_csr.asid。
assign fetch_trans_csr.dmw0_plv0 = dmw0_plv0;                                                       // 组合生成 fetch_trans_csr.dmw0_plv0。
assign fetch_trans_csr.dmw0_plv3 = dmw0_plv3;                                                       // 组合生成 fetch_trans_csr.dmw0_plv3。
assign fetch_trans_csr.dmw1_plv0 = dmw1_plv0;                                                       // 组合生成 fetch_trans_csr.dmw1_plv0。
assign fetch_trans_csr.dmw1_plv3 = dmw1_plv3;                                                       // 组合生成 fetch_trans_csr.dmw1_plv3。
assign fetch_trans_csr.dmw0_vseg = dmw0_vseg;                                                       // 组合生成 fetch_trans_csr.dmw0_vseg。
assign fetch_trans_csr.dmw0_pseg = dmw0_pseg;                                                       // 组合生成 fetch_trans_csr.dmw0_pseg。
assign fetch_trans_csr.dmw1_vseg = dmw1_vseg;                                                       // 组合生成 fetch_trans_csr.dmw1_vseg。
assign fetch_trans_csr.dmw1_pseg = dmw1_pseg;                                                       // 组合生成 fetch_trans_csr.dmw1_pseg。

// TLB search port 0仍是顶层标量端口；core边界负责和IF的结构化端口互相转换。
assign s0_vppn     = fetch_tlb_req.vppn;                                                            // 组合生成 s0_vppn。
assign s0_va_bit12 = fetch_tlb_req.va_bit12;                                                        // 组合生成 s0_va_bit12。
assign s0_asid     = fetch_tlb_req.asid;                                                            // 组合生成 s0_asid。

assign fetch_tlb_resp.found = s0_found;                                                             // 组合生成 fetch_tlb_resp.found。
assign fetch_tlb_resp.ppn   = s0_ppn;                                                               // 组合生成 fetch_tlb_resp.ppn。
assign fetch_tlb_resp.ps    = s0_ps;                                                                // 组合生成 fetch_tlb_resp.ps。
assign fetch_tlb_resp.plv   = s0_plv;                                                               // 组合生成 fetch_tlb_resp.plv。
assign fetch_tlb_resp.mat   = s0_mat;                                                               // 组合生成 fetch_tlb_resp.mat。
assign fetch_tlb_resp.d     = s0_d;                                                                 // 组合生成 fetch_tlb_resp.d。
assign fetch_tlb_resp.v     = s0_v;                                                                 // 组合生成 fetch_tlb_resp.v。

// 当前设计固定走真双提交，两个写回口直接连接寄存器堆与调试接口。
assign ws_to_rf_bus         = wb_ws_to_rf_bus;                                                      // 组合生成 ws_to_rf_bus。
assign ws_to_rf_bus1        = wb_ws_to_rf_bus1;                                                     // 组合生成 ws_to_rf_bus1。
assign debug_wb_pc          = wb_debug_wb_pc;                                                       // 组合生成 debug_wb_pc。
assign debug_wb_rf_we       = wb_debug_wb_rf_we;                                                    // 组合生成 debug_wb_rf_we。
assign debug_wb_rf_wnum     = wb_debug_wb_rf_wnum;                                                  // 组合生成 debug_wb_rf_wnum。
assign debug_wb_rf_wdata    = wb_debug_wb_rf_wdata;                                                 // 组合生成 debug_wb_rf_wdata。
assign debug1_wb_pc         = wb_debug1_wb_pc;                                                      // 组合生成 debug1_wb_pc。
assign debug1_wb_rf_we      = wb_debug1_wb_rf_we;                                                   // 组合生成 debug1_wb_rf_we。
assign debug1_wb_rf_wnum    = wb_debug1_wb_rf_wnum;                                                 // 组合生成 debug1_wb_rf_wnum。
assign debug1_wb_rf_wdata   = wb_debug1_wb_rf_wdata;                                                // 组合生成 debug1_wb_rf_wdata。
assign difftest_commit_bus  = wb_difftest_commit_bus;                                               // 组合生成 difftest_commit_bus。
assign difftest_commit1_bus = wb_difftest_commit1_bus;                                              // 组合生成 difftest_commit1_bus。

// IF级
if_stage if_stage(                                                                                  // 实例化 if_stage 子模块。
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
	    // 其他重定向/冲刷原因已经在core内合成为IF front-end control
	);
id_stage #(.TLBNUM(TLBNUM)) id_stage(                                                               // 实例化 id_stage 子模块。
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
	);
// EX级
exe_stage #(.TLBNUM(TLBNUM)) exe_stage(                                                             // 实例化 exe_stage 子模块。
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
    .crmd_da        (crmd_da        ),
    .crmd_pg        (crmd_pg        ),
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
	);
// MEM级
mem_stage mem_stage(                                                                                // 实例化 mem_stage 子模块。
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
	);
// WB级
wb_stage wb_stage(                                                                                  // 实例化 wb_stage 子模块。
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
		);

`ifdef SIMULATION
wire verify_slot1_issue = ds_to_es_valid && es_allowin                                              // 声明内部信号 verify_slot1_issue、ds_to_es_valid、es_allowin。
                        && ds_to_es_bus.slot1_valid;

dual_commit_verify_monitor u_dual_commit_verify_monitor(                                            // 实例化 dual_commit_verify_monitor 子模块。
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

// GPR regfile
regfile u_regfile(                                                                                  // 实例化 regfile 子模块。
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
	CSR_regfile u_csr(                                                                              // 实例化 CSR_regfile 子模块。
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
timer time_cnt_0(                                                                                   // 实例化 timer 子模块。
    .reset      (reset      ),
    .clk        (clk        ),
    .cntvh      (cntvh      ),
    .cntvl      (cntvl      )
);

// ============================================================================
// core级TLB实体与提交写口集中裁剪边界
// ============================================================================
`ifndef MYCPU_DISABLE_TLB_MMU
assign tlb_commit_tlbfill = ws_is_tlbfill;                                                          // 组合生成 tlb_commit_tlbfill。
assign tlb_commit_tlbwr   = ws_is_tlbwr;                                                            // 组合生成 tlb_commit_tlbwr。

random_index #(.WIDTH(`TLB_IDX_W),
               .LFSR_WIDTH(8)
) tlbfill_commit_index_gen(
    .clk          (clk                 ),
    .reset        (reset               ),
    .en           (tlb_commit_tlbfill  ),
    .random_index (tlbfill_commit_index)
);

// TLB写端口载荷由WB提交点的CSR快照组合生成，避免额外helper module影响Vivado源文件绑定。
wire tlb_commit_is_refill = (csr_estate[21:16] == 6'h3f);                                           // 声明内部信号 tlb_commit_is_refill、csr_estate、h3f。
assign tlb_commit_we = tlb_commit_tlbwr | tlb_commit_tlbfill;                                       // 组合生成 tlb_commit_we。
assign w_index       = tlb_commit_tlbfill ? tlbfill_commit_index : csr_tlbidx[`TLB_IDX_W-1:0];      // 组合生成 w_index。
assign w_e           = tlb_commit_we && (tlb_commit_is_refill || !csr_tlbidx[31]);                  // 组合生成 w_e。
assign w_vppn        = csr_tlbehi[31:13];                                                           // 组合生成 w_vppn。
assign w_ps          = csr_tlbidx[29:24];                                                           // 组合生成 w_ps。
assign w_asid        = csr_asid[9:0];                                                               // 组合生成 w_asid。
assign w_g           = csr_tlbelo0[6] & csr_tlbelo1[6];                                             // 组合生成 w_g。
assign w_ppn0        = csr_tlbelo0[27:8];                                                           // 组合生成 w_ppn0。
assign w_plv0        = csr_tlbelo0[3:2];                                                            // 组合生成 w_plv0。
assign w_mat0        = csr_tlbelo0[5:4];                                                            // 组合生成 w_mat0。
assign w_d0          = csr_tlbelo0[1];                                                              // 组合生成 w_d0。
assign w_v0          = csr_tlbelo0[0];                                                              // 组合生成 w_v0。
assign w_ppn1        = csr_tlbelo1[27:8];                                                           // 组合生成 w_ppn1。
assign w_plv1        = csr_tlbelo1[3:2];                                                            // 组合生成 w_plv1。
assign w_mat1        = csr_tlbelo1[5:4];                                                            // 组合生成 w_mat1。
assign w_d1          = csr_tlbelo1[1];                                                              // 组合生成 w_d1。
assign w_v1          = csr_tlbelo1[0];                                                              // 组合生成 w_v1。
`endif

`ifdef MYCPU_DISABLE_TLB_MMU
assign s0_found = 1'b0;                                                                             // 组合生成 s0_found。
assign s0_index = {$clog2(TLBNUM){1'b0}};                                                           // 组合生成 s0_index。
assign s0_ppn   = 20'b0;                                                                            // 组合生成 s0_ppn。
assign s0_ps    = 6'b0;                                                                             // 组合生成 s0_ps。
assign s0_plv   = 2'b0;                                                                             // 组合生成 s0_plv。
assign s0_mat   = 2'b0;                                                                             // 组合生成 s0_mat。
assign s0_d     = 1'b0;                                                                             // 组合生成 s0_d。
assign s0_v     = 1'b0;                                                                             // 组合生成 s0_v。
`else
tlb #(.TLBNUM(TLBNUM)) tlb (                                                                        // 实例化 tlb 子模块。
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
module dual_commit_verify_monitor(                                                                  // 定义 dual_commit_verify_monitor 模块。
    input wire        clk,                                                                          // 声明模块端口 clk。
    input wire        reset,                                                                        // 声明模块端口 reset。
    input wire        issue_valid,                                                                  // 声明模块端口 issue_valid。
    input wire [31:0] issue_id,                                                                     // 声明模块端口 issue_id。
    input wire [15:0] issue_generation,                                                             // 声明模块端口 issue_generation。
    input wire        ex_kill_valid,                                                                // 声明模块端口 ex_kill_valid。
    input wire [31:0] ex_kill_id,                                                                   // 声明模块端口 ex_kill_id。
    input wire [15:0] ex_kill_generation,                                                           // 声明模块端口 ex_kill_generation。
    input wire        mem_kill_valid,                                                               // 声明模块端口 mem_kill_valid。
    input wire [31:0] mem_kill_id,                                                                  // 声明模块端口 mem_kill_id。
    input wire [15:0] mem_kill_generation,                                                          // 声明模块端口 mem_kill_generation。
    input wire        global_flush,                                                                 // 声明模块端口 global_flush。
    input wire        commit_valid,                                                                 // 声明模块端口 commit_valid。
    input wire [31:0] commit_id,                                                                    // 声明模块端口 commit_id。
    input wire [15:0] commit_generation                                                             // 声明模块端口 commit_generation。
);

localparam integer DEPTH = 16;                                                                      // 定义本模块使用的常量或状态编码。
localparam integer MAX_WAIT_CYCLES = 5_000_000;                                                     // 定义本模块使用的常量或状态编码。
reg [31:0] entry_id [0:DEPTH-1];                                                                    // 声明内部信号 entry_id。
reg [15:0] entry_generation [0:DEPTH-1];                                                            // 声明内部信号 entry_generation。
reg [31:0] entry_wait [0:DEPTH-1];                                                                  // 声明内部信号 entry_wait。
reg        entry_killed [0:DEPTH-1];                                                                // 声明内部信号 entry_killed。
integer count;                                                                                      // 声明内部信号 integer、count。
integer i;                                                                                          // 声明内部信号 integer、i。
integer found;                                                                                      // 声明内部信号 integer、found。
reg [31:0] last_issued_id;                                                                          // 声明内部信号 last_issued_id。
reg [31:0] last_resolved_id;                                                                        // 声明内部信号 last_resolved_id。

task automatic pop_front;
    integer j;                                                                                      // 声明内部信号 integer、j。
    begin
        last_resolved_id = entry_id[0];                                                             // 在当前组合过程设置 last_resolved_id。
        for (j = 0; j < DEPTH-1; j = j + 1) begin
            entry_id[j]         = entry_id[j+1];                                                    // 在当前组合过程设置 entry_id[j]。
            entry_generation[j] = entry_generation[j+1];                                            // 在当前组合过程设置 entry_generation[j]。
            entry_wait[j]       = entry_wait[j+1];                                                  // 在当前组合过程设置 entry_wait[j]。
            entry_killed[j]     = entry_killed[j+1];                                                // 在当前组合过程设置 entry_killed[j]。
        end
        entry_id[DEPTH-1]         = 32'd0;
        entry_generation[DEPTH-1] = 16'd0;
        entry_wait[DEPTH-1]       = 32'd0;
        entry_killed[DEPTH-1]     = 1'b0;
        count = count - 1;                                                                          // 在当前组合过程设置 count。
    end
endtask

task automatic mark_killed;
    input [31:0] kill_id;                                                                           // 声明模块端口 kill_id。
    input [15:0] kill_generation;                                                                   // 声明模块端口 kill_generation。
    input integer kill_source;                                                                      // 声明模块端口 integer、kill_source。
    integer j;                                                                                      // 声明内部信号 integer、j。
    begin
        found = 0;                                                                                  // 在当前组合过程设置 found。
        for (j = 0; j < DEPTH; j = j + 1) begin
            if ((j < count) && (entry_id[j] == kill_id)) begin                                      // 条件成立时执行该分支。
                if (entry_generation[j] != kill_generation)                                         // 条件成立时执行该分支。
                    $fatal(1, "slot1 kill generation mismatch id=%0d", kill_id);
                entry_killed[j] = 1'b1;                                                             // 在当前组合过程设置 entry_killed[j]。
                found = 1;                                                                          // 在当前组合过程设置 found。
            end
        end
        if (!found)                                                                                 // 条件成立时执行该分支。
            $fatal(1, "slot1 legal-flush token not outstanding source=%0d id=%0d gen=%0d count=%0d head=%0d/%0d",
                   kill_source, kill_id, kill_generation, count,
                   entry_id[0], entry_generation[0]);
    end
endtask

always @(negedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        count = 0;                                                                                  // 在当前组合过程设置 count。
        last_issued_id = 32'd0;                                                                     // 在当前组合过程设置 last_issued_id。
        last_resolved_id = 32'd0;                                                                   // 在当前组合过程设置 last_resolved_id。
        for (i = 0; i < DEPTH; i = i + 1) begin
            entry_id[i] = 32'd0;                                                                    // 在当前组合过程设置 entry_id[i]。
            entry_generation[i] = 16'd0;                                                            // 在当前组合过程设置 entry_generation[i]。
            entry_wait[i] = 32'd0;                                                                  // 在当前组合过程设置 entry_wait[i]。
            entry_killed[i] = 1'b0;                                                                 // 在当前组合过程设置 entry_killed[i]。
        end
    end else begin
        for (i = 0; i < DEPTH; i = i + 1) begin
            if (i < count) begin                                                                    // 条件成立时执行该分支。
                entry_wait[i] = entry_wait[i] + 32'd1;                                              // 在当前组合过程设置 entry_wait[i]。
                if (entry_wait[i] > MAX_WAIT_CYCLES)                                                // 条件成立时执行该分支。
                    $fatal(1, "slot1 neither committed nor legally flushed id=%0d gen=%0d",
                           entry_id[i], entry_generation[i]);
            end
        end

        if (global_flush) begin                                                                     // 条件成立时执行该分支。
            count = 0;                                                                              // 在当前组合过程设置 count。
            last_resolved_id = last_issued_id;                                                      // 在当前组合过程设置 last_resolved_id。
            for (i = 0; i < DEPTH; i = i + 1) begin
                entry_id[i] = 32'd0;                                                                // 在当前组合过程设置 entry_id[i]。
                entry_generation[i] = 16'd0;                                                        // 在当前组合过程设置 entry_generation[i]。
                entry_wait[i] = 32'd0;                                                              // 在当前组合过程设置 entry_wait[i]。
                entry_killed[i] = 1'b0;                                                             // 在当前组合过程设置 entry_killed[i]。
            end
        end else begin
            if (commit_valid) begin                                                                 // 条件成立时执行该分支。
                if ((count == 0) || entry_killed[0]                                                 // 条件成立时执行该分支。
                    || (entry_id[0] != commit_id)
                    || (entry_generation[0] != commit_generation))
                    $fatal(1, "slot1 duplicate/out-of-order/old-generation commit id=%0d gen=%0d",
                           commit_id, commit_generation);
                pop_front();
            end

            if (ex_kill_valid)                                                                      // 条件成立时执行该分支。
                mark_killed(ex_kill_id, ex_kill_generation, 1);
            if (mem_kill_valid)                                                                     // 条件成立时执行该分支。
                mark_killed(mem_kill_id, mem_kill_generation, 2);
            while ((count > 0) && entry_killed[0])
                pop_front();

            if (issue_valid) begin                                                                  // 条件成立时执行该分支。
                if ((issue_id == 32'd0) || (issue_id <= last_issued_id)                             // 条件成立时执行该分支。
                    || (issue_id <= last_resolved_id) || (count >= DEPTH))
                    $fatal(1, "slot1 duplicate/non-monotonic issue id=%0d", issue_id);
                entry_id[count] = issue_id;                                                         // 在当前组合过程设置 entry_id[count]。
                entry_generation[count] = issue_generation;                                         // 在当前组合过程设置 entry_generation[count]。
                entry_wait[count] = 32'd0;                                                          // 在当前组合过程设置 entry_wait[count]。
                entry_killed[count] = 1'b0;                                                         // 在当前组合过程设置 entry_killed[count]。
                count = count + 1;                                                                  // 在当前组合过程设置 count。
                last_issued_id = issue_id;                                                          // 在当前组合过程设置 last_issued_id。
            end
        end
    end
end

endmodule
`endif
