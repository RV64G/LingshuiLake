// 参数化L1 Cache：实现两路组相联、回填、早返回、hit-under-miss和写回缓冲。

`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/01/29 20:05:55
// Design Name: 
// Module Name: cache
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
// Key fixes applied (vs exp23-old):
//   A. IS_ICACHE parameter + IBAR flush support: adds ibar_flush input port and
//      IFLUSH FSM state that iterates 256 indices to clear tagv valid bits.
//   B. Combinational loop fix: addr_ok no longer depends on valid; only the
//      state transition to LOOKUP is gated by valid (prevents addr_ok→valid loop).
//   C. Verilator multi-pass eval fixes: merged two always blocks for main_state
//      into one (state transition at block end); unconditional data_ok_f clearing
//      in refill_bank_we==4'b1000 case; removed premature way_*_data clearing in
//      IDLE to prevent REFILL data from being erased in same eval cycle.
//   D. Bug fix: way0_d now reads crt_d0_out (was incorrectly using crt_d1_out).
//   E. First AXI beat in REPLACE: handles ret_valid arriving before REPLACE→REFILL.
//   F. Dirty-line helper wires for cleaner writeback address/data computation.
// 
//////////////////////////////////////////////////////////////////////////////////


module cache #(                                                                                     // 定义 cache 模块。
    parameter IS_ICACHE = 0                                                                         // 定义本模块使用的常量或状态编码。
)(
    input  wire         clk,                                                                        // 声明模块端口 clk。
    input  wire         resetn,                                                                     // 声明模块端口 resetn。
    //to CPU
    input  wire         valid,                                                                      // 声明模块端口 valid。
    input  wire         op,                                                                         // 声明模块端口 op。
    input  wire [ 7:0]  index,                                                                      // 声明模块端口 index。
    input  wire [19:0]  tag,                                                                        // 声明模块端口 tag。
    input  wire [ 3:0]  offset,                                                                     // 声明模块端口 offset。
    input  wire [ 3:0]  wstrb,                                                                      // 声明模块端口 wstrb。
    input  wire [31:0]  wdata,                                                                      // 声明模块端口 wdata。
    input  wire [15:0]  request_generation,                                                         // 声明模块端口 request_generation。
    input  wire         request_kill_valid,                                                         // 声明模块端口 request_kill_valid。
    input  wire [15:0]  request_kill_generation,                                                    // 声明模块端口 request_kill_generation。
    input  wire [31:0]  trace_pc,                                                                   // 声明模块端口 trace_pc。
    input  wire [31:0]  trace_vaddr,                                                                // 声明模块端口 trace_vaddr。
    input  wire [15:0]  trace_flush_generation,                                                     // 声明模块端口 trace_flush_generation。
    input  wire [ 1:0]  request_size,                                                               // 声明模块端口 request_size。
    input  wire         request_load_unsigned,                                                      // 声明模块端口 request_load_unsigned。
    input  wire         request_is_llsc,                                                            // 声明模块端口 request_is_llsc。
    output wire         addr_ok,                                                                    // 声明模块端口 addr_ok。
    output wire         data_ok,                                                                    // 声明模块端口 data_ok。
    output wire         cpu_data_ok,                                                                // 声明模块端口 cpu_data_ok。
    output wire         maint_data_ok,                                                              // 声明模块端口 maint_data_ok。
    output wire [31:0]  rdata,                                                                      // 声明模块端口 rdata。
    output wire [31:0]  rdata_next,                                                                 // 声明模块端口 rdata_next。
    output wire         rdata_next_valid,                                                           // 声明模块端口 rdata_next_valid。
    //CACOP
    input  wire         cacop_valid,                                                                // 声明模块端口 cacop_valid。
    input  wire [ 1:0]  cacop_op,                                                                   // 声明模块端口 cacop_op。
    output wire         cacop_stall,                                                                // 声明模块端口 cacop_stall。
    //IBAR full icache invalidation (only used when IS_ICACHE=1)
    input  wire         ibar_flush,                                                                 // 声明模块端口 ibar_flush。

    //to AXI
    output wire         rd_req,                                                                     // 声明模块端口 rd_req。
    output wire [31:0]  rd_addr,                                                                    // 声明模块端口 rd_addr。
    input  wire         rd_rdy,                                                                     // 声明模块端口 rd_rdy。
    input  wire         ret_valid,                                                                  // 声明模块端口 ret_valid。
    input  wire         ret_last,                                                                   // 声明模块端口 ret_last。
    input  wire [31:0]  ret_data,                                                                   // 声明模块端口 ret_data。
    output wire         wr_req,                                                                     // 声明模块端口 wr_req。
    output wire [31:0]  wr_addr,                                                                    // 声明模块端口 wr_addr。
    output wire [ 3:0]  wr_wstrb,                                                                   // 声明模块端口 wr_wstrb。
    output wire[127:0]  wr_data,                                                                    // 声明模块端口 wr_data。
    input  wire         wr_rdy,                                                                     // 声明模块端口 wr_rdy。
    output wire         writeback_pending                                                           // 声明模块端口 writeback_pending。
    );
wire        reset;                                                                                  // 声明内部信号 reset。
assign reset = ~resetn;                                                                             // 组合生成 reset。

reg         addr_ok_r;                                                                              // 声明内部信号 addr_ok_r。
reg         data_ok_r;                                                                              // 声明内部信号 data_ok_r。
reg         data_ok_f;                                                                              // 声明内部信号 data_ok_f。
reg         data_ok_w;                                                                              // 声明内部信号 data_ok_w。
reg         rd_req_r;                                                                               // 声明内部信号 rd_req_r。

assign addr_ok = addr_ok_r;                                                                         // 组合生成 addr_ok。
assign writeback_pending = dcache_writeback_buffer_enabled && eviction_buffer_valid;                // 组合生成 writeback_pending。
// data_ok保留为兼容输出：普通CPU请求完成或cache维护完成都会拉高。
// wrapper内部优先使用下面拆开的cpu_data_ok/maint_data_ok，避免普通load/fetch
// 被迫串进CACOP dirty/INV等维护专用逻辑。
assign data_ok = data_ok_r | data_ok_f | data_ok_w;                                                 // 组合生成 data_ok。

// cache status
parameter [3:0] IDLE    = 4'b0000;                                                                  // 定义本模块使用的常量或状态编码。
parameter [3:0] LOOKUP  = 4'b0001;                                                                  // 定义本模块使用的常量或状态编码。
parameter [3:0] MISS    = 4'b0010;                                                                  // 定义本模块使用的常量或状态编码。
parameter [3:0] REPLACE = 4'b0100;                                                                  // 定义本模块使用的常量或状态编码。
parameter [3:0] WBWAIT  = 4'b0101; // wait for dirty CACOP writeback completion
parameter [3:0] REFILL  = 4'b1000;                                                                  // 定义本模块使用的常量或状态编码。
parameter [3:0] INIT    = 4'b0011; // CACOP-INIT
parameter [3:0] PREINV  = 4'b0111; // CACOP-INV-step1
parameter [3:0] INV     = 4'b1111; // CACOP-INV-step2
parameter [3:0] IFLUSH  = 4'b1011; // IBAR full icache invalidation
parameter       WR_IDLE = 1'b0;                                                                     // 定义本模块使用的常量或状态编码。
parameter       WR_WRT  = 1'b1;                                                                     // 定义本模块使用的常量或状态编码。
wire        way0_hit;                                                                               // 声明内部信号 way0_hit。
wire        way1_hit;                                                                               // 声明内部信号 way1_hit。
wire        cache_hit;                                                                              // 声明内部信号 cache_hit。
wire        lookup_data_ready;                                                                      // 声明内部信号 lookup_data_ready。
wire        lookup_read_data_ok;                                                                    // 声明内部信号 lookup_read_data_ok。
wire        store_hit_ready;                                                                        // 声明内部信号 store_hit_ready。
reg  [ 3:0] main_state;                                                                             // 声明内部信号 main_state。
reg  [ 3:0] main_next_state;                                                                        // 声明内部信号 main_next_state。
reg         write_state;                                                                            // 声明内部信号 write_state。
reg         write_next_state;                                                                       // 声明内部信号 write_next_state。
wire        write_stall;                                                                            // 声明内部信号 write_stall。

wire [ 3:0] cacop_mode_f;                                                                           // 声明内部信号 cacop_mode_f。
reg  [ 3:0] cacop_mode_r;                                                                           // 声明内部信号 cacop_mode_r。
wire        cacop_req_f;                                                                            // 声明内部信号 cacop_req_f。
wire        cacop_write_stall;                                                                      // 声明内部信号 cacop_write_stall。

assign cacop_mode_f = cacop_valid ? ((cacop_op == 2'b00) ? 4'b0001                                  // 组合生成 cacop_mode_f。
                                    :(cacop_op == 2'b01) ? 4'b0010
                                    :(cacop_op == 2'b10) ? 4'b0100
                                      /*2'b11*/          : 4'b0010)
                                  : 4'b0000;
assign cacop_req_f        = |cacop_mode_f;                                                          // 组合生成 cacop_req_f。
assign cacop_write_stall  = cacop_req_f && (write_state == WR_WRT);                                 // 组合生成 cacop_write_stall。
assign cacop_stall  = ~(main_state == IDLE || main_state == INIT || main_state == INV               // 组合生成 cacop_stall。
                        || main_state == IFLUSH);

// IBAR flush counter (iterates through all 256 indices to clear icache)
reg [8:0] ibar_flush_cnt; // 9 bits: counts 0..255, bit[8]=1 means done
wire      ibar_flushing = (main_state == IFLUSH);                                                   // 声明内部信号 ibar_flushing、main_state、IFLUSH。
reg       reset_flush_pending;                                                                      // 声明内部信号 reset_flush_pending。

// CPU input signal
reg         rq_op;                                                                                  // 声明内部信号 rq_op。
reg  [ 7:0] rq_index;                                                                               // 声明内部信号 rq_index。
reg  [19:0] rq_tag;                                                                                 // 声明内部信号 rq_tag。
reg  [ 3:0] rq_offset;                                                                              // 声明内部信号 rq_offset。
reg  [ 3:0] rq_wstrb;                                                                               // 声明内部信号 rq_wstrb。
reg  [31:0] rq_wdata;                                                                               // 声明内部信号 rq_wdata。
reg  [15:0] rq_generation;                                                                          // 声明内部信号 rq_generation。
reg         rq_request_valid;                                                                       // 声明内部信号 rq_request_valid。
reg         rq_request_killed;                                                                      // 声明内部信号 rq_request_killed。
reg         rq_response_alive;                                                                      // 声明内部信号 rq_response_alive。
reg         rq_response_sent;                                                                       // 声明内部信号 rq_response_sent。

// ============================================================================
// 请求身份、MSHR和默认关闭的并发结构
// ============================================================================
// 主MSHR显式保存一条blocking miss。默认构建仍保持旧回填/写回节拍，
// generation、alive和sent只负责精确kill与单次响应。
reg         mshr_valid;                                                                             // 声明内部信号 mshr_valid。
reg  [27:0] mshr_line_addr;                                                                         // 声明内部信号 mshr_line_addr。
reg         mshr_victim_way;                                                                        // 声明内部信号 mshr_victim_way。
reg         mshr_victim_dirty;                                                                      // 声明内部信号 mshr_victim_dirty。
reg         mshr_writeback_done;                                                                    // 声明内部信号 mshr_writeback_done。
reg  [ 3:0] mshr_received_mask;                                                                     // 声明内部信号 mshr_received_mask。
reg [127:0] mshr_refill_data;                                                                       // 声明内部信号 mshr_refill_data。
reg  [ 1:0] mshr_critical_offset;                                                                   // 声明内部信号 mshr_critical_offset。
reg  [15:0] mshr_request_generation;                                                                // 声明内部信号 mshr_request_generation。
reg         mshr_response_alive;                                                                    // 声明内部信号 mshr_response_alive。
reg         mshr_response_sent;                                                                     // 声明内部信号 mshr_response_sent。
reg  [ 2:0] mshr_beat_count;                                                                        // 声明内部信号 mshr_beat_count。
reg         mshr_rlast_seen;                                                                        // 声明内部信号 mshr_rlast_seen。
reg         mshr_install_pending;                                                                   // 声明内部信号 mshr_install_pending。
reg         mshr_request_is_store;                                                                  // 声明内部信号 mshr_request_is_store。
reg         mshr_request_is_llsc;                                                                   // 声明内部信号 mshr_request_is_llsc。
reg         mshr_refill_ar_sent;                                                                    // 声明内部信号 mshr_refill_ar_sent。
reg  [31:0] mshr_critical_data;                                                                     // 声明内部信号 mshr_critical_data。
reg         mshr_critical_data_valid;                                                               // 声明内部信号 mshr_critical_data_valid。
reg  [ 1:0] rq_request_size;                                                                        // 声明内部信号 rq_request_size。
reg         rq_load_unsigned;                                                                       // 声明内部信号 rq_load_unsigned。
reg         rq_request_is_llsc;                                                                     // 声明内部信号 rq_request_is_llsc。

// 一项脏victim buffer取得完整cache line所有权后，demand refill可以优先走读通道；
// 该结构固定用于DCache，ICache实例中的对应状态由IS_ICACHE常量裁掉。
reg         eviction_buffer_valid;                                                                  // 声明内部信号 eviction_buffer_valid。
reg         eviction_buffer_sent;                                                                   // 声明内部信号 eviction_buffer_sent。
reg  [31:0] eviction_buffer_addr;                                                                   // 声明内部信号 eviction_buffer_addr。
reg [127:0] eviction_buffer_data;                                                                   // 声明内部信号 eviction_buffer_data。

`ifdef MYCPU_ENABLE_DCACHE_WRITEBACK_BUFFER
wire dcache_writeback_buffer_enabled = !IS_ICACHE;                                                  // 性能构建为DCache启用脏行写回缓冲。
`else
wire dcache_writeback_buffer_enabled = 1'b0;                                                        // 系统与功能构建关闭写回缓冲。
`endif

