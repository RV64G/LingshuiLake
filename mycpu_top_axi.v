`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/01/14 13:59:45
// Design Name: 
// Module Name: mycpu_top_axi
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0wire 01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module mycpu_top(
    input  wire         aclk      ,
    input  wire         aresetn   ,   //low active
    //ar
    output wire [ 3:0]  arid      ,
    output wire [31:0]  araddr    ,
    output wire [ 7:0]  arlen     ,
    output wire [ 2:0]  arsize    ,
    output wire [ 1:0]  arburst   ,
    output wire [ 1:0]  arlock    ,
    output wire [ 3:0]  arcache   ,
    output wire [ 2:0]  arprot    ,
    output wire         arvalid   ,
    input  wire         arready   ,
    //r
    input  wire [ 3:0]  rid       ,
    input  wire [31:0]  rdata     ,
    input  wire [ 1:0]  rresp     ,
    input  wire         rlast     ,
    input  wire         rvalid    ,
    output wire         rready    ,
    //aw
    output wire [ 3:0]  awid      ,
    output wire [31:0]  awaddr    ,
    output wire [ 7:0]  awlen     ,
    output wire [ 2:0]  awsize    ,
    output wire [ 1:0]  awburst   ,
    output wire [ 1:0]  awlock    ,
    output wire [ 3:0]  awcache   ,
    output wire [ 2:0]  awprot    ,
    output wire         awvalid   ,
    input  wire         awready   ,
    //w
    output wire [ 3:0]  wid       ,
    output wire [31:0]  wdata     ,
    output wire [ 3:0]  wstrb     ,
    output wire         wlast     ,
    output wire         wvalid    ,
    input  wire         wready    ,
    //b
    input  wire [ 3:0]  bid       ,
    input  wire [ 1:0]  bresp     ,
    input  wire         bvalid    ,
    output wire         bready    ,
    
    //debug interface
    output wire [31:0]  debug_wb_pc      ,
    output wire [ 3:0]  debug_wb_rf_we   ,
    output wire [ 4:0]  debug_wb_rf_wnum ,
    output wire [31:0]  debug_wb_rf_wdata
    /*,
    output wire [31:0]  debug0_wb_pc      ,
    output wire [ 3:0]  debug0_wb_rf_we   ,
    output wire [ 4:0]  debug0_wb_rf_wnum ,
    output wire [31:0]  debug0_wb_rf_wdata*/
    ,
    // Bridge debug outputs for ILA
    output wire         debug_bridge_r1_valid  ,
    output wire         debug_bridge_r2_valid  ,
    output wire         debug_bridge_wr_valid  ,
    output wire         debug_bridge_arvalid_r ,
    output wire         debug_bridge_wvalid_r  ,
    output wire [ 3:0]  debug_bridge_r1_id     ,
    output wire [ 7:0]  debug_bridge_r1_addr_hi,
    output wire         debug_bridge_wr_buf_valid,
    output wire         debug_bridge_awvalid_r ,
    output wire         debug_bridge_cache_data_wr,
    output wire         debug_bridge_cache_data_req,
    output wire         debug_bridge_wr_req,
    // DCache debug
    (* DONT_TOUCH = "yes" *) output wire [ 3:0]  dcache_dbg_main_state,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_write_state,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_read_out,
    (* DONT_TOUCH = "yes" *) output wire [ 3:0]  dcache_dbg_cacop_mode_r,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_addr_ok,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_data_ok,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_cacop_valid_in,
    (* DONT_TOUCH = "yes" *) output wire         dcache_dbg_cache_hit,
    // Bug13 investigation: pipeline store signal
    (* DONT_TOUCH = "yes" *) output wire         dbg_cpu_data_wr,
    (* DONT_TOUCH = "yes" *) output wire         dbg_cpu_data_req,
    (* DONT_TOUCH = "yes" *) output wire         dbg_data_mem_type,
    output wire                                  dbg_has_int,
    // Hardware interrupt inputs
    input  wire [ 7:0] intrpt
    );
//assign debug0_wb_pc = debug_wb_pc;
//assign debug0_wb_rf_we = debug_wb_rf_we;
//assign debug0_wb_rf_wnum = debug_wb_rf_wnum;
//assign debug0_wb_rf_wdata = debug_wb_rf_wdata;


wire cpu_clk;
wire cpu_resetn;
assign cpu_clk = aclk;
assign cpu_resetn = aresetn;

//inst cache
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
wire[127:0] cache_inst_wr_data;
wire        cache_inst_wr_rdy;
//data cahce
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
wire[127:0] cache_data_wr_data;
wire        cache_data_wr_rdy;

wire        data_sram_addr_ok;
wire        data_sram_data_ok;

wire        axi_bridge_busy;

//cpu�� ��SRAM�ӿ�����
core_cache_wrap core_with_caches(
    .clk              (cpu_clk   ),
    .resetn           (cpu_resetn),  //low active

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
    //AXI
    .axi_bridge_busy  (axi_bridge_busy ),

    //debug interface
    .debug_wb_pc      (debug_wb_pc      ),
    .debug_wb_rf_we   (debug_wb_rf_we   ),
    .debug_wb_rf_wnum (debug_wb_rf_wnum ),
    .debug_wb_rf_wdata(debug_wb_rf_wdata),
    // DCache debug
    .dcache_dbg_main_state    (dcache_dbg_main_state    ),
    .dcache_dbg_write_state   (dcache_dbg_write_state   ),
    .dcache_dbg_read_out      (dcache_dbg_read_out      ),
    .dcache_dbg_cacop_mode_r  (dcache_dbg_cacop_mode_r  ),
    .dcache_dbg_addr_ok       (dcache_dbg_addr_ok       ),
    .dcache_dbg_data_ok       (dcache_dbg_data_ok       ),
    .dcache_dbg_cacop_valid_in(dcache_dbg_cacop_valid_in),
    .dcache_dbg_cache_hit     (dcache_dbg_cache_hit     ),
    // Bug13 investigation probes
    .dbg_cpu_data_wr          (dbg_cpu_data_wr          ),
    .dbg_cpu_data_req         (dbg_cpu_data_req         ),
    .dbg_data_mem_type        (dbg_data_mem_type        ),
    .dbg_has_int              (dbg_has_int              ),
    // Hardware interrupts
    .hw_int                   (intrpt                   )
);
// Compare against the original buffered bridge under the same simulation trace.
sram_axi_bridge_2x1 sram_axi_bridge(
    .aclk       (aclk   ),
    .aresetn    (aresetn),
  // ��SRAM�ӷ���
    // inst cache interface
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
    // data cache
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
    //to CPU
    .data_sram_addr_ok      (data_sram_addr_ok   ),
    .data_sram_data_ok      (data_sram_data_ok   ),
    .busy                   (axi_bridge_busy     ),
    // AXI����:
    //ar
    .arid      (arid    ),
    .araddr    (araddr  ),
    .arlen     (arlen   ),
    .arsize    (arsize  ),
    .arburst   (arburst ),
    .arlock    (arlock  ),
    .arcache   (arcache ),
    .arprot    (arprot  ),
    .arvalid   (arvalid ),
    .arready   (arready ),
    //r
    .rid       (rid     ),
    .rdata     (rdata   ),
    .rresp     (rresp   ),
    .rlast     (rlast   ),
    .rvalid    (rvalid  ),
    .rready    (rready  ),
    //aw
    .awid      (awid    ),
    .awaddr    (awaddr  ),
    .awlen     (awlen   ),
    .awsize    (awsize  ),
    .awburst   (awburst ),
    .awlock    (awlock  ),
    .awcache   (awcache ),
    .awprot    (awprot  ),
    .awvalid   (awvalid ),
    .awready   (awready ),
    //w
    .wid       (wid     ),
    .wdata     (wdata   ),
    .wstrb     (wstrb   ),
    .wlast     (wlast   ),
    .wvalid    (wvalid  ),
    .wready    (wready  ),
    //b
    .bid       (bid     ),
    .bresp     (bresp   ),
    .bvalid    (bvalid  ),
    .bready    (bready  ),
    // Debug
    .debug_r1_valid    (debug_bridge_r1_valid  ),
    .debug_r2_valid    (debug_bridge_r2_valid  ),
    .debug_wr_valid    (debug_bridge_wr_valid  ),
    .debug_arvalid_r   (debug_bridge_arvalid_r ),
    .debug_wvalid_r    (debug_bridge_wvalid_r  ),
    .debug_r1_id       (debug_bridge_r1_id     ),
    .debug_r1_addr_hi  (debug_bridge_r1_addr_hi),
    .debug_wr_buf_valid(debug_bridge_wr_buf_valid),
    .debug_awvalid_r   (debug_bridge_awvalid_r ),
    .debug_cache_data_wr (debug_bridge_cache_data_wr ),
    .debug_cache_data_req(debug_bridge_cache_data_req),
    .debug_wr_req        (debug_bridge_wr_req        )
);
endmodule
