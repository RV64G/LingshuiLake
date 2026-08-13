// SoC侧CPU顶层：连接核心、L1/L2 Cache、AXI桥和调试接口。

`timescale 1ns / 1ps
`include "mycpu.h"
`include "l2_cache.sv"

// myCPU 顶层：直接对接 chiplab 框架要求的 core_top 接口
module core_top(                                                                                    // 定义 core_top 模块。
    input           aclk,                                                                           // 声明模块端口 aclk。
    input           aresetn,                                                                        // 声明模块端口 aresetn。
    input    [ 7:0] intrpt,                                                                         // 声明模块端口 intrpt。
    // AXI 接口
    // 读请求通道
    output   [ 3:0] arid,                                                                           // 声明模块端口 arid。
    output   [31:0] araddr,                                                                         // 声明模块端口 araddr。
    output   [ 7:0] arlen,                                                                          // 声明模块端口 arlen。
    output   [ 2:0] arsize,                                                                         // 声明模块端口 arsize。
    output   [ 1:0] arburst,                                                                        // 声明模块端口 arburst。
    output   [ 1:0] arlock,                                                                         // 声明模块端口 arlock。
    output   [ 3:0] arcache,                                                                        // 声明模块端口 arcache。
    output   [ 2:0] arprot,                                                                         // 声明模块端口 arprot。
    output          arvalid,                                                                        // 声明模块端口 arvalid。
    input           arready,                                                                        // 声明模块端口 arready。
    // 读响应通道
    input    [ 3:0] rid,                                                                            // 声明模块端口 rid。
    input    [31:0] rdata,                                                                          // 声明模块端口 rdata。
    input    [ 1:0] rresp,                                                                          // 声明模块端口 rresp。
    input           rlast,                                                                          // 声明模块端口 rlast。
    input           rvalid,                                                                         // 声明模块端口 rvalid。
    output          rready,                                                                         // 声明模块端口 rready。
    // 写请求通道
    output   [ 3:0] awid,                                                                           // 声明模块端口 awid。
    output   [31:0] awaddr,                                                                         // 声明模块端口 awaddr。
    output   [ 7:0] awlen,                                                                          // 声明模块端口 awlen。
    output   [ 2:0] awsize,                                                                         // 声明模块端口 awsize。
    output   [ 1:0] awburst,                                                                        // 声明模块端口 awburst。
    output   [ 1:0] awlock,                                                                         // 声明模块端口 awlock。
    output   [ 3:0] awcache,                                                                        // 声明模块端口 awcache。
    output   [ 2:0] awprot,                                                                         // 声明模块端口 awprot。
    output          awvalid,                                                                        // 声明模块端口 awvalid。
    input           awready,                                                                        // 声明模块端口 awready。
    // 写数据通道
    output   [ 3:0] wid,                                                                            // 声明模块端口 wid。
    output   [31:0] wdata,                                                                          // 声明模块端口 wdata。
    output   [ 3:0] wstrb,                                                                          // 声明模块端口 wstrb。
    output          wlast,                                                                          // 声明模块端口 wlast。
    output          wvalid,                                                                         // 声明模块端口 wvalid。
    input           wready,                                                                         // 声明模块端口 wready。
    // 写响应通道
    input    [ 3:0] bid,                                                                            // 声明模块端口 bid。
    input    [ 1:0] bresp,                                                                          // 声明模块端口 bresp。
    input           bvalid,                                                                         // 声明模块端口 bvalid。
    output          bready,                                                                         // 声明模块端口 bready。

    // 框架调试/信息接口
    input           break_point,                                                                    // 声明模块端口 break_point。
    input           infor_flag,                                                                     // 声明模块端口 infor_flag。
    input    [ 4:0] reg_num,                                                                        // 声明模块端口 reg_num。
    output          ws_valid,                                                                       // 声明模块端口 ws_valid。
    output   [31:0] rf_rdata,                                                                       // 声明模块端口 rf_rdata。

    // 写回级 trace 接口
    output [31:0] debug0_wb_pc,                                                                     // 声明模块端口 debug0_wb_pc。
    output [ 3:0] debug0_wb_rf_wen,                                                                 // 声明模块端口 debug0_wb_rf_wen。
    output [ 4:0] debug0_wb_rf_wnum,                                                                // 声明模块端口 debug0_wb_rf_wnum。
    output [31:0] debug0_wb_rf_wdata                                                                // 声明模块端口 debug0_wb_rf_wdata。
    `ifdef CPU_2CMT
    ,
    output [31:0] debug1_wb_pc,                                                                     // 声明模块端口 debug1_wb_pc。
    output        debug1_wb_rf_wen,                                                                 // 声明模块端口 debug1_wb_rf_wen。
    output [ 4:0] debug1_wb_rf_wnum,                                                                // 声明模块端口 debug1_wb_rf_wnum。
    output [31:0] debug1_wb_rf_wdata                                                                // 声明模块端口 debug1_wb_rf_wdata。
    `endif
);

// =============================================================================
// chiplab 框架辅助接口
// =============================================================================

// 当前未实现交互式寄存器查看，先固定返回空值
assign ws_valid = 1'b0;                                                                             // 组合生成 ws_valid。
assign rf_rdata = 32'b0;                                                                            // 组合生成 rf_rdata。

// =============================================================================
// 写回 trace 与 Difftest 总线
// =============================================================================

// CPU 内部写回级 trace 信号
wire [31:0] debug_wb_pc;                                                                            // 声明内部信号 debug_wb_pc。
wire [ 3:0] debug_wb_rf_we;                                                                         // 声明内部信号 debug_wb_rf_we。
wire [ 4:0] debug_wb_rf_wnum;                                                                       // 声明内部信号 debug_wb_rf_wnum。
wire [31:0] debug_wb_rf_wdata;                                                                      // 声明内部信号 debug_wb_rf_wdata。
wire [31:0] debug1_wb_pc_int;                                                                       // 声明内部信号 debug1_wb_pc_int。
wire        debug1_wb_rf_we_int;                                                                    // 声明内部信号 debug1_wb_rf_we_int。
wire [ 4:0] debug1_wb_rf_wnum_int;                                                                  // 声明内部信号 debug1_wb_rf_wnum_int。
wire [31:0] debug1_wb_rf_wdata_int;                                                                 // 声明内部信号 debug1_wb_rf_wdata_int。

wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus;                                            // 声明内部信号 difftest_commit_bus。
wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit1_bus;                                           // 声明内部信号 difftest_commit1_bus。
wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus;                                               // 声明内部信号 difftest_csr_bus。
wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus;                                               // 声明内部信号 difftest_gpr_bus。

// 映射到 chiplab 框架 trace 接口
assign debug0_wb_pc       = debug_wb_pc;                                                            // 组合生成 debug0_wb_pc。
assign debug0_wb_rf_wen   = debug_wb_rf_we;                                                         // 组合生成 debug0_wb_rf_wen。
assign debug0_wb_rf_wnum  = debug_wb_rf_wnum;                                                       // 组合生成 debug0_wb_rf_wnum。
assign debug0_wb_rf_wdata = debug_wb_rf_wdata;                                                      // 组合生成 debug0_wb_rf_wdata。

`ifdef CPU_2CMT
assign debug1_wb_pc       = debug1_wb_pc_int;                                                       // 组合生成 debug1_wb_pc。
assign debug1_wb_rf_wen   = debug1_wb_rf_we_int;                                                    // 组合生成 debug1_wb_rf_wen。
assign debug1_wb_rf_wnum  = debug1_wb_rf_wnum_int;                                                  // 组合生成 debug1_wb_rf_wnum。
assign debug1_wb_rf_wdata = debug1_wb_rf_wdata_int;                                                 // 组合生成 debug1_wb_rf_wdata。
`endif

// =============================================================================
// cache 与 AXI bridge 之间的内部总线
// =============================================================================

wire        cache_inst_req;                                                                         // 声明内部信号 cache_inst_req。
wire        cache_inst_wr;                                                                          // 声明内部信号 cache_inst_wr。
wire [ 7:0] cache_inst_rd_len;                                                                      // 声明内部信号 cache_inst_rd_len。
wire [31:0] cache_inst_rd_addr;                                                                     // 声明内部信号 cache_inst_rd_addr。
wire        cache_inst_rd_rdy;                                                                      // 声明内部信号 cache_inst_rd_rdy。
wire        cache_inst_ret_valid;                                                                   // 声明内部信号 cache_inst_ret_valid。
wire        cache_inst_ret_last;                                                                    // 声明内部信号 cache_inst_ret_last。
wire [31:0] cache_inst_ret_data;                                                                    // 声明内部信号 cache_inst_ret_data。
wire [ 7:0] cache_inst_wr_len;                                                                      // 声明内部信号 cache_inst_wr_len。
wire [31:0] cache_inst_wr_addr;                                                                     // 声明内部信号 cache_inst_wr_addr。
wire [ 3:0] cache_inst_wr_wstrb;                                                                    // 声明内部信号 cache_inst_wr_wstrb。
wire [127:0] cache_inst_wr_data;                                                                    // 声明内部信号 cache_inst_wr_data。
wire        cache_inst_wr_rdy;                                                                      // 声明内部信号 cache_inst_wr_rdy。

wire        cache_data_req;                                                                         // 声明内部信号 cache_data_req。
wire        cache_data_wr;                                                                          // 声明内部信号 cache_data_wr。
wire [ 7:0] cache_data_rd_len;                                                                      // 声明内部信号 cache_data_rd_len。
wire [31:0] cache_data_rd_addr;                                                                     // 声明内部信号 cache_data_rd_addr。
wire [ 2:0] cache_data_rd_size;                                                                     // 声明内部信号 cache_data_rd_size。
wire        cache_data_rd_rdy;                                                                      // 声明内部信号 cache_data_rd_rdy。
wire        cache_data_ret_valid;                                                                   // 声明内部信号 cache_data_ret_valid。
wire        cache_data_ret_last;                                                                    // 声明内部信号 cache_data_ret_last。
wire [31:0] cache_data_ret_data;                                                                    // 声明内部信号 cache_data_ret_data。
wire [ 7:0] cache_data_wr_len;                                                                      // 声明内部信号 cache_data_wr_len。
wire [31:0] cache_data_wr_addr;                                                                     // 声明内部信号 cache_data_wr_addr。
wire [ 3:0] cache_data_wr_wstrb;                                                                    // 声明内部信号 cache_data_wr_wstrb。
wire [127:0] cache_data_wr_data;                                                                    // 声明内部信号 cache_data_wr_data。
wire        cache_data_wr_rdy;                                                                      // 声明内部信号 cache_data_wr_rdy。

wire        l1_inst_req;                                                                            // 声明内部信号 l1_inst_req。
wire        l1_inst_wr;                                                                             // 声明内部信号 l1_inst_wr。
wire [ 7:0] l1_inst_rd_len;                                                                         // 声明内部信号 l1_inst_rd_len。
wire [31:0] l1_inst_rd_addr;                                                                        // 声明内部信号 l1_inst_rd_addr。
wire        l1_inst_rd_rdy;                                                                         // 声明内部信号 l1_inst_rd_rdy。
wire        l1_inst_ret_valid;                                                                      // 声明内部信号 l1_inst_ret_valid。
wire        l1_inst_ret_last;                                                                       // 声明内部信号 l1_inst_ret_last。
wire [31:0] l1_inst_ret_data;                                                                       // 声明内部信号 l1_inst_ret_data。
wire [ 7:0] l1_inst_wr_len;                                                                         // 声明内部信号 l1_inst_wr_len。
wire [31:0] l1_inst_wr_addr;                                                                        // 声明内部信号 l1_inst_wr_addr。
wire [ 3:0] l1_inst_wr_wstrb;                                                                       // 声明内部信号 l1_inst_wr_wstrb。
wire [127:0] l1_inst_wr_data;                                                                       // 声明内部信号 l1_inst_wr_data。
wire        l1_inst_wr_rdy;                                                                         // 声明内部信号 l1_inst_wr_rdy。

wire        l1_data_req;                                                                            // 声明内部信号 l1_data_req。
wire        l1_data_wr;                                                                             // 声明内部信号 l1_data_wr。
wire [ 7:0] l1_data_rd_len;                                                                         // 声明内部信号 l1_data_rd_len。
wire [31:0] l1_data_rd_addr;                                                                        // 声明内部信号 l1_data_rd_addr。
wire [ 2:0] l1_data_rd_size;                                                                        // 声明内部信号 l1_data_rd_size。
wire        l1_data_rd_rdy;                                                                         // 声明内部信号 l1_data_rd_rdy。
wire        l1_data_ret_valid;                                                                      // 声明内部信号 l1_data_ret_valid。
wire        l1_data_ret_last;                                                                       // 声明内部信号 l1_data_ret_last。
wire [31:0] l1_data_ret_data;                                                                       // 声明内部信号 l1_data_ret_data。
wire [ 7:0] l1_data_wr_len;                                                                         // 声明内部信号 l1_data_wr_len。
wire [31:0] l1_data_wr_addr;                                                                        // 声明内部信号 l1_data_wr_addr。
wire [ 3:0] l1_data_wr_wstrb;                                                                       // 声明内部信号 l1_data_wr_wstrb。
wire [127:0] l1_data_wr_data;                                                                       // 声明内部信号 l1_data_wr_data。
wire        l1_data_wr_rdy;                                                                         // 声明内部信号 l1_data_wr_rdy。

wire        l2_cacop_valid;                                                                         // 声明内部信号 l2_cacop_valid。
wire [ 1:0] l2_cacop_op;                                                                            // 声明内部信号 l2_cacop_op。
wire [31:0] l2_cacop_addr;                                                                          // 声明内部信号 l2_cacop_addr。
wire        l2_cacop_ready;                                                                         // 声明内部信号 l2_cacop_ready。
wire        l2_cacop_done;                                                                          // 声明内部信号 l2_cacop_done。

wire        data_sram_addr_ok;                                                                      // 声明内部信号 data_sram_addr_ok。
wire        data_sram_data_ok;                                                                      // 声明内部信号 data_sram_data_ok。
wire        bridge_data_sram_addr_ok;                                                               // 声明内部信号 bridge_data_sram_addr_ok。
wire        bridge_data_sram_data_ok;                                                               // 声明内部信号 bridge_data_sram_data_ok。
wire        axi_bridge_busy;                                                                        // 声明内部信号 axi_bridge_busy。

// =============================================================================
// CPU 核心和 cache 包装层
// =============================================================================

core_cache_wrap core_with_caches(                                                                   // 实例化 core_cache_wrap 子模块。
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
	    .hw_int                 (intrpt           )
	);

localparam integer MYCPU_L2_LINE_BYTES = 32;                                                        // 定义本模块使用的常量或状态编码。
l2_cache #(.LINE_BYTES(MYCPU_L2_LINE_BYTES)) unified_l2(                                            // 实例化 l2_cache 子模块。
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


assign cache_inst_req = 1'b0;                                                                       // 组合生成 cache_inst_req。
assign cache_inst_wr = 1'b0;                                                                        // 组合生成 cache_inst_wr。
assign cache_inst_rd_len = 8'b0;                                                                    // 组合生成 cache_inst_rd_len。
assign cache_inst_rd_addr = 32'b0;                                                                  // 组合生成 cache_inst_rd_addr。
assign cache_inst_wr_len = 8'b0;                                                                    // 组合生成 cache_inst_wr_len。
assign cache_inst_wr_addr = 32'b0;                                                                  // 组合生成 cache_inst_wr_addr。
assign cache_inst_wr_wstrb = 4'b0;                                                                  // 组合生成 cache_inst_wr_wstrb。
assign cache_inst_wr_data = 128'b0;                                                                 // 组合生成 cache_inst_wr_data。

// =============================================================================
// 两路 cache 访存请求汇入外部 AXI 总线
// =============================================================================

sram_axi_bridge_2x1 sram_axi_bridge(                                                                // 实例化 sram_axi_bridge_2x1 子模块。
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
wire        wb_ws_valid;                                                                            // 声明内部信号 wb_ws_valid。
wire        wb_ws_ex;                                                                               // 声明内部信号 wb_ws_ex。
wire        wb_ertn_flush;                                                                          // 声明内部信号 wb_ertn_flush。
wire [ 5:0] wb_ecode;                                                                               // 声明内部信号 wb_ecode。
wire [31:0] wb_pc;                                                                                  // 声明内部信号 wb_pc。
wire [31:0] wb_inst;                                                                                // 声明内部信号 wb_inst。
wire [ 3:0] wb_rf_we;                                                                               // 声明内部信号 wb_rf_we。
wire [ 4:0] wb_rf_wnum;                                                                             // 声明内部信号 wb_rf_wnum。
wire [31:0] wb_rf_wdata;                                                                            // 声明内部信号 wb_rf_wdata。
wire        wb_is_cnt_inst;                                                                         // 声明内部信号 wb_is_cnt_inst。
wire        wb_is_csr_rstat;                                                                        // 声明内部信号 wb_is_csr_rstat。
wire        wb_is_tlbfill;                                                                          // 声明内部信号 wb_is_tlbfill。
wire [ 4:0] wb_tlbfill_idx;                                                                         // 声明内部信号 wb_tlbfill_idx。
wire        wb_res_from_mem;                                                                        // 声明内部信号 wb_res_from_mem。
wire [31:0] wb_data_addr_pa;                                                                        // 声明内部信号 wb_data_addr_pa。
wire [ 7:0] wb_inst_st_en;                                                                          // 声明内部信号 wb_inst_st_en。
wire [31:0] wb_st_vaddr;                                                                            // 声明内部信号 wb_st_vaddr。
wire [31:0] wb_st_data;                                                                             // 声明内部信号 wb_st_data。
wire [63:0] wb_timer_64;                                                                            // 声明内部信号 wb_timer_64。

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

wire        wb1_ws_valid;                                                                           // 声明内部信号 wb1_ws_valid。
wire        wb1_ws_ex;                                                                              // 声明内部信号 wb1_ws_ex。
wire        wb1_ertn_flush;                                                                         // 声明内部信号 wb1_ertn_flush。
wire [ 5:0] wb1_ecode;                                                                              // 声明内部信号 wb1_ecode。
wire [31:0] wb1_pc;                                                                                 // 声明内部信号 wb1_pc。
wire [31:0] wb1_inst;                                                                               // 声明内部信号 wb1_inst。
wire [ 3:0] wb1_rf_we;                                                                              // 声明内部信号 wb1_rf_we。
wire [ 4:0] wb1_rf_wnum;                                                                            // 声明内部信号 wb1_rf_wnum。
wire [31:0] wb1_rf_wdata;                                                                           // 声明内部信号 wb1_rf_wdata。
wire        wb1_is_cnt_inst;                                                                        // 声明内部信号 wb1_is_cnt_inst。
wire        wb1_is_csr_rstat;                                                                       // 声明内部信号 wb1_is_csr_rstat。
wire        wb1_is_tlbfill;                                                                         // 声明内部信号 wb1_is_tlbfill。
wire [ 4:0] wb1_tlbfill_idx;                                                                        // 声明内部信号 wb1_tlbfill_idx。
wire        wb1_res_from_mem;                                                                       // 声明内部信号 wb1_res_from_mem。
wire [31:0] wb1_data_addr_pa;                                                                       // 声明内部信号 wb1_data_addr_pa。
wire [ 7:0] wb1_inst_st_en;                                                                         // 声明内部信号 wb1_inst_st_en。
wire [31:0] wb1_st_vaddr;                                                                           // 声明内部信号 wb1_st_vaddr。
wire [31:0] wb1_st_data;                                                                            // 声明内部信号 wb1_st_data。
wire [63:0] wb1_timer_64;                                                                           // 声明内部信号 wb1_timer_64。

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

wire [31:0] csr_crmd       = difftest_csr_bus[ 0*32 +: 32];                                         // 声明内部信号 csr_crmd、difftest_csr_bus。
wire [31:0] csr_prmd       = difftest_csr_bus[ 1*32 +: 32];                                         // 声明内部信号 csr_prmd、difftest_csr_bus。
wire [31:0] csr_ecfg       = difftest_csr_bus[ 2*32 +: 32];                                         // 声明内部信号 csr_ecfg、difftest_csr_bus。
wire [31:0] csr_estat_raw  = difftest_csr_bus[ 3*32 +: 32];                                         // 声明内部信号 csr_estat_raw、difftest_csr_bus。
wire [31:0] csr_era        = difftest_csr_bus[ 4*32 +: 32];                                         // 声明内部信号 csr_era、difftest_csr_bus。
wire [31:0] csr_badv       = difftest_csr_bus[ 5*32 +: 32];                                         // 声明内部信号 csr_badv、difftest_csr_bus。
wire [31:0] csr_eentry     = difftest_csr_bus[ 6*32 +: 32];                                         // 声明内部信号 csr_eentry、difftest_csr_bus。
wire [31:0] csr_tlbidx     = difftest_csr_bus[ 7*32 +: 32];                                         // 声明内部信号 csr_tlbidx、difftest_csr_bus。
wire [31:0] csr_tlbehi     = difftest_csr_bus[ 8*32 +: 32];                                         // 声明内部信号 csr_tlbehi、difftest_csr_bus。
wire [31:0] csr_tlbelo0    = difftest_csr_bus[ 9*32 +: 32];                                         // 声明内部信号 csr_tlbelo0、difftest_csr_bus。
wire [31:0] csr_tlbelo1    = difftest_csr_bus[10*32 +: 32];                                         // 声明内部信号 csr_tlbelo1、difftest_csr_bus。
wire [31:0] csr_asid       = difftest_csr_bus[11*32 +: 32];                                         // 声明内部信号 csr_asid、difftest_csr_bus。
wire [31:0] csr_pgdl       = difftest_csr_bus[12*32 +: 32];                                         // 声明内部信号 csr_pgdl、difftest_csr_bus。
wire [31:0] csr_pgdh       = difftest_csr_bus[13*32 +: 32];                                         // 声明内部信号 csr_pgdh、difftest_csr_bus。
wire [31:0] csr_save0      = difftest_csr_bus[14*32 +: 32];                                         // 声明内部信号 csr_save0、difftest_csr_bus。
wire [31:0] csr_save1      = difftest_csr_bus[15*32 +: 32];                                         // 声明内部信号 csr_save1、difftest_csr_bus。
wire [31:0] csr_save2      = difftest_csr_bus[16*32 +: 32];                                         // 声明内部信号 csr_save2、difftest_csr_bus。
wire [31:0] csr_save3      = difftest_csr_bus[17*32 +: 32];                                         // 声明内部信号 csr_save3、difftest_csr_bus。
wire [31:0] csr_tid        = difftest_csr_bus[18*32 +: 32];                                         // 声明内部信号 csr_tid、difftest_csr_bus。
wire [31:0] csr_tcfg       = difftest_csr_bus[19*32 +: 32];                                         // 声明内部信号 csr_tcfg、difftest_csr_bus。
wire [31:0] csr_tval       = difftest_csr_bus[20*32 +: 32];                                         // 声明内部信号 csr_tval、difftest_csr_bus。
wire [31:0] csr_llbctl     = difftest_csr_bus[21*32 +: 32];                                         // 声明内部信号 csr_llbctl、difftest_csr_bus。
wire [31:0] csr_tlbrentry  = difftest_csr_bus[22*32 +: 32];                                         // 声明内部信号 csr_tlbrentry、difftest_csr_bus。
wire [31:0] csr_dmw0       = difftest_csr_bus[23*32 +: 32];                                         // 声明内部信号 csr_dmw0、difftest_csr_bus。
wire [31:0] csr_dmw1       = difftest_csr_bus[24*32 +: 32];                                         // 声明内部信号 csr_dmw1、difftest_csr_bus。

wire [ 7:0] csr_hw_int_masked = intrpt & 8'h1f;                                                     // 声明内部信号 csr_hw_int_masked、intrpt、h1f。
wire [31:0] csr_estat_combined = {csr_estat_raw[31:10], csr_hw_int_masked, csr_estat_raw[1:0]};     // 声明内部信号 csr_estat_raw、csr_hw_int_masked、csr_estat_raw。
wire [31:0] wb_estat        = csr_estat_combined;                                                   // 声明内部信号 wb_estat、csr_estat_combined。
// 只上报外设地址读事件；普通 RAM 读不能触发 DifftestLoadEvent 的寄存器同步。
wire        wb_is_peripheral_load = wb_res_from_mem &&                                              // 声明内部信号 wb_is_peripheral_load、wb_res_from_mem。
                                    (wb_data_addr_pa[28:16] == 13'h1faf ||
                                     wb_data_addr_pa[31:16] == 16'h1fe0 ||
                                     wb_data_addr_pa[28:16] == 13'h1fd0);

// 延后一拍后的提交信号
reg         cmt_valid;       // 正常提交
reg         cmt_ex;          // 异常提交
reg         cmt_ertn;        // ERTN 返回
reg [31:0]  cmt_pc;                                                                                 // 声明内部信号 cmt_pc。
reg [31:0]  cmt_inst;                                                                               // 声明内部信号 cmt_inst。
reg         cmt_rf_wen;                                                                             // 声明内部信号 cmt_rf_wen。
reg [ 4:0]  cmt_rf_wnum;                                                                            // 声明内部信号 cmt_rf_wnum。
reg [31:0]  cmt_rf_wdata;                                                                           // 声明内部信号 cmt_rf_wdata。
reg [ 5:0]  cmt_ecode;                                                                              // 声明内部信号 cmt_ecode。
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
reg         cmt1_valid;                                                                             // 声明内部信号 cmt1_valid。
reg [31:0]  cmt1_pc;                                                                                // 声明内部信号 cmt1_pc。
reg [31:0]  cmt1_inst;                                                                              // 声明内部信号 cmt1_inst。
reg         cmt1_rf_wen;                                                                            // 声明内部信号 cmt1_rf_wen。
reg [ 4:0]  cmt1_rf_wnum;                                                                           // 声明内部信号 cmt1_rf_wnum。
reg [31:0]  cmt1_rf_wdata;                                                                          // 声明内部信号 cmt1_rf_wdata。

always @(posedge aclk) begin                                                                        // 在时钟沿更新本段流水状态。
    if (!aresetn) begin                                                                             // 条件成立时执行该分支。
        cmt_valid    <= 1'b0;                                                                       // 时钟沿更新 cmt_valid。
        cmt_ex       <= 1'b0;                                                                       // 时钟沿更新 cmt_ex。
        cmt_ertn     <= 1'b0;                                                                       // 时钟沿更新 cmt_ertn。
        cmt_pc       <= 32'd0;                                                                      // 时钟沿更新 cmt_pc。
        cmt_inst     <= 32'd0;                                                                      // 时钟沿更新 cmt_inst。
        cmt_rf_wen   <= 1'b0;                                                                       // 时钟沿更新 cmt_rf_wen。
        cmt_rf_wnum  <= 5'd0;                                                                       // 时钟沿更新 cmt_rf_wnum。
        cmt_rf_wdata <= 32'd0;                                                                      // 时钟沿更新 cmt_rf_wdata。
        cmt_ecode    <= 6'd0;                                                                       // 时钟沿更新 cmt_ecode。
        cmt_estat    <= 32'd0;                                                                      // 时钟沿更新 cmt_estat。
        cmt_cnt_inst <= 1'b0;                                                                       // 时钟沿更新 cmt_cnt_inst。
        cmt_timer_64 <= 64'd0;                                                                      // 时钟沿更新 cmt_timer_64。
        cmt_csr_rstat<= 1'b0;                                                                       // 时钟沿更新 cmt_csr_rstat。
        cmt_csr_data <= 32'd0;                                                                      // 时钟沿更新 cmt_csr_data。
        cmt_is_tlbfill  <= 1'b0;                                                                    // 时钟沿更新 cmt_is_tlbfill。
        cmt_tlbfill_idx <= 5'd0;                                                                    // 时钟沿更新 cmt_tlbfill_idx。
        cmt_ld_en       <= 1'b0;                                                                    // 时钟沿更新 cmt_ld_en。
        cmt_ld_paddr    <= 32'd0;                                                                   // 时钟沿更新 cmt_ld_paddr。
        cmt_st_en       <= 8'd0;                                                                    // 时钟沿更新 cmt_st_en。
        cmt_st_paddr    <= 32'd0;                                                                   // 时钟沿更新 cmt_st_paddr。
        cmt_st_vaddr    <= 32'd0;                                                                   // 时钟沿更新 cmt_st_vaddr。
        cmt_st_data     <= 32'd0;                                                                   // 时钟沿更新 cmt_st_data。
        cmt1_valid      <= 1'b0;                                                                    // 时钟沿更新 cmt1_valid。
        cmt1_pc         <= 32'd0;                                                                   // 时钟沿更新 cmt1_pc。
        cmt1_inst       <= 32'd0;                                                                   // 时钟沿更新 cmt1_inst。
        cmt1_rf_wen     <= 1'b0;                                                                    // 时钟沿更新 cmt1_rf_wen。
        cmt1_rf_wnum    <= 5'd0;                                                                    // 时钟沿更新 cmt1_rf_wnum。
        cmt1_rf_wdata   <= 32'd0;                                                                   // 时钟沿更新 cmt1_rf_wdata。
    end else begin
        cmt_valid    <= wb_ws_valid && !wb_ws_ex;                                                   // 时钟沿更新 cmt_valid。
        cmt_ex       <= wb_ws_valid && wb_ws_ex;                                                    // 时钟沿更新 cmt_ex。
        cmt_ertn     <= wb_ws_valid && wb_ertn_flush;                                               // 时钟沿更新 cmt_ertn。
        cmt_pc       <= wb_pc;                                                                      // 时钟沿更新 cmt_pc。
        cmt_inst     <= wb_inst;                                                                    // 时钟沿更新 cmt_inst。
        cmt_rf_wen   <= wb_ws_valid && (|wb_rf_we) && !wb_ws_ex && !wb_ertn_flush;                  // 时钟沿更新 cmt_rf_wen。
        cmt_rf_wnum  <= wb_rf_wnum;                                                                 // 时钟沿更新 cmt_rf_wnum。
        cmt_rf_wdata <= wb_rf_wdata;                                                                // 时钟沿更新 cmt_rf_wdata。
        cmt_ecode    <= wb_ecode;                                                                   // 时钟沿更新 cmt_ecode。
        cmt_estat    <= wb_estat;                                                                   // 时钟沿更新 cmt_estat。
        cmt_cnt_inst <= wb_is_cnt_inst;                                                             // 时钟沿更新 cmt_cnt_inst。
        cmt_timer_64 <= wb_is_cnt_inst ? {wb_timer_64[63:32], wb_rf_wdata}                          // 时钟沿更新 cmt_timer_64。
                                       : wb_timer_64;
        cmt_csr_rstat<= wb_is_csr_rstat;                                                            // 时钟沿更新 cmt_csr_rstat。
        cmt_csr_data <= wb_estat;                                                                   // 时钟沿更新 cmt_csr_data。
        cmt_is_tlbfill  <= wb_is_tlbfill;                                                           // 时钟沿更新 cmt_is_tlbfill。
        cmt_tlbfill_idx <= wb_tlbfill_idx;                                                          // 时钟沿更新 cmt_tlbfill_idx。
        cmt_ld_en       <= wb_ws_valid && !wb_ws_ex && !wb_ertn_flush && wb_is_peripheral_load;     // 时钟沿更新 cmt_ld_en。
        cmt_ld_paddr    <= wb_data_addr_pa;                                                         // 时钟沿更新 cmt_ld_paddr。
        cmt_st_en       <= (wb_ws_valid && !wb_ws_ex && !wb_ertn_flush) ? wb_inst_st_en : 8'd0;     // 时钟沿更新 cmt_st_en。
        cmt_st_paddr    <= wb_data_addr_pa;                                                         // 时钟沿更新 cmt_st_paddr。
        cmt_st_vaddr    <= wb_st_vaddr;                                                             // 时钟沿更新 cmt_st_vaddr。
        cmt_st_data     <= wb_st_data;                                                              // 时钟沿更新 cmt_st_data。
        cmt1_valid      <= wb1_ws_valid && !wb1_ws_ex && !wb1_ertn_flush;                           // 时钟沿更新 cmt1_valid。
        cmt1_pc         <= wb1_pc;                                                                  // 时钟沿更新 cmt1_pc。
        cmt1_inst       <= wb1_inst;                                                                // 时钟沿更新 cmt1_inst。
        cmt1_rf_wen     <= wb1_ws_valid && (|wb1_rf_we) && !wb1_ws_ex && !wb1_ertn_flush;           // 时钟沿更新 cmt1_rf_wen。
        cmt1_rf_wnum    <= wb1_rf_wnum;                                                             // 时钟沿更新 cmt1_rf_wnum。
        cmt1_rf_wdata   <= wb1_rf_wdata;                                                            // 时钟沿更新 cmt1_rf_wdata。
    end
end

wire cmt_excp_valid = cmt_ex;                                                                       // 声明内部信号 cmt_excp_valid、cmt_ex。

// =============================================================================
// Difftest DPI-C 事件和状态上报
// =============================================================================

// 指令提交事件：延后一拍上报
DifftestInstrCommit u_difftest_commit(                                                              // 实例化 DifftestInstrCommit 子模块。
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

DifftestInstrCommit u_difftest_commit1(                                                             // 实例化 DifftestInstrCommit 子模块。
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
DifftestExcpEvent u_difftest_excp(                                                                  // 实例化 DifftestExcpEvent 子模块。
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
DifftestTrapEvent u_difftest_trap(                                                                  // 实例化 DifftestTrapEvent 子模块。
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .valid    (1'b0              ),
    .code     (3'd0              ),
    .pc       (64'd0             ),
    .cycleCnt (64'd0             ),
    .instrCnt (64'd0             )
	);

// store 事件：提交 store 时消费 NEMU 参考队列。
DifftestStoreEvent u_difftest_store(                                                                // 实例化 DifftestStoreEvent 子模块。
    .clock      (aclk              ),
    .coreid     (8'd0              ),
    .index      (8'd0              ),
    .valid      (cmt_st_en         ),
    .storePAddr ({32'd0, cmt_st_paddr}),
    .storeVAddr ({32'd0, cmt_st_vaddr}),
    .storeData  ({32'd0, cmt_st_data })
);

// load 事件：只用于外设地址同步
DifftestLoadEvent u_difftest_load(                                                                  // 实例化 DifftestLoadEvent 子模块。
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .index    (8'd0              ),
    .valid    ({7'd0, cmt_ld_en} ),
    .paddr    ({32'd0, cmt_ld_paddr}),
    .vaddr    ({32'd0, cmt_ld_paddr})
);

// CSR 状态：通过 CSR bus 读取上一拍提交后的寄存器状态。
DifftestCSRRegState u_difftest_csr(                                                                 // 实例化 DifftestCSRRegState 子模块。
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
DifftestGRegState u_difftest_greg(                                                                  // 实例化 DifftestGRegState 子模块。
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
