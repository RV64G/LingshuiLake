`timescale 1ns / 1ps
`include "mycpu_defs.vh"

// myCPU 顶层：直接对接 chiplab 框架要求的 core_top 接口
module core_top(
    input           aclk,
    input           aresetn,
    input    [ 7:0] intrpt,
    // AXI 接口
    // 读请求通道
    output   [ 3:0] arid,
    output   [31:0] araddr,
    output   [ 7:0] arlen,
    output   [ 2:0] arsize,
    output   [ 1:0] arburst,
    output   [ 1:0] arlock,
    output   [ 3:0] arcache,
    output   [ 2:0] arprot,
    output          arvalid,
    input           arready,
    // 读响应通道
    input    [ 3:0] rid,
    input    [31:0] rdata,
    input    [ 1:0] rresp,
    input           rlast,
    input           rvalid,
    output          rready,
    // 写请求通道
    output   [ 3:0] awid,
    output   [31:0] awaddr,
    output   [ 7:0] awlen,
    output   [ 2:0] awsize,
    output   [ 1:0] awburst,
    output   [ 1:0] awlock,
    output   [ 3:0] awcache,
    output   [ 2:0] awprot,
    output          awvalid,
    input           awready,
    // 写数据通道
    output   [ 3:0] wid,
    output   [31:0] wdata,
    output   [ 3:0] wstrb,
    output          wlast,
    output          wvalid,
    input           wready,
    // 写响应通道
    input    [ 3:0] bid,
    input    [ 1:0] bresp,
    input           bvalid,
    output          bready,

    // 框架调试/信息接口
    input           break_point,
    input           infor_flag,
    input    [ 4:0] reg_num,
    output          ws_valid,
    output   [31:0] rf_rdata,

    // 写回级 trace 接口
    output [31:0] debug0_wb_pc,
    output [ 3:0] debug0_wb_rf_wen,
    output [ 4:0] debug0_wb_rf_wnum,
    output [31:0] debug0_wb_rf_wdata,

    // loongson 框架保留的 ILA 探针端口；内部按当前调试目标重新打包
    output [159:0] dbg_ila_pc_bus,
    output [159:0] dbg_ila_addr_bus,
    output [ 95:0] dbg_ila_core_ctrl,
    output [ 95:0] dbg_ila_wrap_ctrl,
    output [ 95:0] dbg_ila_cache_ctrl,
    output [ 95:0] dbg_ila_axi_ctrl,
    output [383:0] dbg_ila_store_bus
    `ifdef CPU_2CMT
    ,
    output [31:0] debug1_wb_pc,
    output        debug1_wb_rf_wen,
    output [ 4:0] debug1_wb_rf_wnum,
    output [31:0] debug1_wb_rf_wdata
    `endif
);

// =============================================================================
// chiplab 框架辅助接口
// =============================================================================

// 当前未实现交互式寄存器查看，先固定返回空值
assign ws_valid = 1'b0;
assign rf_rdata = 32'b0;

// =============================================================================
// 写回 trace 与 Difftest 总线
// =============================================================================

// CPU 内部写回级 trace 信号
wire [31:0] debug_wb_pc;
wire [ 3:0] debug_wb_rf_we;
wire [ 4:0] debug_wb_rf_wnum;
wire [31:0] debug_wb_rf_wdata;

wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus;
wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus;
wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus;

// 映射到 chiplab 框架 trace 接口
assign debug0_wb_pc       = debug_wb_pc;
assign debug0_wb_rf_wen   = debug_wb_rf_we;
assign debug0_wb_rf_wnum  = debug_wb_rf_wnum;
assign debug0_wb_rf_wdata = debug_wb_rf_wdata;

`ifdef CPU_2CMT
assign debug1_wb_pc       = 32'b0;
assign debug1_wb_rf_wen   = 1'b0;
assign debug1_wb_rf_wnum  = 5'b0;
assign debug1_wb_rf_wdata = 32'b0;
`endif

// =============================================================================
// cache 与 AXI bridge 之间的内部总线
// =============================================================================

wire        cache_inst_req;
wire        cache_inst_wr;
wire [ 7:0] cache_inst_rd_len;
wire [31:0] cache_inst_rd_addr;
wire        cache_inst_rd_rdy;
wire        cache_inst_ret_valid;
wire        cache_inst_ret_last;
wire [31:0] cache_inst_ret_data;
wire [ 7:0] cache_inst_wr_len;
wire [31:0] cache_inst_wr_addr;
wire [ 3:0] cache_inst_wr_wstrb;
wire [127:0] cache_inst_wr_data;
wire        cache_inst_wr_rdy;

wire        cache_data_req;
wire        cache_data_wr;
wire [ 7:0] cache_data_rd_len;
wire [31:0] cache_data_rd_addr;
wire [ 2:0] cache_data_rd_size;
wire        cache_data_rd_rdy;
wire        cache_data_ret_valid;
wire        cache_data_ret_last;
wire [31:0] cache_data_ret_data;
wire [ 7:0] cache_data_wr_len;
wire [31:0] cache_data_wr_addr;
wire [ 3:0] cache_data_wr_wstrb;
wire [127:0] cache_data_wr_data;
wire        cache_data_wr_rdy;

wire        data_sram_addr_ok;
wire        data_sram_data_ok;
wire        axi_bridge_busy;

