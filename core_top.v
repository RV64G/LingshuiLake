`timescale 1ns / 1ps
// core_top wrapper: adapts mycpu_top interface to chiplab soc_top expectations
module core_top(
    input           aclk,
    input           aresetn,
    input    [ 7:0] intrpt,
    //AXI interface
    //read request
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
    //read back
    input    [ 3:0] rid,
    input    [31:0] rdata,
    input    [ 1:0] rresp,
    input           rlast,
    input           rvalid,
    output          rready,
    //write request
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
    //write data
    output   [ 3:0] wid,
    output   [31:0] wdata,
    output   [ 3:0] wstrb,
    output          wlast,
    output          wvalid,
    input           wready,
    //write back
    input    [ 3:0] bid,
    input    [ 1:0] bresp,
    input           bvalid,
    output          bready,

    // debug/info ports (active in soc_demo sim)
    input           break_point,
    input           infor_flag,
    input    [ 4:0] reg_num,
    output          ws_valid,
    output   [31:0] rf_rdata,

    //debug info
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
    ,
    // Bridge debug outputs for ILA
    output        debug_bridge_r1_valid,
    output        debug_bridge_r2_valid,
    output        debug_bridge_wr_valid,
    output        debug_bridge_arvalid_r,
    output        debug_bridge_wvalid_r,
    output [ 3:0] debug_bridge_r1_id,
    output [ 7:0] debug_bridge_r1_addr_hi,
    output        debug_bridge_wr_buf_valid,
    output        debug_bridge_awvalid_r,
    output        debug_has_int,
    output        debug_wb_ex,
    output [ 6:0] debug_wb_ecode,
    output [31:0] debug_csr_estat,
    output [31:0] debug_csr_era,
    output [31:0] debug_csr_badv,
    // DCache debug
    output [ 3:0] dcache_dbg_main_state,
    output        dcache_dbg_write_state,
    output        dcache_dbg_read_out,
    output [ 3:0] dcache_dbg_cacop_mode_r,
    output        dcache_dbg_addr_ok,
    output        dcache_dbg_data_ok,
    output        dcache_dbg_cacop_valid_in,
    output        dcache_dbg_cache_hit,
    // Bug13 investigation probes
    output        debug_bridge_cache_data_wr,
    output        debug_bridge_cache_data_req,
    output        debug_bridge_wr_req,
    output        dbg_cpu_data_wr,
    output        dbg_cpu_data_req,
    output        dbg_data_mem_type,
    // Focused ILA buses for CACOP/cache-side-effect deadlock diagnosis.
    output [159:0] dbg_ila_pc_bus,
    output [159:0] dbg_ila_addr_bus,
    output [ 95:0] dbg_ila_core_ctrl,
    output [ 95:0] dbg_ila_wrap_ctrl,
    output [ 95:0] dbg_ila_cache_ctrl,
    output [ 95:0] dbg_ila_axi_ctrl,
    output [383:0] dbg_ila_store_bus
);

// debug/info stubs
assign ws_valid = 1'b0;
assign rf_rdata = 32'b0;

// internal debug signals from mycpu_top
wire [31:0] debug_wb_pc;
wire [ 3:0] debug_wb_rf_we;
wire [ 4:0] debug_wb_rf_wnum;
wire [31:0] debug_wb_rf_wdata;

// map to chiplab debug interface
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

wire        dbg_wb_ws_ex   = u_mycpu_top.core_with_caches.cpu_core.ws_ex;
wire [ 6:0] dbg_wb_ecode   = u_mycpu_top.core_with_caches.cpu_core.ecode;
wire [31:0] dbg_csr_crmd   = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h01];
wire [31:0] dbg_csr_prmd   = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h02];
wire [31:0] csr_estat_raw  = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h04];
wire [ 7:0] csr_hw_int_masked = intrpt & 8'h1f;
wire [31:0] csr_estat_combined = {csr_estat_raw[31:10], csr_hw_int_masked, csr_estat_raw[1:0]};
wire [31:0] dbg_csr_estat  = csr_estat_combined;
wire [31:0] dbg_csr_era    = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h05];
wire [31:0] dbg_csr_badv   = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h06];
wire        dbg_cpu_plv3   = dbg_csr_crmd[1:0] == 2'b11;
wire        dbg_cpu_prmd_plv3 = dbg_csr_prmd[1:0] == 2'b11;
wire        dbg_cpu_user_pc = debug_wb_pc[31] == 1'b0;
wire        dbg_cpu_user_wb = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_valid &&
                              dbg_cpu_plv3;
wire        dbg_cpu_user_ex = dbg_wb_ws_ex &&
                              (dbg_cpu_plv3 || dbg_cpu_prmd_plv3 || dbg_cpu_user_pc);
wire        dbg_cpu_user_debug_trig = dbg_cpu_user_ex;

wire dbg_dma_order_aw_hs   = awvalid & awready & (awaddr == 32'h1fd0_1160);
wire dbg_dma_order_w_hs    = wvalid  & wready  & (u_mycpu_top.sram_axi_bridge.awaddr_r == 32'h1fd0_1160);
wire dbg_dma_order_b_hs    = bvalid  & bready  & (u_mycpu_top.sram_axi_bridge.awaddr_r == 32'h1fd0_1160);
wire dbg_nand_status_ar_hs = arvalid & arready & (araddr == 32'h1fe7_8000);
wire dbg_nand_status_r_hs  = rvalid  & rready  & (u_mycpu_top.sram_axi_bridge.araddr_r == 32'h1fe7_8000);

assign debug_wb_ex     = dbg_wb_ws_ex;
assign debug_wb_ecode  = dbg_wb_ecode;
assign debug_csr_estat = dbg_csr_estat;
assign debug_csr_era   = dbg_csr_era;
assign debug_csr_badv  = dbg_csr_badv;

// Focused ILA bus maps.
// pc_bus   [159:128] WB, [127:96] MS, [95:64] ES, [63:32] DS, [31:0] FS.
assign dbg_ila_pc_bus = {
    debug_wb_pc,
    u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_pc,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_pc,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_pc,
    u_mycpu_top.core_with_caches.cpu_core.if_stage.fs_pc
};

// addr_bus [159:128] AXI AR, [127:96] AXI AW, [95:64] bridge AR,
//          [63:32] bridge AW, [31:0] EX data physical address.
assign dbg_ila_addr_bus = {
    araddr,
    awaddr,
    u_mycpu_top.sram_axi_bridge.araddr_r,
    u_mycpu_top.sram_axi_bridge.awaddr_r,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.data_sram_addr_pa
};

// core_ctrl bit map:
//  0 ds_valid, 1 es_valid, 2 es_ready_go, 3 es_allowin,
//  4 es_to_ms_valid, 5 es_cacop_valid_raw, 6 es_cacop_valid_gated,
//  7 es_ibar_flush, 8 es_data_sram_need, 9 es_data_sram_req,
// 10 ms_valid, 11 ms_ready_go, 12 ms_allowin, 13 ms_to_ws_valid,
// 14 ms_bus_reg_valid, 15 ms_sram_req, 16 ms_cacop_valid,
// 17 ms_res_from_mem, 18 cpu_data_addr_ok, 19 cpu_data_data_ok,
// 20 ws_allowin, 21 ws_valid, 22 ws_ex, 23 ertn_flush,
// 24 pre_in_ex, 25 is_md, 30:26 es_cacop_code,
// 35:31 wrap_cacop_code_f, 40:36 wrap_cacop_code_r,
// 45:41 intrpt[4:0], 46 has_int, 53:47 wb_ecode,
// 85:54 AXI wdata probe for DMA-order debugging,
// 95 user-mode/exception trigger, 94 CRMD.PLV3, 93 ertn_flush,
// 92 user-like exception, 91 user-like WB, 90:89 CRMD.PLV,
// 88 CRMD.DA, 87 CRMD.PG, 86 PRMD.PPLV3.
assign dbg_ila_core_ctrl[0]     = u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_valid;
assign dbg_ila_core_ctrl[1]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_valid;
assign dbg_ila_core_ctrl[2]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_ready_go;
assign dbg_ila_core_ctrl[3]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_allowin;
assign dbg_ila_core_ctrl[4]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_to_ms_valid;
assign dbg_ila_core_ctrl[5]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.cacop_valid_f;
assign dbg_ila_core_ctrl[6]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.cacop_valid;
assign dbg_ila_core_ctrl[7]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.ibar_flush;
assign dbg_ila_core_ctrl[8]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.data_sram_need;
assign dbg_ila_core_ctrl[9]     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.data_sram_req;
assign dbg_ila_core_ctrl[10]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_valid;
assign dbg_ila_core_ctrl[11]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_ready_go;
assign dbg_ila_core_ctrl[12]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_allowin;
assign dbg_ila_core_ctrl[13]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_to_ws_valid;
assign dbg_ila_core_ctrl[14]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_bus_reg_valid;
assign dbg_ila_core_ctrl[15]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_sram_req;
assign dbg_ila_core_ctrl[16]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.cacop_valid;
assign dbg_ila_core_ctrl[17]    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_res_from_mem;
assign dbg_ila_core_ctrl[18]    = u_mycpu_top.core_with_caches.cpu_core.data_sram_addr_ok;
assign dbg_ila_core_ctrl[19]    = u_mycpu_top.core_with_caches.cpu_core.data_sram_data_ok;
assign dbg_ila_core_ctrl[20]    = u_mycpu_top.core_with_caches.cpu_core.ws_allowin;
assign dbg_ila_core_ctrl[21]    = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_valid;
assign dbg_ila_core_ctrl[22]    = u_mycpu_top.core_with_caches.cpu_core.ws_ex;
assign dbg_ila_core_ctrl[23]    = u_mycpu_top.core_with_caches.cpu_core.ertn_flush;
assign dbg_ila_core_ctrl[24]    = u_mycpu_top.core_with_caches.cpu_core.exe_stage.pre_in_ex;
assign dbg_ila_core_ctrl[25]    = u_mycpu_top.core_with_caches.cpu_core.exe_stage.is_md;
assign dbg_ila_core_ctrl[30:26] = u_mycpu_top.core_with_caches.cpu_core.exe_stage.cacop_code;
assign dbg_ila_core_ctrl[35:31] = u_mycpu_top.core_with_caches.cacop_code_f;
assign dbg_ila_core_ctrl[40:36] = u_mycpu_top.core_with_caches.cacop_code_r;
assign dbg_ila_core_ctrl[45:41] = intrpt[4:0];
assign dbg_ila_core_ctrl[46]    = debug_has_int;
assign dbg_ila_core_ctrl[53:47] = debug_wb_ecode;
assign dbg_ila_core_ctrl[85:54] = wdata;
assign dbg_ila_core_ctrl[95]    = dbg_cpu_user_debug_trig;
assign dbg_ila_core_ctrl[94]    = dbg_cpu_plv3;
assign dbg_ila_core_ctrl[93]    = u_mycpu_top.core_with_caches.cpu_core.ertn_flush;
assign dbg_ila_core_ctrl[92]    = dbg_cpu_user_ex;
assign dbg_ila_core_ctrl[91]    = dbg_cpu_user_wb;
assign dbg_ila_core_ctrl[90:89] = dbg_csr_crmd[1:0];
assign dbg_ila_core_ctrl[88]    = dbg_csr_crmd[3];
assign dbg_ila_core_ctrl[87]    = dbg_csr_crmd[4];
assign dbg_ila_core_ctrl[86]    = dbg_cpu_prmd_plv3;

// Linux NAND DMA hang probe.
// The failing sequence is ld.w/ori/st.w at the Linux DMA order register
// setup path.  This bus keeps the whole store-data path together so a single
// ILA probe can show whether a zero is born in ID forwarding, EX store data, or
// the SRAM-to-AXI bridge.
//
// Bit map:
// [383]    recommended trigger: DMA order AW/W/B, NAND status read, or busy-stuck
// [382:352] flags listed below
// [351:320] DS PC
// [319:288] DS instruction
// [287:256] DS rkd_value, final store-data source after rd/rk select
// [255:224] DS rd_raw_value, store-data forwarding mux before rd/rk select
// [223:192] DS rf_rdata2, raw register-file read port 2
// [191:160] EX PC
// [159:128] EX es_rkd_value, store data latched into EX
// [127: 96] EX data_sram_wdata, data sent toward cache/bridge
// [ 95: 64] EX data_sram_addr
// [ 63: 32] AXI AWADDR
// [ 31:  0] AXI WDATA
wire [30:0] dbg_store_flags = {
    dbg_nand_status_r_hs & rdata[31], // [382] NAND status reports busy
    dbg_nand_status_r_hs, // [381] NAND status read data handshake
    dbg_dma_order_b_hs,   // [380] DMA order write response
    dbg_dma_order_w_hs,   // [379] DMA order write data handshake
    dbg_dma_order_aw_hs,  // [378] DMA order write address handshake
    u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_valid,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_ready_go,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.load_stall,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.inst_st_w,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.mem_we,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.src_reg_is_rd,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rd_need_es,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rd_need_ms,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rd_need_ws,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rj_need_es,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rj_need_ms,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rj_need_ws,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_valid,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_ready_go,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_allowin,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_mem_we_f,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_mem_we,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.data_sram_req,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.data_sram_wr,
    u_mycpu_top.core_with_caches.cpu_core.data_sram_addr_ok,
    u_mycpu_top.core_with_caches.cpu_core.data_sram_data_ok,
    wvalid,
    wready,
    awvalid,
    awready,
    bvalid
};

assign dbg_ila_store_bus = {
    dbg_store_flags[30] | dbg_store_flags[29] |
    dbg_dma_order_aw_hs | dbg_dma_order_w_hs | dbg_dma_order_b_hs |
    dbg_nand_status_r_hs,
    dbg_store_flags,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_pc,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_inst,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rkd_value,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rd_raw_value,
    u_mycpu_top.core_with_caches.cpu_core.id_stage.rf_rdata2,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_pc,
    u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_rkd_value,
    u_mycpu_top.core_with_caches.cpu_core.data_sram_wdata,
    u_mycpu_top.core_with_caches.cpu_core.data_sram_addr,
    awaddr,
    wdata
};

// wrap_ctrl bit map:
//  0 cpu_data_req, 1 cpu_data_wr, 2 cpu_data_addr_ok, 3 cpu_data_data_ok,
//  4 data_mem_type_f, 5 data_mem_type, 7:6 data_mem_type_r,
//  8 data_mem_type_resp, 9 cacop_valid_f, 10 cacop_valid_r, 11 cacop_valid,
// 12 icache_cacop, 13 dcache_cacop, 14 icache_cacop_r, 15 dcache_cacop_r,
// 16 cache_inst_req, 17 cache_inst_rd_rdy, 18 cache_inst_ret_valid,
// 19 cache_inst_ret_last, 20 cache_data_req, 21 cache_data_wr,
// 22 cache_data_rd_rdy, 23 cache_data_ret_valid, 24 cache_data_ret_last,
// 25 cache_data_wr_rdy, 26 bridge_data_addr_ok, 27 bridge_data_data_ok,
// 31:28 cache_data_wr_wstrb, 34:32 cache_data_rd_size,
// 42:35 cache_data_rd_len, 50:43 cache_data_wr_len,
// 51 unsupported_cacop, 52 unsupported_cacop_r,
// 84:53 bridge/cache data return, 85 data_mem_type_resp,
// 87:86 latched CPU data addr[1:0], 89:88 latched CPU data size.
assign dbg_ila_wrap_ctrl[0]     = u_mycpu_top.core_with_caches.cpu_data_req;
assign dbg_ila_wrap_ctrl[1]     = u_mycpu_top.core_with_caches.cpu_data_wr;
assign dbg_ila_wrap_ctrl[2]     = u_mycpu_top.core_with_caches.cpu_data_addr_ok;
assign dbg_ila_wrap_ctrl[3]     = u_mycpu_top.core_with_caches.cpu_data_data_ok;
assign dbg_ila_wrap_ctrl[4]     = u_mycpu_top.core_with_caches.data_mem_type_f;
assign dbg_ila_wrap_ctrl[5]     = u_mycpu_top.core_with_caches.data_mem_type;
assign dbg_ila_wrap_ctrl[7:6]   = u_mycpu_top.core_with_caches.data_mem_type_r;
assign dbg_ila_wrap_ctrl[8]     = u_mycpu_top.core_with_caches.data_mem_type_resp;
assign dbg_ila_wrap_ctrl[9]     = u_mycpu_top.core_with_caches.cacop_valid_f;
assign dbg_ila_wrap_ctrl[10]    = u_mycpu_top.core_with_caches.cacop_valid_r;
assign dbg_ila_wrap_ctrl[11]    = u_mycpu_top.core_with_caches.cacop_valid;
assign dbg_ila_wrap_ctrl[12]    = u_mycpu_top.core_with_caches.icache_cacop;
assign dbg_ila_wrap_ctrl[13]    = u_mycpu_top.core_with_caches.dcache_cacop;
assign dbg_ila_wrap_ctrl[14]    = u_mycpu_top.core_with_caches.icache_cacop_r;
assign dbg_ila_wrap_ctrl[15]    = u_mycpu_top.core_with_caches.dcache_cacop_r;
assign dbg_ila_wrap_ctrl[16]    = u_mycpu_top.cache_inst_req;
assign dbg_ila_wrap_ctrl[17]    = u_mycpu_top.cache_inst_rd_rdy;
assign dbg_ila_wrap_ctrl[18]    = u_mycpu_top.cache_inst_ret_valid;
assign dbg_ila_wrap_ctrl[19]    = u_mycpu_top.cache_inst_ret_last;
assign dbg_ila_wrap_ctrl[20]    = u_mycpu_top.cache_data_req;
assign dbg_ila_wrap_ctrl[21]    = u_mycpu_top.cache_data_wr;
assign dbg_ila_wrap_ctrl[22]    = u_mycpu_top.cache_data_rd_rdy;
assign dbg_ila_wrap_ctrl[23]    = u_mycpu_top.cache_data_ret_valid;
assign dbg_ila_wrap_ctrl[24]    = u_mycpu_top.cache_data_ret_last;
assign dbg_ila_wrap_ctrl[25]    = u_mycpu_top.cache_data_wr_rdy;
assign dbg_ila_wrap_ctrl[26]    = u_mycpu_top.data_sram_addr_ok;
assign dbg_ila_wrap_ctrl[27]    = u_mycpu_top.data_sram_data_ok;
assign dbg_ila_wrap_ctrl[31:28] = u_mycpu_top.cache_data_wr_wstrb;
assign dbg_ila_wrap_ctrl[34:32] = u_mycpu_top.cache_data_rd_size;
assign dbg_ila_wrap_ctrl[42:35] = u_mycpu_top.cache_data_rd_len;
assign dbg_ila_wrap_ctrl[50:43] = u_mycpu_top.cache_data_wr_len;
assign dbg_ila_wrap_ctrl[51]    = u_mycpu_top.core_with_caches.unsupported_cacop;
assign dbg_ila_wrap_ctrl[52]    = u_mycpu_top.core_with_caches.unsupported_cacop_r;
assign dbg_ila_wrap_ctrl[84:53] = u_mycpu_top.cache_data_ret_data;
assign dbg_ila_wrap_ctrl[85]    = u_mycpu_top.core_with_caches.data_mem_type_resp;
assign dbg_ila_wrap_ctrl[87:86] = u_mycpu_top.core_with_caches.cpu_data_addr_lo_r;
assign dbg_ila_wrap_ctrl[89:88] = u_mycpu_top.core_with_caches.cpu_data_size_r;
assign dbg_ila_wrap_ctrl[95:90] = 6'b0;

// cache_ctrl bit map:
//  3:0 ic_state, 7:4 dc_state, 11:8 ic_cacop_mode, 15:12 dc_cacop_mode,
// 19:16 ic_refill_we, 23:20 dc_refill_we, 24 ic_read_out, 25 dc_read_out,
// 26 ic_addr_ok, 27 dc_addr_ok, 28 ic_data_ok, 29 dc_data_ok,
// 30 ic_data_ok_f, 31 dc_data_ok_f, 32 ic_data_ok_r, 33 dc_data_ok_r,
// 34 ic_hit, 35 dc_hit, 36 ic_wr_req, 37 dc_wr_req,
// 38 ic_rd_req, 39 dc_rd_req, 40 ic_cacop_stall, 41 dc_cacop_stall,
// 42 ic_reset_flush_pending, 43 dc_reset_flush_pending,
// 52:44 ic_ibar_flush_cnt, 61:53 dc_ibar_flush_cnt,
// 93:62 raw AXI rdata, 95:94 unused.
assign dbg_ila_cache_ctrl[3:0]   = u_mycpu_top.core_with_caches.icache.main_state;
assign dbg_ila_cache_ctrl[7:4]   = u_mycpu_top.core_with_caches.dcache.main_state;
assign dbg_ila_cache_ctrl[11:8]  = u_mycpu_top.core_with_caches.icache.cacop_mode_r;
assign dbg_ila_cache_ctrl[15:12] = u_mycpu_top.core_with_caches.dcache.cacop_mode_r;
assign dbg_ila_cache_ctrl[19:16] = u_mycpu_top.core_with_caches.icache.refill_bank_we;
assign dbg_ila_cache_ctrl[23:20] = u_mycpu_top.core_with_caches.dcache.refill_bank_we;
assign dbg_ila_cache_ctrl[24]    = u_mycpu_top.core_with_caches.icache.read_out;
assign dbg_ila_cache_ctrl[25]    = u_mycpu_top.core_with_caches.dcache.read_out;
assign dbg_ila_cache_ctrl[26]    = u_mycpu_top.core_with_caches.icache.addr_ok;
assign dbg_ila_cache_ctrl[27]    = u_mycpu_top.core_with_caches.dcache.addr_ok;
assign dbg_ila_cache_ctrl[28]    = u_mycpu_top.core_with_caches.icache.data_ok;
assign dbg_ila_cache_ctrl[29]    = u_mycpu_top.core_with_caches.dcache.data_ok;
assign dbg_ila_cache_ctrl[30]    = u_mycpu_top.core_with_caches.icache.data_ok_f;
assign dbg_ila_cache_ctrl[31]    = u_mycpu_top.core_with_caches.dcache.data_ok_f;
assign dbg_ila_cache_ctrl[32]    = u_mycpu_top.core_with_caches.icache.data_ok_r;
assign dbg_ila_cache_ctrl[33]    = u_mycpu_top.core_with_caches.dcache.data_ok_r;
assign dbg_ila_cache_ctrl[34]    = u_mycpu_top.core_with_caches.icache.cache_hit;
assign dbg_ila_cache_ctrl[35]    = u_mycpu_top.core_with_caches.dcache.cache_hit;
assign dbg_ila_cache_ctrl[36]    = u_mycpu_top.core_with_caches.icache.wr_req;
assign dbg_ila_cache_ctrl[37]    = u_mycpu_top.core_with_caches.dcache.wr_req;
assign dbg_ila_cache_ctrl[38]    = u_mycpu_top.core_with_caches.icache.rd_req;
assign dbg_ila_cache_ctrl[39]    = u_mycpu_top.core_with_caches.dcache.rd_req;
assign dbg_ila_cache_ctrl[40]    = u_mycpu_top.core_with_caches.icache.cacop_stall;
assign dbg_ila_cache_ctrl[41]    = u_mycpu_top.core_with_caches.dcache.cacop_stall;
assign dbg_ila_cache_ctrl[42]    = u_mycpu_top.core_with_caches.icache.reset_flush_pending;
assign dbg_ila_cache_ctrl[43]    = u_mycpu_top.core_with_caches.dcache.reset_flush_pending;
assign dbg_ila_cache_ctrl[52:44] = u_mycpu_top.core_with_caches.icache.ibar_flush_cnt;
assign dbg_ila_cache_ctrl[61:53] = u_mycpu_top.core_with_caches.dcache.ibar_flush_cnt;
assign dbg_ila_cache_ctrl[93:62] = rdata;
assign dbg_ila_cache_ctrl[95:94] = 2'b0;

// axi_ctrl bit map:
//  0 arvalid, 1 arready, 2 rvalid, 3 rready, 4 rlast,
//  5 awvalid, 6 awready, 7 wvalid, 8 wready, 9 wlast,
// 10 bvalid, 11 bready, 12 r1_valid, 13 r2_valid, 14 wr_valid,
// 15 wr_buffer_valid, 16 bridge_arvalid, 17 bridge_rready,
// 18 bridge_awvalid, 19 bridge_wvalid, 20 bridge_bready,
// 21 r_req, 22 r_req_d, 23 r_req_i, 24 wr_req, 25 wr_req_d, 26 wr_req_i,
// 30:27 arid, 34:31 rid, 38:35 bid, 42:39 r1_id, 46:43 r2_id,
// 54:47 arlen_r, 62:55 awlen_r, 65:63 arsize, 68:66 awsize, 72:69 wstrb,
// 73 dma_order_aw_hs, 74 dma_order_w_hs, 75 dma_order_b_hs,
// 76 nand_status_ar_hs, 77 nand_status_r_hs.
assign dbg_ila_axi_ctrl[0]     = arvalid;
assign dbg_ila_axi_ctrl[1]     = arready;
assign dbg_ila_axi_ctrl[2]     = rvalid;
assign dbg_ila_axi_ctrl[3]     = rready;
assign dbg_ila_axi_ctrl[4]     = rlast;
assign dbg_ila_axi_ctrl[5]     = awvalid;
assign dbg_ila_axi_ctrl[6]     = awready;
assign dbg_ila_axi_ctrl[7]     = wvalid;
assign dbg_ila_axi_ctrl[8]     = wready;
assign dbg_ila_axi_ctrl[9]     = wlast;
assign dbg_ila_axi_ctrl[10]    = bvalid;
assign dbg_ila_axi_ctrl[11]    = bready;
assign dbg_ila_axi_ctrl[12]    = u_mycpu_top.sram_axi_bridge.r1_valid;
assign dbg_ila_axi_ctrl[13]    = u_mycpu_top.sram_axi_bridge.r2_valid;
assign dbg_ila_axi_ctrl[14]    = u_mycpu_top.sram_axi_bridge.wr_valid;
assign dbg_ila_axi_ctrl[15]    = u_mycpu_top.sram_axi_bridge.wr_buffer_valid;
assign dbg_ila_axi_ctrl[16]    = u_mycpu_top.sram_axi_bridge.arvalid_r;
assign dbg_ila_axi_ctrl[17]    = u_mycpu_top.sram_axi_bridge.rready_r;
assign dbg_ila_axi_ctrl[18]    = u_mycpu_top.sram_axi_bridge.awvalid_r;
assign dbg_ila_axi_ctrl[19]    = u_mycpu_top.sram_axi_bridge.wvalid_r;
assign dbg_ila_axi_ctrl[20]    = u_mycpu_top.sram_axi_bridge.bready_r;
assign dbg_ila_axi_ctrl[21]    = u_mycpu_top.sram_axi_bridge.r_req;
assign dbg_ila_axi_ctrl[22]    = u_mycpu_top.sram_axi_bridge.r_req_d;
assign dbg_ila_axi_ctrl[23]    = u_mycpu_top.sram_axi_bridge.r_req_i;
assign dbg_ila_axi_ctrl[24]    = u_mycpu_top.sram_axi_bridge.wr_req;
assign dbg_ila_axi_ctrl[25]    = u_mycpu_top.sram_axi_bridge.wr_req_d;
assign dbg_ila_axi_ctrl[26]    = u_mycpu_top.sram_axi_bridge.wr_req_i;
assign dbg_ila_axi_ctrl[30:27] = arid;
assign dbg_ila_axi_ctrl[34:31] = rid;
assign dbg_ila_axi_ctrl[38:35] = bid;
assign dbg_ila_axi_ctrl[42:39] = u_mycpu_top.sram_axi_bridge.r1_id;
assign dbg_ila_axi_ctrl[46:43] = u_mycpu_top.sram_axi_bridge.r2_id;
assign dbg_ila_axi_ctrl[54:47] = u_mycpu_top.sram_axi_bridge.arlen_r;
assign dbg_ila_axi_ctrl[62:55] = u_mycpu_top.sram_axi_bridge.awlen_r;
assign dbg_ila_axi_ctrl[65:63] = arsize;
assign dbg_ila_axi_ctrl[68:66] = awsize;
assign dbg_ila_axi_ctrl[72:69] = wstrb;
assign dbg_ila_axi_ctrl[73]    = dbg_dma_order_aw_hs;
assign dbg_ila_axi_ctrl[74]    = dbg_dma_order_w_hs;
assign dbg_ila_axi_ctrl[75]    = dbg_dma_order_b_hs;
assign dbg_ila_axi_ctrl[76]    = dbg_nand_status_ar_hs;
assign dbg_ila_axi_ctrl[77]    = dbg_nand_status_r_hs;
assign dbg_ila_axi_ctrl[95:78] = 18'b0;

mycpu_top u_mycpu_top(
    .aclk              (aclk       ),
    .aresetn           (aresetn    ),
    //ar
    .arid              (arid       ),
    .araddr            (araddr     ),
    .arlen             (arlen      ),
    .arsize            (arsize     ),
    .arburst           (arburst    ),
    .arlock            (arlock     ),
    .arcache           (arcache    ),
    .arprot            (arprot     ),
    .arvalid           (arvalid    ),
    .arready           (arready    ),
    //r
    .rid               (rid        ),
    .rdata             (rdata      ),
    .rresp             (rresp      ),
    .rlast             (rlast      ),
    .rvalid            (rvalid     ),
    .rready            (rready     ),
    //aw
    .awid              (awid       ),
    .awaddr            (awaddr     ),
    .awlen             (awlen      ),
    .awsize            (awsize     ),
    .awburst           (awburst    ),
    .awlock            (awlock     ),
    .awcache           (awcache    ),
    .awprot            (awprot     ),
    .awvalid           (awvalid    ),
    .awready           (awready    ),
    //w
    .wid               (wid        ),
    .wdata             (wdata      ),
    .wstrb             (wstrb      ),
    .wlast             (wlast      ),
    .wvalid            (wvalid     ),
    .wready            (wready     ),
    //b
    .bid               (bid        ),
    .bresp             (bresp      ),
    .bvalid            (bvalid     ),
    .bready            (bready     ),
    //debug
    .debug_wb_pc       (debug_wb_pc      ),
    .debug_wb_rf_we    (debug_wb_rf_we   ),
    .debug_wb_rf_wnum  (debug_wb_rf_wnum ),
    .debug_wb_rf_wdata (debug_wb_rf_wdata),
    // Bridge debug
    .debug_bridge_r1_valid   (debug_bridge_r1_valid  ),
    .debug_bridge_r2_valid   (debug_bridge_r2_valid  ),
    .debug_bridge_wr_valid   (debug_bridge_wr_valid  ),
    .debug_bridge_arvalid_r  (debug_bridge_arvalid_r ),
    .debug_bridge_wvalid_r   (debug_bridge_wvalid_r  ),
    .debug_bridge_r1_id      (debug_bridge_r1_id     ),
    .debug_bridge_r1_addr_hi (debug_bridge_r1_addr_hi),
    .debug_bridge_wr_buf_valid(debug_bridge_wr_buf_valid),
    .debug_bridge_awvalid_r  (debug_bridge_awvalid_r ),
    .dbg_has_int             (debug_has_int          ),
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
    .debug_bridge_cache_data_wr (debug_bridge_cache_data_wr ),
    .debug_bridge_cache_data_req(debug_bridge_cache_data_req),
    .debug_bridge_wr_req        (debug_bridge_wr_req        ),
    .dbg_cpu_data_wr            (dbg_cpu_data_wr            ),
    .dbg_cpu_data_req           (dbg_cpu_data_req           ),
    .dbg_data_mem_type          (dbg_data_mem_type          ),
    // Hardware interrupts from SoC
    .intrpt                     (intrpt                     )
);

`ifdef VERILATOR
// ===== Delayed Difftest Sampling (Verilator simulation only) =====
// All difftest signals are delayed by 1 cycle so that DPI-C reads at posedge N+1
// see post-NBA values from posedge N (CSR/GPR updates from the committed instruction).
// This follows the same pattern as the serval_cat reference CPU.