reg         hum_probe_valid;                                                                        // 声明内部信号 hum_probe_valid。
reg  [19:0] hum_probe_tag;                                                                          // 声明内部信号 hum_probe_tag。
reg  [ 7:0] hum_probe_index;                                                                        // 声明内部信号 hum_probe_index。
reg  [ 3:0] hum_probe_offset;                                                                       // 声明内部信号 hum_probe_offset。
reg  [15:0] hum_probe_generation;                                                                   // 声明内部信号 hum_probe_generation。
reg  [ 1:0] hum_probe_size;                                                                         // 声明内部信号 hum_probe_size。
reg         hum_probe_load_unsigned;                                                                // 声明内部信号 hum_probe_load_unsigned。
reg         hum_response_pending;                                                                   // 声明内部信号 hum_response_pending。
reg  [31:0] hum_response_data;                                                                      // 声明内部信号 hum_response_data。
reg  [15:0] hum_response_generation;                                                                // 声明内部信号 hum_response_generation。
reg         hum_response_alive;                                                                     // 声明内部信号 hum_response_alive。
reg         hum_response_sent;                                                                      // 声明内部信号 hum_response_sent。

wire dcache_hit_under_miss_enabled = !IS_ICACHE;                                                    // 声明内部信号 dcache_hit_under_miss_enabled、IS_ICACHE。

wire dcache_early_restart_enabled = !IS_ICACHE;                                                     // 声明内部信号 dcache_early_restart_enabled、IS_ICACHE。

wire icache_early_restart_enabled = IS_ICACHE;                                                      // 声明内部信号 icache_early_restart_enabled、IS_ICACHE。

wire cache_early_restart_enabled = dcache_early_restart_enabled                                     // 声明内部信号 cache_early_restart_enabled、dcache_early_restart_enabled。
                                 || icache_early_restart_enabled;

wire hum_probe_candidate;                                                                           // 声明内部信号 hum_probe_candidate。
wire hum_probe_issue;                                                                               // 声明内部信号 hum_probe_issue。
wire hum_hit_accept;                                                                                // 声明内部信号 hum_hit_accept。

// synthesis translate_off
integer cache_trace_fd;                                                                             // 声明内部信号 integer、cache_trace_fd。
reg cache_trace_enabled;                                                                            // 声明内部信号 cache_trace_enabled。
reg [8*256-1:0] cache_trace_path;                                                                   // 声明内部信号 cache_trace_path。
reg [63:0] cache_trace_cycle;                                                                       // 声明内部信号 cache_trace_cycle。
reg [63:0] rq_trace_accept_cycle;                                                                   // 声明内部信号 rq_trace_accept_cycle。
reg [31:0] rq_trace_pc;                                                                             // 声明内部信号 rq_trace_pc。
reg [31:0] rq_trace_vaddr;                                                                          // 声明内部信号 rq_trace_vaddr。
reg [15:0] rq_trace_flush_generation;                                                               // 声明内部信号 rq_trace_flush_generation。
reg rq_trace_hit;                                                                                   // 声明内部信号 rq_trace_hit。
reg rq_trace_way;                                                                                   // 声明内部信号 rq_trace_way。
reg rq_trace_replacement_way;                                                                       // 声明内部信号 rq_trace_replacement_way。
reg rq_trace_dirty_eviction;                                                                        // 声明内部信号 rq_trace_dirty_eviction。
reg [63:0] hum_trace_accept_cycle;                                                                  // 声明内部信号 hum_trace_accept_cycle。
reg [31:0] hum_trace_pc;                                                                            // 声明内部信号 hum_trace_pc。
reg [31:0] hum_trace_vaddr;                                                                         // 声明内部信号 hum_trace_vaddr。
reg [15:0] hum_trace_flush_generation;                                                              // 声明内部信号 hum_trace_flush_generation。
reg hum_trace_way;                                                                                  // 声明内部信号 hum_trace_way。
reg [27:0] cache_trace_previous_line;                                                               // 声明内部信号 cache_trace_previous_line。
reg [7:0] cache_trace_previous_set;                                                                 // 声明内部信号 cache_trace_previous_set。
reg cache_trace_previous_valid;                                                                     // 声明内部信号 cache_trace_previous_valid。
reg [3:0] sim_mshr_previous_received_mask;                                                          // 声明内部信号 sim_mshr_previous_received_mask。
// synthesis translate_on
// RAM为同步读。addr_ok当拍把新请求index送进RAM，下一拍LOOKUP时
// crt_index_r==rq_index表示tag/data输出已经对应当前请求。
assign lookup_data_ready = (main_state == LOOKUP) && (crt_index_r == rq_index);                     // 组合生成 lookup_data_ready。

// cache output data
reg  [19:0] way0_tag;                                                                               // 声明内部信号 way0_tag。
reg  [19:0] way1_tag;                                                                               // 声明内部信号 way1_tag。
reg  [31:0] way0_data;                                                                              // 声明内部信号 way0_data。
reg  [31:0] way1_data;                                                                              // 声明内部信号 way1_data。
reg         way0_d;                                                                                 // 声明内部信号 way0_d。
reg         way1_d;                                                                                 // 声明内部信号 way1_d。
reg         way0_v;                                                                                 // 声明内部信号 way0_v。
reg         way1_v;                                                                                 // 声明内部信号 way1_v。

// write_buffer
reg         wb_way;                                                                                 // 声明内部信号 wb_way。
reg  [ 1:0] wb_bank;                                                                                // 声明内部信号 wb_bank。
reg  [ 7:0] wb_index;                                                                               // 声明内部信号 wb_index。
reg  [ 3:0] wb_wstrb;                                                                               // 声明内部信号 wb_wstrb。
reg  [31:0] wb_wdata;                                                                               // 声明内部信号 wb_wdata。

wire dcache_store_pipeline_enabled = !IS_ICACHE;                                                    // 声明内部信号 dcache_store_pipeline_enabled、IS_ICACHE。

// current data with cache
wire [ 7:0] crt_index;                                                                              // 声明内部信号 crt_index。
reg  [ 7:0] crt_index_r;                                                                            // 声明内部信号 crt_index_r。

localparam integer CACHE_WAYS  = 2;                                                                 // 定义本模块使用的常量或状态编码。
localparam integer CACHE_BANKS = 4;                                                                 // 定义本模块使用的常量或状态编码。
localparam integer TAGV_WIDTH  = 21;                                                                // 定义本模块使用的常量或状态编码。
localparam integer DATA_WIDTH  = 32;                                                                // 定义本模块使用的常量或状态编码。
localparam integer WSTRB_WIDTH = 4;                                                                 // 定义本模块使用的常量或状态编码。

// way/bank规则接线统一收成向量，后面用generate实例化RAM，避免手写8个data bank端口。
wire [CACHE_WAYS*TAGV_WIDTH-1:0]                  crt_tagv_in;                                      // 声明内部信号 crt_tagv_in。
wire [CACHE_WAYS*TAGV_WIDTH-1:0]                  crt_tagv_out;                                     // 声明内部信号 crt_tagv_out。
wire [CACHE_WAYS-1:0]                             crt_tagv_we;                                      // 声明内部信号 crt_tagv_we。
wire [CACHE_WAYS-1:0]                             crt_d_in;                                         // 声明内部信号 crt_d_in。
wire [CACHE_WAYS-1:0]                             crt_d_out;                                        // 声明内部信号 crt_d_out。
wire [CACHE_WAYS-1:0]                             crt_d_we;                                         // 声明内部信号 crt_d_we。
wire [CACHE_WAYS*CACHE_BANKS*DATA_WIDTH-1:0]      crt_data_in;                                      // 声明内部信号 crt_data_in。
wire [CACHE_WAYS*CACHE_BANKS*DATA_WIDTH-1:0]      crt_data_out;                                     // 声明内部信号 crt_data_out。
wire [CACHE_WAYS*CACHE_BANKS*WSTRB_WIDTH-1:0]     crt_data_wstrb;                                   // 声明内部信号 crt_data_wstrb。
wire [CACHE_WAYS*CACHE_BANKS-1:0]                 hit_write_bank_we;                                // 声明内部信号 hit_write_bank_we。
wire [CACHE_WAYS*CACHE_BANKS-1:0]                 refill_bank_we_expand;                            // 声明内部信号 refill_bank_we_expand。

wire [31:0] crt_data0_b0_out;                                                                       // 声明内部信号 crt_data0_b0_out。
wire [31:0] crt_data0_b1_out;                                                                       // 声明内部信号 crt_data0_b1_out。
wire [31:0] crt_data0_b2_out;                                                                       // 声明内部信号 crt_data0_b2_out。
wire [31:0] crt_data0_b3_out;                                                                       // 声明内部信号 crt_data0_b3_out。

wire [31:0] crt_data1_b0_out;                                                                       // 声明内部信号 crt_data1_b0_out。
wire [31:0] crt_data1_b1_out;                                                                       // 声明内部信号 crt_data1_b1_out。
wire [31:0] crt_data1_b2_out;                                                                       // 声明内部信号 crt_data1_b2_out。
wire [31:0] crt_data1_b3_out;                                                                       // 声明内部信号 crt_data1_b3_out。

wire [20:0] crt_tagv0_out;                                                                          // 声明内部信号 crt_tagv0_out。
wire [20:0] crt_tagv1_out;                                                                          // 声明内部信号 crt_tagv1_out。
wire        crt_d0_out;                                                                             // 声明内部信号 crt_d0_out。
wire        crt_d1_out;                                                                             // 声明内部信号 crt_d1_out。

wire        need_write_back;                                                                        // 声明内部信号 need_write_back。
wire        lfsr_en;                                                                                // 声明内部信号 lfsr_en。
wire        random_way;                                                                             // 声明内部信号 random_way。
wire        replace_way;                                                                            // 声明内部信号 replace_way。
reg  [ 3:0] refill_bank_we;                                                                         // 声明内部信号 refill_bank_we。
wire [31:0] refill_wdata_wr;                                                                        // 声明内部信号 refill_wdata_wr。
reg  [31:0] refill_wdata;                                                                           // 声明内部信号 refill_wdata。

reg         init_tagv0_we;                                                                          // 声明内部信号 init_tagv0_we。
reg         init_tagv1_we;                                                                          // 声明内部信号 init_tagv1_we。