wire [ 3:0] dcache_dbg_main_state;
wire        dcache_dbg_write_state;
wire        dcache_dbg_read_out;
wire [ 3:0] dcache_dbg_cacop_mode_r;
wire        dcache_dbg_addr_ok;
wire        dcache_dbg_data_ok;
wire        dcache_dbg_cacop_valid_in;
wire        dcache_dbg_cache_hit;
wire        dcache_dbg_way0_hit;
wire        dcache_dbg_way1_hit;
wire        dcache_dbg_way0_dirty;
wire        dcache_dbg_way1_dirty;
wire        dcache_dbg_inv_needs_wr;
wire        dcache_dbg_wr_req_raw;
wire [31:0] dcache_dbg_wr_addr;
wire        dcache_dbg_cacop_tlb_inv_dirty;
wire        dcache_dbg_cacop_dir_inv_dirty;
wire        dcache_dbg_pending_way0_dirty;
wire        dcache_dbg_pending_way1_dirty;
wire        dbg_cpu_data_wr;
wire        dbg_cpu_data_req;
wire [31:0] dbg_cpu_data_addr;
wire [31:0] dbg_cpu_data_wdata;
wire [ 3:0] dbg_cpu_data_wstrb;
wire        dbg_cpu_data_addr_ok;
wire        dbg_data_mem_type;
wire        dbg_has_int;
wire [13:0] dbg_cacop_bus;

wire        debug_r1_valid;
wire        debug_r2_valid;
wire        debug_wr_valid;
wire        debug_arvalid_r;
wire        debug_wvalid_r;
wire [ 3:0] debug_r1_id;
wire [ 7:0] debug_r1_addr_hi;
wire        debug_wr_buf_valid;
wire        debug_awvalid_r;
wire        debug_cache_data_wr;
wire        debug_cache_data_req;
wire        debug_wr_req;

// =============================================================================
// CPU 核心和 cache 包装层
// =============================================================================

core_cache_wrap core_with_caches(
    .clk                    (aclk   ),
    .resetn                 (aresetn),

    .cache_inst_req         (cache_inst_req      ),
    .cache_inst_wr          (cache_inst_wr       ),
    .cache_inst_rd_len      (cache_inst_rd_len   ),
    .cache_inst_rd_addr     (cache_inst_rd_addr  ),
    .cache_inst_rd_rdy      (cache_inst_rd_rdy   ),
    .cache_inst_ret_valid   (cache_inst_ret_valid),
    .cache_inst_ret_last    (cache_inst_ret_last ),
    .cache_inst_ret_data    (cache_inst_ret_data ),
    .cache_inst_wr_len      (cache_inst_wr_len   ),
    .cache_inst_wr_addr     (cache_inst_wr_addr  ),
    .cache_inst_wr_wstrb    (cache_inst_wr_wstrb ),
    .cache_inst_wr_data     (cache_inst_wr_data  ),
    .cache_inst_wr_rdy      (cache_inst_wr_rdy   ),

    .cache_data_req         (cache_data_req      ),
    .cache_data_wr          (cache_data_wr       ),
    .cache_data_rd_len      (cache_data_rd_len   ),
    .cache_data_rd_addr     (cache_data_rd_addr  ),
    .cache_data_rd_size     (cache_data_rd_size  ),
    .cache_data_rd_rdy      (cache_data_rd_rdy   ),
    .cache_data_ret_valid   (cache_data_ret_valid),
    .cache_data_ret_last    (cache_data_ret_last ),
    .cache_data_ret_data    (cache_data_ret_data ),
    .cache_data_wr_len      (cache_data_wr_len   ),
    .cache_data_wr_addr     (cache_data_wr_addr  ),
    .cache_data_wr_wstrb    (cache_data_wr_wstrb ),
    .cache_data_wr_data     (cache_data_wr_data  ),
    .cache_data_wr_rdy      (cache_data_wr_rdy   ),

    .data_sram_addr_ok      (data_sram_addr_ok   ),
    .data_sram_data_ok      (data_sram_data_ok   ),
    .axi_bridge_busy        (axi_bridge_busy     ),

    .debug_wb_pc            (debug_wb_pc      ),
    .debug_wb_rf_we         (debug_wb_rf_we   ),
    .debug_wb_rf_wnum       (debug_wb_rf_wnum ),
    .debug_wb_rf_wdata      (debug_wb_rf_wdata),
    .difftest_commit_bus    (difftest_commit_bus),
    .difftest_csr_bus       (difftest_csr_bus   ),
    .difftest_gpr_bus       (difftest_gpr_bus   ),
    .dcache_dbg_main_state  (dcache_dbg_main_state    ),
    .dcache_dbg_write_state (dcache_dbg_write_state   ),
    .dcache_dbg_read_out    (dcache_dbg_read_out      ),
    .dcache_dbg_cacop_mode_r(dcache_dbg_cacop_mode_r  ),
    .dcache_dbg_addr_ok     (dcache_dbg_addr_ok       ),
    .dcache_dbg_data_ok     (dcache_dbg_data_ok       ),
    .dcache_dbg_cacop_valid_in(dcache_dbg_cacop_valid_in),
    .dcache_dbg_cache_hit   (dcache_dbg_cache_hit     ),
    .dcache_dbg_way0_hit    (dcache_dbg_way0_hit      ),
    .dcache_dbg_way1_hit    (dcache_dbg_way1_hit      ),
    .dcache_dbg_way0_dirty  (dcache_dbg_way0_dirty    ),
    .dcache_dbg_way1_dirty  (dcache_dbg_way1_dirty    ),
    .dcache_dbg_inv_needs_wr(dcache_dbg_inv_needs_wr  ),
    .dcache_dbg_wr_req_raw  (dcache_dbg_wr_req_raw    ),
    .dcache_dbg_wr_addr     (dcache_dbg_wr_addr       ),
    .dcache_dbg_cacop_tlb_inv_dirty(dcache_dbg_cacop_tlb_inv_dirty),
    .dcache_dbg_cacop_dir_inv_dirty(dcache_dbg_cacop_dir_inv_dirty),
    .dcache_dbg_pending_way0_dirty (dcache_dbg_pending_way0_dirty ),
    .dcache_dbg_pending_way1_dirty (dcache_dbg_pending_way1_dirty ),
    .dbg_cpu_data_wr        (dbg_cpu_data_wr          ),
    .dbg_cpu_data_req       (dbg_cpu_data_req         ),
    .dbg_cpu_data_addr      (dbg_cpu_data_addr        ),
    .dbg_cpu_data_wdata     (dbg_cpu_data_wdata       ),
    .dbg_cpu_data_wstrb     (dbg_cpu_data_wstrb       ),
    .dbg_cpu_data_addr_ok   (dbg_cpu_data_addr_ok     ),
    .dbg_data_mem_type      (dbg_data_mem_type        ),
    .dbg_has_int            (dbg_has_int              ),
    .dbg_cacop_bus          (dbg_cacop_bus            ),
    .hw_int                 (intrpt           )
);