// Raw WB stage signals (current cycle)
wire        wb_ws_valid     = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_valid;
wire        wb_ws_ex        = u_mycpu_top.core_with_caches.cpu_core.ws_ex;
wire        wb_ertn_flush   = u_mycpu_top.core_with_caches.cpu_core.ertn_flush;
wire [ 6:0] wb_ecode        = u_mycpu_top.core_with_caches.cpu_core.ecode;
wire [31:0] wb_ws_pc        = u_mycpu_top.core_with_caches.cpu_core.ws_pc;
wire [31:0] wb_estat        = csr_estat_combined;
// Difftest pipeline signals from WB stage
wire        wb_is_cnt_inst  = u_mycpu_top.core_with_caches.cpu_core.ws_is_cnt_inst;
wire        wb_is_csr_rstat = u_mycpu_top.core_with_caches.cpu_core.ws_is_csr_rstat;
wire        wb_is_tlbfill   = u_mycpu_top.core_with_caches.cpu_core.ws_is_tlbfill;
wire [ 4:0] wb_tlbfill_idx  = u_mycpu_top.core_with_caches.cpu_core.ws_tlbfill_index;
// Load event signals from WB stage (for peripheral address sync)
wire        wb_res_from_mem = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_res_from_mem_f;
wire [31:0] wb_data_addr_pa = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_data_addr_pa;
wire [ 7:0] wb_inst_st_en   = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_inst_st_en;
wire [31:0] wb_st_vaddr     = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_st_vaddr;
wire [31:0] wb_st_data      = u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_st_data;
// Only report loads to peripheral addresses (CONFREG 0x1fafxxxx, UART 0x1fe0xxxx)
// RAM loads at 0x1c000000+ must NOT trigger DifftestLoadEvent register sync
wire        wb_is_peripheral_load = wb_res_from_mem &&
                                    (wb_data_addr_pa[28:16] == 13'h1faf ||
                                     wb_data_addr_pa[31:16] == 16'h1fe0 ||
                                     wb_data_addr_pa[28:16] == 13'h1fd0);
// 64-bit stable counter from timer module
wire [63:0] wb_timer_64     = u_mycpu_top.core_with_caches.cpu_core.time_cnt_0.cnt_value;

// Delayed (committed) signals — sampled 1 cycle later
reg         cmt_valid;       // retired instruction commit (no exception)
reg         cmt_ex;          // exception occurred
reg         cmt_ertn;        // ERTN return
reg [31:0]  cmt_pc;
reg         cmt_rf_wen;
reg [ 4:0]  cmt_rf_wnum;
reg [31:0]  cmt_rf_wdata;
reg [ 6:0]  cmt_ecode;
reg [31:0]  cmt_estat;       // ESTAT snapshot for intrNo
reg         cmt_cnt_inst;    // RDCNTVL/RDCNTVH/RDCNTID
reg [63:0]  cmt_timer_64;    // 64-bit stable counter value
reg         cmt_csr_rstat;   // CSRRD/CSRWR/CSRXCHG reading ESTAT
reg [31:0]  cmt_csr_data;    // ESTAT value for sync
reg         cmt_is_tlbfill;  // TLBFILL instruction
reg [ 4:0]  cmt_tlbfill_idx; // TLBFILL random index
reg         cmt_ld_en;       // Load instruction commit
reg [31:0]  cmt_ld_paddr;    // Load physical address
reg [ 7:0]  cmt_st_en;       // Store instruction commit
reg [31:0]  cmt_st_paddr;    // Store physical address
reg [31:0]  cmt_st_vaddr;    // Store virtual address
reg [31:0]  cmt_st_data;     // Store data in active byte lanes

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
        cmt_pc       <= debug_wb_pc;
        cmt_rf_wen   <= wb_ws_valid && (|debug_wb_rf_we) && !wb_ws_ex && !wb_ertn_flush;
        cmt_rf_wnum  <= debug_wb_rf_wnum;
        cmt_rf_wdata <= debug_wb_rf_wdata;
        cmt_ecode    <= wb_ecode;
        cmt_estat    <= wb_estat;
        cmt_cnt_inst <= wb_is_cnt_inst;
        cmt_timer_64 <= wb_is_cnt_inst ? {wb_timer_64[63:32], debug_wb_rf_wdata}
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

reg [3:0] pc_hit_cnt;
reg [31:0] prev_raw_pc;
reg        prev_raw_valid;
always @(posedge aclk) begin
    if (!aresetn) begin
        pc_hit_cnt <= 0;
        prev_raw_pc <= 0;
        prev_raw_valid <= 0;
    end else begin
        prev_raw_pc <= debug_wb_pc;
        prev_raw_valid <= wb_ws_valid;
        // Detect consecutive same-PC WB cycles (any type)
        if (wb_ws_valid && prev_raw_valid && debug_wb_pc == prev_raw_pc) begin
            pc_hit_cnt <= pc_hit_cnt + 1;
            if (pc_hit_cnt < 5) begin
`ifdef VERILATOR_DEBUG_PRINT
                $display("[CONSEC-WB] #%0d pc=%h wsex=%b ertn=%b exf=%b ms2wsv=%b regv=%b",
                         pc_hit_cnt+1, debug_wb_pc, wb_ws_ex, wb_ertn_flush,
                         u_mycpu_top.core_with_caches.cpu_core.wb_stage.ws_ex_f,
                         u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_to_ws_valid,
                         u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_bus_reg_valid);
`endif
            end
        end
    end
end

// === Hardware Duplicate Commit Detector (csrxchg bug diagnosis) ===
// Probe signals from pipeline stages and dcache
wire        dbg_va_cancel     = u_mycpu_top.core_with_caches.cpu_core.exe_stage.va_cancel;
wire        dbg_ms_valid      = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_valid;
wire        dbg_ms_ready_go   = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_ready_go;
wire        dbg_ms_to_ws_v    = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_to_ws_valid;
wire        dbg_ms_bus_reg_v  = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_bus_reg_valid;
wire        dbg_ms_sram_req   = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_sram_req;
wire [31:0] dbg_ms_pc         = u_mycpu_top.core_with_caches.cpu_core.mem_stage.ms_pc;
wire        dbg_es_valid      = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_valid;
wire [31:0] dbg_es_pc         = u_mycpu_top.core_with_caches.cpu_core.exe_stage.es_pc;
wire        dbg_ds_valid      = u_mycpu_top.core_with_caches.cpu_core.id_stage.ds_valid;
wire        dbg_data_ok       = u_mycpu_top.core_with_caches.cpu_core.data_sram_data_ok;
wire        dbg_dcache_dok_f  = u_mycpu_top.core_with_caches.dcache.data_ok_f;
wire        dbg_dcache_dok_r  = u_mycpu_top.core_with_caches.dcache.data_ok_r;
wire [3:0]  dbg_dcache_state  = u_mycpu_top.core_with_caches.dcache.main_state;
wire [3:0]  dbg_dcache_rwe    = u_mycpu_top.core_with_caches.dcache.refill_bank_we;

`ifdef VERILATOR_DEBUG_PRINT
	wire [31:0] dbg_csr_eentry = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h07];
	wire        dbg_core_is_ex = u_mycpu_top.core_with_caches.cpu_core.is_ex;
	wire        dbg_if_valid = u_mycpu_top.core_with_caches.cpu_core.if_stage.fs_valid;
	wire [31:0] dbg_if_pc = u_mycpu_top.core_with_caches.cpu_core.if_stage.fs_pc;
	wire        dbg_if_ex_throw = u_mycpu_top.core_with_caches.cpu_core.if_stage.ex_throw;
	wire        dbg_if_req_pending = u_mycpu_top.core_with_caches.cpu_core.if_stage.inst_req_pending;
	wire        dbg_if_req = u_mycpu_top.core_with_caches.cpu_core.if_stage.inst_sram_req;
	wire        dbg_if_addr_ok = u_mycpu_top.core_with_caches.cpu_core.if_stage.inst_sram_addr_ok;
	wire        dbg_if_data_ok = u_mycpu_top.core_with_caches.cpu_core.if_stage.inst_sram_data_ok;
	wire        dbg_if_data_clean = u_mycpu_top.core_with_caches.cpu_core.if_stage.inst_data_ok_clean;
	wire        dbg_if_to_ds_valid = u_mycpu_top.core_with_caches.cpu_core.if_stage.fs_to_ds_valid;
	wire        dbg_pme_focus_raw_ex = wb_ws_valid && wb_ws_ex && wb_ecode == 7'h04;
	wire        dbg_pme_focus_cmt_ex = cmt_ex && cmt_ecode == 7'h04;
	wire        dbg_pme_focus_raw_r22 = wb_ws_valid && (|debug_wb_rf_we)
	                                 && debug_wb_rf_wnum == 5'd22;
	wire        dbg_pme_focus_cmt_r22 = cmt_valid && cmt_rf_wen
	                                 && cmt_rf_wnum == 5'd22;
	wire        dbg_pme_focus_csr_hit =
	       (dbg_csr_era == 32'h0014b1b8)
	    || (dbg_csr_badv == 32'h007ab5e4);
	wire        dbg_pme_focus_pc_hit =
	       (dbg_pme_focus_raw_ex && debug_wb_pc == 32'h0014b1b8)
	    || (dbg_pme_focus_cmt_ex && cmt_pc == 32'h0014b1b8)
	    || (dbg_pme_focus_csr_hit
	        && (debug_wb_pc == 32'h0014b13c
	         || debug_wb_pc == 32'h0014b140
	         || debug_wb_pc == 32'h0014b1b8
	         || debug_wb_pc == 32'ha0214000
	         || cmt_pc      == 32'h0014b13c
	         || cmt_pc      == 32'h0014b140
	         || cmt_pc      == 32'h0014b1b8
	         || cmt_pc      == 32'ha0214000))
	    || ((dbg_pme_focus_raw_r22 || dbg_pme_focus_cmt_r22) && dbg_pme_focus_csr_hit);

reg [6:0] pme_focus_ctr;
reg       pme_focus_pc_hit_d;
reg       pme_focus_csr_hit_d;
reg [3:0] pme_focus_events;
wire      dbg_pme_focus_start =
          ((dbg_pme_focus_pc_hit  && !pme_focus_pc_hit_d)
        || (dbg_pme_focus_csr_hit && !pme_focus_csr_hit_d))
	       && pme_focus_events < 4'd12;
always @(posedge aclk) begin
    if (!aresetn) begin
        pme_focus_ctr    <= 7'd0;
        pme_focus_pc_hit_d  <= 1'b0;
        pme_focus_csr_hit_d <= 1'b0;
        pme_focus_events <= 4'd0;
    end else begin
        pme_focus_pc_hit_d  <= dbg_pme_focus_pc_hit;
        pme_focus_csr_hit_d <= dbg_pme_focus_csr_hit;
        if (dbg_pme_focus_start) begin
            pme_focus_ctr    <= 7'd64;
            pme_focus_events <= pme_focus_events + 1'b1;
        end else if (pme_focus_ctr != 7'd0) begin
            pme_focus_ctr <= pme_focus_ctr - 1'b1;
        end
    end

    if (aresetn && (dbg_pme_focus_start || pme_focus_ctr != 7'd0)) begin
        if (dbg_pme_focus_start) begin
            $display("[PME-FOCUS-START] t=%0t event=%0d", $time, pme_focus_events + 1'b1);
        end
	        $display("[PME-FOCUS] t=%0t raw={v=%b pc=%h ex=%b ertn=%b ecode=%02h rf_we=%b rf_w=%02d rf_data=%h} cmt={v=%b ex=%b ertn=%b pc=%h ecode=%02h rf_we=%b rf_w=%02d rf_data=%h} csr={era=%h badv=%h estat=%h eentry=%h} pipe={is_ex=%b ms_v=%b ms_pc=%h ms2ws=%b ms_reg=%b es_v=%b es_pc=%h ds_v=%b} if={v=%b pc=%h exthr=%b pend=%b req=%b ao=%b do=%b clean=%b to_ds=%b}",
	                 $time,
	                 wb_ws_valid, debug_wb_pc, wb_ws_ex, wb_ertn_flush, wb_ecode,
	                 debug_wb_rf_we, debug_wb_rf_wnum, debug_wb_rf_wdata,
	                 cmt_valid, cmt_ex, cmt_ertn, cmt_pc, cmt_ecode,
	                 cmt_rf_wen, cmt_rf_wnum, cmt_rf_wdata,
	                 dbg_csr_era, dbg_csr_badv, csr_estat_combined, dbg_csr_eentry,
	                 dbg_core_is_ex, dbg_ms_valid, dbg_ms_pc, dbg_ms_to_ws_v,
	                 dbg_ms_bus_reg_v, dbg_es_valid, dbg_es_pc, dbg_ds_valid,
	                 dbg_if_valid, dbg_if_pc, dbg_if_ex_throw, dbg_if_req_pending,
	                 dbg_if_req, dbg_if_addr_ok, dbg_if_data_ok, dbg_if_data_clean,
	                 dbg_if_to_ds_valid);
    end
end

reg [31:0] dbg_last_gpr22;
reg        dbg_last_gpr22_valid;
reg [5:0]  dbg_r22_change_count;
wire [31:0] dbg_gpr22 = u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[22];
always @(posedge aclk) begin
    if (!aresetn) begin
        dbg_last_gpr22       <= 32'd0;
        dbg_last_gpr22_valid <= 1'b0;
        dbg_r22_change_count <= 6'd0;
    end else begin
        if (dbg_last_gpr22_valid && dbg_gpr22 != dbg_last_gpr22
            && (dbg_pme_focus_csr_hit || (dbg_last_gpr22 == 32'h007aad7c && dbg_gpr22 == 32'h00000001))
            && dbg_r22_change_count < 6'd16) begin
            $display("[R22-CHANGE] t=%0t old=%h new=%h raw={v=%b pc=%h ex=%b ertn=%b ecode=%02h rf_we=%b rf_w=%02d rf_data=%h} cmt={v=%b ex=%b ertn=%b pc=%h ecode=%02h rf_we=%b rf_w=%02d rf_data=%h} csr={era=%h badv=%h estat=%h}",
                     $time, dbg_last_gpr22, dbg_gpr22,
                     wb_ws_valid, debug_wb_pc, wb_ws_ex, wb_ertn_flush, wb_ecode,
                     debug_wb_rf_we, debug_wb_rf_wnum, debug_wb_rf_wdata,
                     cmt_valid, cmt_ex, cmt_ertn, cmt_pc, cmt_ecode,
                     cmt_rf_wen, cmt_rf_wnum, cmt_rf_wdata,
                     dbg_csr_era, dbg_csr_badv, csr_estat_combined);
            if (dbg_last_gpr22 == 32'h007aad7c && dbg_gpr22 == 32'h00000001) begin
                $display("[R22-BAD] t=%0t gpr22 changed from expected frame pointer to 1", $time);
            end
            dbg_r22_change_count <= dbg_r22_change_count + 1'b1;
        end
        dbg_last_gpr22       <= dbg_gpr22;
        dbg_last_gpr22_valid <= 1'b1;
    end
end
`endif

// Track last normally-committed PC and detect duplicate commits
reg [31:0] dup_last_pc;
reg        dup_last_valid;
reg [31:0] dup_detect_count;

always @(posedge aclk) begin
    if (!aresetn) begin
        dup_last_pc      <= 32'd0;
        dup_last_valid   <= 1'b0;
        dup_detect_count <= 32'd0;
    end else begin
        if (wb_ws_valid && !wb_ws_ex && !wb_ertn_flush) begin
            if (dup_last_valid && debug_wb_pc == dup_last_pc && dup_detect_count < 20) begin
                dup_detect_count <= dup_detect_count + 1;
`ifdef VERILATOR_DEBUG_PRINT
                $display("[HW-DUP] t=%0t pc=%h #%0d", $time, debug_wb_pc, dup_detect_count + 1);
                $display("[HW-DUP]   MEM: v=%b rg=%b m2ws=%b regv=%b sram=%b pc=%h",
                    dbg_ms_valid, dbg_ms_ready_go, dbg_ms_to_ws_v,
                    dbg_ms_bus_reg_v, dbg_ms_sram_req, dbg_ms_pc);
                $display("[HW-DUP]   EXE: v=%b va_cancel=%b pc=%h", dbg_es_valid, dbg_va_cancel, dbg_es_pc);
                $display("[HW-DUP]   DCACHE: dok=%b dok_f=%b dok_r=%b state=%h rwe=%b",
                    dbg_data_ok, dbg_dcache_dok_f, dbg_dcache_dok_r,
                    dbg_dcache_state, dbg_dcache_rwe);
`endif
            end
            dup_last_pc    <= debug_wb_pc;
            dup_last_valid <= 1'b1;
        end else if (wb_ws_ex || wb_ertn_flush) begin
            dup_last_valid <= 1'b0;
        end
    end
end

// va_cancel context logger — log WB commits around va_cancel events
reg [4:0] va_log_ctr;
reg [31:0] va_event_count;

always @(posedge aclk) begin
    if (!aresetn) begin
        va_log_ctr     <= 5'd0;
        va_event_count <= 32'd0;
    end else begin
        if (dbg_va_cancel && va_log_ctr == 0 && va_event_count < 50) begin
            va_log_ctr     <= 5'd20;
            va_event_count <= va_event_count + 1;
`ifdef VERILATOR_DEBUG_PRINT
            $display("[VA-START] t=%0t #%0d es_pc=%h", $time, va_event_count + 1, dbg_es_pc);
`endif
        end else if (va_log_ctr > 0) begin
            va_log_ctr <= va_log_ctr - 1;
`ifdef VERILATOR_DEBUG_PRINT
            $display("[VA-PIPE] t=%0t ctr=%0d wb_v=%b wb_pc=%h ms_v=%b ms_pc=%h es_v=%b dok=%b dok_f=%b dc=%h",
                $time, va_log_ctr,
                wb_ws_valid, debug_wb_pc,
                dbg_ms_valid, dbg_ms_pc,
                dbg_es_valid,
                dbg_data_ok, dbg_dcache_dok_f, dbg_dcache_state);
`endif
        end
    end
end

// DifftestInstrCommit: report committed instructions (delayed 1 cycle)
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

// DifftestExcpEvent: report exceptions (delayed 1 cycle)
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

wire wb_ws_idle_op = u_mycpu_top.core_with_caches.cpu_core.ws_idle_op;
wire wb_ws_csr_we  = u_mycpu_top.core_with_caches.cpu_core.ws_csr_we;
wire [31:0] wb_tcfg_rf = u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0d];

