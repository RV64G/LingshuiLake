// 存储桥：把缓存与非缓存请求转换为AXI五通道事务。

module sram_axi_bridge_2x1(                                                                         // 定义 sram_axi_bridge_2x1 模块。
    input  wire         aclk      ,                                                                 // 声明模块端口 aclk。
    input  wire         aresetn   ,   //low active
    
    // with ICache
    input  wire        cache_inst_req       ,                                                       // 声明模块端口 cache_inst_req。
    input  wire        cache_inst_wr        ,                                                       // 声明模块端口 cache_inst_wr。
    input  wire [ 7:0] cache_inst_rd_len    ,                                                       // 声明模块端口 cache_inst_rd_len。
    input  wire [31:0] cache_inst_rd_addr   ,                                                       // 声明模块端口 cache_inst_rd_addr。
    output wire        cache_inst_rd_rdy    ,                                                       // 声明模块端口 cache_inst_rd_rdy。
    output wire        cache_inst_ret_valid ,                                                       // 声明模块端口 cache_inst_ret_valid。
    output wire        cache_inst_ret_last  ,                                                       // 声明模块端口 cache_inst_ret_last。
    output wire [31:0] cache_inst_ret_data  ,                                                       // 声明模块端口 cache_inst_ret_data。
    input  wire [ 7:0] cache_inst_wr_len    ,                                                       // 声明模块端口 cache_inst_wr_len。
    input  wire [31:0] cache_inst_wr_addr   ,                                                       // 声明模块端口 cache_inst_wr_addr。
    input  wire [ 3:0] cache_inst_wr_wstrb  ,                                                       // 声明模块端口 cache_inst_wr_wstrb。
    input  wire[127:0] cache_inst_wr_data   ,                                                       // 声明模块端口 cache_inst_wr_data。
    output wire        cache_inst_wr_rdy    ,                                                       // 声明模块端口 cache_inst_wr_rdy。
    
    // with DCache
    input  wire        cache_data_req       ,                                                       // 声明模块端口 cache_data_req。
    input  wire        cache_data_wr        ,                                                       // 声明模块端口 cache_data_wr。
    input  wire [ 7:0] cache_data_rd_len    ,                                                       // 声明模块端口 cache_data_rd_len。
    input  wire [31:0] cache_data_rd_addr   ,                                                       // 声明模块端口 cache_data_rd_addr。
    input  wire [ 2:0] cache_data_rd_size   ,                                                       // 声明模块端口 cache_data_rd_size。
    output wire        cache_data_rd_rdy    ,                                                       // 声明模块端口 cache_data_rd_rdy。
    output wire        cache_data_ret_valid ,                                                       // 声明模块端口 cache_data_ret_valid。
    output wire        cache_data_ret_last  ,                                                       // 声明模块端口 cache_data_ret_last。
    output wire [31:0] cache_data_ret_data  ,                                                       // 声明模块端口 cache_data_ret_data。
    input  wire [ 7:0] cache_data_wr_len    ,                                                       // 声明模块端口 cache_data_wr_len。
    input  wire [31:0] cache_data_wr_addr   ,                                                       // 声明模块端口 cache_data_wr_addr。
    input  wire [ 3:0] cache_data_wr_wstrb  ,                                                       // 声明模块端口 cache_data_wr_wstrb。
    input  wire[127:0] cache_data_wr_data   ,                                                       // 声明模块端口 cache_data_wr_data。
    output wire        cache_data_wr_rdy    ,                                                       // 声明模块端口 cache_data_wr_rdy。

    //to CPU
    output wire        data_sram_addr_ok    ,                                                       // 声明模块端口 data_sram_addr_ok。
    output wire        data_sram_data_ok    ,                                                       // 声明模块端口 data_sram_data_ok。
    output wire        busy             ,                                                           // 声明模块端口 busy。
    // AXI????:
    //ar
    output wire [ 3:0]  arid      ,                                                                 // 声明模块端口 arid。
    output wire [31:0]  araddr    ,                                                                 // 声明模块端口 araddr。
    output wire [ 7:0]  arlen     , //0
    output wire [ 2:0]  arsize    ,                                                                 // 声明模块端口 arsize。
    output wire [ 1:0]  arburst   , //0b01
    output wire [ 1:0]  arlock    , //0
    output wire [ 3:0]  arcache   , //0
    output wire [ 2:0]  arprot    , //0
    output wire         arvalid   ,                                                                 // 声明模块端口 arvalid。
    input  wire         arready   ,                                                                 // 声明模块端口 arready。
    //r
    input  wire [ 3:0]  rid       ,                                                                 // 声明模块端口 rid。
    input  wire [31:0]  rdata     ,                                                                 // 声明模块端口 rdata。
    input  wire [ 1:0]  rresp     , //????
    input  wire         rlast     , //?????
    input  wire         rvalid    ,                                                                 // 声明模块端口 rvalid。
    output wire         rready    ,                                                                 // 声明模块端口 rready。
    //aw
    output wire [ 3:0]  awid      , //1
    output wire [31:0]  awaddr    ,                                                                 // 声明模块端口 awaddr。
    output wire [ 7:0]  awlen     , //0
    output wire [ 2:0]  awsize    ,                                                                 // 声明模块端口 awsize。
    output wire [ 1:0]  awburst   , //0b01
    output wire [ 1:0]  awlock    , //0
    output wire [ 3:0]  awcache   , //0
    output wire [ 2:0]  awprot    , //0
    output wire         awvalid   ,                                                                 // 声明模块端口 awvalid。
    input  wire         awready   ,                                                                 // 声明模块端口 awready。
    //w
    output wire [ 3:0]  wid       , //1
    output wire [31:0]  wdata     ,                                                                 // 声明模块端口 wdata。
    output wire [ 3:0]  wstrb     ,                                                                 // 声明模块端口 wstrb。
    output wire         wlast     , //1
    output wire         wvalid    ,                                                                 // 声明模块端口 wvalid。
    input  wire         wready    ,                                                                 // 声明模块端口 wready。
    //b
    input  wire [ 3:0]  bid       , //????
    input  wire [ 1:0]  bresp     , //????
    input  wire         bvalid    ,                                                                 // 声明模块端口 bvalid。
    output wire         bready                                                                      // 声明模块端口 bready。
);
wire        clk;                                                                                    // 声明内部信号 clk。
wire reset;                                                                                         // 声明内部信号 reset。
assign clk = aclk;                                                                                  // 组合生成 clk。
assign reset = ~aresetn;                                                                            // 组合生成 reset。