// =============================================================================
// 两路 cache 访存请求汇入外部 AXI 总线
// =============================================================================

sram_axi_bridge_2x1 sram_axi_bridge(
    .aclk                   (aclk   ),
    .aresetn                (aresetn),

    .cache_inst_req         (cache_inst_req      ),
    .cache_inst_wr          (cache_inst_wr       ),
    .cache_inst_rd_len      (cache_inst_rd_len   ),
    .cache_inst_rd_addr     (cache_inst_rd_addr  ),
    .cache_inst_rd_rdy      (cache_inst_rd_rdy   ),
    .cache_inst_ret_valid   (cache_inst_ret_valid),
    .cache_inst_ret_last    (cache_inst_ret_last ),
    .cache_inst_ret_data    (cache_inst_ret_data ),
    .cache_inst_wr_len      (cache_inst_wr_len   ),
    .cache_inst_wr_addr     (cache_inst_wr_addr  ),
    .cache_inst_wr_wstrb    (cache_inst_wr_wstrb ),
    .cache_inst_wr_data     (cache_inst_wr_data  ),
    .cache_inst_wr_rdy      (cache_inst_wr_rdy   ),

    .cache_data_req         (cache_data_req      ),
    .cache_data_wr          (cache_data_wr       ),
    .cache_data_rd_len      (cache_data_rd_len   ),
    .cache_data_rd_addr     (cache_data_rd_addr  ),
    .cache_data_rd_size     (cache_data_rd_size  ),
    .cache_data_rd_rdy      (cache_data_rd_rdy   ),
    .cache_data_ret_valid   (cache_data_ret_valid),
    .cache_data_ret_last    (cache_data_ret_last ),
    .cache_data_ret_data    (cache_data_ret_data ),
    .cache_data_wr_len      (cache_data_wr_len   ),
    .cache_data_wr_addr     (cache_data_wr_addr  ),
    .cache_data_wr_wstrb    (cache_data_wr_wstrb ),
    .cache_data_wr_data     (cache_data_wr_data  ),
    .cache_data_wr_rdy      (cache_data_wr_rdy   ),

    .data_sram_addr_ok      (data_sram_addr_ok   ),
    .data_sram_data_ok      (data_sram_data_ok   ),
    .busy                   (axi_bridge_busy     ),

    .arid                   (arid    ),
    .araddr                 (araddr  ),
    .arlen                  (arlen   ),
    .arsize                 (arsize  ),
    .arburst                (arburst ),
    .arlock                 (arlock  ),
    .arcache                (arcache ),
    .arprot                 (arprot  ),
    .arvalid                (arvalid ),
    .arready                (arready ),
    .rid                    (rid     ),
    .rdata                  (rdata   ),
    .rresp                  (rresp   ),
    .rlast                  (rlast   ),
    .rvalid                 (rvalid  ),
    .rready                 (rready  ),
    .awid                   (awid    ),
    .awaddr                 (awaddr  ),
    .awlen                  (awlen   ),
    .awsize                 (awsize  ),
    .awburst                (awburst ),
    .awlock                 (awlock  ),
    .awcache                (awcache ),
    .awprot                 (awprot  ),
    .awvalid                (awvalid ),
    .awready                (awready ),
    .wid                    (wid     ),
    .wdata                  (wdata   ),
    .wstrb                  (wstrb   ),
    .wlast                  (wlast   ),
    .wvalid                 (wvalid  ),
    .wready                 (wready  ),
    .bid                    (bid     ),
    .bresp                  (bresp   ),
    .bvalid                 (bvalid  ),
    .bready                 (bready  ),

    .debug_r1_valid         (debug_r1_valid     ),
    .debug_r2_valid         (debug_r2_valid     ),
    .debug_wr_valid         (debug_wr_valid     ),
    .debug_arvalid_r        (debug_arvalid_r    ),
    .debug_wvalid_r         (debug_wvalid_r     ),
    .debug_r1_id            (debug_r1_id        ),
    .debug_r1_addr_hi       (debug_r1_addr_hi   ),
    .debug_wr_buf_valid     (debug_wr_buf_valid ),
    .debug_awvalid_r        (debug_awvalid_r    ),
    .debug_cache_data_wr    (debug_cache_data_wr),
    .debug_cache_data_req   (debug_cache_data_req),
    .debug_wr_req           (debug_wr_req       )
);

