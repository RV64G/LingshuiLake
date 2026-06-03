`include "mycpu.h"

// Key fixes applied (vs exp23-old):
//   A. IBAR flush propagation: ibar_flush wired from CPU core to icache.
//   B. IS_ICACHE parameter: icache instantiated with .IS_ICACHE(1), dcache with 0.
//   C. Data size/address latching: cpu_data_size_r and cpu_data_addr_lo_r latch
//      size and byte address when request is accepted, so sub-word read alignment
//      uses stable values (fixes timing when EXE advances before data_ok).
//   D. align_read_data() function for cleaner sub-word read handling.
//   E. Cacop routing: icache_cacop / dcache_cacop helper wires for cleaner dispatch.
//   F. cache_data_wr_data widened to [127:0] for full cache line writes.
//   G. data_mem_type operator precedence fix: added parentheses around OR before AND.
//   H. Bug 16: Gate cpu_data_req_c and cpu_data_addr_ok on data_mem_type_f to prevent
//      stale data_mem_type routing uncached requests into DCache -> REFILL deadlock.
//   I. Latch data memory type on accepted requests and use that latched type for
//      data_ok/rdata return muxing, so response routing cannot be corrupted by the
//      next request's mem_type.

module core_cache_wrap(
    input  wire       clk               ,
    input  wire       resetn            ,
    //AXI
    input  wire        axi_bridge_busy  ,//##########################
    //to AXI
    // with DCache
    output wire        cache_data_req,
    output wire        cache_data_wr,
    output wire [ 7:0] cache_data_rd_len,
    output wire [31:0] cache_data_rd_addr,
    output wire [ 2:0] cache_data_rd_size,  // AXI ARSIZE for uncached reads
    input  wire        cache_data_rd_rdy,   //# arready
    input  wire        cache_data_ret_valid,//# data_ok
    input  wire        cache_data_ret_last, //# last
    input  wire [31:0] cache_data_ret_data,
    output wire [ 7:0] cache_data_wr_len,   //#
    output wire [31:0] cache_data_wr_addr,
    output wire [ 3:0] cache_data_wr_wstrb,
    output wire[127:0] cache_data_wr_data,
    input  wire        cache_data_wr_rdy,   //# awready

    // data sram interface
    input  wire        data_sram_addr_ok,
    input  wire        data_sram_data_ok,

    // with ICache
    output wire        cache_inst_req,
    output wire        cache_inst_wr,
    output wire [ 7:0] cache_inst_rd_len,
    output wire [31:0] cache_inst_rd_addr,
    input  wire        cache_inst_rd_rdy,   //# arready
    input  wire        cache_inst_ret_valid,//# data_ok
    input  wire        cache_inst_ret_last, //# last
    input  wire [31:0] cache_inst_ret_data,
    output wire [ 7:0] cache_inst_wr_len,   //#
    output wire [31:0] cache_inst_wr_addr,
    output wire [ 3:0] cache_inst_wr_wstrb,
    output wire[127:0] cache_inst_wr_data,
    input  wire        cache_inst_wr_rdy,   //# awready

    // 写回级 trace 接口
    output wire [31:0] debug_wb_pc      ,
    output wire [ 3:0] debug_wb_rf_we   ,
    output wire [ 4:0] debug_wb_rf_wnum ,
    output wire [31:0] debug_wb_rf_wdata,
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] difftest_commit_bus,
    output wire [`DIFFTEST_CSR_BUS_WD    -1:0] difftest_csr_bus,
    output wire [`DIFFTEST_GPR_BUS_WD    -1:0] difftest_gpr_bus,
    // ILA 观测信号
    output wire [ 3:0] dcache_dbg_main_state,
    output wire        dcache_dbg_write_state,
    output wire        dcache_dbg_read_out,
    output wire [ 3:0] dcache_dbg_cacop_mode_r,
    output wire        dcache_dbg_addr_ok,
    output wire        dcache_dbg_data_ok,
    output wire        dcache_dbg_cacop_valid_in,
    output wire        dcache_dbg_cache_hit,
    output wire        dcache_dbg_way0_hit,
    output wire        dcache_dbg_way1_hit,
    output wire        dcache_dbg_way0_dirty,
    output wire        dcache_dbg_way1_dirty,
    output wire        dcache_dbg_inv_needs_wr,
    output wire        dcache_dbg_wr_req_raw,
    output wire [31:0] dcache_dbg_wr_addr,
    output wire        dcache_dbg_cacop_tlb_inv_dirty,
    output wire        dcache_dbg_cacop_dir_inv_dirty,
    output wire        dcache_dbg_pending_way0_dirty,
    output wire        dcache_dbg_pending_way1_dirty,
    output wire        dbg_cpu_data_wr,
    output wire        dbg_cpu_data_req,
    output wire [31:0] dbg_cpu_data_addr,
    output wire [31:0] dbg_cpu_data_wdata,
    output wire [ 3:0] dbg_cpu_data_wstrb,
    output wire        dbg_cpu_data_addr_ok,
    output wire        dbg_data_mem_type,
    output wire        dbg_has_int,
    output wire [13:0] dbg_cacop_bus,
    // 硬件中断输入
    input  wire [ 7:0] hw_int
);

wire         ibar_flush;

wire         cacop_valid;
wire         cacop_valid_f;
reg          cacop_valid_r;

// inst sram interface
wire        cpu_data_req    ;
wire        cpu_data_wr     ;
wire [ 1:0] cpu_data_size   ;
wire [31:0] cpu_data_addr   ;
wire [ 3:0] cpu_data_wstrb  ;
wire [31:0] cpu_data_wdata  ;
wire        cpu_data_addr_ok;
wire        cpu_data_data_ok;
wire [31:0] cpu_data_rdata  ;

always @(posedge clk) begin
    if(~resetn) begin
        cacop_valid_r <= 1'b0;
    end
    else if(cacop_valid_f & cpu_data_addr_ok) begin
        cacop_valid_r <= 1'b1;
    end
    else if(cacop_valid_r & cpu_data_data_ok) begin
        cacop_valid_r <= 1'b0;
    end
end

assign cacop_valid = cacop_valid_f | cacop_valid_r;

wire [ 4:0]  cacop_code_f;
reg  [ 4:0]  cacop_code_r;
wire         cacop_stall;

always @(posedge clk) begin
    if(~resetn) begin
        cacop_code_r <= 5'b0;
    end
    else if(cacop_valid_f) begin
        cacop_code_r <= cacop_code_f;
    end
    else if(cacop_valid_r & cpu_data_data_ok) begin
        cacop_code_r <= 5'b0;
    end
end

wire         icache_cacop;
wire         dcache_cacop;
wire         unsupported_cacop;
wire [ 1:0]  cacop_op;
wire         cacop_is_icache_f;
wire         cacop_is_dcache_f;

assign cacop_is_icache_f = (cacop_code_f[2:0] == 3'b000);
// Linux 的 DMA cache 维护可能发到 type/level 2。当前 CPU 没有独立二级 cache，
// 所以把它并入 DCache 处理，避免 descriptor 仍停在 DCache 里而 DMA 从 DDR 读到 0。
assign cacop_is_dcache_f = (cacop_code_f[2:0] == 3'b001) |
                           (cacop_code_f[2:0] == 3'b010);
assign icache_cacop = cacop_valid_f & cacop_is_icache_f;
assign dcache_cacop = cacop_valid_f & cacop_is_dcache_f;
assign unsupported_cacop = cacop_valid_f & ~cacop_is_icache_f & ~cacop_is_dcache_f;
assign cacop_op = cacop_code_f[4:3];

wire         data_mem_type;
wire         data_mem_type_f;
reg  [ 1:0]  data_mem_type_r; // 00: IDLE, 01: cached (CC), 10: uncached (SUC)

always @(posedge clk) begin
    if(~resetn) begin
        data_mem_type_r <= 2'b00;
    end
    else if(cpu_data_req & cpu_data_addr_ok) begin
        if(data_mem_type_f) begin
            data_mem_type_r <= 2'b01;
        end
        else begin
            data_mem_type_r <= 2'b10;
        end
    end
    else if(cpu_data_data_ok) begin
        data_mem_type_r <= 2'b00;
    end
end
// Active when not in uncached (SUC) state AND either fresh or registered as cached
wire not_uncached_state = ~data_mem_type_r[1];
assign data_mem_type = (data_mem_type_f | data_mem_type_r[0]) & not_uncached_state;
wire data_mem_type_resp = data_mem_type_r[0];

wire         cache_inst_rd_req;
wire         cache_inst_wr_req;
wire [ 2:0]  cache_inst_rd_type;
wire [ 2:0]  cache_inst_wr_type;

wire         cache_data_rd_req;
wire         cache_data_wr_req;
wire [ 2:0]  cache_data_rd_type;
wire [ 2:0]  cache_data_wr_type;

assign cache_inst_req    = cache_inst_rd_req | cache_inst_wr_req;
assign cache_inst_wr     = cache_inst_wr_req;
assign cache_inst_rd_len = cache_inst_rd_type[2] ? 8'h03
                                                 : 8'h00;
assign cache_inst_wr_len = cache_inst_wr_type[2] ? 8'h03
                                                 : 8'h00;

//with CPU
// inst sram interface
wire        cpu_inst_req    ;
wire        cpu_inst_wr     ;
wire [ 1:0] cpu_inst_size   ;
wire [31:0] cpu_inst_addr   ;
wire [ 3:0] cpu_inst_wstrb  ;
wire [31:0] cpu_inst_wdata  ;
wire        cpu_inst_addr_ok;
wire        cpu_inst_data_ok;
wire        cpu_inst_addr_ok_c;
wire        cpu_inst_data_ok_c;
wire [31:0] cpu_inst_rdata  ;


//with ICache
wire [ 7:0]  cache_inst_index ;
wire [19:0]  cache_inst_tag   ;
wire [ 3:0]  cache_inst_offset;
wire [31:0]  cache_inst_rdata ;

// Sub-word read alignment: return data at natural byte position (CPU extracts)
function [31:0] align_read_data;
    input [31:0] raw_data;
    input [1:0]  size;
    input [1:0]  addr_lo;
    align_read_data = (size == 2'b10) ? raw_data
                    : (size == 2'b01) ? ((addr_lo == 2'b00) ? {16'b0, raw_data[15: 0]}
                                                            : {raw_data[31:16], 16'b0})
                                      : ((addr_lo == 2'b00) ? {24'b0, raw_data[ 7: 0]       }
                                       : (addr_lo == 2'b01) ? {16'b0, raw_data[15: 8],  8'b0}
                                       : (addr_lo == 2'b10) ? { 8'b0, raw_data[23:16], 16'b0}
                                                            : {       raw_data[31:24], 24'b0});
endfunction

// During icache cacop, use data port address (cacop address arrives through data SRAM)
assign cache_inst_tag    = icache_cacop ? cpu_data_addr[31:12] : cpu_inst_addr[31:12];
assign cache_inst_index  = icache_cacop ? cpu_data_addr[11: 4] : cpu_inst_addr[11: 4];
assign cache_inst_offset = icache_cacop ? cpu_data_addr[ 3: 0] : cpu_inst_addr[ 3: 0];

assign cpu_inst_rdata = align_read_data(cache_inst_rdata, cpu_inst_size, cpu_inst_addr[1:0]);

// 多周期 CACOP 执行期间使用锁存后的 cache 类型。
wire cacop_is_icache_r = (cacop_code_r[2:0] == 3'b000);
wire cacop_is_dcache_r = (cacop_code_r[2:0] == 3'b001) |
                         (cacop_code_r[2:0] == 3'b010);
wire icache_cacop_r = cacop_valid_r & cacop_is_icache_r;
wire dcache_cacop_r = cacop_valid_r & cacop_is_dcache_r;
wire unsupported_cacop_r = cacop_valid_r & ~cacop_is_icache_r & ~cacop_is_dcache_r;

assign dbg_cacop_bus = {
    cacop_valid_f,                 // [13] 新发出的 CACOP
    dcache_cacop,                  // [12] 本拍走 DCache
    unsupported_cacop,             // [11] 本拍 unsupported/no-op
    cacop_code_f[2:0] == 3'b010,   // [10] type/level 2
    cacop_code_f,                  // [ 9: 5] 原始 CACOP code
    cacop_valid_r,                 // [ 4] 多周期 CACOP 已锁存
    dcache_cacop_r,                // [ 3] 锁存后走 DCache
    unsupported_cacop_r,           // [ 2] 锁存后 unsupported/no-op
    cacop_code_r[2:0] == 3'b010,   // [ 1] 锁存后 type/level 2
    cpu_data_data_ok               // [ 0] CACOP/数据口完成返回
};

// Block CPU instruction access while icache cacop is being serviced
assign cpu_inst_addr_ok = ~(icache_cacop & ~cacop_stall) & cpu_inst_addr_ok_c;
assign cpu_inst_data_ok = ~(icache_cacop_r & ~cacop_stall) & cpu_inst_data_ok_c;


//with DCache
wire [ 7:0]  cache_data_index ;
wire [19:0]  cache_data_tag   ;
wire [ 3:0]  cache_data_offset;
wire [31:0]  cache_data_rdata ;
//  with DCache, SUC
wire        cpu_data_req_c;
wire        cpu_data_addr_ok_c;
wire        cpu_data_data_ok_c;
wire [31:0] cache_data_rd_addr_c;
wire [31:0] cache_data_wr_addr_c;
wire [ 3:0] cache_data_wr_wstrb_c;
wire [127:0] cache_data_wr_data_c;

    // CPU 不在 DMA order 写入处做硬件特判。Linux/PMON 应通过通用 cache
    // 属性和 CACOP 保证 descriptor 对 DMA 可见；这也和参考核 theirCPU 的做法一致。
    wire dcache_cacop_any      = dcache_cacop;
    wire [1:0] dcache_cacop_op = cacop_op;
    // CACOP 可能从 uncached 映射地址发出，但 DCache 产生的 dirty writeback
    // 仍必须走 cache_data_* 到 AXI bridge，不能被 CPU 访问属性挡掉。
    wire dcache_bus_active     = data_mem_type | dcache_cacop_any | dcache_cacop_r |
                                  cache_data_rd_req | cache_data_wr_req;
wire [31:0] cache_data_addr = cpu_data_addr;

assign cache_data_tag    = cache_data_addr[31:12];
assign cache_data_index  = cache_data_addr[11: 4];
assign cache_data_offset = cache_data_addr[ 3: 0];

assign cache_data_req    = dcache_bus_active ? (cache_data_rd_req | cache_data_wr_req)
                                             : cpu_data_req;
assign cache_data_wr     = dcache_bus_active ? cache_data_wr_req
                                             : cpu_data_wr;
assign cache_data_rd_len = dcache_bus_active ? (cache_data_rd_type[2] ? 8'h03
                                                                      : 8'h00)
                                             : 8'h00;
assign cache_data_rd_addr= dcache_bus_active ? cache_data_rd_addr_c
                                             : cpu_data_addr; // Bug17: use exact byte address; ARSIZE now matches CPU size
assign cache_data_rd_size= dcache_bus_active ? 3'b010           // cached burst: word beats
                                             : {1'b0, cpu_data_size}; // uncached: actual CPU ld size

assign cache_data_wr_len   = dcache_bus_active ? (cache_data_wr_type[2] ? 8'h03
                                                                        : 8'h00)
                                               : 8'h00;
assign cache_data_wr_addr  = dcache_bus_active ? cache_data_wr_addr_c
                                               : cpu_data_addr;
assign cache_data_wr_wstrb = dcache_bus_active ? cache_data_wr_wstrb_c
                                               : cpu_data_wstrb;
assign cache_data_wr_data  = dcache_bus_active ? cache_data_wr_data_c
                                               : {96'b0, cpu_data_wdata};

// Suppress dcache request during dcache cacop (cache handles it internally)
// Bug 16 fix: Also require data_mem_type_f=1 (fresh cached type from CPU) to
// prevent an uncached request from entering DCache when data_mem_type is stale.
// Race condition: when a cached access completes (data_ok) and an uncached request
// arrives in the same cycle, stale data_mem_type_r[0]=1 makes data_mem_type=1,
// wrongly routing the uncached request into DCache.  Next cycle data_mem_type_r
// flips to 2'b10 -> data_mem_type=0 -> bridge can't see DCache's rd_req -> deadlock.
assign cpu_data_req_c   = dcache_cacop_any                  ? 1'b0
                        : (data_mem_type & data_mem_type_f) ? cpu_data_req
                                                            : 1'b0;
// Icache cacop: redirect addr_ok from icache (cacop address goes through data port)
// Bug 9 fix: dcache_cacop must route addr_ok from dcache regardless of data_mem_type,
// otherwise cacop on uncached addresses (e.g. DMW0 0x80000000) never gets addr_ok.
// Bug 16 fix: Suppress DCache addr_ok when data_mem_type_f=0 (fresh uncached) but
// data_mem_type=1 (stale). This prevents the CPU from thinking an uncached request
// was accepted by DCache. The CPU retries next cycle when data_mem_type is correct.
assign cpu_data_addr_ok = unsupported_cacop                 ? 1'b1
                        : (icache_cacop & ~cacop_stall) ? cpu_inst_addr_ok_c
                        : icache_cacop                   ? 1'b0
                        : dcache_cacop                   ? cpu_data_addr_ok_c
                        : (data_mem_type & data_mem_type_f) ? cpu_data_addr_ok_c
                        : ~data_mem_type                    ? data_sram_addr_ok
                                                            : 1'b0;
assign cpu_data_data_ok = unsupported_cacop_r              ? 1'b1
                        : (icache_cacop_r & ~cacop_stall) ? cpu_inst_data_ok_c
                        : dcache_cacop_r                   ? cpu_data_data_ok_c
                        : data_mem_type_resp               ? cpu_data_data_ok_c
                                                           : data_sram_data_ok;
// Latch size and byte address when data request is accepted,
// since EXE stage may advance to the next instruction before data_ok fires.
reg [1:0] cpu_data_size_r;
reg [1:0] cpu_data_addr_lo_r;
always @(posedge clk) begin
    if (~resetn) begin
        cpu_data_size_r    <= 2'b10;
        cpu_data_addr_lo_r <= 2'b00;
    end
    else if (cpu_data_req & cpu_data_addr_ok) begin
        cpu_data_size_r    <= cpu_data_size;
        cpu_data_addr_lo_r <= cpu_data_addr[1:0];
    end
end
// Cached data already arrives as the natural 32-bit word containing the target byte
// lane, and MEM stage performs the final sub-word extraction/sign extension.
// Only the uncached/MMIO path needs align_read_data() because the AXI bridge shifts
// return data according to ARSIZE/address.
assign cpu_data_rdata   = data_mem_type_resp ? cache_data_rdata
                                             : align_read_data(cache_data_ret_data, cpu_data_size_r, cpu_data_addr_lo_r);


//cpu core(sram interface)
mycpu_core cpu_core(
    .clk              (clk             ),
    .resetn           (resetn          ),  //low active

    .inst_sram_req    (cpu_inst_req    ),
    .inst_sram_wr     (cpu_inst_wr     ),
    .inst_sram_size   (cpu_inst_size   ),
    .inst_sram_wstrb  (cpu_inst_wstrb  ),
    .inst_sram_addr   (cpu_inst_addr   ),
    .inst_sram_wdata  (cpu_inst_wdata  ),
    .inst_sram_addr_ok(cpu_inst_addr_ok),
    .inst_sram_data_ok(cpu_inst_data_ok),
    .inst_sram_rdata  (cpu_inst_rdata  ),
    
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
    //AXI
    .axi_bridge_busy  (axi_bridge_busy ),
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
    .difftest_commit_bus(difftest_commit_bus),
    .difftest_csr_bus   (difftest_csr_bus   ),
    .difftest_gpr_bus   (difftest_gpr_bus   ),
    .dbg_has_int        (dbg_has_int        )
);

cache #(.IS_ICACHE(1)) icache(
    .clk      (clk                 ),
    .resetn   (resetn              ),

    .valid    (cpu_inst_req        ),
    .op       (cpu_inst_wr         ),
    .index    (cache_inst_index    ),
    .tag      (cache_inst_tag      ),
    .offset   (cache_inst_offset   ),
    .wstrb    (cpu_inst_wstrb      ),
    .wdata    (cpu_inst_wdata      ),

    .cacop_valid(icache_cacop      ),
    .cacop_op   (cacop_op          ),
    .cacop_stall(cacop_stall       ),
    .ibar_flush (ibar_flush        ),

    .addr_ok  (cpu_inst_addr_ok_c  ),
    .data_ok  (cpu_inst_data_ok_c  ),
    .rdata    (cache_inst_rdata    ),

    .rd_req   (cache_inst_rd_req   ),
    .rd_type  (cache_inst_rd_type  ),
    .rd_addr  (cache_inst_rd_addr  ),
    .rd_rdy   (cache_inst_rd_rdy   ),
    .ret_valid(cache_inst_ret_valid),
    .ret_last (cache_inst_ret_last ),
    .ret_data (cache_inst_ret_data ),

    .wr_req   (cache_inst_wr_req   ),
    .wr_type  (cache_inst_wr_type  ),
    .wr_addr  (cache_inst_wr_addr  ),
    .wr_wstrb (cache_inst_wr_wstrb ),
    .wr_data  (cache_inst_wr_data  ),
    .wr_rdy   (cache_inst_wr_rdy   ),

    .dbg_main_state    (),
    .dbg_write_state   (),
    .dbg_read_out      (),
    .dbg_cacop_mode_r  (),
    .dbg_addr_ok       (),
    .dbg_data_ok       (),
    .dbg_cacop_valid_in(),
    .dbg_cache_hit     (),
    .dbg_way0_hit      (),
    .dbg_way1_hit      (),
    .dbg_way0_dirty    (),
    .dbg_way1_dirty    (),
    .dbg_inv_needs_wr  (),
    .dbg_wr_req_raw    (),
    .dbg_wr_addr       (),
    .dbg_cacop_tlb_inv_dirty(),
    .dbg_cacop_dir_inv_dirty(),
    .dbg_pending_way0_dirty (),
    .dbg_pending_way1_dirty ()
);

cache dcache(
    .clk      (clk                 ),
    .resetn   (resetn              ),
    
    .valid    (cpu_data_req_c      ),
    .op       (cpu_data_wr         ),
    .index    (cache_data_index    ),
    .tag      (cache_data_tag      ),
    .offset   (cache_data_offset   ),
    .wstrb    (cpu_data_wstrb      ),
    .wdata    (cpu_data_wdata      ),

    .cacop_valid(dcache_cacop_any  ),
    .cacop_op   (dcache_cacop_op   ),
    .cacop_stall(                  ),
    .ibar_flush (1'b0              ),

    .addr_ok  (cpu_data_addr_ok_c  ),
    .data_ok  (cpu_data_data_ok_c  ),
    .rdata    (cache_data_rdata    ),

    .rd_req   (cache_data_rd_req   ),
    .rd_type  (cache_data_rd_type  ),
    .rd_addr  (cache_data_rd_addr_c),
    .rd_rdy   (cache_data_rd_rdy   ),
    .ret_valid(cache_data_ret_valid),
    .ret_last (cache_data_ret_last ),
    .ret_data (cache_data_ret_data ),

    .wr_req   (cache_data_wr_req   ),
    .wr_type  (cache_data_wr_type  ),
    .wr_addr  (cache_data_wr_addr_c),
    .wr_wstrb (cache_data_wr_wstrb_c),
    .wr_data  (cache_data_wr_data_c),
    .wr_rdy   (cache_data_wr_rdy   ),

    .dbg_main_state    (dcache_dbg_main_state    ),
    .dbg_write_state   (dcache_dbg_write_state   ),
    .dbg_read_out      (dcache_dbg_read_out      ),
    .dbg_cacop_mode_r  (dcache_dbg_cacop_mode_r  ),
    .dbg_addr_ok       (dcache_dbg_addr_ok       ),
    .dbg_data_ok       (dcache_dbg_data_ok       ),
    .dbg_cacop_valid_in(dcache_dbg_cacop_valid_in),
    .dbg_cache_hit     (dcache_dbg_cache_hit     ),
    .dbg_way0_hit      (dcache_dbg_way0_hit      ),
    .dbg_way1_hit      (dcache_dbg_way1_hit      ),
    .dbg_way0_dirty    (dcache_dbg_way0_dirty    ),
    .dbg_way1_dirty    (dcache_dbg_way1_dirty    ),
    .dbg_inv_needs_wr  (dcache_dbg_inv_needs_wr  ),
    .dbg_wr_req_raw    (dcache_dbg_wr_req_raw    ),
    .dbg_wr_addr       (dcache_dbg_wr_addr       ),
    .dbg_cacop_tlb_inv_dirty(dcache_dbg_cacop_tlb_inv_dirty),
    .dbg_cacop_dir_inv_dirty(dcache_dbg_cacop_dir_inv_dirty),
    .dbg_pending_way0_dirty (dcache_dbg_pending_way0_dirty ),
    .dbg_pending_way1_dirty (dcache_dbg_pending_way1_dirty )
);

assign dbg_cpu_data_wr   = cpu_data_wr;
assign dbg_cpu_data_req  = cpu_data_req;
assign dbg_cpu_data_addr = cpu_data_addr;
assign dbg_cpu_data_wdata = cpu_data_wdata;
assign dbg_cpu_data_wstrb = cpu_data_wstrb;
assign dbg_cpu_data_addr_ok = cpu_data_addr_ok;
assign dbg_data_mem_type = data_mem_type;

endmodule