//to cache
reg  [ 3:0] rid_r;                                                                                  // 声明内部信号 rid_r。
reg         rlast_r;                                                                                // 声明内部信号 rlast_r。
reg         arvalid_r;                                                                              // 声明内部信号 arvalid_r。
reg  [ 3:0] arid_r;                                                                                 // 声明内部信号 arid_r。
reg         wr_buffer_valid;                                                                        // 声明内部信号 wr_buffer_valid。
// Bug10: buffer AW params alongside write data so deferred AW can fire
reg  [31:0] wr_buf_addr;                                                                            // 声明内部信号 wr_buf_addr。
reg  [ 7:0] wr_buf_len;                                                                             // 声明内部信号 wr_buf_len。
reg         wr_buf_burst;                                                                           // 声明内部信号 wr_buf_burst。
reg  [ 3:0] wr_buf_strb;                                                                            // 声明内部信号 wr_buf_strb。
reg  [ 2:0] wr_buf_size;                                                                            // 声明内部信号 wr_buf_size。

// rid_r/rlast_r are managed entirely in the ar/r always block below.

assign cache_inst_ret_last = rlast_r & (rid_r == 4'b0);                                             // 组合生成 cache_inst_ret_last。

assign cache_data_ret_last = rlast_r & (rid_r == 4'b1);                                             // 组合生成 cache_data_ret_last。
// Treat wr_rdy as "no outstanding write" so CACOP writeback can wait until
// the AXI B response has drained before software starts a DMA that reads RAM.
assign cache_data_wr_rdy   = ~wr_buffer_valid & ~wr_valid & ~awvalid_r &                            // 组合生成 cache_data_wr_rdy。
                             ~wvalid_r & ~bready_r;
assign cache_inst_wr_rdy   = 1'b1;  // ICache never writes

// AXI AWSIZE must match the effective MMIO store width.  Some board devices
// such as the SPI controller reject a byte-lane write if it is tagged as a
// word-size transfer even when WSTRB is one-hot.
function [2:0] single_write_size;
    input [3:0] strb;                                                                               // 声明模块端口 strb。
    begin
        single_write_size = ((strb == 4'b0001) ||
                             (strb == 4'b0010) ||
                             (strb == 4'b0100) ||
                             (strb == 4'b1000)) ? 3'b000 :
                            ((strb == 4'b0011) ||
                             (strb == 4'b1100)) ? 3'b001 :
                                                   3'b010;
    end
endfunction

function [2:0] data_write_size;
    input [7:0] len;                                                                                // 声明模块端口 len。
    input [3:0] strb;                                                                               // 声明模块端口 strb。
    begin
        data_write_size = (len != 8'b0) ? 3'b010 : single_write_size(strb);                         // 在当前组合过程设置 data_write_size。
    end
endfunction

//burst for chche line
reg [127:0] wr_buffer;                                                                              // 声明内部信号 wr_buffer。
reg         wr_burst;                                                                               // 声明内部信号 wr_burst。
reg [  3:0] wr_cnt; // meanwhile plays a role as wr_we
reg         wr_last;                                                                                // 声明内部信号 wr_last。

// ar
reg [31:0]  araddr_r ;                                                                              // 声明内部信号 araddr_r。
reg [ 2:0]  arsize_r ;                                                                              // 声明内部信号 arsize_r。
reg [ 7:0]  arlen_r  ;                                                                              // 声明内部信号 arlen_r。
//r_r
reg         rready_r ;                                                                              // 声明内部信号 rready_r。
reg [31:0]  r1_rdata ;                                                                              // 声明内部信号 r1_rdata。
reg [31:0]  r2_rdata ;                                                                              // 声明内部信号 r2_rdata。
reg         r1_data_ok_r;                                                                           // 声明内部信号 r1_data_ok_r。
reg         r2_data_ok_r;                                                                           // 声明内部信号 r2_data_ok_r。
reg [ 3:0]  r1_id;                                                                                  // 声明内部信号 r1_id。
reg         r1_valid;                                                                               // 声明内部信号 r1_valid。
reg [ 3:0]  r2_id;                                                                                  // 声明内部信号 r2_id。
reg         r2_valid;                                                                               // 声明内部信号 r2_valid。
reg         r1_filled_after_r2;  // Bug5: track fill order for same-ID routing
//aw_r
reg [31:0]  awaddr_r ;                                                                              // 声明内部信号 awaddr_r。
reg [ 2:0]  awsize_r ;                                                                              // 声明内部信号 awsize_r。
reg         awvalid_r;                                                                              // 声明内部信号 awvalid_r。
reg [ 7:0]  awlen_r;                                                                                // 声明内部信号 awlen_r。
//w_r
reg [ 3:0]  wstrb_r  ;                                                                              // 声明内部信号 wstrb_r。
reg         wvalid_r ;                                                                              // 声明内部信号 wvalid_r。
//b_r
reg         bready_r ;                                                                              // 声明内部信号 bready_r。

//states
reg  wr_valid;                                                                                      // 声明内部信号 wr_valid。
wire reading;                                                                                       // 声明内部信号 reading。
wire writing;                                                                                       // 声明内部信号 writing。
wire [31:0] sram_addr;                                                                              // 声明内部信号 sram_addr。
wire [ 7:0] cache_r_len;                                                                            // 声明内部信号 cache_r_len。

//ar
wire r_req_d;                                                                                       // 声明内部信号 r_req_d。
wire r_req_i;                                                                                       // 声明内部信号 r_req_i。
wire r_req;                                                                                         // 声明内部信号 r_req。
// Bug6 fix: prevent duplicate AXI read requests from the same cache.
// The ICache/DCache rd_req_r stays HIGH across REPLACE→REFILL, so the
// bridge could accept the same request twice into r1 and r2.  The phantom
// second response later interferes with subsequent misses.  Guard each
// request source: if a slot already holds a request with that ID, reject.
wire icache_already_pending = (r1_valid && r1_id==4'b0) || (r2_valid && r2_id==4'b0);               // 声明内部信号 r2_valid、r2_id、b0。
wire dcache_already_pending = (r1_valid && r1_id==4'b1) || (r2_valid && r2_id==4'b1);               // 声明内部信号 r2_valid、r2_id、b1。
wire read_slots_full = r1_valid & r2_valid;                                                         // 声明内部信号 read_slots_full、r1_valid、r2_valid。

// cache把rd_rdy当成“bridge可以接收读”的提前许可，而不是严格的valid&ready fire。
// 因此rd_rdy不能依赖本拍rd_req已经拉高，否则每次miss都会多等一拍。
// 但真正压入AR通道的fire必须由同一组优先级条件派生，避免bridge发了请求而
// cache没有看到rd_rdy、仍停在REPLACE态。
wire bridge_can_issue_read = ~arvalid_r && ~busy && ~read_slots_full;                               // 声明内部信号 arvalid_r、busy、read_slots_full。
wire data_read_raw         = cache_data_req & ~cache_data_wr;                                       // 声明内部信号 data_read_raw、cache_data_req、cache_data_wr。
wire inst_read_raw         = cache_inst_req & ~cache_inst_wr;                                       // 声明内部信号 inst_read_raw、cache_inst_req、cache_inst_wr。
wire data_read_candidate   = data_read_raw & ~dcache_already_pending;                               // 声明内部信号 data_read_candidate、data_read_raw、dcache_already_pending。
wire inst_read_candidate   = inst_read_raw & ~icache_already_pending;                               // 声明内部信号 inst_read_candidate、inst_read_raw、icache_already_pending。
wire data_read_write_conflict = wr_valid && data_read_candidate && (cache_data_rd_addr == awaddr_r); // 声明内部信号 data_read_candidate、cache_data_rd_addr、awaddr_r。
wire data_read_ready       = bridge_can_issue_read && ~dcache_already_pending && ~data_read_write_conflict; // 声明内部信号 bridge_can_issue_read、dcache_already_pending、data_read_write_conflict。
wire inst_read_ready       = bridge_can_issue_read && ~icache_already_pending && ~data_read_candidate; // 声明内部信号 bridge_can_issue_read、icache_already_pending、data_read_candidate。
wire data_read_fire        = data_read_raw && data_read_ready;                                      // 声明内部信号 data_read_fire、data_read_raw、data_read_ready。
wire inst_read_fire        = inst_read_raw && inst_read_ready;                                      // 声明内部信号 inst_read_fire、inst_read_raw、inst_read_ready。

// Bug3 fix: rd_rdy uses internal state, not arready (avoids circular dependency).
// Bug6 fix: also gate on *_already_pending; each cache can only have one read miss pending.
assign cache_inst_rd_rdy = inst_read_ready;                                                         // 组合生成 cache_inst_rd_rdy。
assign cache_data_rd_rdy = data_read_ready;                                                         // 组合生成 cache_data_rd_rdy。
assign r_req_d = data_read_fire;                                                                    // 组合生成 r_req_d。
assign r_req_i = inst_read_fire;                                                                    // 组合生成 r_req_i。
assign r_req   = r_req_d || r_req_i;                                                                // 组合生成 r_req。
wire [ 3:0] sram_id;                                                                                // 声明内部信号 sram_id。
wire [ 2:0] sram_size;                                                                              // 声明内部信号 sram_size。
assign sram_id   = r_req_d ? 4'b1 : 4'b0;                                                           // 组合生成 sram_id。
assign sram_size = r_req_d ? cache_data_rd_size  // Bug17: use actual size for data reads
                 : r_req_i ? 3'b010              // ICache: always word
                           : 3'b000;
assign sram_addr = r_req_d ? cache_data_rd_addr                                                     // 组合生成 sram_addr。
                 : r_req_i ? cache_inst_rd_addr
                           : 32'b0;
assign cache_r_len = r_req_d ? cache_data_rd_len                                                    // 组合生成 cache_r_len。
                   : r_req_i ? cache_inst_rd_len
                             : 8'b0;

//w/r states
assign reading = read_slots_full;                                                                   // 组合生成 reading。
assign writing = ~read_slots_full && data_read_write_conflict;                                      // 组合生成 writing。

assign busy = reading | writing;                                                                    // 组合生成 busy。

// write_buffer valid
// Bug10 fix: also capture AW params so deferred AW can fire after wr_valid clears
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        wr_buffer_valid <= 1'b0;                                                                    // 时钟沿更新 wr_buffer_valid。
        wr_buffer <= 128'b0;                                                                        // 时钟沿更新 wr_buffer。
    end
    else if(cache_data_wr_rdy & cache_data_req & cache_data_wr) begin                               // 条件成立时执行该分支。
        wr_buffer_valid <= 1'b1;                                                                    // 时钟沿更新 wr_buffer_valid。
        wr_buffer       <= cache_data_wr_data;                                                      // 时钟沿更新 wr_buffer。
        wr_buf_addr     <= cache_data_wr_addr;                                                      // 时钟沿更新 wr_buf_addr。
        wr_buf_len      <= cache_data_wr_len;                                                       // 时钟沿更新 wr_buf_len。
        wr_buf_burst    <= |cache_data_wr_len;                                                      // 时钟沿更新 wr_buf_burst。
        wr_buf_strb     <= cache_data_wr_wstrb;                                                     // 时钟沿更新 wr_buf_strb。
        wr_buf_size     <= data_write_size(cache_data_wr_len, cache_data_wr_wstrb);                 // 时钟沿更新 wr_buf_size。
    end
    // Bug12 fix: clear wr_buffer_valid at LAST W beat, not AW handshake.
    // Old code cleared at AW handshake, which let DCache overwrite wr_buffer
    // while previous write's W beats were still reading from it → data corruption.
    else if(wr_buffer_valid && wvalid_r && wready && wr_last) begin                                 // 条件成立时执行该分支。
        wr_buffer_valid <= 1'b0;                                                                    // 时钟沿更新 wr_buffer_valid。
    end
end

// Bug5: same-ID response routing priority
wire same_id_r2_priority = r1_valid && r2_valid && (r1_id == r2_id) && r1_filled_after_r2;          // 声明内部信号 r1_id、r2_id、r1_filled_after_r2。

// ar/r state
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        arvalid_r <= 1'b0;                                                                          // 时钟沿更新 arvalid_r。
        rready_r  <= 1'b0;                                                                          // 时钟沿更新 rready_r。
        r1_valid  <= 1'b0;                                                                          // 时钟沿更新 r1_valid。
        r2_valid  <= 1'b0;                                                                          // 时钟沿更新 r2_valid。
        r1_data_ok_r <= 1'b0;                                                                       // 时钟沿更新 r1_data_ok_r。
        r2_data_ok_r <= 1'b0;                                                                       // 时钟沿更新 r2_data_ok_r。
        arlen_r   <= 8'b0;                                                                          // 时钟沿更新 arlen_r。
        r1_filled_after_r2 <= 1'b0;                                                                 // 时钟沿更新 r1_filled_after_r2。
        rid_r     <= 4'b0;                                                                          // 时钟沿更新 rid_r。
        rlast_r   <= 1'b0;                                                                          // 时钟沿更新 rlast_r。
    end
    else begin
        //ar
        //2. ask for read done(r1)
        if(arvalid_r && arready && ~r1_valid) begin                                                 // 条件成立时执行该分支。
            arvalid_r <= 1'b0;                                                                      // 时钟沿更新 arvalid_r。
            r1_valid  <= 1'b1;                                                                      // 时钟沿更新 r1_valid。
            r1_id     <= arid_r;                                                                    // 时钟沿更新 r1_id。
            r1_filled_after_r2 <= 1'b1;  // Bug5: r1 is newer
        end
        //2. ask for read done(r2)
        else if(arvalid_r && arready && ~r2_valid) begin                                            // 条件成立时执行该分支。
            arvalid_r <= 1'b0;                                                                      // 时钟沿更新 arvalid_r。
            r2_valid  <= 1'b1;                                                                      // 时钟沿更新 r2_valid。
            r2_id     <= arid_r;                                                                    // 时钟沿更新 r2_id。
            r1_filled_after_r2 <= 1'b0;  // Bug5: r2 is newer, r1 is older
        end
        //0. ask for read
        else if(~arvalid_r && r_req) begin // data proior than inst
            arvalid_r <= 1'b1;                                                                      // 时钟沿更新 arvalid_r。
            arid_r    <= sram_id;                                                                   // 时钟沿更新 arid_r。
            arsize_r  <= sram_size;                                                                 // 时钟沿更新 arsize_r。
            araddr_r  <= sram_addr;                                                                 // 时钟沿更新 araddr_r。
            arlen_r   <= cache_r_len;                                                               // 时钟沿更新 arlen_r。
        end
        
        //r
        // Bug5: when both slots have same ID and r1 is newer, route to r2 first
        //3.1 read done (Bug4: add r1_valid/r2_valid checks)
        if(rready_r && rvalid && r1_valid && (rid==r1_id) && !same_id_r2_priority) begin            // 条件成立时执行该分支。
            r1_data_ok_r <= 1'b1;                                                                   // 时钟沿更新 r1_data_ok_r。
            if(rlast) begin                                                                         // 条件成立时执行该分支。
                rlast_r <= 1'b1;                                                                    // 时钟沿更新 rlast_r。
                rid_r   <= rid;                                                                     // 时钟沿更新 rid_r。
                if(~r2_valid) begin                                                                 // 条件成立时执行该分支。
                    rready_r <= 1'b0;                                                               // 时钟沿更新 rready_r。
                end
            end
            r1_rdata <= rdata;                                                                      // 时钟沿更新 r1_rdata。
        end
        else if(rready_r && rvalid && r2_valid && (rid==r2_id)) begin                               // 条件成立时执行该分支。
            r2_data_ok_r <= 1'b1;                                                                   // 时钟沿更新 r2_data_ok_r。
            if(rlast) begin                                                                         // 条件成立时执行该分支。
                rlast_r <= 1'b1;                                                                    // 时钟沿更新 rlast_r。
                rid_r   <= rid;                                                                     // 时钟沿更新 rid_r。
                if(~r1_valid) begin                                                                 // 条件成立时执行该分支。
                    rready_r <= 1'b0;                                                               // 时钟沿更新 rready_r。
                end
            end
            r2_rdata <= rdata;                                                                      // 时钟沿更新 r2_rdata。
        end
        //1. ready to read
        else if(arvalid_r && arready) begin                                                         // 条件成立时执行该分支。
            rready_r <= 1'b1;                                                                       // 时钟沿更新 rready_r。
        end
        // edge case: need rready but always 0 (Bug2: add parentheses)
        else if(~rready_r && (r1_valid | r2_valid)) begin                                           // 条件成立时执行该分支。
            rready_r <= 1'b1;                                                                       // 时钟沿更新 rready_r。
        end
        
        //3.2 one clk read done
        if(r1_data_ok_r && ~(rvalid & (rid==r1_id))) begin                                          // 条件成立时执行该分支。
            r1_data_ok_r <= 1'b0;                                                                   // 时钟沿更新 r1_data_ok_r。
            if(rlast_r) begin                                                                       // 条件成立时执行该分支。
                r1_valid <= 1'b0;                                                                   // 时钟沿更新 r1_valid。
                if(~rlast | ~rvalid)  // Bug1: check rvalid before using rlast
                    rlast_r  <= 1'b0;                                                               // 时钟沿更新 rlast_r。
            end
        end
        if(r2_data_ok_r && ~(rvalid & (rid==r2_id))) begin                                          // 条件成立时执行该分支。
            r2_data_ok_r <= 1'b0;                                                                   // 时钟沿更新 r2_data_ok_r。
            if(rlast_r) begin                                                                       // 条件成立时执行该分支。
                r2_valid <= 1'b0;                                                                   // 时钟沿更新 r2_valid。
                if(~rlast | ~rvalid)  // Bug1: check rvalid before using rlast
                    rlast_r  <= 1'b0;                                                               // 时钟沿更新 rlast_r。
            end
        end
    end
end
//ar
assign data_sram_addr_ok = ((arid_r==4'b1) && (arvalid_r & arready)) || awvalid_r & awready;        // 组合生成 data_sram_addr_ok。

//r
assign data_sram_data_ok = (r1_valid && (r1_id==4'b1)) ? r1_data_ok_r                               // 组合生成 data_sram_data_ok。
                         : (r2_valid && (r2_id==4'b1)) ? r2_data_ok_r
                         : (bid == 4'b1)               ? bready_r && bvalid
                                                       : 1'b0;

assign cache_data_ret_valid = (r1_valid && (r1_id==4'b1)) ? r1_data_ok_r                            // 组合生成 cache_data_ret_valid。
                            : (r2_valid && (r2_id==4'b1)) ? r2_data_ok_r
                                                          : 1'b0;
                                          //: awvalid_r && awready;
assign cache_inst_ret_valid = (r1_valid && (r1_id==4'b0)) ? r1_data_ok_r                            // 组合生成 cache_inst_ret_valid。
                            : (r2_valid && (r2_id==4'b0)) ? r2_data_ok_r
                                                          : 1'b0;
                                          //: awvalid_r && awready;
// Bug6 fix: ret_data MUX must mirror ret_valid MUX (check ID, not just data_ok_r)
// Without this, when r1=DCache(id=1) and r2=ICache(id=0) both have data_ok,
// ICache gets r1's DCache data instead of r2's ICache data.
assign cache_data_ret_data = (r1_valid && r1_id==4'b1 && r1_data_ok_r) ? r1_rdata                   // 组合生成 cache_data_ret_data。
                           : (r2_valid && r2_id==4'b1 && r2_data_ok_r) ? r2_rdata
                                                                       : 32'b0;
assign cache_inst_ret_data = (r1_valid && r1_id==4'b0 && r1_data_ok_r) ? r1_rdata                   // 组合生成 cache_inst_ret_data。
                           : (r2_valid && r2_id==4'b0 && r2_data_ok_r) ? r2_rdata
                                                                       : 32'b0;

//aw w b
wire wr_req_i;                                                                                      // 声明内部信号 wr_req_i。
wire wr_req_d;                                                                                      // 声明内部信号 wr_req_d。
wire wr_req;                                                                                        // 声明内部信号 wr_req。
assign wr_req_i = ~wr_valid && (cache_inst_req & cache_inst_wr);                                    // 组合生成 wr_req_i。
assign wr_req_d = ~wr_valid && cache_data_wr_rdy && (cache_data_req & cache_data_wr);               // 组合生成 wr_req_d。
assign wr_req = wr_req_d || wr_req_i;                                                               // 组合生成 wr_req。

wire[ 2:0] wr_size;                                                                                 // 声明内部信号 wr_size。
wire[31:0] wr_addr;                                                                                 // 声明内部信号 wr_addr。
reg [ 3:0] aw_strb;                                                                                 // 声明内部信号 aw_strb。
wire[ 7:0] cache_w_len;                                                                             // 声明内部信号 cache_w_len。
wire       aw_burst;                                                                                // 声明内部信号 aw_burst。
reg        aw_burst_r;                                                                              // 声明内部信号 aw_burst_r。

assign wr_size = wr_req_d ? data_write_size(cache_data_wr_len, cache_data_wr_wstrb)                 // 组合生成 wr_size。
               : wr_req_i ? 3'b010
                          : 3'b000;
assign wr_addr = wr_req_d ? cache_data_wr_addr                                                      // 组合生成 wr_addr。
               : wr_req_i ? cache_inst_wr_addr
                          : 32'b0;

assign cache_w_len = wr_req_d ? cache_data_wr_len                                                   // 组合生成 cache_w_len。
                   : wr_req_i ? cache_inst_wr_len
                              : 8'b0;
assign aw_burst = |cache_w_len;                                                                     // 组合生成 aw_burst。

always @(posedge clk)begin                                                                          // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        awvalid_r <= 1'b0;                                                                          // 时钟沿更新 awvalid_r。
        wvalid_r  <= 1'b0;                                                                          // 时钟沿更新 wvalid_r。
        bready_r  <= 1'b0;                                                                          // 时钟沿更新 bready_r。
        wr_valid  <= 1'b0;                                                                          // 时钟沿更新 wr_valid。
        wr_burst  <= 1'b0;                                                                          // 时钟沿更新 wr_burst。
        wr_cnt    <= 4'b0000;                                                                       // 时钟沿更新 wr_cnt。
        aw_strb   <= 4'b0;                                                                          // 时钟沿更新 aw_strb。
    end
    else begin
        //aw w
        //writing
        if(wvalid_r && wready) begin                                                                // 条件成立时执行该分支。
            if(wr_burst) begin                                                                      // 条件成立时执行该分支。
                case(wr_cnt)                                                                        // 按 wr_cnt 选择处理路径。
                    4'b0001: wr_cnt <= 4'b0010;
                    4'b0010: wr_cnt <= 4'b0100;
                    4'b0100: begin
                        wr_cnt  <= 4'b1000;                                                         // 时钟沿更新 wr_cnt。
                        wr_last <= 1'b1;                                                            // 时钟沿更新 wr_last。
                    end
                    4'b1000: begin
                        wr_cnt  <= 4'b0000;                                                         // 时钟沿更新 wr_cnt。
                        wr_last <= 1'b0;                                                            // 时钟沿更新 wr_last。
                        wvalid_r<= 1'b0;                                                            // 时钟沿更新 wvalid_r。
                    end
                    4'b0000: ;
                    default: begin
                        // wr_cnt是one-hot beat计数；非法编码时回到空闲计数。
                        wr_cnt  <= 4'b0000;                                                         // 时钟沿更新 wr_cnt。
                        wr_last <= 1'b0;                                                            // 时钟沿更新 wr_last。
                    end
                endcase
            end
            else begin
                wr_cnt   <= 4'b0000;                                                                // 时钟沿更新 wr_cnt。
                wvalid_r <= 1'b0;                                                                   // 时钟沿更新 wvalid_r。
                wr_last  <= 1'b0;                                                                   // 时钟沿更新 wr_last。
            end
        end
        //ask for writing end && writing begin
        else if(awvalid_r && awready) begin                                                         // 条件成立时执行该分支。
            awvalid_r <= 1'b0;                                                                      // 时钟沿更新 awvalid_r。
            wvalid_r  <= 1'b1;                                                                      // 时钟沿更新 wvalid_r。
            bready_r  <= 1'b1;                                                                      // 时钟沿更新 bready_r。
            wstrb_r   <= aw_strb;                                                                   // 时钟沿更新 wstrb_r。
            wr_burst  <= aw_burst_r;                                                                // 时钟沿更新 wr_burst。
            wr_cnt    <= 4'b0001;                                                                   // 时钟沿更新 wr_cnt。
            wr_valid  <= 1'b1;                                                                      // 时钟沿更新 wr_valid。
            wr_last   <= ~aw_burst_r;                                                               // 时钟沿更新 wr_last。
        end
        //ask for writing start
        else if(wr_req) begin                                                                       // 条件成立时执行该分支。
            awvalid_r <= 1'b1;                                                                      // 时钟沿更新 awvalid_r。
            awsize_r  <= wr_size;                                                                   // 时钟沿更新 awsize_r。
            awaddr_r  <= wr_addr;                                                                   // 时钟沿更新 awaddr_r。
            awlen_r   <= cache_w_len;                                                               // 时钟沿更新 awlen_r。
            aw_burst_r<= aw_burst;                                                                  // 时钟沿更新 aw_burst_r。
            aw_strb   <= cache_data_wr_wstrb;                                                       // 时钟沿更新 aw_strb。
        end
        // Bug10 fix: deferred AW — buffer was filled while previous write
        // was in W/B phase (wr_valid=1), so awvalid_r was never set.
        // Now that the previous write completed, start AW from buffered params.
        else if(wr_buffer_valid && ~wr_valid && ~awvalid_r) begin                                   // 条件成立时执行该分支。
            awvalid_r  <= 1'b1;                                                                     // 时钟沿更新 awvalid_r。
            awsize_r   <= wr_buf_size;                                                              // 时钟沿更新 awsize_r。
            awaddr_r   <= wr_buf_addr;                                                              // 时钟沿更新 awaddr_r。
            awlen_r    <= wr_buf_len;                                                               // 时钟沿更新 awlen_r。
            aw_burst_r <= wr_buf_burst;                                                             // 时钟沿更新 aw_burst_r。
            aw_strb    <= wr_buf_strb;                                                              // 时钟沿更新 aw_strb。
        end

        //b
        // end of teh writing
        if(bready_r && bvalid && (bid==4'b1)) begin                                                 // 条件成立时执行该分支。
            bready_r <= 1'b0;                                                                       // 时钟沿更新 bready_r。
            wr_valid <= 1'b0;                                                                       // 时钟沿更新 wr_valid。
        end
    end
end

//burst for chcheline
assign arlen   = arlen_r;                                                                           // 组合生成 arlen。
assign arburst = 2'b01;                                                                             // 组合生成 arburst。
assign wlast   = wr_last;                                                                           // 组合生成 wlast。
assign awlen   = awlen_r;                                                                           // 组合生成 awlen。
assign awburst = 2'b01;                                                                             // 组合生成 awburst。


//AXI?????????????????????Q??
assign arid    = arid_r   ;                                                                         // 组合生成 arid。
assign araddr  = araddr_r ;                                                                         // 组合生成 araddr。
assign arsize  = arsize_r ;                                                                         // 组合生成 arsize。
assign arvalid = arvalid_r;                                                                         // 组合生成 arvalid。
assign rready  = rready_r ;                                                                         // 组合生成 rready。
assign awaddr  = awaddr_r ;                                                                         // 组合生成 awaddr。
assign awsize  = awsize_r ;                                                                         // 组合生成 awsize。
assign awvalid = awvalid_r;                                                                         // 组合生成 awvalid。
assign wdata   = wr_cnt[0] ? wr_buffer[ 31: 0]                                                      // 组合生成 wdata。
               : wr_cnt[1] ? wr_buffer[ 63:32]
               : wr_cnt[2] ? wr_buffer[ 95:64]
               : wr_cnt[3] ? wr_buffer[127:96]
                           : 32'h0000;
assign wstrb   = wstrb_r  ;                                                                         // 组合生成 wstrb。
assign wvalid  = wvalid_r ;                                                                         // 组合生成 wvalid。
assign bready  = bready_r ;                                                                         // 组合生成 bready。

// DEBUG: bridge trace for ICache requests
// Track when ICache has a pending request and bridge state
assign arlock  = 2'b0;                                                                              // 组合生成 arlock。
assign arcache = 4'b0;                                                                              // 组合生成 arcache。
assign arprot  = 3'b0;                                                                              // 组合生成 arprot。
assign awid    = 4'b1;                                                                              // 组合生成 awid。
assign awlock  = 2'b0;                                                                              // 组合生成 awlock。
assign awcache = 4'b0;                                                                              // 组合生成 awcache。
assign awprot  = 3'b0;                                                                              // 组合生成 awprot。
assign wid     = 4'b1;                                                                              // 组合生成 wid。

endmodule
