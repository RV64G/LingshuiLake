`include "mycpu.h"

module core_cache_wrap(
    input  wire       clk               ,
    input  wire       resetn            ,
    //to AXI
    // with DCache
    output wire        cache_data_req,
    output wire        cache_data_wr,
    output wire [ 7:0] cache_data_rd_len,
    output wire [31:0] cache_data_rd_addr,
    output wire [ 2:0] cache_data_rd_size,  // AXI ARSIZE：cached refill每拍word，uncached按CPU原始宽度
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
`ifdef MYCPU_ENABLE_PERF_COUNTER
    output wire [`MYCPU_PERF_COUNTER_BUS_WD -1:0] perf_debug_bus,
`endif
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
wire         cacop_stall;

wire         icache_cacop;
wire         dcache_cacop;
wire         unsupported_cacop;
wire [ 1:0]  cacop_op;
wire         cacop_is_icache_f;
wire         cacop_is_dcache_f;
reg          icache_cacop_accepted;
reg          dcache_cacop_accepted;
reg          unsupported_cacop_accepted;

assign cacop_is_icache_f = (cacop_code_f[2:0] == 3'b000);
// 本核未声明/实现L2，type/level 2 CACOP不并入DCache处理。
assign cacop_is_dcache_f = (cacop_code_f[2:0] == 3'b001);
assign icache_cacop = cacop_valid_f & cacop_is_icache_f;
assign dcache_cacop = cacop_valid_f & cacop_is_dcache_f;
assign unsupported_cacop = cacop_valid_f & ~cacop_is_icache_f & ~cacop_is_dcache_f;
assign cacop_op = cacop_code_f[4:3];

always @(posedge clk) begin
    if(~resetn) begin
        icache_cacop_accepted      <= 1'b0;
        dcache_cacop_accepted      <= 1'b0;
        unsupported_cacop_accepted <= 1'b0;
    end
    else if(cacop_valid_f & cpu_data_addr_ok) begin
        icache_cacop_accepted      <= cacop_is_icache_f;
        dcache_cacop_accepted      <= cacop_is_dcache_f;
        unsupported_cacop_accepted <= ~cacop_is_icache_f & ~cacop_is_dcache_f;
    end
    else if(cacop_valid_r & cpu_data_data_ok) begin
        icache_cacop_accepted      <= 1'b0;
        dcache_cacop_accepted      <= 1'b0;
        unsupported_cacop_accepted <= 1'b0;
    end
end

wire         data_mem_type;
wire         data_mem_type_f; // fresh CPU数据请求的缓存属性：1=CC cached，0=SUC uncached
reg  [ 1:0]  data_mem_type_r; // 已被addr_ok接收、正在等data_ok的请求类型：00空闲，01 cached，10 uncached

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
// data_mem_type表示DCache路径当前是否应占用data口：
// fresh请求是cached，或已有pending cached响应未返回；pending uncached时强制为0。
wire not_uncached_state = ~data_mem_type_r[1];
assign data_mem_type = (data_mem_type_f | data_mem_type_r[0]) & not_uncached_state;//那不就是cached或者空转吗
wire data_mem_type_resp = data_mem_type_r[0];

wire         cache_inst_rd_req;
wire         cache_inst_wr_req;

wire         dcache_bus_rd_req;
wire         dcache_bus_wr_req;

assign cache_inst_req    = cache_inst_rd_req | cache_inst_wr_req;
assign cache_inst_wr     = cache_inst_wr_req;
// Cache端口只发整条cache line：4个32-bit beat，所以AXI len固定为3。
assign cache_inst_rd_len = 8'h03;
assign cache_inst_wr_len = 8'h03;

//with CPU
// inst sram interface
wire        cpu_inst_req    ;
wire [31:0] cpu_inst_addr   ;
wire        cpu_inst_addr_ok;
wire        cpu_inst_data_ok;
wire        cpu_inst_addr_ok_c;
wire        cpu_inst_data_ok_c;       // ICache普通取指完成，不含CACOP维护完成
wire        cpu_inst_maint_data_ok_c; // ICache维护操作完成，只给CACOP响应使用
wire        cpu_inst_any_data_ok_c;   // 兼容总完成信号，调试/对照用
wire [31:0] cpu_inst_rdata  ;


//with ICache
wire [ 7:0]  cache_inst_index ;
wire [19:0]  cache_inst_tag   ;
wire [ 3:0]  cache_inst_offset;
wire [31:0]  cache_inst_rdata ;

// uncached/MMIO读返回后，先把目标数据放回MEM级按地址低位期望的字节lane。
// 最终的符号/零扩展仍在MEM级统一完成。
function [31:0] align_read_data;
    input [31:0] raw_data;
    input [1:0]  size;
    input [1:0]  addr_lo;
    begin
        case (size)
            2'b10: begin
                align_read_data = raw_data;
            end
            2'b01: begin
                case (addr_lo)
                    2'b00:  align_read_data = {16'b0, raw_data[15: 0]};
                    default: align_read_data = {raw_data[31:16], 16'b0};
                endcase
            end
            default: begin
                case (addr_lo)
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
assign cache_inst_tag    = icache_cacop ? cpu_data_addr[31:12] : cpu_inst_addr[31:12];
assign cache_inst_index  = icache_cacop ? cpu_data_addr[11: 4] : cpu_inst_addr[11: 4];
assign cache_inst_offset = icache_cacop ? cpu_data_addr[ 3: 0] : cpu_inst_addr[ 3: 0];

assign cpu_inst_rdata = cache_inst_rdata;

// 多周期 CACOP 返回阶段使用addr_ok时锁存的请求类型。
wire icache_cacop_resp = cacop_valid_r & icache_cacop_accepted;
wire dcache_cacop_resp = cacop_valid_r & dcache_cacop_accepted;
wire unsupported_cacop_resp = cacop_valid_r & unsupported_cacop_accepted;

// ICache CACOP来自更老的EX级指令；只要它在等待或正在占用ICache，
// 普通取指就不能在它前面拿到addr_ok。cacop_stall为1时，cache内部也不会
// 给普通取指addr_ok_c，这里显式按pending的CACOP屏蔽，避免依赖双重取反表达。
assign cpu_inst_addr_ok = ~icache_cacop & cpu_inst_addr_ok_c;
// 已接收的ICache CACOP还在等待维护完成时，普通IF不能收到取指data_ok；
// CACOP自己的完成走data口的maint_data_ok路径。
assign cpu_inst_data_ok = ~icache_cacop_resp & cpu_inst_data_ok_c;


// DCache普通lookup端口：只给DCache阵列使用，和输出到bridge的cache_data_*合并通道区分开。
wire [ 7:0]  dcache_index ;
wire [19:0]  dcache_tag   ;
wire [ 3:0]  dcache_offset;
wire [31:0]  dcache_rdata ;
// *_c是DCache实例侧信号：还没经过wrapper对CACOP/uncached路径的最终选择。
wire        cpu_data_req_c;
wire        cpu_data_addr_ok_c;
wire        cpu_data_data_ok_c;       // DCache普通CPU访问完成，不含CACOP维护完成
wire        cpu_data_maint_data_ok_c; // DCache维护操作完成，只给CACOP响应使用
wire        cpu_data_any_data_ok_c;   // 兼容总完成信号，调试/对照用
wire [31:0] dcache_bus_rd_addr;
wire [31:0] dcache_bus_wr_addr;
wire [ 3:0] dcache_bus_wr_wstrb;
wire [127:0] dcache_bus_wr_data;

// CPU 不在 DMA order 写入处做硬件特判。Linux/PMON 应通过通用 cache
// 属性和 CACOP 保证 descriptor 对 DMA 可见
wire dcache_cacop_any      = dcache_cacop;
wire [1:0] dcache_cacop_op = cacop_op;
// DCache内部发到AXI bridge的请求，包含miss refill读、脏行写回和CACOP写回。
wire dcache_bus_req    = dcache_bus_rd_req | dcache_bus_wr_req;
// data_mem_type 带有 bug16 的 stale cached 防护：上一拍 cached 刚完成、这一拍
// fresh uncached 到来时，DCache 仍先占住 data 口一拍，避免 uncached 被错接进 DCache。
// CACOP 可能从 uncached 映射地址发出，但 DCache 产生的 dirty writeback
// 仍必须走 cache_data_* 到 AXI bridge，不能被 CPU 访问属性挡掉。
wire dcache_owns_data_port = data_mem_type | dcache_cacop_any | dcache_cacop_resp | dcache_bus_req;
// CPU uncached 只有在 DCache/CACOP 不占用 data 口时才能直通 AXI bridge。
wire cpu_uncached_req    = cpu_data_req & ~dcache_owns_data_port;
wire cpu_uncached_rd_req = cpu_uncached_req & ~cpu_data_wr;
wire cpu_uncached_wr_req = cpu_uncached_req &  cpu_data_wr;
wire [31:0] cache_data_addr = cpu_data_addr;

assign cache_data_tag    = cache_data_addr[31:12];
assign cache_data_index  = cache_data_addr[11: 4];
assign cache_data_offset = cache_data_addr[ 3: 0];

assign cache_data_req    = dcache_bus_req | cpu_uncached_rd_req | cpu_uncached_wr_req;
assign cache_data_wr     = dcache_bus_wr_req | cpu_uncached_wr_req;
assign cache_data_rd_len = dcache_bus_rd_req ? 8'h03
                                             : 8'h00;
assign cache_data_rd_addr= dcache_bus_rd_req ? cache_data_rd_addr_c
                                             : cpu_data_addr; // Bug17: 使用精确字节地址；ARSIZE 已按 CPU 访问宽度生成
assign cache_data_rd_size= dcache_bus_rd_req ? 3'b010              // cached burst 每拍 1 word
                                             : {1'b0, cpu_data_size}; // uncached 使用 CPU 原始访问宽度

assign cache_data_wr_len   = dcache_bus_wr_req ? 8'h03
                                               : 8'h00;
assign cache_data_wr_addr  = dcache_bus_wr_req ? cache_data_wr_addr_c
                                               : cpu_data_addr;
assign cache_data_wr_wstrb = dcache_bus_wr_req ? cache_data_wr_wstrb_c
                                               : cpu_data_wstrb;
assign cache_data_wr_data  = dcache_bus_wr_req ? cache_data_wr_data_c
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
    .inst_sram_addr   (cpu_inst_addr   ),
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
    .op       (1'b0                ),
    .index    (cache_inst_index    ),
    .tag      (cache_inst_tag      ),
    .offset   (cache_inst_offset   ),
    .wstrb    (4'b0                ),
    .wdata    (32'b0               ),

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
