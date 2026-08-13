// 核心与存储层封装：仲裁缓存、非缓存访问和Cache维护请求。

`include "mycpu.h"

module core_cache_wrap(                                                                             // 定义 core_cache_wrap 模块。
    input  wire       clk               ,                                                           // 声明模块端口 clk。
    input  wire       resetn            ,                                                           // 声明模块端口 resetn。
    //to AXI
    // with DCache
    output wire        cache_data_req,                                                              // 声明模块端口 cache_data_req。
    output wire        cache_data_wr,                                                               // 声明模块端口 cache_data_wr。
    output wire [ 7:0] cache_data_rd_len,                                                           // 声明模块端口 cache_data_rd_len。
    output wire [31:0] cache_data_rd_addr,                                                          // 声明模块端口 cache_data_rd_addr。
    output wire [ 2:0] cache_data_rd_size,  // AXI ARSIZE：cached refill每拍word，uncached按CPU原始宽度
    input  wire        cache_data_rd_rdy,   //# arready
    input  wire        cache_data_ret_valid,//# data_ok
    input  wire        cache_data_ret_last, //# last
    input  wire [31:0] cache_data_ret_data,                                                         // 声明模块端口 cache_data_ret_data。
    output wire [ 7:0] cache_data_wr_len,   //#
    output wire [31:0] cache_data_wr_addr,                                                          // 声明模块端口 cache_data_wr_addr。
    output wire [ 3:0] cache_data_wr_wstrb,                                                         // 声明模块端口 cache_data_wr_wstrb。
    output wire[127:0] cache_data_wr_data,                                                          // 声明模块端口 cache_data_wr_data。
    input  wire        cache_data_wr_rdy,   //# awready

    // data sram interface
    input  wire        data_sram_addr_ok,                                                           // 声明模块端口 data_sram_addr_ok。
    input  wire        data_sram_data_ok,                                                           // 声明模块端口 data_sram_data_ok。

    // Unified L2 maintenance sideband.
    output wire        l2_cacop_valid,                                                              // 声明模块端口 l2_cacop_valid。
    output wire [ 1:0] l2_cacop_op,                                                                 // 声明模块端口 l2_cacop_op。
    output wire [31:0] l2_cacop_addr,                                                               // 声明模块端口 l2_cacop_addr。
    input  wire        l2_cacop_ready,                                                              // 声明模块端口 l2_cacop_ready。
    input  wire        l2_cacop_done,                                                               // 声明模块端口 l2_cacop_done。

    // with ICache
    output wire        cache_inst_req,                                                              // 声明模块端口 cache_inst_req。
    output wire        cache_inst_wr,                                                               // 声明模块端口 cache_inst_wr。
    output wire [ 7:0] cache_inst_rd_len,                                                           // 声明模块端口 cache_inst_rd_len。
    output wire [31:0] cache_inst_rd_addr,                                                          // 声明模块端口 cache_inst_rd_addr。
    input  wire        cache_inst_rd_rdy,   //# arready
    input  wire        cache_inst_ret_valid,//# data_ok
    input  wire        cache_inst_ret_last, //# last
    input  wire [31:0] cache_inst_ret_data,                                                         // 声明模块端口 cache_inst_ret_data。
    output wire [ 7:0] cache_inst_wr_len,   //#
    output wire [31:0] cache_inst_wr_addr,                                                          // 声明模块端口 cache_inst_wr_addr。
    output wire [ 3:0] cache_inst_wr_wstrb,                                                         // 声明模块端口 cache_inst_wr_wstrb。
    output wire[127:0] cache_inst_wr_data,                                                          // 声明模块端口 cache_inst_wr_data。
    input  wire        cache_inst_wr_rdy,   //# awready

    // 写回级 trace 接口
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
    output wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus,                                    // 声明模块端口 difftest_gpr_bus。
    // 硬件中断输入
    input  wire [ 7:0] hw_int                                                                       // 声明模块端口 hw_int。
);

wire         ibar_flush;                                                                            // 声明内部信号 ibar_flush。

wire         cacop_valid;                                                                           // 声明内部信号 cacop_valid。
wire         cacop_valid_f;                                                                         // 声明内部信号 cacop_valid_f。
reg          cacop_valid_r;                                                                         // 声明内部信号 cacop_valid_r。

// inst sram interface
wire        cpu_data_req    ;                                                                       // 声明内部信号 cpu_data_req。
wire        cpu_data_wr     ;                                                                       // 声明内部信号 cpu_data_wr。
wire [ 1:0] cpu_data_size   ;                                                                       // 声明内部信号 cpu_data_size。
wire [31:0] cpu_data_addr   ;                                                                       // 声明内部信号 cpu_data_addr。
wire [ 3:0] cpu_data_wstrb  ;                                                                       // 声明内部信号 cpu_data_wstrb。
wire [31:0] cpu_data_wdata  ;                                                                       // 声明内部信号 cpu_data_wdata。
wire        cpu_data_addr_ok;                                                                       // 声明内部信号 cpu_data_addr_ok。
wire        cpu_data_data_ok;                                                                       // 声明内部信号 cpu_data_data_ok。
wire [31:0] cpu_data_rdata  ;                                                                       // 声明内部信号 cpu_data_rdata。
wire [15:0] cpu_data_request_generation;                                                            // 声明内部信号 cpu_data_request_generation。
wire        cpu_data_request_kill_valid;                                                            // 声明内部信号 cpu_data_request_kill_valid。
wire [15:0] cpu_data_request_kill_generation;                                                       // 声明内部信号 cpu_data_request_kill_generation。
wire [31:0] cpu_data_request_pc;                                                                    // 声明内部信号 cpu_data_request_pc。
wire [31:0] cpu_data_request_vaddr;                                                                 // 声明内部信号 cpu_data_request_vaddr。
wire        cpu_data_request_load_unsigned;                                                         // 声明内部信号 cpu_data_request_load_unsigned。
wire        cpu_data_request_is_llsc;                                                               // 声明内部信号 cpu_data_request_is_llsc。

// ============================================================================
// 1. CACOP请求生命周期和L1/L2维护顺序
// ============================================================================
// CPU侧CACOP只接受一次。DCache type1先等L1维护完成，再把同一op/address
// 入队到L2；显式type2直接入队。完成信号覆盖请求实际经过的全部层级。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(~resetn) begin                                                                               // 条件成立时执行该分支。
        cacop_valid_r <= 1'b0;                                                                      // 时钟沿更新 cacop_valid_r。
    end
    else if(cacop_valid_f & cpu_data_addr_ok) begin                                                 // 条件成立时执行该分支。
        cacop_valid_r <= 1'b1;                                                                      // 时钟沿更新 cacop_valid_r。
    end
    else if(cacop_valid_r & cpu_data_data_ok) begin                                                 // 条件成立时执行该分支。
        cacop_valid_r <= 1'b0;                                                                      // 时钟沿更新 cacop_valid_r。
    end
end

assign cacop_valid = cacop_valid_f | cacop_valid_r;                                                 // 组合生成 cacop_valid。

wire [ 4:0]  cacop_code_f;                                                                          // 声明内部信号 cacop_code_f。
wire         cacop_stall;                                                                           // 声明内部信号 cacop_stall。

wire         icache_cacop;                                                                          // 声明内部信号 icache_cacop。
wire         dcache_cacop;                                                                          // 声明内部信号 dcache_cacop。
wire         unsupported_cacop;                                                                     // 声明内部信号 unsupported_cacop。
wire [ 1:0]  cacop_op;                                                                              // 声明内部信号 cacop_op。
wire         cacop_is_icache_f;                                                                     // 声明内部信号 cacop_is_icache_f。
wire         cacop_is_dcache_f;                                                                     // 声明内部信号 cacop_is_dcache_f。
wire         cacop_is_l2_f;                                                                         // 声明内部信号 cacop_is_l2_f。
reg          l2_cacop_pending;                                                                      // 声明内部信号 l2_cacop_pending。
reg  [ 1:0]  l2_cacop_op_r;                                                                         // 声明内部信号 l2_cacop_op_r。
reg  [31:0]  l2_cacop_addr_r;                                                                       // 声明内部信号 l2_cacop_addr_r。
reg          l2_cacop_queued_r;                                                                     // 声明内部信号 l2_cacop_queued_r。
reg  [ 1:0]  cacop_op_accepted_r;                                                                   // 声明内部信号 cacop_op_accepted_r。
reg  [31:0]  cacop_addr_accepted_r;                                                                 // 声明内部信号 cacop_addr_accepted_r。
reg          icache_cacop_accepted;                                                                 // 声明内部信号 icache_cacop_accepted。
reg          dcache_cacop_accepted;                                                                 // 声明内部信号 dcache_cacop_accepted。
reg          l2_cacop_accepted;                                                                     // 声明内部信号 l2_cacop_accepted。
reg          cacop_needs_l2_accepted;                                                               // 声明内部信号 cacop_needs_l2_accepted。
reg          unsupported_cacop_accepted;                                                            // 声明内部信号 unsupported_cacop_accepted。
reg          cacop_l1_done_r;                                                                       // 声明内部信号 cacop_l1_done_r。
reg          cacop_l2_done_r;                                                                       // 声明内部信号 cacop_l2_done_r。

assign cacop_is_icache_f = (cacop_code_f[2:0] == 3'b000);                                           // 组合生成 cacop_is_icache_f。
assign cacop_is_dcache_f = (cacop_code_f[2:0] == 3'b001);                                           // 组合生成 cacop_is_dcache_f。
assign cacop_is_l2_f = (cacop_code_f[2:0] == 3'b010);                                               // 组合生成 cacop_is_l2_f。
assign icache_cacop = cacop_valid_f & cacop_is_icache_f;                                            // 组合生成 icache_cacop。
assign dcache_cacop = cacop_valid_f & cacop_is_dcache_f;                                            // 组合生成 dcache_cacop。
wire l2_cacop = cacop_valid_f & cacop_is_l2_f;                                                      // 声明内部信号 l2_cacop、cacop_valid_f、cacop_is_l2_f。
assign unsupported_cacop = cacop_valid_f & ~cacop_is_icache_f                                       // 组合生成 unsupported_cacop。
                                         & ~cacop_is_dcache_f
                                         & ~cacop_is_l2_f;
assign cacop_op = cacop_code_f[4:3];                                                                // 组合生成 cacop_op。
assign l2_cacop_valid = l2_cacop_pending;                                                           // 组合生成 l2_cacop_valid。
wire l2_cacop_queue_ready = !l2_cacop_pending;                                                      // 声明内部信号 l2_cacop_queue_ready、l2_cacop_pending。
assign l2_cacop_op = l2_cacop_op_r;                                                                 // 组合生成 l2_cacop_op。
assign l2_cacop_addr = l2_cacop_addr_r;                                                             // 组合生成 l2_cacop_addr。
wire cascade_l1_cacop_to_l2 = cacop_valid_r                                                         // 声明内部信号 cascade_l1_cacop_to_l2、cacop_valid_r。
                            && dcache_cacop_accepted
                            && cacop_l1_done_r
                            && !l2_cacop_queued_r;

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!resetn) begin                                                                              // 条件成立时执行该分支。
        l2_cacop_pending <= 1'b0;                                                                   // 时钟沿更新 l2_cacop_pending。
        l2_cacop_op_r <= 2'b0;                                                                      // 时钟沿更新 l2_cacop_op_r。
        l2_cacop_addr_r <= 32'b0;                                                                   // 时钟沿更新 l2_cacop_addr_r。
        l2_cacop_queued_r <= 1'b0;                                                                  // 时钟沿更新 l2_cacop_queued_r。
    end else begin
        if (l2_cacop_pending && l2_cacop_ready)                                                     // 条件成立时执行该分支。
            l2_cacop_pending <= 1'b0;                                                               // 时钟沿更新 l2_cacop_pending。
        if (l2_cacop && l2_cacop_queue_ready) begin                                                 // 条件成立时执行该分支。
            l2_cacop_pending <= 1'b1;                                                               // 时钟沿更新 l2_cacop_pending。
            l2_cacop_op_r <= cacop_op;                                                              // 时钟沿更新 l2_cacop_op_r。
            l2_cacop_addr_r <= cpu_data_addr;                                                       // 时钟沿更新 l2_cacop_addr_r。
            l2_cacop_queued_r <= 1'b1;                                                              // 时钟沿更新 l2_cacop_queued_r。
        end else if (cascade_l1_cacop_to_l2 && l2_cacop_queue_ready) begin
            l2_cacop_pending <= 1'b1;                                                               // 时钟沿更新 l2_cacop_pending。
            l2_cacop_op_r <= cacop_op_accepted_r;                                                   // 时钟沿更新 l2_cacop_op_r。
            l2_cacop_addr_r <= cacop_addr_accepted_r;                                               // 时钟沿更新 l2_cacop_addr_r。
            l2_cacop_queued_r <= 1'b1;                                                              // 时钟沿更新 l2_cacop_queued_r。
        end
        if (cacop_valid_r && cpu_data_data_ok)                                                      // 条件成立时执行该分支。
            l2_cacop_queued_r <= 1'b0;                                                              // 时钟沿更新 l2_cacop_queued_r。
    end
end

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(~resetn) begin                                                                               // 条件成立时执行该分支。
        icache_cacop_accepted      <= 1'b0;                                                         // 时钟沿更新 icache_cacop_accepted。
        dcache_cacop_accepted      <= 1'b0;                                                         // 时钟沿更新 dcache_cacop_accepted。
        l2_cacop_accepted          <= 1'b0;                                                         // 时钟沿更新 l2_cacop_accepted。
        cacop_needs_l2_accepted    <= 1'b0;                                                         // 时钟沿更新 cacop_needs_l2_accepted。
        unsupported_cacop_accepted <= 1'b0;                                                         // 时钟沿更新 unsupported_cacop_accepted。
        cacop_op_accepted_r         <= 2'b0;                                                        // 时钟沿更新 cacop_op_accepted_r。
        cacop_addr_accepted_r       <= 32'b0;                                                       // 时钟沿更新 cacop_addr_accepted_r。
    end
    else if(cacop_valid_f & cpu_data_addr_ok) begin                                                 // 条件成立时执行该分支。
        icache_cacop_accepted      <= cacop_is_icache_f;                                            // 时钟沿更新 icache_cacop_accepted。
        dcache_cacop_accepted      <= cacop_is_dcache_f;                                            // 时钟沿更新 dcache_cacop_accepted。
        l2_cacop_accepted          <= cacop_is_l2_f;                                                // 时钟沿更新 l2_cacop_accepted。
        cacop_needs_l2_accepted    <= cacop_is_dcache_f                                             // 时钟沿更新 cacop_needs_l2_accepted。
                                   | cacop_is_l2_f;
        unsupported_cacop_accepted <= ~cacop_is_icache_f & ~cacop_is_dcache_f                       // 时钟沿更新 unsupported_cacop_accepted。
                                                           & ~cacop_is_l2_f;
        cacop_op_accepted_r         <= cacop_op;                                                    // 时钟沿更新 cacop_op_accepted_r。
        cacop_addr_accepted_r       <= cpu_data_addr;                                               // 时钟沿更新 cacop_addr_accepted_r。
    end
    else if(cacop_valid_r & cpu_data_data_ok) begin                                                 // 条件成立时执行该分支。
        icache_cacop_accepted      <= 1'b0;                                                         // 时钟沿更新 icache_cacop_accepted。
        dcache_cacop_accepted      <= 1'b0;                                                         // 时钟沿更新 dcache_cacop_accepted。
        l2_cacop_accepted          <= 1'b0;                                                         // 时钟沿更新 l2_cacop_accepted。
        cacop_needs_l2_accepted    <= 1'b0;                                                         // 时钟沿更新 cacop_needs_l2_accepted。
        unsupported_cacop_accepted <= 1'b0;                                                         // 时钟沿更新 unsupported_cacop_accepted。
    end
end

wire         data_mem_type_f; // fresh CPU数据请求的缓存属性：1=CC cached，0=SUC uncached
reg  [ 1:0]  data_mem_type_r; // 已被addr_ok接收、正在等data_ok的请求类型：00空闲，01 cached，10 uncached

// ============================================================================
// 2. 数据请求缓存属性锁存
// ============================================================================
// addr_ok后CPU地址可以变化，因此cached/uncached归属必须保持到data_ok。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(~resetn) begin                                                                               // 条件成立时执行该分支。
        data_mem_type_r <= 2'b00;                                                                   // 时钟沿更新 data_mem_type_r。
    end
    else if(cpu_data_req & cpu_data_addr_ok) begin                                                  // 条件成立时执行该分支。
        if(data_mem_type_f) begin                                                                   // 条件成立时执行该分支。
            data_mem_type_r <= 2'b01;                                                               // 时钟沿更新 data_mem_type_r。
        end
        else begin
            data_mem_type_r <= 2'b10;                                                               // 时钟沿更新 data_mem_type_r。
        end
    end
    else if((pending_data_cached && cpu_data_any_data_ok_c)                                         // 条件成立时执行该分支。
         || (pending_data_uncached && cpu_data_data_ok)) begin
        data_mem_type_r <= 2'b00;                                                                   // 时钟沿更新 data_mem_type_r。
    end
end
// data口没有真正排队，只记录一条已接收但未返回的请求类型。
// 同类型切换允许“上一条data_ok”和“下一条addr_ok”同拍发生；cached/uncached互相切换时停一拍，
// 等data_mem_type_r清空后再接收，避免fresh请求被送进错误路径。
wire pending_data_cached   = data_mem_type_r[0];                                                    // 声明内部信号 pending_data_cached、data_mem_type_r。
wire pending_data_uncached = data_mem_type_r[1];                                                    // 声明内部信号 pending_data_uncached、data_mem_type_r。
wire fresh_data_cached     = data_mem_type_f;                                                       // 声明内部信号 fresh_data_cached、data_mem_type_f。
wire fresh_data_uncached   = ~data_mem_type_f;                                                      // 声明内部信号 fresh_data_uncached、data_mem_type_f。
wire fresh_cached_can_enter   = fresh_data_cached   & ~pending_data_uncached;                       // 声明内部信号 fresh_cached_can_enter、fresh_data_cached、pending_data_uncached。
wire fresh_uncached_can_enter = fresh_data_uncached & ~pending_data_cached;                         // 声明内部信号 fresh_uncached_can_enter、fresh_data_uncached、pending_data_cached。
wire dcache_path_busy      = pending_data_cached | fresh_cached_can_enter;                          // 声明内部信号 dcache_path_busy、pending_data_cached、fresh_cached_can_enter。
wire data_mem_type_resp    = pending_data_cached;                                                   // 声明内部信号 data_mem_type_resp、pending_data_cached。

wire         cache_inst_rd_req;                                                                     // 声明内部信号 cache_inst_rd_req。
wire         cache_inst_wr_req;                                                                     // 声明内部信号 cache_inst_wr_req。

wire         dcache_bus_rd_req;                                                                     // 声明内部信号 dcache_bus_rd_req。
wire         dcache_bus_wr_req;                                                                     // 声明内部信号 dcache_bus_wr_req。

// ============================================================================
// 3. ICache请求和维护路由
// ============================================================================
assign cache_inst_req    = cache_inst_rd_req | cache_inst_wr_req;                                   // 组合生成 cache_inst_req。
assign cache_inst_wr     = cache_inst_wr_req;                                                       // 组合生成 cache_inst_wr。
// Cache端口只发整条cache line：4个32-bit beat，所以AXI len固定为3。
assign cache_inst_rd_len = 8'h03;                                                                   // 组合生成 cache_inst_rd_len。
assign cache_inst_wr_len = 8'h03;                                                                   // 组合生成 cache_inst_wr_len。

//with CPU
// inst sram interface
wire        cpu_inst_req    ;                                                                       // 声明内部信号 cpu_inst_req。
wire [31:0] cpu_inst_addr   ;                                                                       // 声明内部信号 cpu_inst_addr。
wire        cpu_inst_addr_ok;                                                                       // 声明内部信号 cpu_inst_addr_ok。
wire        cpu_inst_data_ok;                                                                       // 声明内部信号 cpu_inst_data_ok。
wire [31:0] cpu_inst_request_vaddr;                                                                 // 声明内部信号 cpu_inst_request_vaddr。
wire [15:0] cpu_inst_request_generation;                                                            // 声明内部信号 cpu_inst_request_generation。
wire        cpu_inst_request_kill_valid;                                                            // 声明内部信号 cpu_inst_request_kill_valid。
wire [15:0] cpu_inst_request_kill_generation;                                                       // 声明内部信号 cpu_inst_request_kill_generation。
wire [15:0] cpu_cache_flush_generation;                                                             // 声明内部信号 cpu_cache_flush_generation。
wire        cpu_inst_addr_ok_c;                                                                     // 声明内部信号 cpu_inst_addr_ok_c。
wire        cpu_inst_data_ok_c;       // ICache普通取指完成，不含CACOP维护完成
wire        cpu_inst_maint_data_ok_c; // ICache维护操作完成，只给CACOP响应使用
wire        cpu_inst_any_data_ok_c;   // 兼容总完成信号，调试/对照用
wire [31:0] cpu_inst_rdata  ;                                                                       // 声明内部信号 cpu_inst_rdata。
wire [31:0] cpu_inst_rdata_next;                                                                    // 声明内部信号 cpu_inst_rdata_next。
wire        cpu_inst_rdata_next_valid;                                                              // 声明内部信号 cpu_inst_rdata_next_valid。


//with ICache
wire [ 7:0]  cache_inst_index ;                                                                     // 声明内部信号 cache_inst_index。
wire [19:0]  cache_inst_tag   ;                                                                     // 声明内部信号 cache_inst_tag。
wire [ 3:0]  cache_inst_offset;                                                                     // 声明内部信号 cache_inst_offset。
wire [31:0]  cache_inst_rdata ;                                                                     // 声明内部信号 cache_inst_rdata。
wire [31:0]  cache_inst_rdata_next;                                                                 // 声明内部信号 cache_inst_rdata_next。
wire         cache_inst_rdata_next_valid;                                                           // 声明内部信号 cache_inst_rdata_next_valid。

// uncached/MMIO读返回后，先把目标数据放回MEM级按地址低位期望的字节lane。
// 最终的符号/零扩展仍在MEM级统一完成。
function [31:0] align_read_data;
    input [31:0] raw_data;                                                                          // 声明模块端口 raw_data。
    input [1:0]  size;                                                                              // 声明模块端口 size。
    input [1:0]  addr_lo;                                                                           // 声明模块端口 addr_lo。
    begin
        case (size)                                                                                 // 按 size 选择处理路径。
            2'b10: begin
                align_read_data = raw_data;                                                         // 在当前组合过程设置 align_read_data。
            end
            2'b01: begin
                case (addr_lo)                                                                      // 按 addr_lo 选择处理路径。
                    2'b00:  align_read_data = {16'b0, raw_data[15: 0]};
                    default: align_read_data = {raw_data[31:16], 16'b0};
                endcase
            end
            default: begin
                case (addr_lo)                                                                      // 按 addr_lo 选择处理路径。
                    2'b00: align_read_data = {24'b0, raw_data[ 7: 0]};
                    2'b01: align_read_data = {16'b0, raw_data[15: 8],  8'b0};
                    2'b10: align_read_data = { 8'b0, raw_data[23:16], 16'b0};
                    2'b11: align_read_data = {       raw_data[31:24], 24'b0};
                endcase
            end
        endcase
    end
endfunction

// ICache CACOP指令从数据侧进入，本拍维护ICache时用data口携带的地址。
assign cache_inst_tag    = icache_cacop ? cpu_data_addr[31:12] : cpu_inst_addr[31:12];              // 组合生成 cache_inst_tag。
assign cache_inst_index  = icache_cacop ? cpu_data_addr[11: 4] : cpu_inst_addr[11: 4];              // 组合生成 cache_inst_index。
assign cache_inst_offset = icache_cacop ? cpu_data_addr[ 3: 0] : cpu_inst_addr[ 3: 0];              // 组合生成 cache_inst_offset。

assign cpu_inst_rdata = cache_inst_rdata;                                                           // 组合生成 cpu_inst_rdata。
assign cpu_inst_rdata_next = cache_inst_rdata_next;                                                 // 组合生成 cpu_inst_rdata_next。

// 多周期 CACOP 返回阶段使用addr_ok时锁存的请求类型。
wire icache_cacop_resp = cacop_valid_r & icache_cacop_accepted;                                     // 声明内部信号 icache_cacop_resp、cacop_valid_r、icache_cacop_accepted。
wire dcache_cacop_resp = cacop_valid_r & dcache_cacop_accepted;                                     // 声明内部信号 dcache_cacop_resp、cacop_valid_r、dcache_cacop_accepted。
wire l2_cacop_resp = cacop_valid_r & l2_cacop_accepted;                                             // 声明内部信号 l2_cacop_resp、cacop_valid_r、l2_cacop_accepted。
wire unsupported_cacop_resp = cacop_valid_r & unsupported_cacop_accepted;                           // 声明内部信号 unsupported_cacop_resp、cacop_valid_r、unsupported_cacop_accepted。

// ICache CACOP来自更老的EX级指令；只要它在等待或正在占用ICache，
// 普通取指就不能在它前面拿到addr_ok。cacop_stall为1时，cache内部也不会
// 给普通取指addr_ok_c，这里显式按pending的CACOP屏蔽，避免依赖双重取反表达。
assign cpu_inst_addr_ok = ~icache_cacop & cpu_inst_addr_ok_c;                                       // 组合生成 cpu_inst_addr_ok。
// 已接收的ICache CACOP还在等待维护完成时，普通IF不能收到取指data_ok；
// CACOP自己的完成走data口的maint_data_ok路径。
assign cpu_inst_data_ok = ~icache_cacop_resp & cpu_inst_data_ok_c;                                  // 组合生成 cpu_inst_data_ok。
assign cpu_inst_rdata_next_valid = ~icache_cacop_resp & cache_inst_rdata_next_valid;                // 组合生成 cpu_inst_rdata_next_valid。


// DCache普通lookup端口：只给DCache阵列使用，和输出到bridge的cache_data_*合并通道区分开。
wire [ 7:0]  dcache_index ;                                                                         // 声明内部信号 dcache_index。
wire [19:0]  dcache_tag   ;                                                                         // 声明内部信号 dcache_tag。
wire [ 3:0]  dcache_offset;                                                                         // 声明内部信号 dcache_offset。
wire [31:0]  dcache_rdata ;                                                                         // 声明内部信号 dcache_rdata。
// DCache实例侧信号：还没经过wrapper对CACOP/uncached路径的最终选择。
wire        cached_cpu_data_req;                                                                    // 声明内部信号 cached_cpu_data_req。
wire        cpu_data_addr_ok_c;                                                                     // 声明内部信号 cpu_data_addr_ok_c。
wire        cpu_data_data_ok_c;       // DCache普通CPU访问完成，不含CACOP维护完成
wire        cpu_data_maint_data_ok_c; // DCache维护操作完成，只给CACOP响应使用
wire        cpu_data_any_data_ok_c;   // 兼容总完成信号，调试/对照用
wire [31:0] dcache_bus_rd_addr;                                                                     // 声明内部信号 dcache_bus_rd_addr。
wire [31:0] dcache_bus_wr_addr;                                                                     // 声明内部信号 dcache_bus_wr_addr。
wire [ 3:0] dcache_bus_wr_wstrb;                                                                    // 声明内部信号 dcache_bus_wr_wstrb。
wire [127:0] dcache_bus_wr_data;                                                                    // 声明内部信号 dcache_bus_wr_data。
wire         dcache_writeback_pending;                                                              // 声明内部信号 dcache_writeback_pending。

// ============================================================================
// 4. DCache与uncached/MMIO互斥仲裁
// ============================================================================
// CPU 不在 DMA order 写入处做硬件特判。Linux/PMON 应通过通用 cache
// 属性和 CACOP 保证 descriptor 对 DMA 可见
wire dcache_cacop_any      = dcache_cacop;                                                          // 声明内部信号 dcache_cacop_any、dcache_cacop。
wire [1:0] dcache_cacop_op = cacop_op;                                                              // 声明内部信号 dcache_cacop_op、cacop_op。
// DCache内部发到AXI bridge的请求，包含miss refill读、脏行写回和CACOP写回。
wire dcache_bus_req    = dcache_bus_rd_req | dcache_bus_wr_req;                                     // 声明内部信号 dcache_bus_req、dcache_bus_rd_req、dcache_bus_wr_req。
// data口不是队列，而是在DCache、uncached直通、CACOP之间选择：
// - 对CPU返回addr_ok/data_ok时，要选DCache还是AXI直通；
// - 对AXI bridge发请求时，要选DCache refill/writeback还是uncached请求。
// fresh_*_can_enter已经把“同路径可同拍、换路径停一拍”的规则做成对称判断。
// CACOP 可能从 uncached 映射地址发出，但 DCache 产生的 dirty writeback
// 仍必须走 cache_data_* 到 AXI bridge，不能被 CPU 访问属性挡掉。
wire data_port_owned_by_dcache = dcache_path_busy | dcache_cacop_any | dcache_cacop_resp            // 声明内部信号 dcache_path_busy、dcache_cacop_any、dcache_cacop_resp。
                               | dcache_bus_req | dcache_writeback_pending;
// CPU uncached 只有在 DCache/CACOP 不占用 data 口时才能直通 AXI bridge。
wire uncached_path_can_forward = fresh_uncached_can_enter & ~data_port_owned_by_dcache;             // 声明内部信号 uncached_path_can_forward、fresh_uncached_can_enter、data_port_owned_by_dcache。
wire uncached_bus_req    = cpu_data_req & uncached_path_can_forward;                                // 声明内部信号 uncached_bus_req、cpu_data_req、uncached_path_can_forward。
wire uncached_bus_rd_req = uncached_bus_req & ~cpu_data_wr;                                         // 声明内部信号 uncached_bus_rd_req、uncached_bus_req、cpu_data_wr。
wire uncached_bus_wr_req = uncached_bus_req &  cpu_data_wr;                                         // 声明内部信号 uncached_bus_wr_req、uncached_bus_req、cpu_data_wr。
wire [ 7:0] uncached_bus_rd_len   = 8'h00;                                                          // 声明内部信号 uncached_bus_rd_len、h00。
wire [31:0] uncached_bus_rd_addr  = cpu_data_addr;        // 使用精确字节地址；ARSIZE按CPU访问宽度生成
wire [ 2:0] uncached_bus_rd_size  = {1'b0, cpu_data_size}; // lb/lh/lw分别对应1/2/4字节
wire [ 7:0] uncached_bus_wr_len   = 8'h00;                                                          // 声明内部信号 uncached_bus_wr_len、h00。
wire [31:0] uncached_bus_wr_addr  = cpu_data_addr;                                                  // 声明内部信号 uncached_bus_wr_addr、cpu_data_addr。
wire [ 3:0] uncached_bus_wr_wstrb = cpu_data_wstrb;                                                 // 声明内部信号 uncached_bus_wr_wstrb、cpu_data_wstrb。
wire [127:0] uncached_bus_wr_data = {96'b0, cpu_data_wdata};                                        // 声明内部信号 uncached_bus_wr_data、b0、cpu_data_wdata。
wire [31:0] dcache_lookup_addr = cpu_data_addr;                                                     // 声明内部信号 dcache_lookup_addr、cpu_data_addr。

assign dcache_tag    = dcache_lookup_addr[31:12];                                                   // 组合生成 dcache_tag。
assign dcache_index  = dcache_lookup_addr[11: 4];                                                   // 组合生成 dcache_index。
assign dcache_offset = dcache_lookup_addr[ 3: 0];                                                   // 组合生成 dcache_offset。

// 目前不放开DCache和uncached并发：两类请求在这里合成原来的data侧bridge通道。
assign cache_data_req    = dcache_bus_req | uncached_bus_req;                                       // 组合生成 cache_data_req。
assign cache_data_wr     = dcache_bus_wr_req | uncached_bus_wr_req;                                 // 组合生成 cache_data_wr。
assign cache_data_rd_len = dcache_bus_rd_req ? 8'h03                                                // 组合生成 cache_data_rd_len。
                                             : uncached_bus_rd_len;
assign cache_data_rd_addr= dcache_bus_rd_req ? dcache_bus_rd_addr                                   // 组合生成 cache_data_rd_addr。
                                             : uncached_bus_rd_addr;
assign cache_data_rd_size= dcache_bus_rd_req ? 3'b010              // cached burst 每拍 1 word
                                             : uncached_bus_rd_size; // uncached使用CPU原始访问宽度

assign cache_data_wr_len   = dcache_bus_wr_req ? 8'h03                                              // 组合生成 cache_data_wr_len。
                                               : uncached_bus_wr_len;
assign cache_data_wr_addr  = dcache_bus_wr_req ? dcache_bus_wr_addr                                 // 组合生成 cache_data_wr_addr。
                                               : uncached_bus_wr_addr;
assign cache_data_wr_wstrb = dcache_bus_wr_req ? dcache_bus_wr_wstrb                                // 组合生成 cache_data_wr_wstrb。
                                               : uncached_bus_wr_wstrb;
assign cache_data_wr_data  = dcache_bus_wr_req ? dcache_bus_wr_data                                 // 组合生成 cache_data_wr_data。
                                               : uncached_bus_wr_data;

// DCache CACOP由cache内部消化，不把CPU数据请求送进普通DCache访问口。
assign cached_cpu_data_req = dcache_cacop_any       ? 1'b0                                          // 组合生成 cached_cpu_data_req。
                           : fresh_cached_can_enter ? cpu_data_req
                                                    : 1'b0;

// data口addr_ok按请求来源仲裁。CACOP优先于普通CPU data访问；ICache CACOP
// 被stall时保持阻塞，不允许后面的DCache/uncached请求插队。uncached只有在
// 本拍真的送给bridge时才回addr_ok，避免把其它路径的ready误回给MMIO请求。
assign cpu_data_addr_ok = unsupported_cacop ? 1'b1                                                  // 组合生成 cpu_data_addr_ok。
                        : icache_cacop      ? (~cacop_stall & cpu_inst_addr_ok_c)
                        : dcache_cacop      ? cpu_data_addr_ok_c
                        : l2_cacop          ? l2_cacop_queue_ready
                        : fresh_cached_can_enter ? cpu_data_addr_ok_c
                        : uncached_bus_req  ? data_sram_addr_ok
                                            : 1'b0;

wire select_unsupported_cacop_data = unsupported_cacop_resp;                                        // 声明内部信号 select_unsupported_cacop_data、unsupported_cacop_resp。
wire select_icache_cacop_data      = ~select_unsupported_cacop_data                                 // 声明内部信号 select_icache_cacop_data、select_unsupported_cacop_data。
                                  && icache_cacop_resp
                                  && ~cacop_stall;
wire select_dcache_cacop_data      = ~select_unsupported_cacop_data                                 // 声明内部信号 select_dcache_cacop_data、select_unsupported_cacop_data。
                                  && ~select_icache_cacop_data
                                  && dcache_cacop_resp;
wire select_l2_cacop_data          = ~select_unsupported_cacop_data                                 // 声明内部信号 select_l2_cacop_data、select_unsupported_cacop_data。
                                  && ~select_icache_cacop_data
                                  && ~select_dcache_cacop_data
                                  && l2_cacop_resp;
wire no_data_cacop_selected        = ~select_unsupported_cacop_data                                 // 声明内部信号 no_data_cacop_selected、select_unsupported_cacop_data。
                                  && ~select_icache_cacop_data
                                  && ~select_dcache_cacop_data
                                  && ~select_l2_cacop_data;
wire select_cached_cpu_data        = no_data_cacop_selected & data_mem_type_resp;                   // 声明内部信号 select_cached_cpu_data、no_data_cacop_selected、data_mem_type_resp。
wire select_uncached_cpu_data      = no_data_cacop_selected & ~data_mem_type_resp;                  // 声明内部信号 select_uncached_cpu_data、no_data_cacop_selected、data_mem_type_resp。

// ============================================================================
// 5. CPU响应选择和重复响应防护
// ============================================================================
wire unsupported_cacop_data_ok = select_unsupported_cacop_data;                                     // 声明内部信号 unsupported_cacop_data_ok、select_unsupported_cacop_data。
wire cacop_l1_done_now = (icache_cacop_accepted && cpu_inst_maint_data_ok_c)                        // 声明内部信号 cacop_l1_done_now、icache_cacop_accepted、cpu_inst_maint_data_ok_c。
                       || (dcache_cacop_accepted && cpu_data_maint_data_ok_c);
wire cacop_l1_complete = l2_cacop_accepted || cacop_l1_done_r || cacop_l1_done_now;                 // 声明内部信号 l2_cacop_accepted、cacop_l1_done_r、cacop_l1_done_now。
wire cacop_l2_complete = !cacop_needs_l2_accepted || cacop_l2_done_r || l2_cacop_done;              // 声明内部信号 cacop_needs_l2_accepted、cacop_l2_done_r、l2_cacop_done。
wire cacop_all_levels_done = cacop_l1_complete && cacop_l2_complete;                                // 声明内部信号 cacop_all_levels_done、cacop_l1_complete、cacop_l2_complete。
wire icache_cacop_data_ok      = select_icache_cacop_data & cacop_all_levels_done;                  // 声明内部信号 icache_cacop_data_ok、select_icache_cacop_data、cacop_all_levels_done。
wire dcache_cacop_data_ok      = select_dcache_cacop_data & cacop_all_levels_done;                  // 声明内部信号 dcache_cacop_data_ok、select_dcache_cacop_data、cacop_all_levels_done。
wire l2_cacop_data_ok          = select_l2_cacop_data & cacop_all_levels_done;                      // 声明内部信号 l2_cacop_data_ok、select_l2_cacop_data、cacop_all_levels_done。
wire cached_cpu_data_ok        = select_cached_cpu_data   & cpu_data_data_ok_c;                     // 声明内部信号 cached_cpu_data_ok、select_cached_cpu_data、cpu_data_data_ok_c。
wire uncached_cpu_data_ok      = select_uncached_cpu_data & data_sram_data_ok;                      // 声明内部信号 uncached_cpu_data_ok、select_uncached_cpu_data、data_sram_data_ok。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!resetn || (cacop_valid_f && cpu_data_addr_ok)) begin                                       // 条件成立时执行该分支。
        cacop_l1_done_r <= 1'b0;                                                                    // 时钟沿更新 cacop_l1_done_r。
        cacop_l2_done_r <= 1'b0;                                                                    // 时钟沿更新 cacop_l2_done_r。
    end else if (cacop_valid_r) begin
        if (cacop_l1_done_now)                                                                      // 条件成立时执行该分支。
            cacop_l1_done_r <= 1'b1;                                                                // 时钟沿更新 cacop_l1_done_r。
        if (l2_cacop_done)                                                                          // 条件成立时执行该分支。
            cacop_l2_done_r <= 1'b1;                                                                // 时钟沿更新 cacop_l2_done_r。
    end
end

assign cpu_data_data_ok = unsupported_cacop_data_ok                                                 // 组合生成 cpu_data_data_ok。
                        | icache_cacop_data_ok
                        | dcache_cacop_data_ok
                        | l2_cacop_data_ok
                        | cached_cpu_data_ok
                        | uncached_cpu_data_ok;
// data请求被接受后锁存宽度和低位地址；data_ok返回前EX可能已经进入下一条指令。
reg [1:0] cpu_data_size_r;                                                                          // 声明内部信号 cpu_data_size_r。
reg [1:0] cpu_data_addr_lo_r;                                                                       // 声明内部信号 cpu_data_addr_lo_r。
reg       cpu_data_wr_r;                                                                            // 声明内部信号 cpu_data_wr_r。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (~resetn) begin                                                                              // 条件成立时执行该分支。
        cpu_data_size_r    <= 2'b10;                                                                // 时钟沿更新 cpu_data_size_r。
        cpu_data_addr_lo_r <= 2'b00;                                                                // 时钟沿更新 cpu_data_addr_lo_r。
        cpu_data_wr_r      <= 1'b0;                                                                 // 时钟沿更新 cpu_data_wr_r。
    end
    else if (cpu_data_req & cpu_data_addr_ok) begin                                                 // 条件成立时执行该分支。
        cpu_data_size_r    <= cpu_data_size;                                                        // 时钟沿更新 cpu_data_size_r。
        cpu_data_addr_lo_r <= cpu_data_addr[1:0];                                                   // 时钟沿更新 cpu_data_addr_lo_r。
        cpu_data_wr_r      <= cpu_data_wr;                                                          // 时钟沿更新 cpu_data_wr_r。
    end
end
// cached返回的是包含目标byte lane的自然32-bit word，由MEM完成子字提取和符号扩展。
// uncached/MMIO返回会受AXI ARSIZE和地址低位影响，因此只对该路径执行align_read_data。
assign cpu_data_rdata   = data_mem_type_resp ? dcache_rdata                                         // 组合生成 cpu_data_rdata。
                                             : align_read_data(cache_data_ret_data, cpu_data_size_r, cpu_data_addr_lo_r);


// ============================================================================
// 6. CPU核心和L1 Cache实例
// ============================================================================
mycpu_core cpu_core(                                                                                // 实例化 mycpu_core 子模块。
    .clk              (clk             ),
    .resetn           (resetn          ),  //low active

    .inst_sram_req    (cpu_inst_req    ),
    .inst_sram_addr   (cpu_inst_addr   ),
    .inst_request_vaddr(cpu_inst_request_vaddr),
    .inst_request_generation(cpu_inst_request_generation),
    .inst_request_kill_valid(cpu_inst_request_kill_valid),
    .inst_request_kill_generation(cpu_inst_request_kill_generation),
    .cache_flush_generation(cpu_cache_flush_generation),
    .inst_sram_addr_ok(cpu_inst_addr_ok),
    .inst_sram_data_ok(cpu_inst_data_ok),
    .inst_sram_rdata  (cpu_inst_rdata  ),
    .inst_sram_rdata_next (cpu_inst_rdata_next),
    .inst_sram_rdata_next_valid(cpu_inst_rdata_next_valid),
    
    .data_sram_req    (cpu_data_req    ),
    .data_sram_wr     (cpu_data_wr     ),
    .data_sram_size   (cpu_data_size   ),
    .data_sram_wstrb  (cpu_data_wstrb  ),
    .data_sram_addr   (cpu_data_addr   ),
    .data_sram_wdata  (cpu_data_wdata  ),
    .data_sram_addr_ok(cpu_data_addr_ok),
    .data_sram_data_ok(cpu_data_data_ok),
    .data_sram_rdata  (cpu_data_rdata  ),
    .data_mem_type    (data_mem_type_f ),
    .data_request_generation(cpu_data_request_generation),
    .data_request_kill_valid(cpu_data_request_kill_valid),
    .data_request_kill_generation(cpu_data_request_kill_generation),
    .data_request_pc(cpu_data_request_pc),
    .data_request_vaddr(cpu_data_request_vaddr),
    .data_request_load_unsigned(cpu_data_request_load_unsigned),
    .data_request_is_llsc(cpu_data_request_is_llsc),
    //CACOP
    .cacop_valid      (cacop_valid_f   ),
    .cacop_code       (cacop_code_f    ),
    //IBAR
    .ibar_flush       (ibar_flush      ),
    // Hardware interrupts
    .hw_int           (hw_int          ),
    
    // 写回级 trace 接口
    .debug_wb_pc      (debug_wb_pc      ),
    .debug_wb_rf_we   (debug_wb_rf_we   ),
    .debug_wb_rf_wnum (debug_wb_rf_wnum ),
    .debug_wb_rf_wdata(debug_wb_rf_wdata),
    .debug1_wb_pc      (debug1_wb_pc      ),
    .debug1_wb_rf_we   (debug1_wb_rf_we   ),
    .debug1_wb_rf_wnum (debug1_wb_rf_wnum ),
    .debug1_wb_rf_wdata(debug1_wb_rf_wdata),
    .difftest_commit_bus(difftest_commit_bus),
    .difftest_commit1_bus(difftest_commit1_bus),
    .difftest_csr_bus   (difftest_csr_bus   ),
    .difftest_gpr_bus   (difftest_gpr_bus   )
);

cache #(.IS_ICACHE(1)) icache(                                                                      // 实例化 cache 子模块。
    .clk      (clk                 ),
    .resetn   (resetn              ),

    .valid    (cpu_inst_req        ),
    .op       (1'b0                ),
    .index    (cache_inst_index    ),
    .tag      (cache_inst_tag      ),
    .offset   (cache_inst_offset   ),
    .wstrb    (4'b0                ),
    .wdata    (32'b0               ),
    .request_generation(cpu_inst_request_generation),
    .request_kill_valid(cpu_inst_request_kill_valid),
    .request_kill_generation(cpu_inst_request_kill_generation),
    .trace_pc(cpu_inst_request_vaddr),
    .trace_vaddr(cpu_inst_request_vaddr),
    .trace_flush_generation(cpu_cache_flush_generation),
    .request_size(2'b10),
    .request_load_unsigned(1'b0),
    .request_is_llsc(1'b0),

    .cacop_valid(icache_cacop      ),
    .cacop_op   (cacop_op          ),
    .cacop_stall(cacop_stall       ),
    .ibar_flush (ibar_flush        ),

    .addr_ok  (cpu_inst_addr_ok_c  ),
    .data_ok  (cpu_inst_any_data_ok_c),
    .cpu_data_ok  (cpu_inst_data_ok_c),
    .maint_data_ok(cpu_inst_maint_data_ok_c),
    .rdata    (cache_inst_rdata    ),
    .rdata_next(cache_inst_rdata_next),
    .rdata_next_valid(cache_inst_rdata_next_valid),

    .rd_req   (cache_inst_rd_req   ),
    .rd_addr  (cache_inst_rd_addr  ),
    .rd_rdy   (cache_inst_rd_rdy   ),
    .ret_valid(cache_inst_ret_valid),
    .ret_last (cache_inst_ret_last ),
    .ret_data (cache_inst_ret_data ),

    .wr_req   (cache_inst_wr_req   ),
    .wr_addr  (cache_inst_wr_addr  ),
    .wr_wstrb (cache_inst_wr_wstrb ),
    .wr_data  (cache_inst_wr_data  ),
    .wr_rdy   (cache_inst_wr_rdy   ),
    .writeback_pending()
);

cache dcache(                                                                                       // 实例化 cache 子模块。
    .clk      (clk                 ),
    .resetn   (resetn              ),
    
    .valid    (cached_cpu_data_req ),
    .op       (cpu_data_wr         ),
    .index    (dcache_index        ),
    .tag      (dcache_tag          ),
    .offset   (dcache_offset       ),
    .wstrb    (cpu_data_wstrb      ),
    .wdata    (cpu_data_wdata      ),
    .request_generation(cpu_data_request_generation),
    .request_kill_valid(cpu_data_request_kill_valid),
    .request_kill_generation(cpu_data_request_kill_generation),
    .trace_pc(cpu_data_request_pc),
    .trace_vaddr(cpu_data_request_vaddr),
    .trace_flush_generation(cpu_cache_flush_generation),
    .request_size(cpu_data_size),
    .request_load_unsigned(cpu_data_request_load_unsigned),
    .request_is_llsc(cpu_data_request_is_llsc),

    .cacop_valid(dcache_cacop_any  ),
    .cacop_op   (dcache_cacop_op   ),
    .cacop_stall(                  ),
    .ibar_flush (1'b0              ),

    .addr_ok  (cpu_data_addr_ok_c  ),
    .data_ok  (cpu_data_any_data_ok_c),
    .cpu_data_ok  (cpu_data_data_ok_c),
    .maint_data_ok(cpu_data_maint_data_ok_c),
    .rdata    (dcache_rdata        ),
    .rdata_next(),
    .rdata_next_valid(),

    .rd_req   (dcache_bus_rd_req   ),
    .rd_addr  (dcache_bus_rd_addr  ),
    .rd_rdy   (cache_data_rd_rdy   ),
    .ret_valid(cache_data_ret_valid),
    .ret_last (cache_data_ret_last ),
    .ret_data (cache_data_ret_data ),

    .wr_req   (dcache_bus_wr_req   ),
    .wr_addr  (dcache_bus_wr_addr  ),
    .wr_wstrb (dcache_bus_wr_wstrb ),
    .wr_data  (dcache_bus_wr_data  ),
    .wr_rdy   (cache_data_wr_rdy   ),
    .writeback_pending(dcache_writeback_pending)
);


endmodule