// DifftestTrapEvent: disabled — using END_PC mechanism in difftest.cpp instead
DifftestTrapEvent u_difftest_trap(
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .valid    (1'b0              ),
    .code     (3'd0              ),
    .pc       (64'd0             ),
    .cycleCnt (64'd0             ),
    .instrCnt (64'd0             )
	);

// DifftestStoreEvent: consume NEMU's reference store queue on committed stores.
DifftestStoreEvent u_difftest_store(
    .clock      (aclk              ),
    .coreid     (8'd0              ),
    .index      (8'd0              ),
    .valid      (cmt_st_en         ),
    .storePAddr ({32'd0, cmt_st_paddr}),
    .storeVAddr ({32'd0, cmt_st_vaddr}),
    .storeData  ({32'd0, cmt_st_data })
);

// DifftestLoadEvent: report load instructions for peripheral address sync
DifftestLoadEvent u_difftest_load(
    .clock    (aclk              ),
    .coreid   (8'd0              ),
    .index    (8'd0              ),
    .valid    ({7'd0, cmt_ld_en} ),
    .paddr    ({32'd0, cmt_ld_paddr}),
    .vaddr    ({32'd0, cmt_ld_paddr})
);

// DifftestCSRRegState: read CSR register file directly.
// Because all difftest events are delayed 1 cycle, by the time the DPI-C fires
// the CSR rf[] values are naturally post-NBA from the previous cycle.
DifftestCSRRegState u_difftest_csr(
    .clock      (aclk),
    .coreid     (8'd0),
    .crmd       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h01]}),
    .prmd       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h02]}),
    .euen       (64'd0),
    .ecfg       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h03]}),
    .estat      ({32'd0, csr_estat_combined}),
    .era        ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h05]}),
    .badv       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h06]}),
    .eentry     ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h07]}),
    .tlbidx     ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0f]}),
    .tlbehi     ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h10]}),
    .tlbelo0    ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h11]}),
    .tlbelo1    ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h12]}),
    .asid       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h13]}),
    .pgdl       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h17]}),
    .pgdh       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h18]}),
    .save0      ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h08]}),
    .save1      ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h09]}),
    .save2      ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0a]}),
    .save3      ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0b]}),
    .tid        ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0c]}),
    .tcfg       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h0d]}),
    .tval       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.time_cnt}),
    .ticlr      (64'd0),
    .llbctl     ({61'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h1a][2], 1'b0, u_mycpu_top.core_with_caches.cpu_core.LLbit}),
    .tlbrentry  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h14]}),
    .dmw0       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h15]}),
    .dmw1       ({32'd0, u_mycpu_top.core_with_caches.cpu_core.u_csr.rf[5'h16]})
);