// loongson 工程将这些端口接到 ILA。这里直接常开，方便上板先抓 CACOP/DMA 现场。
assign dbg_ila_pc_bus = {
    debug_wb_pc,
    cache_inst_rd_addr,
    cache_data_rd_addr,
    araddr,
    awaddr
};

assign dbg_ila_addr_bus = {
    cache_inst_wr_addr,
    cache_data_wr_addr,
    cache_data_wr_data[31:0],
    wdata,
    cache_data_ret_data
};

assign dbg_ila_core_ctrl = {
    52'b0,
    debug_wb_rf_we,
    debug_wb_rf_wnum,
    dbg_has_int,
    debug_wb_rf_wdata,
    debug_wb_pc[1:0]
};

assign dbg_ila_wrap_ctrl = {
    70'b0,
    dbg_cpu_data_req,
    dbg_cpu_data_wr,
    dbg_data_mem_type,
    data_sram_addr_ok,
    data_sram_data_ok,
    axi_bridge_busy,
    dcache_dbg_main_state,
    dcache_dbg_write_state,
    dcache_dbg_read_out,
    dcache_dbg_cacop_mode_r,
    dcache_dbg_addr_ok,
    dcache_dbg_data_ok,
    dcache_dbg_cacop_valid_in,
    dcache_dbg_cache_hit,
    cache_data_req,
    cache_data_wr,
    cache_data_rd_rdy,
    cache_data_wr_rdy,
    cache_data_ret_valid,
    cache_data_ret_last
};

assign dbg_ila_cache_ctrl = {
    70'b0,
    dcache_dbg_main_state,
    dcache_dbg_write_state,
    dcache_dbg_read_out,
    dcache_dbg_cacop_mode_r,
    dcache_dbg_addr_ok,
    dcache_dbg_data_ok,
    dcache_dbg_cacop_valid_in,
    dcache_dbg_cache_hit,
    cache_inst_req,
    cache_inst_wr,
    cache_inst_rd_rdy,
    cache_inst_wr_rdy,
    cache_inst_ret_valid,
    cache_inst_ret_last,
    cache_data_req,
    cache_data_wr,
    cache_data_rd_rdy,
    cache_data_wr_rdy,
    cache_data_ret_valid,
    cache_data_ret_last
};

assign dbg_ila_axi_ctrl = {
    20'b0,
    debug_r1_valid,
    debug_r2_valid,
    debug_wr_valid,
    debug_arvalid_r,
    debug_wvalid_r,
    debug_r1_id,
    debug_r1_addr_hi,
    debug_wr_buf_valid,
    debug_awvalid_r,
    debug_cache_data_wr,
    debug_cache_data_req,
    debug_wr_req,
    arvalid,
    arready,
    rvalid,
    rready,
    rlast,
    awvalid,
    awready,
    wvalid,
    wready,
    wlast,
    bvalid,
    bready,
    arid,
    rid,
    awid,
    bid,
    arlen,
    awlen,
    arsize,
    awsize,
    wstrb
};

localparam [31:0] NAND_STATUS_ADDR = 32'h1fe7_8000;
localparam [31:0] DMA_ORDER_ADDR   = 32'h1fd0_1160;

