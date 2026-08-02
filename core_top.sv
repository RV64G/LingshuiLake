`timescale 1ns / 1ps
`include "mycpu.h"
`ifdef MYCPU_ENABLE_L2_CACHE
`include "l2_cache.sv"
`endif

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
    output [31:0] debug0_wb_rf_wdata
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
wire [31:0] debug1_wb_pc_int;
wire        debug1_wb_rf_we_int;
wire [ 4:0] debug1_wb_rf_wnum_int;
wire [31:0] debug1_wb_rf_wdata_int;

wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus;
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit1_bus;
wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus;
wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus;
`ifdef MYCPU_ENABLE_PERF_COUNTER
wire [`MYCPU_PERF_COUNTER_BUS_WD -1:0] perf_debug_bus;
`endif

// 映射到 chiplab 框架 trace 接口
assign debug0_wb_pc       = debug_wb_pc;
assign debug0_wb_rf_wen   = debug_wb_rf_we;
assign debug0_wb_rf_wnum  = debug_wb_rf_wnum;
assign debug0_wb_rf_wdata = debug_wb_rf_wdata;

`ifdef CPU_2CMT
assign debug1_wb_pc       = debug1_wb_pc_int;
assign debug1_wb_rf_wen   = debug1_wb_rf_we_int;
assign debug1_wb_rf_wnum  = debug1_wb_rf_wnum_int;
assign debug1_wb_rf_wdata = debug1_wb_rf_wdata_int;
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

wire        l1_inst_req;
wire        l1_inst_wr;
wire [ 7:0] l1_inst_rd_len;
wire [31:0] l1_inst_rd_addr;
wire        l1_inst_rd_rdy;
wire        l1_inst_ret_valid;
wire        l1_inst_ret_last;
wire [31:0] l1_inst_ret_data;
wire [ 7:0] l1_inst_wr_len;
wire [31:0] l1_inst_wr_addr;
wire [ 3:0] l1_inst_wr_wstrb;
wire [127:0] l1_inst_wr_data;
wire        l1_inst_wr_rdy;

wire        l1_data_req;
wire        l1_data_wr;
wire [ 7:0] l1_data_rd_len;
wire [31:0] l1_data_rd_addr;
wire [ 2:0] l1_data_rd_size;
wire        l1_data_rd_rdy;
wire        l1_data_ret_valid;
wire        l1_data_ret_last;
wire [31:0] l1_data_ret_data;
wire [ 7:0] l1_data_wr_len;
wire [31:0] l1_data_wr_addr;
wire [ 3:0] l1_data_wr_wstrb;
wire [127:0] l1_data_wr_data;
wire        l1_data_wr_rdy;

wire        l2_cacop_valid;
wire [ 1:0] l2_cacop_op;
wire [31:0] l2_cacop_addr;
wire        l2_cacop_ready;
wire        l2_cacop_done;

wire        data_sram_addr_ok;
wire        data_sram_data_ok;
wire        bridge_data_sram_addr_ok;
wire        bridge_data_sram_data_ok;
wire        axi_bridge_busy;

// =============================================================================
// CPU 核心和 cache 包装层
// =============================================================================

core_cache_wrap core_with_caches(
    .clk                    (aclk   ),
    .resetn                 (aresetn),

    .cache_inst_req         (l1_inst_req      ),
    .cache_inst_wr          (l1_inst_wr       ),
    .cache_inst_rd_len      (l1_inst_rd_len   ),
    .cache_inst_rd_addr     (l1_inst_rd_addr  ),
    .cache_inst_rd_rdy      (l1_inst_rd_rdy   ),
    .cache_inst_ret_valid   (l1_inst_ret_valid),
    .cache_inst_ret_last    (l1_inst_ret_last ),
    .cache_inst_ret_data    (l1_inst_ret_data ),
    .cache_inst_wr_len      (l1_inst_wr_len   ),
    .cache_inst_wr_addr     (l1_inst_wr_addr  ),
    .cache_inst_wr_wstrb    (l1_inst_wr_wstrb ),
    .cache_inst_wr_data     (l1_inst_wr_data  ),
    .cache_inst_wr_rdy      (l1_inst_wr_rdy   ),

    .cache_data_req         (l1_data_req      ),
    .cache_data_wr          (l1_data_wr       ),
    .cache_data_rd_len      (l1_data_rd_len   ),
    .cache_data_rd_addr     (l1_data_rd_addr  ),
    .cache_data_rd_size     (l1_data_rd_size  ),
    .cache_data_rd_rdy      (l1_data_rd_rdy   ),
    .cache_data_ret_valid   (l1_data_ret_valid),
    .cache_data_ret_last    (l1_data_ret_last ),
    .cache_data_ret_data    (l1_data_ret_data ),
    .cache_data_wr_len      (l1_data_wr_len   ),
    .cache_data_wr_addr     (l1_data_wr_addr  ),
    .cache_data_wr_wstrb    (l1_data_wr_wstrb ),
    .cache_data_wr_data     (l1_data_wr_data  ),
    .cache_data_wr_rdy      (l1_data_wr_rdy   ),

    .data_sram_addr_ok      (data_sram_addr_ok   ),
    .data_sram_data_ok      (data_sram_data_ok   ),

    .l2_cacop_valid        (l2_cacop_valid),
    .l2_cacop_op           (l2_cacop_op),
    .l2_cacop_addr         (l2_cacop_addr),
    .l2_cacop_ready        (l2_cacop_ready),
    .l2_cacop_done         (l2_cacop_done),

    .debug_wb_pc            (debug_wb_pc      ),
    .debug_wb_rf_we         (debug_wb_rf_we   ),
	    .debug_wb_rf_wnum       (debug_wb_rf_wnum ),
	    .debug_wb_rf_wdata      (debug_wb_rf_wdata),
	    .debug1_wb_pc           (debug1_wb_pc_int),
	    .debug1_wb_rf_we        (debug1_wb_rf_we_int),
	    .debug1_wb_rf_wnum      (debug1_wb_rf_wnum_int),
	    .debug1_wb_rf_wdata     (debug1_wb_rf_wdata_int),
		    .difftest_commit_bus    (difftest_commit_bus),
		    .difftest_commit1_bus   (difftest_commit1_bus),
	    .difftest_csr_bus       (difftest_csr_bus   ),
	    .difftest_gpr_bus       (difftest_gpr_bus   ),
`ifdef MYCPU_ENABLE_PERF_COUNTER
	    .perf_debug_bus         (perf_debug_bus     ),
`endif
	    .hw_int                 (intrpt           )
	);

`ifdef MYCPU_ENABLE_L2_CACHE
`ifdef MYCPU_ENABLE_L2_32B_LINE
localparam integer MYCPU_L2_LINE_BYTES = 32;
`else
localparam integer MYCPU_L2_LINE_BYTES = 16;
`endif
l2_cache #(.LINE_BYTES(MYCPU_L2_LINE_BYTES)) unified_l2(
    .clk                    (aclk),
    .resetn                 (aresetn),
    .inst_req               (l1_inst_req),
    .inst_rd_addr           (l1_inst_rd_addr),
    .inst_rd_rdy            (l1_inst_rd_rdy),
    .inst_ret_valid         (l1_inst_ret_valid),
    .inst_ret_last          (l1_inst_ret_last),
    .inst_ret_data          (l1_inst_ret_data),
    .inst_wr_rdy            (l1_inst_wr_rdy),
    .data_req               (l1_data_req),
    .data_wr                (l1_data_wr),
    .data_rd_len            (l1_data_rd_len),
    .data_rd_addr           (l1_data_rd_addr),
    .data_rd_size           (l1_data_rd_size),
    .data_rd_rdy            (l1_data_rd_rdy),
    .data_ret_valid         (l1_data_ret_valid),
    .data_ret_last          (l1_data_ret_last),
    .data_ret_data          (l1_data_ret_data),
    .data_wr_len            (l1_data_wr_len),
    .data_wr_addr           (l1_data_wr_addr),
    .data_wr_wstrb          (l1_data_wr_wstrb),
    .data_wr_data           (l1_data_wr_data),
    .data_wr_rdy            (l1_data_wr_rdy),
    .cacop_valid            (l2_cacop_valid),
    .cacop_op               (l2_cacop_op),
    .cacop_addr             (l2_cacop_addr),
    .cacop_ready            (l2_cacop_ready),
    .cacop_done             (l2_cacop_done),
    .mem_req                (cache_data_req),
    .mem_wr                 (cache_data_wr),
    .mem_rd_len             (cache_data_rd_len),
    .mem_rd_addr            (cache_data_rd_addr),
    .mem_rd_size            (cache_data_rd_size),
    .mem_rd_rdy             (cache_data_rd_rdy),
    .mem_ret_valid          (cache_data_ret_valid),
    .mem_ret_last           (cache_data_ret_last),
    .mem_ret_data           (cache_data_ret_data),
    .mem_wr_len             (cache_data_wr_len),
    .mem_wr_addr            (cache_data_wr_addr),
    .mem_wr_wstrb           (cache_data_wr_wstrb),
    .mem_wr_data            (cache_data_wr_data),
    .mem_wr_rdy             (cache_data_wr_rdy),
    .mem_data_addr_ok       (bridge_data_sram_addr_ok),
    .mem_data_data_ok       (bridge_data_sram_data_ok),
    .uncached_addr_ok       (data_sram_addr_ok),
    .uncached_data_ok       (data_sram_data_ok)
);

`ifdef MYCPU_ENABLE_PERF_COUNTER
`ifndef SYNTHESIS
// 仿真时按性能程序的rdcnt窗口截取L2事件，排除启动和UART轮询。
wire perf_l2_window_en = core_with_caches.cpu_core.perf_window_count_en;
reg [63:0] perf_win_l2_cycle_cnt;
reg [63:0] perf_win_l2_busy_cycle_cnt;
reg [63:0] perf_win_l2_inst_accept_cnt;
reg [63:0] perf_win_l2_data_read_accept_cnt;
reg [63:0] perf_win_l2_data_write_accept_cnt;
reg [63:0] perf_win_l2_inst_blocked_by_data_cnt;
reg [63:0] perf_win_l2_inst_blocked_busy_cnt;
reg [63:0] perf_win_l2_data_blocked_busy_cnt;
reg [63:0] perf_win_l2_inst_hit_cnt;
reg [63:0] perf_win_l2_inst_miss_cnt;
reg [63:0] perf_win_l2_data_read_hit_cnt;
reg [63:0] perf_win_l2_data_read_miss_cnt;
reg [63:0] perf_win_l2_data_writeback_hit_cnt;
reg [63:0] perf_win_l2_data_writeback_miss_cnt;
reg [63:0] perf_win_l2_dirty_evict_cnt;
reg [63:0] perf_win_l2_adjacent_miss_cnt;
reg [63:0] perf_win_l2_response_cycle_cnt;
reg [63:0] perf_win_l2_mem_read_req_wait_cnt;
reg [63:0] perf_win_l2_mem_refill_cycle_cnt;
reg [63:0] perf_win_l2_mem_refill_wait_cnt;
reg [63:0] perf_win_l2_mem_write_req_wait_cnt;
reg [63:0] perf_win_l2_mem_write_wait_cycle_cnt;
reg        perf_win_l2_dump_enabled;

initial perf_win_l2_dump_enabled = $test$plusargs("MYCPU_DUMP_PERF");

reg perf_post32_l2_trace_enabled;
reg perf_post32_l2_prev_window;
initial perf_post32_l2_trace_enabled = $test$plusargs("MYCPU_POST32_ATTR");

always @(posedge aclk) begin
    if (!aresetn) begin
        perf_win_l2_cycle_cnt <= 64'b0;
        perf_win_l2_busy_cycle_cnt <= 64'b0;
        perf_win_l2_inst_accept_cnt <= 64'b0;
        perf_win_l2_data_read_accept_cnt <= 64'b0;
        perf_win_l2_data_write_accept_cnt <= 64'b0;
        perf_win_l2_inst_blocked_by_data_cnt <= 64'b0;
        perf_win_l2_inst_blocked_busy_cnt <= 64'b0;
        perf_win_l2_data_blocked_busy_cnt <= 64'b0;
        perf_win_l2_inst_hit_cnt <= 64'b0;
        perf_win_l2_inst_miss_cnt <= 64'b0;
        perf_win_l2_data_read_hit_cnt <= 64'b0;
        perf_win_l2_data_read_miss_cnt <= 64'b0;
        perf_win_l2_data_writeback_hit_cnt <= 64'b0;
        perf_win_l2_data_writeback_miss_cnt <= 64'b0;
        perf_win_l2_dirty_evict_cnt <= 64'b0;
        perf_win_l2_adjacent_miss_cnt <= 64'b0;
        perf_win_l2_response_cycle_cnt <= 64'b0;
        perf_win_l2_mem_read_req_wait_cnt <= 64'b0;
        perf_win_l2_mem_refill_cycle_cnt <= 64'b0;
        perf_win_l2_mem_refill_wait_cnt <= 64'b0;
        perf_win_l2_mem_write_req_wait_cnt <= 64'b0;
        perf_win_l2_mem_write_wait_cycle_cnt <= 64'b0;
        perf_post32_l2_prev_window <= 1'b0;
    end else if (perf_l2_window_en) begin
        perf_post32_l2_prev_window <= 1'b1;
        perf_win_l2_cycle_cnt <= perf_win_l2_cycle_cnt + 64'b1;
        if (!unified_l2.idle)
            perf_win_l2_busy_cycle_cnt <= perf_win_l2_busy_cycle_cnt + 64'b1;
        if (unified_l2.accept_inst_read)
            perf_win_l2_inst_accept_cnt <= perf_win_l2_inst_accept_cnt + 64'b1;
        if (unified_l2.accept_data_read)
            perf_win_l2_data_read_accept_cnt <= perf_win_l2_data_read_accept_cnt + 64'b1;
        if (unified_l2.accept_data_write)
            perf_win_l2_data_write_accept_cnt <= perf_win_l2_data_write_accept_cnt + 64'b1;
        if (unified_l2.idle && l1_inst_req && l1_data_req)
            perf_win_l2_inst_blocked_by_data_cnt <= perf_win_l2_inst_blocked_by_data_cnt + 64'b1;
        if (!unified_l2.idle && l1_inst_req)
            perf_win_l2_inst_blocked_busy_cnt <= perf_win_l2_inst_blocked_busy_cnt + 64'b1;
        if (!unified_l2.idle && l1_data_req)
            perf_win_l2_data_blocked_busy_cnt <= perf_win_l2_data_blocked_busy_cnt + 64'b1;
        if (unified_l2.state == 5'd2 && !unified_l2.req_source_data) begin
            if (unified_l2.lookup_hit)
                perf_win_l2_inst_hit_cnt <= perf_win_l2_inst_hit_cnt + 64'b1;
            else
                perf_win_l2_inst_miss_cnt <= perf_win_l2_inst_miss_cnt + 64'b1;
        end
        if (unified_l2.state == 5'd2 && unified_l2.req_source_data
            && !unified_l2.req_is_writeback) begin
            if (unified_l2.lookup_hit)
                perf_win_l2_data_read_hit_cnt <= perf_win_l2_data_read_hit_cnt + 64'b1;
            else
                perf_win_l2_data_read_miss_cnt <= perf_win_l2_data_read_miss_cnt + 64'b1;
        end
        if (unified_l2.state == 5'd2 && unified_l2.req_source_data
            && unified_l2.req_is_writeback) begin
            if (unified_l2.lookup_hit)
                perf_win_l2_data_writeback_hit_cnt <= perf_win_l2_data_writeback_hit_cnt + 64'b1;
            else
                perf_win_l2_data_writeback_miss_cnt <= perf_win_l2_data_writeback_miss_cnt + 64'b1;
        end
        if (unified_l2.state == 5'd2 && !unified_l2.lookup_hit) begin
            if (unified_l2.replacement_dirty)
                perf_win_l2_dirty_evict_cnt <= perf_win_l2_dirty_evict_cnt + 64'b1;
            if (unified_l2.perf_last_miss_valid
                && ((unified_l2.req_addr[31:4] == unified_l2.perf_last_miss_line + 28'b1)
                    || (unified_l2.perf_last_miss_line == unified_l2.req_addr[31:4] + 28'b1)))
                perf_win_l2_adjacent_miss_cnt <= perf_win_l2_adjacent_miss_cnt + 64'b1;
        end
        if (unified_l2.state == 5'd3)
            perf_win_l2_response_cycle_cnt <= perf_win_l2_response_cycle_cnt + 64'b1;
        if (unified_l2.state == 5'd6 && !unified_l2.mem_rd_rdy)
            perf_win_l2_mem_read_req_wait_cnt <= perf_win_l2_mem_read_req_wait_cnt + 64'b1;
        if (unified_l2.state == 5'd7) begin
            perf_win_l2_mem_refill_cycle_cnt <= perf_win_l2_mem_refill_cycle_cnt + 64'b1;
            if (!unified_l2.mem_ret_valid)
                perf_win_l2_mem_refill_wait_cnt <= perf_win_l2_mem_refill_wait_cnt + 64'b1;
        end
        if (unified_l2.state == 5'd4 && !unified_l2.mem_wr_rdy)
            perf_win_l2_mem_write_req_wait_cnt <= perf_win_l2_mem_write_req_wait_cnt + 64'b1;
        if (unified_l2.state == 5'd5)
            perf_win_l2_mem_write_wait_cycle_cnt <= perf_win_l2_mem_write_wait_cycle_cnt + 64'b1;
        if (perf_post32_l2_trace_enabled && unified_l2.state == 5'd2) begin
            $display("MYCPU_POST32_L2_ACCESS addr=%08x kind=%0d hit=%0d replacement_dirty=%0d",
                     unified_l2.req_addr,
                     !unified_l2.req_source_data ? 0
                     : unified_l2.req_is_writeback ? 2 : 1,
                     unified_l2.lookup_hit,
                     unified_l2.replacement_dirty);
        end
    end else begin
        perf_post32_l2_prev_window <= 1'b0;
        if (perf_post32_l2_trace_enabled && perf_post32_l2_prev_window) begin
            $display("MYCPU_POST32_L2_SUM demand_miss=%0d dirty_evict=%0d refill_cycle=%0d refill_wait=%0d write_wait=%0d",
                     perf_win_l2_inst_miss_cnt + perf_win_l2_data_read_miss_cnt,
                     perf_win_l2_dirty_evict_cnt,
                     perf_win_l2_mem_refill_cycle_cnt,
                     perf_win_l2_mem_refill_wait_cnt,
                     perf_win_l2_mem_write_wait_cycle_cnt);
            $display("MYCPU_POST32_L2_END");
        end
    end
end

final begin
    if (perf_post32_l2_trace_enabled) begin
        $display("MYCPU_POST32_L2_SUM demand_miss=%0d dirty_evict=%0d refill_cycle=%0d refill_wait=%0d write_wait=%0d",
                 perf_win_l2_inst_miss_cnt + perf_win_l2_data_read_miss_cnt,
                 perf_win_l2_dirty_evict_cnt,
                 perf_win_l2_mem_refill_cycle_cnt,
                 perf_win_l2_mem_refill_wait_cnt,
                 perf_win_l2_mem_write_wait_cycle_cnt);
        $display("MYCPU_POST32_L2_END");
    end
end

final begin
    if (perf_win_l2_dump_enabled) begin
        $display("MYCPU_L2_PERF win_cycle=%0d", perf_win_l2_cycle_cnt);
        $display("MYCPU_L2_PERF win_busy_cycle=%0d", perf_win_l2_busy_cycle_cnt);
        $display("MYCPU_L2_PERF win_inst_accept=%0d", perf_win_l2_inst_accept_cnt);
        $display("MYCPU_L2_PERF win_data_read_accept=%0d", perf_win_l2_data_read_accept_cnt);
        $display("MYCPU_L2_PERF win_data_write_accept=%0d", perf_win_l2_data_write_accept_cnt);
        $display("MYCPU_L2_PERF win_inst_blocked_by_data=%0d", perf_win_l2_inst_blocked_by_data_cnt);
        $display("MYCPU_L2_PERF win_inst_blocked_busy=%0d", perf_win_l2_inst_blocked_busy_cnt);
        $display("MYCPU_L2_PERF win_data_blocked_busy=%0d", perf_win_l2_data_blocked_busy_cnt);
        $display("MYCPU_L2_PERF win_inst_hit=%0d", perf_win_l2_inst_hit_cnt);
        $display("MYCPU_L2_PERF win_inst_miss=%0d", perf_win_l2_inst_miss_cnt);
        $display("MYCPU_L2_PERF win_data_read_hit=%0d", perf_win_l2_data_read_hit_cnt);
        $display("MYCPU_L2_PERF win_data_read_miss=%0d", perf_win_l2_data_read_miss_cnt);
        $display("MYCPU_L2_PERF win_data_writeback_hit=%0d", perf_win_l2_data_writeback_hit_cnt);
        $display("MYCPU_L2_PERF win_data_writeback_miss=%0d", perf_win_l2_data_writeback_miss_cnt);
        $display("MYCPU_L2_PERF win_dirty_evict=%0d", perf_win_l2_dirty_evict_cnt);
        $display("MYCPU_L2_PERF win_adjacent_16B_miss=%0d", perf_win_l2_adjacent_miss_cnt);
        $display("MYCPU_L2_PERF win_response_cycle=%0d", perf_win_l2_response_cycle_cnt);
        $display("MYCPU_L2_PERF win_mem_read_req_wait=%0d", perf_win_l2_mem_read_req_wait_cnt);
        $display("MYCPU_L2_PERF win_mem_refill_cycle=%0d", perf_win_l2_mem_refill_cycle_cnt);
        $display("MYCPU_L2_PERF win_mem_refill_wait=%0d", perf_win_l2_mem_refill_wait_cnt);
        $display("MYCPU_L2_PERF win_mem_write_req_wait=%0d", perf_win_l2_mem_write_req_wait_cnt);
        $display("MYCPU_L2_PERF win_mem_write_wait_cycle=%0d", perf_win_l2_mem_write_wait_cycle_cnt);
    end
end
`endif
`endif

assign cache_inst_req = 1'b0;
assign cache_inst_wr = 1'b0;
assign cache_inst_rd_len = 8'b0;
assign cache_inst_rd_addr = 32'b0;
assign cache_inst_wr_len = 8'b0;
assign cache_inst_wr_addr = 32'b0;
assign cache_inst_wr_wstrb = 4'b0;
assign cache_inst_wr_data = 128'b0;
`else
assign cache_inst_req = l1_inst_req;
assign cache_inst_wr = l1_inst_wr;
assign cache_inst_rd_len = l1_inst_rd_len;
assign cache_inst_rd_addr = l1_inst_rd_addr;
assign l1_inst_rd_rdy = cache_inst_rd_rdy;
assign l1_inst_ret_valid = cache_inst_ret_valid;
assign l1_inst_ret_last = cache_inst_ret_last;
assign l1_inst_ret_data = cache_inst_ret_data;
assign cache_inst_wr_len = l1_inst_wr_len;
assign cache_inst_wr_addr = l1_inst_wr_addr;
assign cache_inst_wr_wstrb = l1_inst_wr_wstrb;
assign cache_inst_wr_data = l1_inst_wr_data;
assign l1_inst_wr_rdy = cache_inst_wr_rdy;

assign cache_data_req = l1_data_req;
assign cache_data_wr = l1_data_wr;
assign cache_data_rd_len = l1_data_rd_len;
assign cache_data_rd_addr = l1_data_rd_addr;
assign cache_data_rd_size = l1_data_rd_size;
assign l1_data_rd_rdy = cache_data_rd_rdy;
assign l1_data_ret_valid = cache_data_ret_valid;
assign l1_data_ret_last = cache_data_ret_last;
assign l1_data_ret_data = cache_data_ret_data;
assign cache_data_wr_len = l1_data_wr_len;
assign cache_data_wr_addr = l1_data_wr_addr;
assign cache_data_wr_wstrb = l1_data_wr_wstrb;
assign cache_data_wr_data = l1_data_wr_data;
assign l1_data_wr_rdy = cache_data_wr_rdy;

assign l2_cacop_ready = 1'b1;
assign l2_cacop_done = 1'b1;
assign data_sram_addr_ok = bridge_data_sram_addr_ok;
assign data_sram_data_ok = bridge_data_sram_data_ok;
`endif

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

    .data_sram_addr_ok      (bridge_data_sram_addr_ok),
    .data_sram_data_ok      (bridge_data_sram_data_ok),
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
    .bready                 (bready  )
);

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
wire [ 5:0] wb_ecode;
wire [31:0] wb_pc;
wire [31:0] wb_inst;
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
    wb_inst,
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

wire        wb1_ws_valid;
wire        wb1_ws_ex;
wire        wb1_ertn_flush;
wire [ 5:0] wb1_ecode;
wire [31:0] wb1_pc;
wire [31:0] wb1_inst;
wire [ 3:0] wb1_rf_we;
wire [ 4:0] wb1_rf_wnum;
wire [31:0] wb1_rf_wdata;
wire        wb1_is_cnt_inst;
wire        wb1_is_csr_rstat;
wire        wb1_is_tlbfill;
wire [ 4:0] wb1_tlbfill_idx;
wire        wb1_res_from_mem;
wire [31:0] wb1_data_addr_pa;
wire [ 7:0] wb1_inst_st_en;
wire [31:0] wb1_st_vaddr;
wire [31:0] wb1_st_data;
wire [63:0] wb1_timer_64;

assign {
    wb1_ws_valid,
    wb1_ws_ex,
    wb1_ertn_flush,
    wb1_ecode,
    wb1_pc,
    wb1_inst,
    wb1_rf_we,
    wb1_rf_wnum,
    wb1_rf_wdata,
    wb1_is_cnt_inst,
    wb1_is_csr_rstat,
    wb1_is_tlbfill,
    wb1_tlbfill_idx,
    wb1_res_from_mem,
    wb1_data_addr_pa,
    wb1_inst_st_en,
    wb1_st_vaddr,
    wb1_st_data,
    wb1_timer_64
} = difftest_commit1_bus;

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
reg [31:0]  cmt_inst;
reg         cmt_rf_wen;
reg [ 4:0]  cmt_rf_wnum;
reg [31:0]  cmt_rf_wdata;
reg [ 5:0]  cmt_ecode;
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
reg         cmt1_valid;
reg [31:0]  cmt1_pc;
reg [31:0]  cmt1_inst;
reg         cmt1_rf_wen;
reg [ 4:0]  cmt1_rf_wnum;
reg [31:0]  cmt1_rf_wdata;

always @(posedge aclk) begin
    if (!aresetn) begin
        cmt_valid    <= 1'b0;
        cmt_ex       <= 1'b0;
        cmt_ertn     <= 1'b0;
        cmt_pc       <= 32'd0;
        cmt_inst     <= 32'd0;
        cmt_rf_wen   <= 1'b0;
        cmt_rf_wnum  <= 5'd0;
        cmt_rf_wdata <= 32'd0;
        cmt_ecode    <= 6'd0;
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
        cmt1_valid      <= 1'b0;
        cmt1_pc         <= 32'd0;
        cmt1_inst       <= 32'd0;
        cmt1_rf_wen     <= 1'b0;
        cmt1_rf_wnum    <= 5'd0;
        cmt1_rf_wdata   <= 32'd0;
    end else begin
        cmt_valid    <= wb_ws_valid && !wb_ws_ex;
        cmt_ex       <= wb_ws_valid && wb_ws_ex;
        cmt_ertn     <= wb_ws_valid && wb_ertn_flush;
        cmt_pc       <= wb_pc;
        cmt_inst     <= wb_inst;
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
        cmt1_valid      <= wb1_ws_valid && !wb1_ws_ex && !wb1_ertn_flush;
        cmt1_pc         <= wb1_pc;
        cmt1_inst       <= wb1_inst;
        cmt1_rf_wen     <= wb1_ws_valid && (|wb1_rf_we) && !wb1_ws_ex && !wb1_ertn_flush;
        cmt1_rf_wnum    <= wb1_rf_wnum;
        cmt1_rf_wdata   <= wb1_rf_wdata;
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
    .instr          (cmt_inst                     ),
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

DifftestInstrCommit u_difftest_commit1(
    .clock          (aclk                         ),
    .coreid         (8'd0                         ),
    .index          (8'd1                         ),
    .valid          (cmt1_valid                   ),
    .pc             ({32'd0, cmt1_pc}             ),
    .instr          (cmt1_inst                    ),
    .skip           (1'b0                         ),
    .is_TLBFILL     (1'b0                         ),
    .TLBFILL_index  (5'd0                         ),
    .is_CNTinst     (1'b0                         ),
    .timer_64_value (64'd0                        ),
    .wen            (cmt1_rf_wen                  ),
    .wdest          ({3'd0, cmt1_rf_wnum}         ),
    .wdata          ({32'd0, cmt1_rf_wdata}       ),
    .csr_rstat      (1'b0                         ),
    .csr_data       (32'd0                        )
);

// 异常事件：延后一拍上报
DifftestExcpEvent u_difftest_excp(
    .clock          (aclk),
    .coreid         (8'd0),
    .excp_valid     (cmt_excp_valid),
    .eret           (cmt_ertn),
    .intrNo         ({21'd0, cmt_estat[12:2]}),
    .cause          ({26'd0, cmt_ecode}),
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