// DifftestGRegState: read GPR register file directly (post-NBA from previous cycle)
DifftestGRegState u_difftest_greg(
    .clock   (aclk),
    .coreid  (8'd0),
    .gpr_0   (64'd0),
    .gpr_1   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 1]}),
    .gpr_2   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 2]}),
    .gpr_3   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 3]}),
    .gpr_4   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 4]}),
    .gpr_5   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 5]}),
    .gpr_6   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 6]}),
    .gpr_7   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 7]}),
    .gpr_8   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 8]}),
    .gpr_9   ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[ 9]}),
    .gpr_10  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[10]}),
    .gpr_11  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[11]}),
    .gpr_12  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[12]}),
    .gpr_13  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[13]}),
    .gpr_14  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[14]}),
    .gpr_15  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[15]}),
    .gpr_16  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[16]}),
    .gpr_17  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[17]}),
    .gpr_18  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[18]}),
    .gpr_19  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[19]}),
    .gpr_20  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[20]}),
    .gpr_21  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[21]}),
    .gpr_22  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[22]}),
    .gpr_23  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[23]}),
    .gpr_24  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[24]}),
    .gpr_25  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[25]}),
    .gpr_26  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[26]}),
    .gpr_27  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[27]}),
    .gpr_28  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[28]}),
    .gpr_29  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[29]}),
    .gpr_30  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[30]}),
    .gpr_31  ({32'd0, u_mycpu_top.core_with_caches.cpu_core.id_stage.u_regfile.rf[31]})
);
`endif // VERILATOR

endmodule