wire axi_data_ar_hs = arvalid && arready && (arid == 4'h1);
wire axi_data_r_hs  = rvalid  && rready  && (rid  == 4'h1);
wire axi_data_aw_hs = awvalid && awready && (awid == 4'h1);
wire axi_data_w_hs  = wvalid  && wready;
wire axi_data_b_hs  = bvalid  && bready  && (bid  == 4'h1);

reg  [31:0] dbg_last_data_araddr;
reg  [31:0] dbg_active_data_awaddr;
reg  [31:0] dbg_last_nand_status_data;
reg  [31:0] dbg_last_dma_order_wdata;
reg  [13:0] dbg_last_cacop_bus;
reg  [ 7:0] dbg_nand_busy_cnt;
reg  [ 7:0] dbg_dma_order_write_cnt;
reg [383:0] dbg_cpu_nand_bus_r;
wire [383:0] dbg_cpu_nand_bus_next;

wire cpu_nand_status_ar_hs = axi_data_ar_hs && (araddr == NAND_STATUS_ADDR);
wire cpu_nand_status_r_hs  = axi_data_r_hs  && (dbg_last_data_araddr == NAND_STATUS_ADDR);
wire cpu_nand_status_busy  = cpu_nand_status_r_hs && !rdata[10];
wire cpu_nand_busy_streak  = dbg_nand_busy_cnt[7] || (dbg_nand_busy_cnt >= 8'd16);
wire cpu_nand_ar_any       = axi_data_ar_hs && (araddr[31:16] == 16'h1fe7);
wire cpu_nand_r_any        = axi_data_r_hs  && (dbg_last_data_araddr[31:16] == 16'h1fe7);

wire cpu_dma_order_aw_hs        = axi_data_aw_hs && (awaddr == DMA_ORDER_ADDR);
wire cpu_dma_order_w_addr_hit   = (dbg_active_data_awaddr == DMA_ORDER_ADDR) ||
                                  cpu_dma_order_aw_hs;
wire cpu_dma_order_w_hs         = axi_data_w_hs  && cpu_dma_order_w_addr_hit;
wire cpu_dma_order_b_hs         = axi_data_b_hs  && (dbg_active_data_awaddr == DMA_ORDER_ADDR);
wire cpu_dma_order_zero_wdata   = cpu_dma_order_w_hs && (wdata == 32'b0);
wire cpu_nand_status_done_bit   = cpu_nand_status_r_hs ? rdata[10] : dbg_last_nand_status_data[10];
wire cpu_nand_status_dma_req    = cpu_nand_status_r_hs ? rdata[31] : dbg_last_nand_status_data[31];
wire cpu_cacop_event            = dbg_cacop_bus[13] || dbg_cacop_bus[4] ||
                                  dcache_dbg_cacop_valid_in ||
                                  (dcache_dbg_cacop_mode_r != 4'b0);
wire cpu_nand_debug_trigger     = cpu_nand_ar_any || cpu_nand_r_any ||
                                  cpu_dma_order_aw_hs ||
                                  cpu_dma_order_w_hs || cpu_dma_order_b_hs ||
                                  cpu_nand_status_busy || cpu_nand_busy_streak ||
                                  cpu_dma_order_zero_wdata || cpu_cacop_event;

always @(posedge aclk) begin
    if (!aresetn) begin
        dbg_last_data_araddr      <= 32'b0;
        dbg_active_data_awaddr    <= 32'b0;
        dbg_last_nand_status_data <= 32'b0;
        dbg_last_dma_order_wdata  <= 32'b0;
        dbg_last_cacop_bus        <= 14'b0;
        dbg_nand_busy_cnt         <= 8'b0;
        dbg_dma_order_write_cnt   <= 8'b0;
        dbg_cpu_nand_bus_r        <= 384'b0;
    end else begin
        if (axi_data_ar_hs) begin
            dbg_last_data_araddr <= araddr;
        end

        if (axi_data_aw_hs) begin
            dbg_active_data_awaddr <= awaddr;
        end

        if (cpu_nand_status_r_hs) begin
            dbg_last_nand_status_data <= rdata;
            if (!rdata[10] && dbg_nand_busy_cnt != 8'hff) begin
                dbg_nand_busy_cnt <= dbg_nand_busy_cnt + 8'b1;
            end else if (rdata[10]) begin
                dbg_nand_busy_cnt <= 8'b0;
            end
        end

        if (cpu_dma_order_w_hs) begin
            dbg_last_dma_order_wdata <= wdata;
            if (dbg_dma_order_write_cnt != 8'hff) begin
                dbg_dma_order_write_cnt <= dbg_dma_order_write_cnt + 8'b1;
            end
        end

        if (dbg_cacop_bus[13] || dbg_cacop_bus[4] || dcache_dbg_cacop_valid_in) begin
            dbg_last_cacop_bus <= dbg_cacop_bus;
        end

        dbg_cpu_nand_bus_r <= dbg_cpu_nand_bus_next;
    end
end

// CPU 侧 NAND/DMA 调试总线。ILA 只接寄存后的版本，避免调试负载直接挂在 CPU 主路径上。
assign dbg_cpu_nand_bus_next[383:350] = {
    1'b1,
    cpu_nand_status_busy,
    cpu_nand_busy_streak,
    cpu_nand_status_r_hs,
    cpu_nand_status_ar_hs,
    cpu_nand_status_done_bit,
    cpu_nand_status_dma_req,
    cpu_dma_order_zero_wdata,
    cpu_nand_debug_trigger,
    cpu_dma_order_b_hs,
    cpu_dma_order_w_hs,
    cpu_dma_order_aw_hs,
    cpu_cacop_event,
    dbg_cacop_bus[10],
    dbg_cacop_bus[12],
    dbg_cacop_bus[11],
    cache_data_req & cache_data_wr,
    cache_data_wr_rdy,
    debug_wr_req,
    debug_awvalid_r,
    debug_wr_valid,
    debug_wr_buf_valid,
    dcache_dbg_cacop_valid_in,
    |dcache_dbg_cacop_mode_r,
    dcache_dbg_data_ok,
    dcache_dbg_addr_ok,
    cache_data_ret_valid,
    cache_data_ret_last,
    axi_data_aw_hs,
    axi_data_w_hs,
    axi_data_b_hs,
    axi_data_ar_hs,
    axi_data_r_hs,
    wlast
};
assign dbg_cpu_nand_bus_next[349:342] = {
    3'b0,
    dcache_dbg_main_state,
    dcache_dbg_write_state
};
assign dbg_cpu_nand_bus_next[341:320] = {
    dcache_dbg_read_out,             // [341]
    dcache_dbg_cache_hit,            // [340]
    dcache_dbg_way0_hit,             // [339]
    dcache_dbg_way1_hit,             // [338]
    dcache_dbg_way0_dirty,           // [337]
    dcache_dbg_way1_dirty,           // [336]
    dcache_dbg_inv_needs_wr,         // [335]
    dcache_dbg_wr_req_raw,           // [334]
    dcache_dbg_cacop_tlb_inv_dirty,  // [333]
    dcache_dbg_cacop_dir_inv_dirty,  // [332]
    dcache_dbg_pending_way0_dirty,   // [331]
    dcache_dbg_pending_way1_dirty,   // [330]
    dbg_cpu_data_addr_ok,            // [329]
    dbg_data_mem_type,               // [328]
    dcache_dbg_wr_addr[11:4]         // [327:320]
};
assign dbg_cpu_nand_bus_next[319:288] = cpu_nand_status_r_hs
                                      ? rdata
                                      : dbg_last_nand_status_data;
assign dbg_cpu_nand_bus_next[287:256] = dbg_last_data_araddr;
assign dbg_cpu_nand_bus_next[255:224] = cpu_dma_order_w_hs
                                      ? wdata
                                      : dbg_last_dma_order_wdata;
assign dbg_cpu_nand_bus_next[223:192] = dbg_cpu_data_addr;
assign dbg_cpu_nand_bus_next[191:160] = axi_data_aw_hs
                                      ? awaddr
                                      : dbg_active_data_awaddr;
assign dbg_cpu_nand_bus_next[159:128] = debug_wb_pc;
assign dbg_cpu_nand_bus_next[127:  0] = {
    dbg_cpu_data_addr,
    dbg_last_dma_order_wdata,
    dbg_last_cacop_bus,
    18'b0,
    debug_wb_pc
};

assign dbg_ila_store_bus = dbg_cpu_nand_bus_r;

`ifdef DIFFTEST_EN
// =============================================================================
// Difftest 延迟采样，仅用于仿真
// =============================================================================

// Difftest 信号整体延后一拍，让 DPI-C 在 N+1 拍读到 N 拍非阻塞赋值后的 CSR/GPR 状态。
// 这种做法与 serval_cat 参考 CPU 的采样方式一致。

// 写回级原始信号：当前拍
wire        wb_ws_valid;
wire        wb_ws_ex;
wire        wb_ertn_flush;
wire [ 6:0] wb_ecode;
wire [31:0] wb_pc;
wire [ 3:0] wb_rf_we;
wire [ 4:0] wb_rf_wnum;
wire [31:0] wb_rf_wdata;
wire        wb_is_cnt_inst;
wire        wb_is_csr_rstat;
wire        wb_is_tlbfill;
wire [ 4:0] wb_tlbfill_idx;
wire        wb_res_from_mem;
wire [31:0] wb_data_addr_pa;
wire [ 7:0] wb_inst_st_en;
wire [31:0] wb_st_vaddr;
wire [31:0] wb_st_data;
wire [63:0] wb_timer_64;

assign {
    wb_ws_valid,
    wb_ws_ex,
    wb_ertn_flush,
    wb_ecode,
    wb_pc,
    wb_rf_we,
    wb_rf_wnum,
    wb_rf_wdata,
    wb_is_cnt_inst,
    wb_is_csr_rstat,
    wb_is_tlbfill,
    wb_tlbfill_idx,
    wb_res_from_mem,
    wb_data_addr_pa,
    wb_inst_st_en,
    wb_st_vaddr,
    wb_st_data,
    wb_timer_64
} = difftest_commit_bus;

wire [31:0] csr_crmd       = difftest_csr_bus[ 0*32 +: 32];
wire [31:0] csr_prmd       = difftest_csr_bus[ 1*32 +: 32];
wire [31:0] csr_ecfg       = difftest_csr_bus[ 2*32 +: 32];
wire [31:0] csr_estat_raw  = difftest_csr_bus[ 3*32 +: 32];
wire [31:0] csr_era        = difftest_csr_bus[ 4*32 +: 32];
wire [31:0] csr_badv       = difftest_csr_bus[ 5*32 +: 32];
wire [31:0] csr_eentry     = difftest_csr_bus[ 6*32 +: 32];
wire [31:0] csr_tlbidx     = difftest_csr_bus[ 7*32 +: 32];
wire [31:0] csr_tlbehi     = difftest_csr_bus[ 8*32 +: 32];
wire [31:0] csr_tlbelo0    = difftest_csr_bus[ 9*32 +: 32];
wire [31:0] csr_tlbelo1    = difftest_csr_bus[10*32 +: 32];
wire [31:0] csr_asid       = difftest_csr_bus[11*32 +: 32];
wire [31:0] csr_pgdl       = difftest_csr_bus[12*32 +: 32];
wire [31:0] csr_pgdh       = difftest_csr_bus[13*32 +: 32];
wire [31:0] csr_save0      = difftest_csr_bus[14*32 +: 32];
wire [31:0] csr_save1      = difftest_csr_bus[15*32 +: 32];
wire [31:0] csr_save2      = difftest_csr_bus[16*32 +: 32];
wire [31:0] csr_save3      = difftest_csr_bus[17*32 +: 32];
wire [31:0] csr_tid        = difftest_csr_bus[18*32 +: 32];
wire [31:0] csr_tcfg       = difftest_csr_bus[19*32 +: 32];
wire [31:0] csr_tval       = difftest_csr_bus[20*32 +: 32];
wire [31:0] csr_llbctl     = difftest_csr_bus[21*32 +: 32];
wire [31:0] csr_tlbrentry  = difftest_csr_bus[22*32 +: 32];
wire [31:0] csr_dmw0       = difftest_csr_bus[23*32 +: 32];
wire [31:0] csr_dmw1       = difftest_csr_bus[24*32 +: 32];

wire [ 7:0] csr_hw_int_masked = intrpt & 8'h1f;
wire [31:0] csr_estat_combined = {csr_estat_raw[31:10], csr_hw_int_masked, csr_estat_raw[1:0]};
wire [31:0] wb_estat        = csr_estat_combined;
// 只上报外设地址读事件；普通 RAM 读不能触发 DifftestLoadEvent 的寄存器同步。
wire        wb_is_peripheral_load = wb_res_from_mem &&
                                    (wb_data_addr_pa[28:16] == 13'h1faf ||
                                     wb_data_addr_pa[31:16] == 16'h1fe0 ||
                                     wb_data_addr_pa[28:16] == 13'h1fd0);

// 延后一拍后的提交信号
reg         cmt_valid;       // 正常提交
reg         cmt_ex;          // 异常提交
reg         cmt_ertn;        // ERTN 返回
reg [31:0]  cmt_pc;
reg         cmt_rf_wen;
reg [ 4:0]  cmt_rf_wnum;
reg [31:0]  cmt_rf_wdata;
reg [ 6:0]  cmt_ecode;
reg [31:0]  cmt_estat;       // ESTAT 快照，用于 intrNo
reg         cmt_cnt_inst;    // RDCNTVL/RDCNTVH/RDCNTID
reg [63:0]  cmt_timer_64;    // 64 位稳定计数器
reg         cmt_csr_rstat;   // 读取 ESTAT 的 CSR 指令
reg [31:0]  cmt_csr_data;    // 用于同步的 ESTAT 值
reg         cmt_is_tlbfill;  // TLBFILL 指令
reg [ 4:0]  cmt_tlbfill_idx; // TLBFILL 随机索引
reg         cmt_ld_en;       // load 指令提交
reg [31:0]  cmt_ld_paddr;    // load 物理地址
reg [ 7:0]  cmt_st_en;       // store 指令提交
reg [31:0]  cmt_st_paddr;    // store 物理地址
reg [31:0]  cmt_st_vaddr;    // store 虚拟地址
reg [31:0]  cmt_st_data;     // store 有效字节数据

always @(posedge aclk) begin
    if (!aresetn) begin
        cmt_valid    <= 1'b0;
        cmt_ex       <= 1'b0;
        cmt_ertn     <= 1'b0;
        cmt_pc       <= 32'd0;
        cmt_rf_wen   <= 1'b0;
        cmt_rf_wnum  <= 5'd0;
        cmt_rf_wdata <= 32'd0;
        cmt_ecode    <= 7'd0;
        cmt_estat    <= 32'd0;
        cmt_cnt_inst <= 1'b0;
        cmt_timer_64 <= 64'd0;
        cmt_csr_rstat<= 1'b0;
        cmt_csr_data <= 32'd0;
        cmt_is_tlbfill  <= 1'b0;
        cmt_tlbfill_idx <= 5'd0;
        cmt_ld_en       <= 1'b0;
        cmt_ld_paddr    <= 32'd0;
        cmt_st_en       <= 8'd0;
        cmt_st_paddr    <= 32'd0;
        cmt_st_vaddr    <= 32'd0;
        cmt_st_data     <= 32'd0;
    end else begin
        cmt_valid    <= wb_ws_valid && !wb_ws_ex;
        cmt_ex       <= wb_ws_valid && wb_ws_ex;
        cmt_ertn     <= wb_ws_valid && wb_ertn_flush;
        cmt_pc       <= wb_pc;
        cmt_rf_wen   <= wb_ws_valid && (|wb_rf_we) && !wb_ws_ex && !wb_ertn_flush;
        cmt_rf_wnum  <= wb_rf_wnum;
        cmt_rf_wdata <= wb_rf_wdata;
        cmt_ecode    <= wb_ecode;
        cmt_estat    <= wb_estat;
        cmt_cnt_inst <= wb_is_cnt_inst;
        cmt_timer_64 <= wb_is_cnt_inst ? {wb_timer_64[63:32], wb_rf_wdata}
                                       : wb_timer_64;
        cmt_csr_rstat<= wb_is_csr_rstat;
        cmt_csr_data <= wb_estat;
        cmt_is_tlbfill  <= wb_is_tlbfill;
        cmt_tlbfill_idx <= wb_tlbfill_idx;
        cmt_ld_en       <= wb_ws_valid && !wb_ws_ex && !wb_ertn_flush && wb_is_peripheral_load;
        cmt_ld_paddr    <= wb_data_addr_pa;
        cmt_st_en       <= (wb_ws_valid && !wb_ws_ex && !wb_ertn_flush) ? wb_inst_st_en : 8'd0;
        cmt_st_paddr    <= wb_data_addr_pa;
        cmt_st_vaddr    <= wb_st_vaddr;
        cmt_st_data     <= wb_st_data;
    end
end

wire cmt_excp_valid = cmt_ex;

// =============================================================================
// Difftest DPI-C 事件和状态上报
// =============================================================================

// 指令提交事件：延后一拍上报
DifftestInstrCommit u_difftest_commit(
    .clock          (aclk                         ),
    .coreid         (8'd0                         ),
    .index          (8'd0                         ),
    .valid          (cmt_valid                    ),
    .pc             ({32'd0, cmt_pc}              ),
    .instr          (32'd0                        ),
    .skip           (1'b0                         ),
    .is_TLBFILL     (cmt_is_tlbfill               ),
    .TLBFILL_index  (cmt_tlbfill_idx              ),
    .is_CNTinst     (cmt_cnt_inst                 ),
    .timer_64_value (cmt_timer_64                 ),
    .wen            (cmt_rf_wen                   ),
    .wdest          ({3'd0, cmt_rf_wnum}          ),
    .wdata          ({32'd0, cmt_rf_wdata}        ),
    .csr_rstat      (cmt_csr_rstat                ),
    .csr_data       (cmt_csr_data                 )
);

// 异常事件：延后一拍上报
DifftestExcpEvent u_difftest_excp(
    .clock          (aclk),
    .coreid         (8'd0),
    .excp_valid     (cmt_excp_valid),
    .eret           (cmt_ertn),
    .intrNo         ({21'd0, cmt_estat[12:2]}),
    .cause          ({25'd0, cmt_ecode}),
    .exceptionPC    ({32'd0, cmt_pc}),
    .exceptionInst  (32'd0)
);

// Trap 事件关闭，当前由 difftest.cpp 使用 END_PC 判断结束。
DifftestTrapEvent u_difftest_trap(
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .valid    (1'b0              ),
    .code     (3'd0              ),
    .pc       (64'd0             ),
    .cycleCnt (64'd0             ),
    .instrCnt (64'd0             )
	);

// store 事件：提交 store 时消费 NEMU 参考队列。
DifftestStoreEvent u_difftest_store(
    .clock      (aclk              ),
    .coreid     (8'd0              ),
    .index      (8'd0              ),
    .valid      (cmt_st_en         ),
    .storePAddr ({32'd0, cmt_st_paddr}),
    .storeVAddr ({32'd0, cmt_st_vaddr}),
    .storeData  ({32'd0, cmt_st_data })
);

// load 事件：只用于外设地址同步
DifftestLoadEvent u_difftest_load(
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .index    (8'd0              ),
    .valid    ({7'd0, cmt_ld_en} ),
    .paddr    ({32'd0, cmt_ld_paddr}),
    .vaddr    ({32'd0, cmt_ld_paddr})
);

// CSR 状态：通过 CSR bus 读取上一拍提交后的寄存器状态。
DifftestCSRRegState u_difftest_csr(
    .clock      (aclk),
    .coreid     (8'd0),
    .crmd       ({32'd0, csr_crmd}),
    .prmd       ({32'd0, csr_prmd}),
    .euen       (64'd0),
    .ecfg       ({32'd0, csr_ecfg}),
    .estat      ({32'd0, csr_estat_combined}),
    .era        ({32'd0, csr_era}),
    .badv       ({32'd0, csr_badv}),
    .eentry     ({32'd0, csr_eentry}),
    .tlbidx     ({32'd0, csr_tlbidx}),
    .tlbehi     ({32'd0, csr_tlbehi}),
    .tlbelo0    ({32'd0, csr_tlbelo0}),
    .tlbelo1    ({32'd0, csr_tlbelo1}),
    .asid       ({32'd0, csr_asid}),
    .pgdl       ({32'd0, csr_pgdl}),
    .pgdh       ({32'd0, csr_pgdh}),
    .save0      ({32'd0, csr_save0}),
    .save1      ({32'd0, csr_save1}),
    .save2      ({32'd0, csr_save2}),
    .save3      ({32'd0, csr_save3}),
    .tid        ({32'd0, csr_tid}),
    .tcfg       ({32'd0, csr_tcfg}),
    .tval       ({32'd0, csr_tval}),
    .ticlr      (64'd0),
    .llbctl     ({32'd0, csr_llbctl}),
    .tlbrentry  ({32'd0, csr_tlbrentry}),
    .dmw0       ({32'd0, csr_dmw0}),
    .dmw1       ({32'd0, csr_dmw1})
);

// 通用寄存器状态：通过 GPR bus 读取上一拍提交后的寄存器状态。
DifftestGRegState u_difftest_greg(
    .clock   (aclk),
    .coreid  (8'd0),
    .gpr_0   (64'd0),
    .gpr_1   ({32'd0, difftest_gpr_bus[ 1*32 +: 32]}),
    .gpr_2   ({32'd0, difftest_gpr_bus[ 2*32 +: 32]}),
    .gpr_3   ({32'd0, difftest_gpr_bus[ 3*32 +: 32]}),
    .gpr_4   ({32'd0, difftest_gpr_bus[ 4*32 +: 32]}),
    .gpr_5   ({32'd0, difftest_gpr_bus[ 5*32 +: 32]}),
    .gpr_6   ({32'd0, difftest_gpr_bus[ 6*32 +: 32]}),
    .gpr_7   ({32'd0, difftest_gpr_bus[ 7*32 +: 32]}),
    .gpr_8   ({32'd0, difftest_gpr_bus[ 8*32 +: 32]}),
    .gpr_9   ({32'd0, difftest_gpr_bus[ 9*32 +: 32]}),
    .gpr_10  ({32'd0, difftest_gpr_bus[10*32 +: 32]}),
    .gpr_11  ({32'd0, difftest_gpr_bus[11*32 +: 32]}),
    .gpr_12  ({32'd0, difftest_gpr_bus[12*32 +: 32]}),
    .gpr_13  ({32'd0, difftest_gpr_bus[13*32 +: 32]}),
    .gpr_14  ({32'd0, difftest_gpr_bus[14*32 +: 32]}),
    .gpr_15  ({32'd0, difftest_gpr_bus[15*32 +: 32]}),
    .gpr_16  ({32'd0, difftest_gpr_bus[16*32 +: 32]}),
    .gpr_17  ({32'd0, difftest_gpr_bus[17*32 +: 32]}),
    .gpr_18  ({32'd0, difftest_gpr_bus[18*32 +: 32]}),
    .gpr_19  ({32'd0, difftest_gpr_bus[19*32 +: 32]}),
    .gpr_20  ({32'd0, difftest_gpr_bus[20*32 +: 32]}),
    .gpr_21  ({32'd0, difftest_gpr_bus[21*32 +: 32]}),
    .gpr_22  ({32'd0, difftest_gpr_bus[22*32 +: 32]}),
    .gpr_23  ({32'd0, difftest_gpr_bus[23*32 +: 32]}),
    .gpr_24  ({32'd0, difftest_gpr_bus[24*32 +: 32]}),
    .gpr_25  ({32'd0, difftest_gpr_bus[25*32 +: 32]}),
    .gpr_26  ({32'd0, difftest_gpr_bus[26*32 +: 32]}),
    .gpr_27  ({32'd0, difftest_gpr_bus[27*32 +: 32]}),
    .gpr_28  ({32'd0, difftest_gpr_bus[28*32 +: 32]}),
    .gpr_29  ({32'd0, difftest_gpr_bus[29*32 +: 32]}),
    .gpr_30  ({32'd0, difftest_gpr_bus[30*32 +: 32]}),
    .gpr_31  ({32'd0, difftest_gpr_bus[31*32 +: 32]})
);
`endif // DIFFTEST_EN 仿真逻辑结束

endmodule