// 控制逻辑仍用way0/way1、bank0..3这些语义名读数据；底层RAM接线已经收进向量。
assign crt_tagv0_out     = crt_tagv_out[0*TAGV_WIDTH +: TAGV_WIDTH];                                // 组合生成 crt_tagv0_out。
assign crt_tagv1_out     = crt_tagv_out[1*TAGV_WIDTH +: TAGV_WIDTH];                                // 组合生成 crt_tagv1_out。
assign crt_d0_out        = crt_d_out[0];                                                            // 组合生成 crt_d0_out。
assign crt_d1_out        = crt_d_out[1];                                                            // 组合生成 crt_d1_out。
assign crt_data0_b0_out  = crt_data_out[(0*CACHE_BANKS + 0)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data0_b0_out。
assign crt_data0_b1_out  = crt_data_out[(0*CACHE_BANKS + 1)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data0_b1_out。
assign crt_data0_b2_out  = crt_data_out[(0*CACHE_BANKS + 2)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data0_b2_out。
assign crt_data0_b3_out  = crt_data_out[(0*CACHE_BANKS + 3)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data0_b3_out。
assign crt_data1_b0_out  = crt_data_out[(1*CACHE_BANKS + 0)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data1_b0_out。
assign crt_data1_b1_out  = crt_data_out[(1*CACHE_BANKS + 1)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data1_b1_out。
assign crt_data1_b2_out  = crt_data_out[(1*CACHE_BANKS + 2)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data1_b2_out。
assign crt_data1_b3_out  = crt_data_out[(1*CACHE_BANKS + 3)*DATA_WIDTH +: DATA_WIDTH];              // 组合生成 crt_data1_b3_out。

// hazard: addr_ok must NOT depend on valid (breaks combinational loop);
// write_stall is computed purely from address/op, independent of valid.
assign write_stall = ((main_state == LOOKUP) & rq_op                                                // 组合生成 write_stall。
                     & ~op & (index == rq_index)
                     & (rq_offset[3:2] == offset[3:2]))
                  || ((write_state == WR_WRT)
                     & ~op & (index == wb_index)
                     & (wb_bank[1:0] == offset[3:2]));

// main state machine
// main_state register merged into Block C (sequential FSM block) below
// to avoid Verilator evaluation-order issues between separate always blocks
    // state control
always @(*) begin                                                                                   // 组合计算本段控制与数据。
    main_next_state = main_state;                                                                   // 在当前组合过程设置 main_next_state。
    addr_ok_r       = 1'b0;                                                                         // 在当前组合过程设置 addr_ok_r。
    data_ok_r       = 1'b0;                                                                         // 在当前组合过程设置 data_ok_r。
    init_tagv0_we   = 1'b0;                                                                         // 在当前组合过程设置 init_tagv0_we。
    init_tagv1_we   = 1'b0;                                                                         // 在当前组合过程设置 init_tagv1_we。
    case (main_state)                                                                               // 按 main_state 选择处理路径。
        IDLE:   begin
            if(reset_flush_pending || (ibar_flush & IS_ICACHE))begin                                // 条件成立时执行该分支。
                main_next_state = IFLUSH;                                                           // 在当前组合过程设置 main_next_state。
            end
            else if(cacop_req_f)begin                                                               // 条件成立时执行该分支。
                // 等待上一拍写命中真正落到 data/tag/dirty RAM 后再执行 CACOP。
                // 否则紧跟 store 的 hit-writeback 可能把旧 cache line 写回 DDR。
                if(!cacop_write_stall) begin                                                        // 条件成立时执行该分支。
                    if(cacop_mode_f[0]) begin                                                       // 条件成立时执行该分支。
                        main_next_state = INIT;                                                     // 在当前组合过程设置 main_next_state。
                    end
                    else begin
                        main_next_state = LOOKUP;                                                   // 在当前组合过程设置 main_next_state。
                    end
                    addr_ok_r = 1'b1;                                                               // 在当前组合过程设置 addr_ok_r。
                end
            end
            else if(~write_stall) begin                                                             // 条件成立时执行该分支。
                addr_ok_r       = 1'b1;                                                             // 在当前组合过程设置 addr_ok_r。
                if(valid) begin                                                                     // 条件成立时执行该分支。
                    main_next_state = LOOKUP;                                                       // 在当前组合过程设置 main_next_state。
                end
            end
        end
        LOOKUP: begin
            // RAM输出已对齐后才能判断命中、缺失或CACOP维护动作。
            if(lookup_data_ready && (cacop_mode_r[1] | cacop_mode_r[2])) begin                      // 条件成立时执行该分支。
                main_next_state = PREINV;                                                           // 在当前组合过程设置 main_next_state。
            end
            else if(lookup_miss_detected) begin                                                     // 条件成立时执行该分支。
                if (lookup_miss_can_start)                                                          // 条件成立时执行该分支。
                    main_next_state = MISS;                                                         // 在当前组合过程设置 main_next_state。
                else
                    main_next_state = LOOKUP;                                                       // 在当前组合过程设置 main_next_state。
            end
            // 读命中时可以当拍返回，并在下一个请求有效时直接继续LOOKUP。
            else if(lookup_data_ready & cache_hit                                                   // 条件成立时执行该分支。
                    & (~rq_op | (dcache_store_pipeline_enabled & op))
                    & ~write_stall & ~cacop_valid) begin
                addr_ok_r       = 1'b1;  // ready regardless of valid
                if(valid) begin                                                                     // 条件成立时执行该分支。
                    main_next_state = LOOKUP;  // stay in LOOKUP only if new req arrives
                end else begin
                    main_next_state = IDLE;    // no new request, return to IDLE
                end
            end
            // 写命中或本拍没有后续请求时，本次LOOKUP结束。
            else if(lookup_data_ready) begin                                                        // 条件成立时执行该分支。
                main_next_state = IDLE;                                                             // 在当前组合过程设置 main_next_state。
            end
            // RAM输出还没对齐当前请求，继续等待。
            else begin
                main_next_state = LOOKUP;                                                           // 在当前组合过程设置 main_next_state。
            end
            
            if(lookup_data_ready & cache_hit & ~rq_op & ~(cacop_mode_r[1] | cacop_mode_r[2]))begin  // 条件成立时执行该分支。
                data_ok_r = 1'b1;                                                                   // 在当前组合过程设置 data_ok_r。
            end
        end
        INIT:   begin
            main_next_state = IDLE;                                                                 // 在当前组合过程设置 main_next_state。
            init_tagv0_we = ~rq_offset[0];                                                          // 在当前组合过程设置 init_tagv0_we。
            init_tagv1_we = rq_offset[0];                                                           // 在当前组合过程设置 init_tagv1_we。
            data_ok_r = 1'b1;                                                                       // 在当前组合过程设置 data_ok_r。
        end
        IFLUSH: begin
            // Clear both ways at current counter index
            init_tagv0_we = 1'b1;                                                                   // 在当前组合过程设置 init_tagv0_we。
            init_tagv1_we = 1'b1;                                                                   // 在当前组合过程设置 init_tagv1_we。
            if (ibar_flush_cnt[8]) begin                                                            // 条件成立时执行该分支。
                main_next_state = IDLE;                                                             // 在当前组合过程设置 main_next_state。
            end
        end
        MISS:   begin
            // wr_rdy在bridge里表示写通道完全空闲；需要写回脏行时先等它为1，
            // 下一拍REPLACE再拉wr_req，避免和旧写响应/写缓冲重叠。
            if(dcache_writeback_buffer_enabled || wr_rdy | ~need_write_back) begin                  // 条件成立时执行该分支。
                main_next_state = REPLACE;                                                          // 在当前组合过程设置 main_next_state。
            end
        end
        PREINV: begin
            if (preinv_can_advance) begin                                                           // 条件成立时执行该分支。
                main_next_state = INV;                                                              // 在当前组合过程设置 main_next_state。

                if(cacop_mode_r[1]) begin                                                           // 条件成立时执行该分支。
                    init_tagv0_we = ~rq_offset[0];                                                  // 在当前组合过程设置 init_tagv0_we。
                    init_tagv1_we = rq_offset[0];                                                   // 在当前组合过程设置 init_tagv1_we。
                end
                else begin
                    if(way0_hit) begin                                                              // 条件成立时执行该分支。
                        init_tagv0_we = 1'b1;                                                       // 在当前组合过程设置 init_tagv0_we。
                    end
                    else if(way1_hit) begin                                                         // 条件成立时执行该分支。
                        init_tagv1_we = 1'b1;                                                       // 在当前组合过程设置 init_tagv1_we。
                    end
                end
            end
        end
        REPLACE:begin
            // REPLACE拍真正发出脏行写回请求；rd_req_r在时序块里拉起，下一拍读缺失行。
            // 无writeback buffer时先完成写请求握手，再单独发refill读，避免共享
            // rd_rdy被同拍的ICache事务误认为本次DCache AR已被接收。
            // Bug6 fix: removed "|| ret_valid" — phantom ret_valid from duplicate
            // AXI requests (caused by rd_req_r persisting across REPLACE→REFILL)
            // could trigger premature REFILL without sending a real read request.
            if(replace_read_can_issue && rd_rdy) begin                                              // 条件成立时执行该分支。
                main_next_state  = REFILL;                                                          // 在当前组合过程设置 main_next_state。
            end
        end
        INV:    begin
            // CACOP失效脏行时先发写回请求；wr_rdy为1说明bridge此刻可接收新写。
            if(dcache_writeback_buffer_enabled && inv_needs_wr) begin                               // 条件成立时执行该分支。
                main_next_state = WBWAIT;                                                           // 在当前组合过程设置 main_next_state。
            end
            else if(inv_needs_wr) begin                                                             // 条件成立时执行该分支。
                if(wr_rdy) begin                                                                    // 条件成立时执行该分支。
                    main_next_state = WBWAIT;                                                       // 在当前组合过程设置 main_next_state。
                end
            end
            else begin
                main_next_state = IDLE;                                                             // 在当前组合过程设置 main_next_state。
                data_ok_r       = 1'b1;                                                             // 在当前组合过程设置 data_ok_r。
            end
        end
        WBWAIT: begin
            // 写回发出后bridge会把wr_rdy拉低；再次为1表示B响应已排空，可以向CPU报完成。
            if((dcache_writeback_buffer_enabled && !eviction_buffer_valid)                          // 条件成立时执行该分支。
                || (!dcache_writeback_buffer_enabled && wr_rdy)) begin
                main_next_state = IDLE;                                                             // 在当前组合过程设置 main_next_state。
                data_ok_r       = 1'b1;                                                             // 在当前组合过程设置 data_ok_r。
            end
        end
        REFILL: begin
            // 用refill_bank_we而不是ret_last决定退出，避免Verilator多轮组合求值时
            // 同一时钟沿内提前从REFILL跳回IDLE并清掉data_ok_f。
            if(refill_bank_we == 4'b1000) begin                                                     // 条件成立时执行该分支。
                main_next_state = IDLE;                                                             // 在当前组合过程设置 main_next_state。
            end
            else if(hum_hit_accept) begin                                                           // 条件成立时执行该分支。
                addr_ok_r = 1'b1;                                                                   // 在当前组合过程设置 addr_ok_r。
            end
        end
        default: begin
            // 非法状态自恢复；正常状态枚举不会走到这里。
            main_next_state = IDLE;                                                                 // 在当前组合过程设置 main_next_state。
        end
    endcase
end

// ============================================================================
// 请求、MSHR和回填状态更新
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        main_state <=  IDLE;                                                                        // 时钟沿更新 main_state。
        rq_op     <=  1'b0;                                                                         // 时钟沿更新 rq_op。
        rq_index  <=  8'b0;                                                                         // 时钟沿更新 rq_index。
        rq_tag    <= 20'b0;                                                                         // 时钟沿更新 rq_tag。
        rq_offset <=  4'b0;                                                                         // 时钟沿更新 rq_offset。
        rq_wstrb  <=  4'b0;                                                                         // 时钟沿更新 rq_wstrb。
        rq_wdata  <= 32'b0;                                                                         // 时钟沿更新 rq_wdata。
        rq_generation <= 16'b0;                                                                     // 时钟沿更新 rq_generation。
        rq_request_valid <= 1'b0;                                                                   // 时钟沿更新 rq_request_valid。
        rq_request_killed <= 1'b0;                                                                  // 时钟沿更新 rq_request_killed。
        rq_response_alive <= 1'b0;                                                                  // 时钟沿更新 rq_response_alive。
        rq_response_sent <= 1'b0;                                                                   // 时钟沿更新 rq_response_sent。
        rq_request_size <= 2'b10;                                                                   // 时钟沿更新 rq_request_size。
        rq_load_unsigned <= 1'b0;                                                                   // 时钟沿更新 rq_load_unsigned。
        rq_request_is_llsc <= 1'b0;                                                                 // 时钟沿更新 rq_request_is_llsc。
        eviction_buffer_valid <= 1'b0;                                                              // 时钟沿更新 eviction_buffer_valid。
        eviction_buffer_sent <= 1'b0;                                                               // 时钟沿更新 eviction_buffer_sent。
        hum_probe_valid <= 1'b0;                                                                    // 时钟沿更新 hum_probe_valid。
        hum_probe_tag <= 20'b0;                                                                     // 时钟沿更新 hum_probe_tag。
        hum_probe_index <= 8'b0;                                                                    // 时钟沿更新 hum_probe_index。
        hum_probe_offset <= 4'b0;                                                                   // 时钟沿更新 hum_probe_offset。
        hum_probe_generation <= 16'b0;                                                              // 时钟沿更新 hum_probe_generation。
        hum_probe_size <= 2'b10;                                                                    // 时钟沿更新 hum_probe_size。
        hum_probe_load_unsigned <= 1'b0;                                                            // 时钟沿更新 hum_probe_load_unsigned。
        hum_response_pending <= 1'b0;                                                               // 时钟沿更新 hum_response_pending。
        hum_response_data <= 32'b0;                                                                 // 时钟沿更新 hum_response_data。
        hum_response_generation <= 16'b0;                                                           // 时钟沿更新 hum_response_generation。
        hum_response_alive <= 1'b0;                                                                 // 时钟沿更新 hum_response_alive。
        hum_response_sent <= 1'b0;                                                                  // 时钟沿更新 hum_response_sent。
        mshr_valid <= 1'b0;                                                                         // 时钟沿更新 mshr_valid。
        mshr_line_addr <= 28'b0;                                                                    // 时钟沿更新 mshr_line_addr。
        mshr_victim_way <= 1'b0;                                                                    // 时钟沿更新 mshr_victim_way。
        mshr_victim_dirty <= 1'b0;                                                                  // 时钟沿更新 mshr_victim_dirty。
        mshr_writeback_done <= 1'b0;                                                                // 时钟沿更新 mshr_writeback_done。
        mshr_received_mask <= 4'b0;                                                                 // 时钟沿更新 mshr_received_mask。
        mshr_refill_data <= 128'b0;                                                                 // 时钟沿更新 mshr_refill_data。
        mshr_critical_offset <= 2'b0;                                                               // 时钟沿更新 mshr_critical_offset。
        mshr_request_generation <= 16'b0;                                                           // 时钟沿更新 mshr_request_generation。
        mshr_response_alive <= 1'b0;                                                                // 时钟沿更新 mshr_response_alive。
        mshr_response_sent <= 1'b0;                                                                 // 时钟沿更新 mshr_response_sent。
        mshr_beat_count <= 3'b0;                                                                    // 时钟沿更新 mshr_beat_count。
        mshr_rlast_seen <= 1'b0;                                                                    // 时钟沿更新 mshr_rlast_seen。
        mshr_install_pending <= 1'b0;                                                               // 时钟沿更新 mshr_install_pending。
        mshr_request_is_store <= 1'b0;                                                              // 时钟沿更新 mshr_request_is_store。
        mshr_request_is_llsc <= 1'b0;                                                               // 时钟沿更新 mshr_request_is_llsc。
        mshr_refill_ar_sent <= 1'b0;                                                                // 时钟沿更新 mshr_refill_ar_sent。
        mshr_critical_data <= 32'b0;                                                                // 时钟沿更新 mshr_critical_data。
        mshr_critical_data_valid <= 1'b0;                                                           // 时钟沿更新 mshr_critical_data_valid。
        way0_tag  <= 20'b0;                                                                         // 时钟沿更新 way0_tag。
        way0_v    <=  1'b0;                                                                         // 时钟沿更新 way0_v。
        way0_data <= 32'b0;                                                                         // 时钟沿更新 way0_data。
        way0_d    <=  1'b0;                                                                         // 时钟沿更新 way0_d。
        way1_tag  <= 20'b0;                                                                         // 时钟沿更新 way1_tag。
        way1_v    <=  1'b0;                                                                         // 时钟沿更新 way1_v。
        way1_data <= 32'b0;                                                                         // 时钟沿更新 way1_data。
        way1_d    <=  1'b0;                                                                         // 时钟沿更新 way1_d。
        rd_req_r  <=  1'b0;                                                                         // 时钟沿更新 rd_req_r。
        data_ok_f <=  1'b0;                                                                         // 时钟沿更新 data_ok_f。
        cacop_mode_r <= 4'b0;                                                                       // 时钟沿更新 cacop_mode_r。
        ibar_flush_cnt <= 9'd0;                                                                     // 时钟沿更新 ibar_flush_cnt。
        reset_flush_pending <= 1'b1; // Both I$ and D$ auto-sweep tagv on reset
    end
    else begin
        if (request_kill_match) begin                                                               // 条件成立时执行该分支。
            rq_request_killed <= 1'b1;                                                              // 时钟沿更新 rq_request_killed。
            rq_response_alive <= 1'b0;                                                              // 时钟沿更新 rq_response_alive。
        end
        if (mshr_kill_match)                                                                        // 条件成立时执行该分支。
            mshr_response_alive <= 1'b0;                                                            // 时钟沿更新 mshr_response_alive。
        if (hum_kill_match)                                                                         // 条件成立时执行该分支。
            hum_response_alive <= 1'b0;                                                             // 时钟沿更新 hum_response_alive。
        if (cpu_data_ok_raw && rq_request_valid) begin                                              // 条件成立时执行该分支。
            rq_request_valid <= 1'b0;                                                               // 时钟沿更新 rq_request_valid。
            if (rq_response_alive && !request_kill_match)                                           // 条件成立时执行该分支。
                rq_response_sent <= 1'b1;                                                           // 时钟沿更新 rq_response_sent。
        end
        if (cpu_data_ok_raw && mshr_valid && mshr_response_alive                                    // 条件成立时执行该分支。
            && !mshr_kill_match)
            mshr_response_sent <= 1'b1;                                                             // 时钟沿更新 mshr_response_sent。
        if (hum_response_raw) begin                                                                 // 条件成立时执行该分支。
            hum_response_pending <= 1'b0;                                                           // 时钟沿更新 hum_response_pending。
            if (!hum_kill_match)                                                                    // 条件成立时执行该分支。
                hum_response_sent <= 1'b1;                                                          // 时钟沿更新 hum_response_sent。
        end
        if (hum_probe_issue) begin                                                                  // 条件成立时执行该分支。
            hum_probe_valid <= 1'b1;                                                                // 时钟沿更新 hum_probe_valid。
            hum_probe_tag <= tag;                                                                   // 时钟沿更新 hum_probe_tag。
            hum_probe_index <= index;                                                               // 时钟沿更新 hum_probe_index。
            hum_probe_offset <= offset;                                                             // 时钟沿更新 hum_probe_offset。
            hum_probe_generation <= request_generation;                                             // 时钟沿更新 hum_probe_generation。
            hum_probe_size <= request_size;                                                         // 时钟沿更新 hum_probe_size。
            hum_probe_load_unsigned <= request_load_unsigned;                                       // 时钟沿更新 hum_probe_load_unsigned。
        end
        if (hum_hit_accept) begin                                                                   // 条件成立时执行该分支。
            hum_probe_valid <= 1'b0;                                                                // 时钟沿更新 hum_probe_valid。
            hum_response_pending <= 1'b1;                                                           // 时钟沿更新 hum_response_pending。
            hum_response_data <= hum_hit_data;                                                      // 时钟沿更新 hum_response_data。
            hum_response_generation <= hum_probe_generation;                                        // 时钟沿更新 hum_response_generation。
            hum_response_alive <= 1'b1;                                                             // 时钟沿更新 hum_response_alive。
            hum_response_sent <= 1'b0;                                                              // 时钟沿更新 hum_response_sent。
        end
        // Capture the miss descriptor as soon as the lookup RAM data is
        // available.  Keeping this wide payload off lookup_miss shortens the
        // late tag-compare/valid cone; a hit simply leaves the prewrite unused.
        if (lookup_data_ready) begin                                                                // 条件成立时执行该分支。
            mshr_line_addr <= {rq_tag, rq_index};                                                   // 时钟沿更新 mshr_line_addr。
            mshr_victim_way <= replace_way;                                                         // 时钟沿更新 mshr_victim_way。
            mshr_victim_dirty <= selected_victim_dirty;                                             // 时钟沿更新 mshr_victim_dirty。
            mshr_writeback_done <= dcache_writeback_buffer_enabled                                  // 时钟沿更新 mshr_writeback_done。
                                 || !selected_victim_dirty;
            mshr_critical_offset <= rq_offset[3:2];                                                 // 时钟沿更新 mshr_critical_offset。
            mshr_request_generation <= rq_generation;                                               // 时钟沿更新 mshr_request_generation。
            mshr_response_alive <= rq_response_alive && !request_kill_match;                        // 时钟沿更新 mshr_response_alive。
            mshr_request_is_store <= rq_op;                                                         // 时钟沿更新 mshr_request_is_store。
            mshr_request_is_llsc <= rq_request_is_llsc;                                             // 时钟沿更新 mshr_request_is_llsc。
        end
        // Likewise, prewrite the eviction payload while lookup data is
        // aligned.  validity is still asserted only for a real dirty miss.
        if (lookup_data_ready && dcache_writeback_buffer_enabled                                    // 条件成立时执行该分支。
            && !eviction_buffer_valid) begin
            eviction_buffer_addr <= selected_victim_addr;                                           // 时钟沿更新 eviction_buffer_addr。
            eviction_buffer_data <= selected_victim_data;                                           // 时钟沿更新 eviction_buffer_data。
        end

        if (eviction_buffer_valid && !eviction_buffer_sent && wr_req && wr_rdy)                     // 条件成立时执行该分支。
            eviction_buffer_sent <= 1'b1;                                                           // 时钟沿更新 eviction_buffer_sent。
        else if (eviction_buffer_valid && eviction_buffer_sent && wr_rdy) begin                     // 条件成立时执行该分支。
            eviction_buffer_valid <= 1'b0;                                                          // 时钟沿更新 eviction_buffer_valid。
            eviction_buffer_sent <= 1'b0;                                                           // 时钟沿更新 eviction_buffer_sent。
        end
        if (lookup_miss && dcache_writeback_buffer_enabled                                          // 条件成立时执行该分支。
            && selected_victim_dirty) begin
            eviction_buffer_valid <= 1'b1;                                                          // 时钟沿更新 eviction_buffer_valid。
            eviction_buffer_sent <= 1'b0;                                                           // 时钟沿更新 eviction_buffer_sent。
        end
        if (preinv_buffer_allocate) begin                                                           // 条件成立时执行该分支。
            eviction_buffer_valid <= 1'b1;                                                          // 时钟沿更新 eviction_buffer_valid。
            eviction_buffer_sent <= 1'b0;                                                           // 时钟沿更新 eviction_buffer_sent。
            eviction_buffer_addr <= cacop_wb_addr;                                                  // 时钟沿更新 eviction_buffer_addr。
            eviction_buffer_data <= cacop_wb_data;                                                  // 时钟沿更新 eviction_buffer_data。
        end
        if (lookup_miss) begin                                                                      // 条件成立时执行该分支。
            mshr_valid <= 1'b1;                                                                     // 时钟沿更新 mshr_valid。
            mshr_install_pending <= 1'b1;                                                           // 时钟沿更新 mshr_install_pending。
        end
        if (mshr_valid && !dcache_writeback_buffer_enabled && wr_req && wr_rdy)                     // 条件成立时执行该分支。
            mshr_writeback_done <= 1'b1;                                                            // 时钟沿更新 mshr_writeback_done。
        if (mshr_valid && rd_req && rd_rdy)                                                         // 条件成立时执行该分支。
            mshr_refill_ar_sent <= 1'b1;                                                            // 时钟沿更新 mshr_refill_ar_sent。
        if (mshr_valid && main_state == REFILL && ret_valid                                         // 条件成立时执行该分支。
            && mshr_beat_count < 3'd4) begin
            mshr_received_mask[mshr_beat_count[1:0]] <= 1'b1;                                       // 时钟沿更新 mshr_received_mask[mshr_beat_count[1:0]]。
            mshr_refill_data[mshr_beat_count[1:0]*32 +: 32] <= mshr_refill_beat_data;
            mshr_beat_count <= mshr_beat_count + 3'b1;                                              // 时钟沿更新 mshr_beat_count。
            mshr_rlast_seen <= mshr_rlast_seen | ret_last;                                          // 时钟沿更新 mshr_rlast_seen。
            if (cache_early_restart_enabled && !mshr_request_is_store                               // 条件成立时执行该分支。
                && !mshr_request_is_llsc
                && (mshr_beat_count[1:0] == mshr_critical_offset)) begin
                mshr_critical_data <= mshr_refill_beat_data;                                        // 时钟沿更新 mshr_critical_data。
                mshr_critical_data_valid <= 1'b1;                                                   // 时钟沿更新 mshr_critical_data_valid。
            end
        end
        if (refill_install_fire) begin                                                              // 条件成立时执行该分支。
            mshr_valid <= 1'b0;                                                                     // 时钟沿更新 mshr_valid。
            mshr_install_pending <= 1'b0;                                                           // 时钟沿更新 mshr_install_pending。
            // Clear per-transaction state after the completed line has been
            // consumed, rather than putting these controls on miss detection.
            mshr_received_mask <= 4'b0;                                                             // 时钟沿更新 mshr_received_mask。
            mshr_response_sent <= 1'b0;                                                             // 时钟沿更新 mshr_response_sent。
            mshr_beat_count <= 3'b0;                                                                // 时钟沿更新 mshr_beat_count。
            mshr_rlast_seen <= 1'b0;                                                                // 时钟沿更新 mshr_rlast_seen。
            mshr_refill_ar_sent <= 1'b0;                                                            // 时钟沿更新 mshr_refill_ar_sent。
            mshr_critical_data_valid <= 1'b0;                                                       // 时钟沿更新 mshr_critical_data_valid。
            hum_probe_valid <= 1'b0;                                                                // 时钟沿更新 hum_probe_valid。
        end
        case (main_state)                                                                           // 按 main_state 选择处理路径。
            IDLE:   begin
                data_ok_f <= 1'b0;                                                                  // 时钟沿更新 data_ok_f。
                if(reset_flush_pending || (ibar_flush & IS_ICACHE)) begin                           // 条件成立时执行该分支。
                    ibar_flush_cnt <= 9'd0;                                                         // 时钟沿更新 ibar_flush_cnt。
                end
                rq_op     <= op;                                                                    // 时钟沿更新 rq_op。
                rq_index  <= index;                                                                 // 时钟沿更新 rq_index。
                rq_tag    <= tag;                                                                   // 时钟沿更新 rq_tag。
                rq_offset <= offset;                                                                // 时钟沿更新 rq_offset。
                rq_wstrb  <= wstrb;                                                                 // 时钟沿更新 rq_wstrb。
                rq_wdata  <= wdata;                                                                 // 时钟沿更新 rq_wdata。
                if (valid && addr_ok_r && !cacop_req_f) begin                                       // 条件成立时执行该分支。
                    rq_generation <= request_generation;                                            // 时钟沿更新 rq_generation。
                    rq_request_valid <= 1'b1;                                                       // 时钟沿更新 rq_request_valid。
                    rq_request_killed <= 1'b0;                                                      // 时钟沿更新 rq_request_killed。
                    rq_response_alive <= 1'b1;                                                      // 时钟沿更新 rq_response_alive。
                    rq_response_sent <= 1'b0;                                                       // 时钟沿更新 rq_response_sent。
                    rq_request_size <= request_size;                                                // 时钟沿更新 rq_request_size。
                    rq_load_unsigned <= request_load_unsigned;                                      // 时钟沿更新 rq_load_unsigned。
                    rq_request_is_llsc <= request_is_llsc;                                          // 时钟沿更新 rq_request_is_llsc。
                end
                // NOTE: Do NOT clear way_data/way_v/way_tag/way_d here.
                // Multi-pass evaluation can process REFILL then IDLE
                // in the same clock edge, clearing data set by REFILL
                // before it is consumed. LOOKUP always overwrites these
                // from bank RAM output, so stale values are harmless.
                refill_bank_we <=  4'b0000;                                                         // 时钟沿更新 refill_bank_we。
                refill_wdata   <= 32'h0000;                                                         // 时钟沿更新 refill_wdata。
                cacop_mode_r   <= cacop_mode_f;                                                     // 时钟沿更新 cacop_mode_r。
                // IBAR flush: reset counter when entering IFLUSH
                if (ibar_flush & IS_ICACHE)                                                         // 条件成立时执行该分支。
                    ibar_flush_cnt <= 9'd0;                                                         // 时钟沿更新 ibar_flush_cnt。
            end
            LOOKUP: begin
                if(lookup_data_ready) begin                                                         // 条件成立时执行该分支。
                    way0_tag  <= crt_tagv0_out[19:0];                                               // 时钟沿更新 way0_tag。
                    way0_v    <= crt_tagv0_out[  20];                                               // 时钟沿更新 way0_v。
                    way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out                       // 时钟沿更新 way0_data。
                               : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                               : (rq_offset[3:2] == 2'b10) ? crt_data0_b2_out
                             /*(rq_offset[3:2] == 2'b11)*/ : crt_data0_b3_out;
                    way0_d    <= crt_d0_out;                                                        // 时钟沿更新 way0_d。

                    way1_tag  <= crt_tagv1_out[19:0];                                               // 时钟沿更新 way1_tag。
                    way1_v    <= crt_tagv1_out[  20];                                               // 时钟沿更新 way1_v。
                    way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out                       // 时钟沿更新 way1_data。
                               : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                               : (rq_offset[3:2] == 2'b10) ? crt_data1_b2_out
                             /*(rq_offset[3:2] == 2'b11)*/ : crt_data1_b3_out;
                    way1_d    <= crt_d1_out;                                                        // 时钟沿更新 way1_d。
                end
                // 读命中可连续接收下一请求；写命中只连续接收下一条写请求。
                if(lookup_data_ready & cache_hit & valid && ~write_stall                            // 条件成立时执行该分支。
                   & (~rq_op | (dcache_store_pipeline_enabled & op))
                   & ~(cacop_mode_r[1] | cacop_mode_r[2])) begin
                    rq_op     <= op;                                                                // 时钟沿更新 rq_op。
                    rq_index  <= index;                                                             // 时钟沿更新 rq_index。
                    rq_tag    <= tag;                                                               // 时钟沿更新 rq_tag。
                    rq_offset <= offset;                                                            // 时钟沿更新 rq_offset。
                    rq_wstrb  <= wstrb;                                                             // 时钟沿更新 rq_wstrb。
                    rq_wdata  <= wdata;                                                             // 时钟沿更新 rq_wdata。
                    rq_generation <= request_generation;                                            // 时钟沿更新 rq_generation。
                    rq_request_valid <= 1'b1;                                                       // 时钟沿更新 rq_request_valid。
                    rq_request_killed <= 1'b0;                                                      // 时钟沿更新 rq_request_killed。
                    rq_response_alive <= 1'b1;                                                      // 时钟沿更新 rq_response_alive。
                    rq_response_sent <= 1'b0;                                                       // 时钟沿更新 rq_response_sent。
                    rq_request_size <= request_size;                                                // 时钟沿更新 rq_request_size。
                    rq_load_unsigned <= request_load_unsigned;                                      // 时钟沿更新 rq_load_unsigned。
                    rq_request_is_llsc <= request_is_llsc;                                          // 时钟沿更新 rq_request_is_llsc。
                end
            end
            INIT:   begin
            end
            MISS:   begin
            end
            PREINV: begin
                
            end
            REPLACE:begin
                refill_bank_we <= 4'b0000;                                                          // 时钟沿更新 refill_bank_we。
                rd_req_r       <= 1'b1;                                                             // 时钟沿更新 rd_req_r。
                // Bug6 fix: removed ret_valid early-data handling in REPLACE.
                // Previously, phantom ret_valid from a prior duplicate request
                // would set bank_we=0001 and clear rd_req_r, causing the cache
                // to enter REFILL thinking it already received beat 0, while
                // never sending its own AXI read request → permanent stall.
            end
            INV:    begin
                if(!inv_needs_wr)                                                                   // 条件成立时执行该分支。
                    data_ok_f <= 1'b1;                                                              // 时钟沿更新 data_ok_f。
            end
            WBWAIT: begin
                if((dcache_writeback_buffer_enabled && !eviction_buffer_valid)                      // 条件成立时执行该分支。
                    || (!dcache_writeback_buffer_enabled && wr_rdy))
                    data_ok_f <= 1'b1;                                                              // 时钟沿更新 data_ok_f。
            end
            IFLUSH: begin
                // Use the same sweep for software IBAR and for reset-time cleanup
                // so a soft reset also starts from clean tag/valid state.
                if (ibar_flush_cnt[8]) begin                                                        // 条件成立时执行该分支。
                    ibar_flush_cnt <= 9'd0;                                                         // 时钟沿更新 ibar_flush_cnt。
                    reset_flush_pending <= 1'b0;                                                    // 时钟沿更新 reset_flush_pending。
                end else begin
                    ibar_flush_cnt <= ibar_flush_cnt + 9'd1;                                        // 时钟沿更新 ibar_flush_cnt。
                end
            end
            REFILL: begin
                // Bug6 fix: rd_req_r is cleared when first beat arrives (ret_valid).
                // Duplicate AXI requests are prevented at the bridge level via
                // icache_already_pending / dcache_already_pending guards.
                if(ret_valid) rd_req_r <= 1'b0;                                                     // 条件成立时执行该分支。
                // load
                way0_tag  <= crt_tagv0_out[19:0];                                                   // 时钟沿更新 way0_tag。
                way0_v    <= crt_tagv0_out[  20];                                                   // 时钟沿更新 way0_v。
                way0_d    <= crt_d0_out;                                                            // 时钟沿更新 way0_d。
                
                way1_tag  <= crt_tagv1_out[19:0];                                                   // 时钟沿更新 way1_tag。
                way1_v    <= crt_tagv1_out[  20];                                                   // 时钟沿更新 way1_v。
                way1_d    <= crt_d1_out;                                                            // 时钟沿更新 way1_d。
                // refresh cache & store
                case(refill_bank_we)                                                                // 按 refill_bank_we 选择处理路径。
                    4'b0000: begin
                        if(ret_valid) begin                                                         // 条件成立时执行该分支。
                            refill_bank_we <= 4'b0001;                                              // 时钟沿更新 refill_bank_we。
                            if(rq_op && (rq_offset[3:2] == 2'b00)) begin                            // 条件成立时执行该分支。
                                refill_wdata <= refill_wdata_wr;                                    // 时钟沿更新 refill_wdata。
                            end
                            else begin
                                refill_wdata   <= ret_data;                                         // 时钟沿更新 refill_wdata。
                            end
                        end
                    end
                    4'b0001: begin
                        if(ret_valid) begin                                                         // 条件成立时执行该分支。
                            refill_bank_we <= 4'b0010;                                              // 时钟沿更新 refill_bank_we。
                            if(rq_op && (rq_offset[3:2] == 2'b01)) begin                            // 条件成立时执行该分支。
                                refill_wdata <= refill_wdata_wr;                                    // 时钟沿更新 refill_wdata。
                            end
                            else begin
                                refill_wdata   <= ret_data;                                         // 时钟沿更新 refill_wdata。
                            end
                        end
                    end
                    4'b0010: begin
                        if(ret_valid) begin                                                         // 条件成立时执行该分支。
                            refill_bank_we <= 4'b0100;                                              // 时钟沿更新 refill_bank_we。
                            if(rq_op && (rq_offset[3:2] == 2'b10)) begin                            // 条件成立时执行该分支。
                                refill_wdata <= refill_wdata_wr;                                    // 时钟沿更新 refill_wdata。
                            end
                            else begin
                                refill_wdata   <= ret_data;                                         // 时钟沿更新 refill_wdata。
                            end
                        end
                    end
                    4'b0100: begin
                        if(ret_valid) begin                                                         // 条件成立时执行该分支。
                            refill_bank_we <= 4'b1000;                                              // 时钟沿更新 refill_bank_we。
                            data_ok_f <= 1'b1;                                                      // 时钟沿更新 data_ok_f。
                            if(rq_op && (rq_offset[3:2] == 2'b11)) begin                            // 条件成立时执行该分支。
                                refill_wdata <= refill_wdata_wr;                                    // 时钟沿更新 refill_wdata。
                                
                                way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out           // 时钟沿更新 way0_data。
                                           : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (!mshr_victim_way)       ? refill_wdata_wr
                                                                       : crt_data0_b3_out;
                                way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out           // 时钟沿更新 way1_data。
                                           : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (mshr_victim_way)        ? refill_wdata_wr
                                                                       : crt_data1_b3_out;
                            end
                            else begin
                                refill_wdata   <= ret_data;                                         // 时钟沿更新 refill_wdata。
                                
                                way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out           // 时钟沿更新 way0_data。
                                           : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (!mshr_victim_way)       ? ret_data
                                                                       : crt_data0_b3_out;
                                way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out           // 时钟沿更新 way1_data。
                                           : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (mshr_victim_way)        ? ret_data
                                                                       : crt_data1_b3_out;
                            end
                        end
                    end
                    4'b1000:begin
                            refill_bank_we <=  4'b0000;                                             // 时钟沿更新 refill_bank_we。
                            refill_wdata   <= 32'h0000;                                             // 时钟沿更新 refill_wdata。
                            // Clear data_ok_f before REFILL→IDLE transition to
                            // prevent stale data_ok during Verilator multi-pass
                            // eval. Previously icache-only; now unconditional to
                            // also fix dcache double-commit after csrxchg CRMD.
                            data_ok_f <= 1'b0;                                                      // 时钟沿更新 data_ok_f。
                    end
                    default: begin
                            // refill_bank_we只允许0000/0001/0010/0100/1000；
                            // 非法编码丢弃当前refill进度，避免卡在REFILL。
                            refill_bank_we <= 4'b0000;                                              // 时钟沿更新 refill_bank_we。
                            refill_wdata   <= 32'h0000;                                             // 时钟沿更新 refill_wdata。
                            data_ok_f      <= 1'b0;                                                 // 时钟沿更新 data_ok_f。
                    end
                endcase
            end
            default: begin
                // main_state非法时，组合FSM会把下一状态拉回IDLE。
            end
        endcase
        // State transition at end of block — ensures case() above reads OLD main_state
        main_state <= main_next_state;                                                              // 时钟沿更新 main_state。
    end
end
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        write_state <= WR_IDLE;                                                                     // 时钟沿更新 write_state。
    end
    else begin
        write_state <= write_next_state;                                                            // 时钟沿更新 write_state。
    end
end
    // state control
always @(*) begin                                                                                   // 组合计算本段控制与数据。
    write_next_state = write_state;                                                                 // 在当前组合过程设置 write_next_state。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        data_ok_w = 1'b0;                                                                           // 在当前组合过程设置 data_ok_w。
        write_next_state = WR_IDLE;                                                                 // 在当前组合过程设置 write_next_state。
    end
    else begin
        case(write_state)                                                                           // 按 write_state 选择处理路径。
            WR_IDLE: begin
                data_ok_w = store_hit_ready;                                                        // 在当前组合过程设置 data_ok_w。
                if(store_hit_ready) begin                                                           // 条件成立时执行该分支。
                    write_next_state = WR_WRT;                                                      // 在当前组合过程设置 write_next_state。
                end
            end
            WR_WRT:  begin
                data_ok_w = store_hit_ready;                                                        // 在当前组合过程设置 data_ok_w。
                if(store_hit_ready) begin                                                           // 条件成立时执行该分支。
                    write_next_state = WR_WRT;                                                      // 在当前组合过程设置 write_next_state。
                end
                else begin
                    write_next_state = WR_IDLE;                                                     // 在当前组合过程设置 write_next_state。
                end
            end
        endcase
    end
end
    // operations
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(~reset) begin                                                                                // 条件成立时执行该分支。
        case(write_state)                                                                           // 按 write_state 选择处理路径。
            WR_IDLE: begin
                //data_ok_w <= 1'b0;
                wb_way   <= way1_hit; // 1: way1; 0: way0
                wb_bank  <= rq_offset[3:2];                                                         // 时钟沿更新 wb_bank。
                wb_index <= rq_index;                                                               // 时钟沿更新 wb_index。
                wb_wstrb <= rq_wstrb;                                                               // 时钟沿更新 wb_wstrb。
                wb_wdata <= rq_wdata;                                                               // 时钟沿更新 wb_wdata。
            end
            WR_WRT:  begin
                //data_ok_w <= 1'b1;
                //next WR_WRT reset
                if(store_hit_ready) begin                                                           // 条件成立时执行该分支。
                    wb_way   <= way1_hit; // 1: way1; 0: way0
                    wb_bank  <= rq_offset[3:2];                                                     // 时钟沿更新 wb_bank。
                    wb_index <= rq_index;                                                           // 时钟沿更新 wb_index。
                    wb_wstrb <= rq_wstrb;                                                           // 时钟沿更新 wb_wstrb。
                    wb_wdata <= rq_wdata;                                                           // 时钟沿更新 wb_wdata。
                end
            end
        endcase
    end
end

// lookup命中判断：LOOKUP当拍直接使用RAM同步读出的tag/data，减少命中返回等待；
// 离开LOOKUP后使用保存副本，供MISS/REPLACE/CACOP继续引用被查到的cache行。
wire        use_lookup_ram_out = lookup_data_ready;                                                 // 声明内部信号 use_lookup_ram_out、lookup_data_ready。
wire [19:0] way0_tag_eff  = use_lookup_ram_out ? crt_tagv0_out[19:0] : way0_tag;                    // 声明内部信号 use_lookup_ram_out、crt_tagv0_out、way0_tag。
wire        way0_v_eff    = use_lookup_ram_out ? crt_tagv0_out[  20] : way0_v;                      // 声明内部信号 use_lookup_ram_out、crt_tagv0_out、way0_v。
wire [31:0] way0_data_eff = use_lookup_ram_out ? ((rq_offset[3:2] == 2'b00) ? crt_data0_b0_out      // 声明内部信号 rq_offset、b00、crt_data0_b0_out。
                                                 : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                                 : (rq_offset[3:2] == 2'b10) ? crt_data0_b2_out
                                               /*(rq_offset[3:2] == 2'b11)*/ : crt_data0_b3_out)
                                               : way0_data;
wire [31:0] way0_data_next_eff = use_lookup_ram_out ? ((rq_offset[3:2] == 2'b00) ? crt_data0_b1_out // 声明内部信号 rq_offset、b00、crt_data0_b1_out。
                                                       : (rq_offset[3:2] == 2'b01) ? crt_data0_b2_out
                                                       : (rq_offset[3:2] == 2'b10) ? crt_data0_b3_out
                                                     /*(rq_offset[3:2] == 2'b11)*/ : 32'b0)
                                                     : 32'b0;
wire [19:0] way1_tag_eff  = use_lookup_ram_out ? crt_tagv1_out[19:0] : way1_tag;                    // 声明内部信号 use_lookup_ram_out、crt_tagv1_out、way1_tag。
wire        way1_v_eff    = use_lookup_ram_out ? crt_tagv1_out[  20] : way1_v;                      // 声明内部信号 use_lookup_ram_out、crt_tagv1_out、way1_v。
wire [31:0] way1_data_eff = use_lookup_ram_out ? ((rq_offset[3:2] == 2'b00) ? crt_data1_b0_out      // 声明内部信号 rq_offset、b00、crt_data1_b0_out。
                                                 : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                                 : (rq_offset[3:2] == 2'b10) ? crt_data1_b2_out
                                               /*(rq_offset[3:2] == 2'b11)*/ : crt_data1_b3_out)
                                               : way1_data;
wire [31:0] way1_data_next_eff = use_lookup_ram_out ? ((rq_offset[3:2] == 2'b00) ? crt_data1_b1_out // 声明内部信号 rq_offset、b00、crt_data1_b1_out。
                                                       : (rq_offset[3:2] == 2'b01) ? crt_data1_b2_out
                                                       : (rq_offset[3:2] == 2'b10) ? crt_data1_b3_out
                                                     /*(rq_offset[3:2] == 2'b11)*/ : 32'b0)
                                                     : 32'b0;


assign cache_hit = (way0_hit | way1_hit);                                                           // 组合生成 cache_hit。
assign way0_hit  = way0_v_eff && (way0_tag_eff == rq_tag);                                          // 组合生成 way0_hit。
assign way1_hit  = way1_v_eff && (way1_tag_eff == rq_tag);                                          // 组合生成 way1_hit。
assign store_hit_ready = rq_op & cache_hit & lookup_data_ready;                                     // 组合生成 store_hit_ready。
wire hum_way0_hit = hum_probe_valid && crt_tagv0_out[20]                                            // 声明内部信号 hum_way0_hit、hum_probe_valid、crt_tagv0_out。
                  && (crt_tagv0_out[19:0] == hum_probe_tag);
wire hum_way1_hit = hum_probe_valid && crt_tagv1_out[20]                                            // 声明内部信号 hum_way1_hit、hum_probe_valid、crt_tagv1_out。
                  && (crt_tagv1_out[19:0] == hum_probe_tag);
wire [31:0] hum_way0_data = (hum_probe_offset[3:2] == 2'b00) ? crt_data0_b0_out                     // 声明内部信号 hum_probe_offset、b00、crt_data0_b0_out。
                           : (hum_probe_offset[3:2] == 2'b01) ? crt_data0_b1_out
                           : (hum_probe_offset[3:2] == 2'b10) ? crt_data0_b2_out
                                                             : crt_data0_b3_out;
wire [31:0] hum_way1_data = (hum_probe_offset[3:2] == 2'b00) ? crt_data1_b0_out                     // 声明内部信号 hum_probe_offset、b00、crt_data1_b0_out。
                           : (hum_probe_offset[3:2] == 2'b01) ? crt_data1_b1_out
                           : (hum_probe_offset[3:2] == 2'b10) ? crt_data1_b2_out
                                                             : crt_data1_b3_out;
wire [31:0] hum_hit_data = hum_way1_hit ? hum_way1_data : hum_way0_data;                            // 声明内部信号 hum_way1_hit、hum_way1_data、hum_way0_data。
assign hum_probe_candidate = dcache_hit_under_miss_enabled                                          // 组合生成 hum_probe_candidate。
                           && (main_state == REFILL)
                           && mshr_response_sent
                           && !refill_install_fire
                           && valid && !op && !request_is_llsc
                           && (index != mshr_line_addr[7:0])
                           && !hum_response_pending;
assign hum_probe_issue = hum_probe_candidate && !hum_probe_valid;                                   // 组合生成 hum_probe_issue。
wire hum_request_matches_probe = valid && !op && !request_is_llsc                                   // 声明内部信号 valid、op、request_is_llsc。
                               && (tag == hum_probe_tag)
                               && (index == hum_probe_index)
                               && (offset == hum_probe_offset)
                               && (request_generation == hum_probe_generation)
                               && (request_size == hum_probe_size)
                               && (request_load_unsigned == hum_probe_load_unsigned);
assign hum_hit_accept = hum_probe_candidate && hum_probe_valid                                      // 组合生成 hum_hit_accept。
                      && (crt_index_r == hum_probe_index)
                      && hum_request_matches_probe
                      && (hum_way0_hit || hum_way1_hit);
wire early_restart_response_raw = cache_early_restart_enabled                                       // 声明内部信号 early_restart_response_raw、cache_early_restart_enabled。
                                && mshr_valid
                                && !mshr_request_is_store
                                && !mshr_request_is_llsc
                                && mshr_critical_data_valid
                                && mshr_response_alive
                                && !(request_kill_valid && mshr_valid
                                  && (request_kill_generation
                                      == mshr_request_generation))
                                && !mshr_response_sent;
wire response_way = mshr_valid ? mshr_victim_way : way1_hit;                                        // 声明内部信号 mshr_valid、mshr_victim_way、way1_hit。
wire [31:0] mshr_response_data = mshr_refill_data[mshr_critical_offset*32 +: 32];                   // 声明内部信号 mshr_response_data、mshr_refill_data。
assign rdata = hum_response_raw          ? hum_response_data                                        // 组合生成 rdata。
             : early_restart_response_raw ? mshr_critical_data
             : (refill_response_raw && mshr_valid) ? mshr_response_data
             : response_way               ? way1_data_eff
                                          : way0_data_eff;
assign rdata_next = way1_hit ? way1_data_next_eff : way0_data_next_eff;                             // 组合生成 rdata_next。
assign rdata_next_valid = IS_ICACHE && lookup_read_data_ok && (rq_offset[3:2] != 2'b11);            // 组合生成 rdata_next_valid。

assign crt_index = ibar_flushing             ? ibar_flush_cnt[7:0]                                  // 组合生成 crt_index。
                 : (write_state == WR_WRT)    ? wb_index
                 : addr_ok_r                  ? index
                 : refill_install_fire        ? mshr_line_addr[7:0]
                 : hum_probe_valid            ? hum_probe_index
                 : hum_probe_issue            ? index
                 : mshr_valid                 ? mshr_line_addr[7:0]
                                              : rq_index;
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        crt_index_r <= 8'b0;                                                                        // 时钟沿更新 crt_index_r。
    end
    else begin
        crt_index_r <= crt_index;                                                                   // 时钟沿更新 crt_index_r。
    end
end



//miss & PREINV
assign lfsr_en = (main_state == MISS);                                                              // 组合生成 lfsr_en。
random_index #(.WIDTH       (1),
               .LFSR_WIDTH  (8)
)replace_way_select(
    .clk            (clk        ),
    .reset          (reset      ),
    .en             (lfsr_en    ),
    .random_index   (random_way )
);

assign replace_way = ~way0_v_eff ? 1'b0                                                             // 组合生成 replace_way。
                   : ~way1_v_eff ? 1'b1
                                       : random_way;

// Dirty way detection.  Match theirCPU's behavior by considering a hit write
// still resident in the write buffer as dirty for a following CACOP lookup.
wire pending_way0_dirty = (write_state == WR_WRT) && !wb_way && (wb_index == rq_index);             // 声明内部信号 wb_way、wb_index、rq_index。
wire pending_way1_dirty = (write_state == WR_WRT) &&  wb_way && (wb_index == rq_index);             // 声明内部信号 wb_way、wb_index、rq_index。
wire way0_dirty = way0_v & (way0_d | pending_way0_dirty);                                           // 声明内部信号 way0_v、way0_d、pending_way0_dirty。
wire way1_dirty = way1_v & (way1_d | pending_way1_dirty);                                           // 声明内部信号 way1_v、way1_d、pending_way1_dirty。

// Full cache line address and data for each way
wire [31:0]  way0_line_addr = {way0_tag, rq_index, 4'b0};                                           // 声明内部信号 way0_tag、rq_index、b0。
wire [31:0]  way1_line_addr = {way1_tag, rq_index, 4'b0};                                           // 声明内部信号 way1_tag、rq_index、b0。
wire [127:0] way0_line_data = {crt_data0_b3_out, crt_data0_b2_out, crt_data0_b1_out, crt_data0_b0_out}; // 声明内部信号 crt_data0_b2_out、crt_data0_b1_out、crt_data0_b0_out。
wire [127:0] way1_line_data = {crt_data1_b3_out, crt_data1_b2_out, crt_data1_b1_out, crt_data1_b0_out}; // 声明内部信号 crt_data1_b2_out、crt_data1_b1_out、crt_data1_b0_out。
wire         selected_victim_dirty_current = replace_way                                            // 声明内部信号 selected_victim_dirty_current、replace_way。
                                             ? (crt_tagv1_out[20]
                                                && (crt_d1_out || pending_way1_dirty))
                                             : (crt_tagv0_out[20]
                                                && (crt_d0_out || pending_way0_dirty));
wire         selected_victim_dirty = selected_victim_dirty_current;                                 // 声明内部信号 selected_victim_dirty、selected_victim_dirty_current。
wire [31:0]  selected_victim_addr = replace_way                                                     // 声明内部信号 selected_victim_addr、replace_way。
                                   ? {way1_tag_eff, rq_index, 4'b0}
                                   : {way0_tag_eff, rq_index, 4'b0};
wire [127:0] selected_victim_data = replace_way ? way1_line_data : way0_line_data;                  // 声明内部信号 replace_way、way1_line_data、way0_line_data。
// Cacop dirty-line detection (shared by PREINV and INV states)
wire cacop_tlb_inv_dirty = cacop_mode_r[2] && ((way0_hit & way0_dirty) || (way1_hit & way1_dirty)); // 声明内部信号 way0_dirty、way1_hit、way1_dirty。
wire cacop_dir_inv_dirty = cacop_mode_r[1] && (rq_offset[0] ? way1_dirty : way0_dirty);             // 声明内部信号 rq_offset、way1_dirty、way0_dirty。
wire cacop_dirty = cacop_tlb_inv_dirty || cacop_dir_inv_dirty;                                      // 声明内部信号 cacop_dirty、cacop_tlb_inv_dirty、cacop_dir_inv_dirty。

// MISS: writeback needed if the eviction victim is dirty
// PREINV: writeback needed if cacop invalidates a dirty line
wire miss_needs_wb   = (main_state == MISS) & mshr_victim_dirty;                                    // 声明内部信号 main_state、MISS、mshr_victim_dirty。
wire preinv_needs_wb = (main_state == PREINV) && (cacop_tlb_inv_dirty || cacop_dir_inv_dirty);      // 声明内部信号 PREINV、cacop_tlb_inv_dirty、cacop_dir_inv_dirty。
assign need_write_back = miss_needs_wb || preinv_needs_wb;                                          // 组合生成 need_write_back。

// REPLACE/INV: issue AXI write for dirty eviction/invalidation
wire replace_read_can_issue = dcache_writeback_buffer_enabled                                       // 声明内部信号 replace_read_can_issue、dcache_writeback_buffer_enabled。
                            || !mshr_victim_dirty || mshr_writeback_done;
wire replace_needs_wr = (main_state == REPLACE) & mshr_victim_dirty                                 // 声明内部信号 main_state、REPLACE、mshr_victim_dirty。
                      & !mshr_writeback_done;
wire inv_needs_wr     = (main_state == INV) && (cacop_tlb_inv_dirty || cacop_dir_inv_dirty);        // 声明内部信号 INV、cacop_tlb_inv_dirty、cacop_dir_inv_dirty。
wire preinv_can_advance = !dcache_writeback_buffer_enabled || !cacop_dirty                          // 声明内部信号 preinv_can_advance、dcache_writeback_buffer_enabled、cacop_dirty。
                        || !eviction_buffer_valid;
wire preinv_buffer_allocate = dcache_writeback_buffer_enabled                                       // 声明内部信号 preinv_buffer_allocate、dcache_writeback_buffer_enabled。
                            && (main_state == PREINV) && cacop_dirty
                            && !eviction_buffer_valid;
assign wr_req = dcache_writeback_buffer_enabled                                                     // 组合生成 wr_req。
              ? (eviction_buffer_valid && !eviction_buffer_sent)
              : (replace_needs_wr || inv_needs_wr);

// ============================================================================
// CPU响应、维护完成和kill过滤
// ============================================================================
// 完成信号按用途拆开：
// - cpu_data_ok：普通CPU读/写命中、refill完成；给流水线load/fetch使用。
// - maint_data_ok：CACOP INIT/INV/WBWAIT完成；给CACOP提交等待使用。
// data_ok_f是跨拍保持用的完成脉冲，用cacop_mode_r判断它属于CPU refill还是维护操作。
wire cache_maint_active      = |cacop_mode_r;                                                       // 声明内部信号 cache_maint_active、cacop_mode_r。
wire lookup_miss_detected    = lookup_data_ready & ~cache_hit & ~cache_maint_active;                // 声明内部信号 lookup_data_ready、cache_hit、cache_maint_active。
wire lookup_miss_raw_hazard  = eviction_buffer_valid                                                // 声明内部信号 lookup_miss_raw_hazard、eviction_buffer_valid。
                             && (eviction_buffer_addr[31:4] == {rq_tag, rq_index});
wire lookup_miss_can_start   = !dcache_writeback_buffer_enabled                                     // 声明内部信号 lookup_miss_can_start、dcache_writeback_buffer_enabled。
                             || ((!selected_victim_dirty || !eviction_buffer_valid)
                                 && !lookup_miss_raw_hazard);
wire lookup_miss             = lookup_miss_detected && lookup_miss_can_start;                       // 声明内部信号 lookup_miss、lookup_miss_detected、lookup_miss_can_start。
assign lookup_read_data_ok = lookup_data_ready & cache_hit & ~rq_op                                 // 组合生成 lookup_read_data_ok。
                           & ~(cacop_mode_r[1] | cacop_mode_r[2]);
wire init_maint_data_ok      = (main_state == INIT);                                                // 声明内部信号 init_maint_data_ok、main_state、INIT。
wire inv_maint_data_ok       = (main_state == INV) && ~inv_needs_wr;                                // 声明内部信号 main_state、INV、inv_needs_wr。
wire wbwait_maint_data_ok    = (main_state == WBWAIT)                                               // 声明内部信号 wbwait_maint_data_ok、main_state、WBWAIT。
                             && (dcache_writeback_buffer_enabled
                                 ? !eviction_buffer_valid : wr_rdy);

wire refill_response_raw = (data_ok_f & ~cache_maint_active)                                        // 声明内部信号 refill_response_raw、data_ok_f、cache_maint_active。
                         && !mshr_response_sent;
wire cpu_data_ok_raw = lookup_read_data_ok | refill_response_raw | data_ok_w                        // 声明内部信号 lookup_read_data_ok、refill_response_raw、data_ok_w。
                     | early_restart_response_raw | hum_response_raw;
wire request_kill_match = request_kill_valid && rq_request_valid                                    // 声明内部信号 request_kill_match、request_kill_valid、rq_request_valid。
                        && (request_kill_generation == rq_generation);
wire mshr_kill_match = request_kill_valid && mshr_valid                                             // 声明内部信号 mshr_kill_match、request_kill_valid、mshr_valid。
                     && (request_kill_generation == mshr_request_generation);
wire hum_kill_match = request_kill_valid && hum_response_pending                                    // 声明内部信号 hum_kill_match、request_kill_valid、hum_response_pending。
                    && (request_kill_generation == hum_response_generation);
wire hum_response_raw = hum_response_pending && hum_response_alive                                  // 声明内部信号 hum_response_raw、hum_response_pending、hum_response_alive。
                      && !hum_response_sent;
wire request_response_alive = hum_response_pending ? hum_response_alive                             // 声明内部信号 request_response_alive、hum_response_pending、hum_response_alive。
                            : mshr_valid            ? mshr_response_alive
                                                    : rq_response_alive;
wire active_kill_match = hum_response_pending ? hum_kill_match                                      // 声明内部信号 active_kill_match、hum_response_pending、hum_kill_match。
                       : mshr_valid            ? mshr_kill_match
                                               : request_kill_match;
wire refill_install_fire = (main_state == REFILL)                                                   // 声明内部信号 refill_install_fire、main_state、REFILL。
                         && (refill_bank_we == 4'b1000);
wire [3:0] mshr_received_mask_now =                                                                 // 声明内部信号 mshr_received_mask_now。
    (mshr_valid && main_state == REFILL && ret_valid && mshr_beat_count < 3'd4)
    ? (mshr_received_mask | (4'b0001 << mshr_beat_count[1:0]))
    : mshr_received_mask;
assign cpu_data_ok   = cpu_data_ok_raw                                                              // 组合生成 cpu_data_ok。
                     && (IS_ICACHE || (request_response_alive
                                     && !active_kill_match));
assign maint_data_ok = init_maint_data_ok | inv_maint_data_ok | wbwait_maint_data_ok                // 组合生成 maint_data_ok。
                     | (data_ok_f & cache_maint_active);
// ============================================================================
// 仿真trace和Cache不变量
// ============================================================================
// synthesis translate_off
initial begin
    cache_trace_enabled = 1'b0;                                                                     // 在当前组合过程设置 cache_trace_enabled。
    cache_trace_fd = 0;                                                                             // 在当前组合过程设置 cache_trace_fd。
    if (IS_ICACHE) begin                                                                            // 条件成立时执行该分支。
        if ($value$plusargs("MYCPU_ICACHE_TRACE=%s", cache_trace_path)) begin                       // 条件成立时执行该分支。
            cache_trace_fd = $fopen(cache_trace_path, "w");                                         // 在当前组合过程设置 cache_trace_fd。
            cache_trace_enabled = cache_trace_fd != 0;                                              // 在当前组合过程设置 cache_trace_enabled。
        end
    end
    else if ($value$plusargs("MYCPU_DCACHE_TRACE=%s", cache_trace_path)) begin                      // 条件成立时执行该分支。
        cache_trace_fd = $fopen(cache_trace_path, "w");                                             // 在当前组合过程设置 cache_trace_fd。
        cache_trace_enabled = cache_trace_fd != 0;                                                  // 在当前组合过程设置 cache_trace_enabled。
    end
end

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        cache_trace_cycle <= 64'b0;                                                                 // 时钟沿更新 cache_trace_cycle。
        rq_trace_accept_cycle <= 64'b0;                                                             // 时钟沿更新 rq_trace_accept_cycle。
        rq_trace_pc <= 32'b0;                                                                       // 时钟沿更新 rq_trace_pc。
        rq_trace_vaddr <= 32'b0;                                                                    // 时钟沿更新 rq_trace_vaddr。
        rq_trace_flush_generation <= 16'b0;                                                         // 时钟沿更新 rq_trace_flush_generation。
        rq_trace_hit <= 1'b0;                                                                       // 时钟沿更新 rq_trace_hit。
        rq_trace_way <= 1'b0;                                                                       // 时钟沿更新 rq_trace_way。
        rq_trace_replacement_way <= 1'b0;                                                           // 时钟沿更新 rq_trace_replacement_way。
        rq_trace_dirty_eviction <= 1'b0;                                                            // 时钟沿更新 rq_trace_dirty_eviction。
        hum_trace_accept_cycle <= 64'b0;                                                            // 时钟沿更新 hum_trace_accept_cycle。
        hum_trace_pc <= 32'b0;                                                                      // 时钟沿更新 hum_trace_pc。
        hum_trace_vaddr <= 32'b0;                                                                   // 时钟沿更新 hum_trace_vaddr。
        hum_trace_flush_generation <= 16'b0;                                                        // 时钟沿更新 hum_trace_flush_generation。
        hum_trace_way <= 1'b0;                                                                      // 时钟沿更新 hum_trace_way。
        cache_trace_previous_line <= 28'b0;                                                         // 时钟沿更新 cache_trace_previous_line。
        cache_trace_previous_set <= 8'b0;                                                           // 时钟沿更新 cache_trace_previous_set。
        cache_trace_previous_valid <= 1'b0;                                                         // 时钟沿更新 cache_trace_previous_valid。
        sim_mshr_previous_received_mask <= 4'b0;                                                    // 时钟沿更新 sim_mshr_previous_received_mask。
    end
    else begin
        cache_trace_cycle <= cache_trace_cycle + 64'b1;                                             // 时钟沿更新 cache_trace_cycle。
        if (!mshr_valid)                                                                            // 条件成立时执行该分支。
            sim_mshr_previous_received_mask <= 4'b0;                                                // 时钟沿更新 sim_mshr_previous_received_mask。
        else begin
            if ((mshr_received_mask & sim_mshr_previous_received_mask)                              // 条件成立时执行该分支。
                != sim_mshr_previous_received_mask)
                $fatal(1, "MSHR received_mask regressed old=%b new=%b",
                       sim_mshr_previous_received_mask, mshr_received_mask);
            sim_mshr_previous_received_mask <= mshr_received_mask;                                  // 时钟沿更新 sim_mshr_previous_received_mask。
        end
        if (valid && addr_ok && !cacop_req_f) begin                                                 // 条件成立时执行该分支。
            rq_trace_accept_cycle <= cache_trace_cycle;                                             // 时钟沿更新 rq_trace_accept_cycle。
            rq_trace_pc <= trace_pc;                                                                // 时钟沿更新 rq_trace_pc。
            rq_trace_vaddr <= trace_vaddr;                                                          // 时钟沿更新 rq_trace_vaddr。
            rq_trace_flush_generation <= trace_flush_generation;                                    // 时钟沿更新 rq_trace_flush_generation。
        end
        if (lookup_data_ready && !cache_maint_active) begin                                         // 条件成立时执行该分支。
            rq_trace_hit <= cache_hit;                                                              // 时钟沿更新 rq_trace_hit。
            rq_trace_way <= way1_hit;                                                               // 时钟沿更新 rq_trace_way。
            rq_trace_replacement_way <= replace_way;                                                // 时钟沿更新 rq_trace_replacement_way。
            rq_trace_dirty_eviction <= !cache_hit                                                   // 时钟沿更新 rq_trace_dirty_eviction。
                                     && (replace_way ? way1_dirty : way0_dirty);
        end
        if (hum_hit_accept) begin                                                                   // 条件成立时执行该分支。
            hum_trace_accept_cycle <= cache_trace_cycle;                                            // 时钟沿更新 hum_trace_accept_cycle。
            hum_trace_pc <= trace_pc;                                                               // 时钟沿更新 hum_trace_pc。
            hum_trace_vaddr <= trace_vaddr;                                                         // 时钟沿更新 hum_trace_vaddr。
            hum_trace_flush_generation <= trace_flush_generation;                                   // 时钟沿更新 hum_trace_flush_generation。
            hum_trace_way <= hum_way1_hit;                                                          // 时钟沿更新 hum_trace_way。
        end
        if (cache_trace_enabled && cpu_data_ok_raw && rq_request_valid) begin                       // 条件成立时执行该分支。
            $fdisplay(cache_trace_fd,
                "{\"event\":\"access\",\"cycle\":%0d,\"kind\":\"%s\",\"pc\":\"0x%08x\",\"vaddr\":\"0x%08x\",\"paddr\":\"0x%08x\",\"cached\":1,\"hit\":%0d,\"set\":%0d,\"way\":%0d,\"replacement_way\":%0d,\"dirty_eviction\":%0d,\"refill_latency\":%0d,\"line_offset\":%0d,\"generation\":%0d,\"flush_generation\":%0d,\"committed\":%0d,\"killed\":%0d,\"prefetch\":0,\"same_line_existing_miss\":0,\"relation_to_previous\":\"%s\"}",
                cache_trace_cycle,
                IS_ICACHE ? "fetch" : (rq_op ? "store" : "load"),
                rq_trace_pc, rq_trace_vaddr, {rq_tag, rq_index, rq_offset},
                lookup_data_ready ? cache_hit : rq_trace_hit,
                rq_index,
                lookup_data_ready ? way1_hit : rq_trace_way,
                lookup_data_ready ? replace_way : rq_trace_replacement_way,
                lookup_data_ready ? (!cache_hit && (replace_way ? way1_dirty : way0_dirty))
                                  : rq_trace_dirty_eviction,
                cache_trace_cycle - rq_trace_accept_cycle,
                rq_offset,
                rq_generation,
                rq_trace_flush_generation,
                rq_response_alive && !request_kill_match,
                rq_request_killed || request_kill_match,
                !cache_trace_previous_valid ? "first"
                    : (cache_trace_previous_line == {rq_tag, rq_index}) ? "same-line"
                    : (cache_trace_previous_set == rq_index) ? "same-set"
                                                            : "different-set");
            cache_trace_previous_line <= {rq_tag, rq_index};                                        // 时钟沿更新 cache_trace_previous_line。
            cache_trace_previous_set <= rq_index;                                                   // 时钟沿更新 cache_trace_previous_set。
            cache_trace_previous_valid <= 1'b1;                                                     // 时钟沿更新 cache_trace_previous_valid。
        end
        if (cache_trace_enabled && hum_response_raw) begin                                          // 条件成立时执行该分支。
            $fdisplay(cache_trace_fd,
                "{\"event\":\"access\",\"cycle\":%0d,\"kind\":\"load\",\"pc\":\"0x%08x\",\"vaddr\":\"0x%08x\",\"paddr\":\"0x%08x\",\"cached\":1,\"hit\":1,\"set\":%0d,\"way\":%0d,\"replacement_way\":0,\"dirty_eviction\":0,\"refill_latency\":%0d,\"line_offset\":%0d,\"generation\":%0d,\"flush_generation\":%0d,\"committed\":%0d,\"killed\":%0d,\"prefetch\":0,\"same_line_existing_miss\":0,\"relation_to_previous\":\"different-set\"}",
                cache_trace_cycle,
                hum_trace_pc, hum_trace_vaddr,
                {hum_probe_tag, hum_probe_index, hum_probe_offset},
                hum_probe_index, hum_trace_way,
                cache_trace_cycle - hum_trace_accept_cycle,
                hum_probe_offset,
                hum_response_generation,
                hum_trace_flush_generation,
                hum_response_alive && !hum_kill_match,
                hum_kill_match);
            cache_trace_previous_line <= {hum_probe_tag, hum_probe_index};                          // 时钟沿更新 cache_trace_previous_line。
            cache_trace_previous_set <= hum_probe_index;                                            // 时钟沿更新 cache_trace_previous_set。
            cache_trace_previous_valid <= 1'b1;                                                     // 时钟沿更新 cache_trace_previous_valid。
        end
        if (rq_response_sent && cpu_data_ok_raw && rq_request_valid)                                // 条件成立时执行该分支。
            $fatal(1, "cache request generation %0d responded more than once", rq_generation);
        if (mshr_response_sent && cpu_data_ok_raw && mshr_valid                                     // 条件成立时执行该分支。
            && !hum_response_raw)
            $fatal(1, "MSHR generation %0d responded more than once",
                   mshr_request_generation);
        if (hum_response_sent && hum_response_raw)                                                  // 条件成立时执行该分支。
            $fatal(1, "hit-under-miss generation %0d responded more than once",
                   hum_response_generation);
        if (hum_hit_accept) begin                                                                   // 条件成立时执行该分支。
            if (!mshr_valid || !mshr_response_sent || refill_install_fire)                          // 条件成立时执行该分支。
                $fatal(1, "unsafe hit-under-miss accept state");
            if (hum_probe_index == mshr_line_addr[7:0])                                             // 条件成立时执行该分支。
                $fatal(1, "same-set request accepted under miss");
        end
        if (!IS_ICACHE && rq_request_killed && cpu_data_ok)                                         // 条件成立时执行该分支。
            $fatal(1, "killed cache request generation %0d produced cpu_data_ok", rq_generation);
        if (request_kill_valid && rq_request_valid                                                  // 条件成立时执行该分支。
            && request_kill_generation != rq_generation)
            $fatal(1, "cache kill generation mismatch pending=%0d kill=%0d",
                   rq_generation, request_kill_generation);
        if (lookup_miss && mshr_valid)                                                              // 条件成立时执行该分支。
            $fatal(1, "valid MSHR overwritten by a second miss");
        if (mshr_valid && rd_req && rd_rdy && mshr_refill_ar_sent)                                  // 条件成立时执行该分支。
            $fatal(1, "MSHR issued duplicate refill AR");
        if (mshr_valid && main_state == REFILL && ret_valid) begin                                  // 条件成立时执行该分支。
            if (mshr_beat_count >= 3'd4)                                                            // 条件成立时执行该分支。
                $fatal(1, "MSHR consumed more than four refill beats");
            if (mshr_received_mask[mshr_beat_count[1:0]])                                           // 条件成立时执行该分支。
                $fatal(1, "MSHR consumed duplicate refill beat %0d", mshr_beat_count);
            if (ret_last != (mshr_beat_count == 3'd3))                                              // 条件成立时执行该分支。
                $fatal(1, "MSHR RLAST mismatch beat=%0d rlast=%0d",
                       mshr_beat_count, ret_last);
        end
        if (mshr_valid && cpu_data_ok_raw && !early_restart_response_raw                            // 条件成立时执行该分支。
            && !hum_response_raw
            && mshr_received_mask_now != 4'b1111)
            $fatal(1, "MSHR responded before all refill beats arrived mask=%b",
                   mshr_received_mask_now);
        if (refill_install_fire) begin                                                              // 条件成立时执行该分支。
            if (!mshr_valid || !mshr_install_pending)                                               // 条件成立时执行该分支。
                $fatal(1, "MSHR installed more than once or without a valid entry");
            if (mshr_received_mask != 4'b1111 || mshr_beat_count != 3'd4                            // 条件成立时执行该分支。
                || !mshr_rlast_seen)
                $fatal(1, "MSHR installed incomplete line mask=%b beats=%0d rlast=%0d",
                       mshr_received_mask, mshr_beat_count, mshr_rlast_seen);
            if (mshr_victim_dirty && !mshr_writeback_done)                                          // 条件成立时执行该分支。
                $fatal(1, "MSHR overwrote dirty victim before writeback");
        end
        if (dcache_writeback_buffer_enabled && lookup_miss                                          // 条件成立时执行该分支。
            && selected_victim_dirty && eviction_buffer_valid)
            $fatal(1, "dirty victim allocated into a full eviction buffer");
        if (dcache_writeback_buffer_enabled && rd_req                                               // 条件成立时执行该分支。
            && eviction_buffer_valid
            && (eviction_buffer_addr[31:4] == mshr_line_addr))
            $fatal(1, "refill read bypassed same-line pending writeback");
        if (dcache_writeback_buffer_enabled && eviction_buffer_sent                                 // 条件成立时执行该分支。
            && !eviction_buffer_valid)
            $fatal(1, "invalid eviction buffer retained sent state");
    end
end

final begin
    if (cache_trace_fd != 0)                                                                        // 条件成立时执行该分支。
        $fclose(cache_trace_fd);
end
// synthesis translate_on


// Writeback address: {tag, index, 4'b0} of evicted/invalidated way
wire [31:0] replace_wb_addr = mshr_victim_way ? way1_line_addr : way0_line_addr;                    // 声明内部信号 mshr_victim_way、way1_line_addr、way0_line_addr。
wire [31:0] cacop_wb_addr   = cacop_mode_r[2] ? (way0_hit ? way0_line_addr : way1_line_addr)        // 声明内部信号 way0_hit、way0_line_addr、way1_line_addr。
                            : cacop_mode_r[1] ? (rq_offset[0] ? way1_line_addr : way0_line_addr)
                                              : 32'b0;
assign wr_addr = (dcache_writeback_buffer_enabled && eviction_buffer_valid)                         // 组合生成 wr_addr。
                                                 ? eviction_buffer_addr
               : (main_state == REPLACE)         ? replace_wb_addr
               : (main_state == INV)             ? cacop_wb_addr
                                                 : 32'b0;
assign wr_wstrb = 4'hf;                                                                             // 组合生成 wr_wstrb。

// Writeback data: full cache line of evicted/invalidated way
wire [127:0] replace_wb_data = mshr_victim_way ? way1_line_data : way0_line_data;                   // 声明内部信号 mshr_victim_way、way1_line_data、way0_line_data。
wire [127:0] cacop_wb_data   = cacop_mode_r[2] ? (way0_hit ? way0_line_data : way1_line_data)       // 声明内部信号 way0_hit、way0_line_data、way1_line_data。
                             : cacop_mode_r[1] ? (rq_offset[0] ? way1_line_data : way0_line_data)
                                               : 128'b0;
assign wr_data = (dcache_writeback_buffer_enabled && eviction_buffer_valid)                         // 组合生成 wr_data。
                                                 ? eviction_buffer_data
               : (main_state == REPLACE)         ? replace_wb_data
               : (main_state == INV)             ? cacop_wb_data
                                                 : 128'b0;

//refill
assign rd_req  = rd_req_r && !mshr_refill_ar_sent && replace_read_can_issue;                        // 组合生成 rd_req。
assign rd_addr = {mshr_line_addr, 4'b0};                                                            // 组合生成 rd_addr。

// Byte-enable merge: blend CPU write data with AXI refill data per wstrb bits
assign refill_wdata_wr = {(({8{rq_wstrb[3]}} & rq_wdata[31:24]) | ({8{~rq_wstrb[3]}} & ret_data[31:24])), // 组合生成 refill_wdata_wr。
                          (({8{rq_wstrb[2]}} & rq_wdata[23:16]) | ({8{~rq_wstrb[2]}} & ret_data[23:16])),
                          (({8{rq_wstrb[1]}} & rq_wdata[15: 8]) | ({8{~rq_wstrb[1]}} & ret_data[15: 8])),
                          (({8{rq_wstrb[0]}} & rq_wdata[ 7: 0]) | ({8{~rq_wstrb[0]}} & ret_data[ 7: 0]))};
wire [31:0] mshr_refill_beat_data =                                                                 // 声明内部信号 mshr_refill_beat_data。
    mshr_request_is_store && (mshr_critical_offset == mshr_beat_count[1:0])
    ? refill_wdata_wr : ret_data;

// storage module
// 每路way包含1份tagv、1份dirty和4个32-bit data bank。这里用generate生成，
// 避免手写way0/way1、bank0..3时接错端口。
genvar ram_way;                                                                                     // 声明内部信号 genvar、ram_way。
genvar ram_bank;                                                                                    // 声明内部信号 genvar、ram_bank。
generate
    for(ram_way = 0; ram_way < CACHE_WAYS; ram_way = ram_way + 1) begin : gen_cache_way
        wire way_selected_by_wb      = (ram_way == 0) ? ~wb_way        : wb_way;                    // 声明内部信号 ram_way、wb_way、wb_way。
        wire way_selected_by_refill  = (ram_way == 0) ? ~mshr_victim_way : mshr_victim_way;         // 声明内部信号 ram_way、mshr_victim_way、mshr_victim_way。
        wire init_tagv_we_for_way    = (ram_way == 0) ? init_tagv0_we  : init_tagv1_we;             // 声明内部信号 ram_way、init_tagv0_we、init_tagv1_we。

        assign crt_tagv_in[ram_way*TAGV_WIDTH +: TAGV_WIDTH] =                                      // 组合生成 crt_tagv_in[ram_way*TAGV_WIDTH +: TAGV_WIDTH]。
            init_tagv_we_for_way ? {TAGV_WIDTH{1'b0}} : {1'b1, mshr_line_addr[27:8]};
        assign crt_tagv_we[ram_way] = (refill_install_fire && way_selected_by_refill)               // 组合生成 crt_tagv_we[ram_way]。
                                    || init_tagv_we_for_way;

        assign crt_d_in[ram_way] = (write_state == WR_WRT)                                          // 组合生成 crt_d_in[ram_way]。
                                || (refill_install_fire && mshr_request_is_store);
        assign crt_d_we[ram_way] = ((write_state == WR_WRT) && way_selected_by_wb)                  // 组合生成 crt_d_we[ram_way]。
                                || (refill_install_fire && way_selected_by_refill);

        // tag[19:0]/v[20]
        TAGV_RAM cache_TAGV(                                                                        // 实例化 TAGV_RAM 子模块。
            .clka   (clk                                            ),
            .addra  (crt_index                                      ),
            .dina   (crt_tagv_in[ram_way*TAGV_WIDTH +: TAGV_WIDTH]  ),
            .douta  (crt_tagv_out[ram_way*TAGV_WIDTH +: TAGV_WIDTH] ),
            .wea    (crt_tagv_we[ram_way]                           )
        );

        cache_dirty_array cache_D(                                                                  // 实例化 cache_dirty_array 子模块。
            .clk    (clk                  ),
            .addr   (crt_index            ),
            .din    (crt_d_in[ram_way]    ),
            .dout   (crt_d_out[ram_way]   ),
            .we     (crt_d_we[ram_way]    )
        );

        for(ram_bank = 0; ram_bank < CACHE_BANKS; ram_bank = ram_bank + 1) begin : gen_data_bank
            wire bank_selected_by_wb = (ram_bank == 0) ? (wb_bank == 2'b00)                         // 声明内部信号 ram_bank、wb_bank、b00。
                                      : (ram_bank == 1) ? (wb_bank == 2'b01)
                                      : (ram_bank == 2) ? (wb_bank == 2'b10)
                                                        : (wb_bank == 2'b11);
            assign hit_write_bank_we[ram_way*CACHE_BANKS + ram_bank] =                              // 组合生成 hit_write_bank_we[ram_way*CACHE_BANKS + ram_bank]。
                (write_state == WR_WRT) && way_selected_by_wb && bank_selected_by_wb;
            assign refill_bank_we_expand[ram_way*CACHE_BANKS + ram_bank] =                          // 组合生成 refill_bank_we_expand[ram_way*CACHE_BANKS + ram_bank]。
                way_selected_by_refill
                && (dcache_hit_under_miss_enabled ? refill_install_fire
                                                   : refill_bank_we[ram_bank]);
            assign crt_data_in[(ram_way*CACHE_BANKS + ram_bank)*DATA_WIDTH +: DATA_WIDTH] =         // 组合生成 crt_data_in[(ram_way*CACHE_BANKS + ram_bank)*DATA_WIDTH +: DATA_WIDTH]。
                (write_state == WR_WRT) ? wb_wdata
                : dcache_hit_under_miss_enabled
                    ? mshr_refill_data[ram_bank*DATA_WIDTH +: DATA_WIDTH]
                    : refill_wdata;
            assign crt_data_wstrb[(ram_way*CACHE_BANKS + ram_bank)*WSTRB_WIDTH +: WSTRB_WIDTH] =    // 组合生成 crt_data_wstrb[(ram_way*CACHE_BANKS + ram_bank)*WSTRB_WIDTH +: WSTRB_WIDTH]。
                hit_write_bank_we[ram_way*CACHE_BANKS + ram_bank]     ? wb_wstrb :
                refill_bank_we_expand[ram_way*CACHE_BANKS + ram_bank] ? 4'b1111  :
                                                                         4'b0000;

            DATA_BANK_RAM cache_DATA(                                                               // 实例化 DATA_BANK_RAM 子模块。
                .clka   (clk                                                                 ),
                .addra  (crt_index                                                           ),
                .dina   (crt_data_in[(ram_way*CACHE_BANKS + ram_bank)*DATA_WIDTH +: DATA_WIDTH]     ),
                .douta  (crt_data_out[(ram_way*CACHE_BANKS + ram_bank)*DATA_WIDTH +: DATA_WIDTH]    ),
                .wea    (crt_data_wstrb[(ram_way*CACHE_BANKS + ram_bank)*WSTRB_WIDTH +: WSTRB_WIDTH])
            );
        end
    end
endgenerate

endmodule

// Cache 脏位阵列，只记录每个 cache 行是否被写脏；不是通用寄存器堆。
module cache_dirty_array(                                                                           // 定义 cache_dirty_array 模块。
    input  wire       clk,                                                                          // 声明模块端口 clk。
    input  wire [7:0] addr,                                                                         // 声明模块端口 addr。
    input  wire       din,                                                                          // 声明模块端口 din。
    input  wire       we,                                                                           // 声明模块端口 we。
    output wire       dout                                                                          // 声明模块端口 dout。
);

// Do not reset the payload: a resettable 256-bit vector becomes 256 FFs and a
// wide reset net.  Tag-valid is reset/swept separately and gates every dirty
// observation, so an uninitialized bit can never describe a valid cache line.
(* ram_style = "distributed" *) reg D [0:255];
reg dout_r;                                                                                         // 声明内部信号 dout_r。

// TagV and data banks already return the address sampled on the preceding
// edge.  Register dirty in the same way so all three lookup payloads stay
// aligned, and so crt_index does not pass through an asynchronous RAMS64/F7/F8
// read tree into the miss/CACOP state machine in one cycle.  WRITE_FIRST keeps
// a same-address store/refill observation consistent with the other arrays.
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (we) begin                                                                                   // 条件成立时执行该分支。
        D[addr] <= din;                                                                             // 时钟沿更新 D[addr]。
        dout_r <= din;                                                                              // 时钟沿更新 dout_r。
    end
    else begin
        dout_r <= D[addr];                                                                          // 时钟沿更新 dout_r。
    end
end

assign dout = dout_r;                                                                               // 组合生成 dout。

endmodule
