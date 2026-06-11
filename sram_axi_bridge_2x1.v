module sram_axi_bridge_2x1(
    input  wire         aclk      ,
    input  wire         aresetn   ,   //low active
    
    // with ICache
    input  wire        cache_inst_req       ,
    input  wire        cache_inst_wr        ,
    input  wire [ 7:0] cache_inst_rd_len    ,
    input  wire [31:0] cache_inst_rd_addr   ,
    output wire        cache_inst_rd_rdy    ,
    output wire        cache_inst_ret_valid ,
    output wire        cache_inst_ret_last  ,
    output wire [31:0] cache_inst_ret_data  ,
    input  wire [ 7:0] cache_inst_wr_len    ,
    input  wire [31:0] cache_inst_wr_addr   ,
    input  wire [ 3:0] cache_inst_wr_wstrb  ,
    input  wire[127:0] cache_inst_wr_data   ,
    output wire        cache_inst_wr_rdy    ,
    
    // with DCache
    input  wire        cache_data_req       ,
    input  wire        cache_data_wr        ,
    input  wire [ 7:0] cache_data_rd_len    ,
    input  wire [31:0] cache_data_rd_addr   ,
    input  wire [ 2:0] cache_data_rd_size   ,
    output wire        cache_data_rd_rdy    ,
    output wire        cache_data_ret_valid ,
    output wire        cache_data_ret_last  ,
    output wire [31:0] cache_data_ret_data  ,
    input  wire [ 7:0] cache_data_wr_len    ,
    input  wire [31:0] cache_data_wr_addr   ,
    input  wire [ 3:0] cache_data_wr_wstrb  ,
    input  wire[127:0] cache_data_wr_data   ,
    output wire        cache_data_wr_rdy    ,

    //to CPU
    output wire        data_sram_addr_ok    ,
    output wire        data_sram_data_ok    ,
    output wire        busy             ,
    // AXI????:
    //ar
    output wire [ 3:0]  arid      , 
    output wire [31:0]  araddr    ,
    output wire [ 7:0]  arlen     , //0
    output wire [ 2:0]  arsize    ,
    output wire [ 1:0]  arburst   , //0b01
    output wire [ 1:0]  arlock    , //0
    output wire [ 3:0]  arcache   , //0
    output wire [ 2:0]  arprot    , //0
    output wire         arvalid   ,
    input  wire         arready   ,
    //r
    input  wire [ 3:0]  rid       ,
    input  wire [31:0]  rdata     ,
    input  wire [ 1:0]  rresp     , //????
    input  wire         rlast     , //?????
    input  wire         rvalid    ,
    output wire         rready    ,
    //aw
    output wire [ 3:0]  awid      , //1
    output wire [31:0]  awaddr    ,
    output wire [ 7:0]  awlen     , //0
    output wire [ 2:0]  awsize    ,
    output wire [ 1:0]  awburst   , //0b01
    output wire [ 1:0]  awlock    , //0
    output wire [ 3:0]  awcache   , //0
    output wire [ 2:0]  awprot    , //0
    output wire         awvalid   ,
    input  wire         awready   ,
    //w
    output wire [ 3:0]  wid       , //1
    output wire [31:0]  wdata     ,
    output wire [ 3:0]  wstrb     ,
    output wire         wlast     , //1
    output wire         wvalid    ,
    input  wire         wready    ,
    //b
    input  wire [ 3:0]  bid       , //????
    input  wire [ 1:0]  bresp     , //????
    input  wire         bvalid    ,
    output wire         bready    ,

    // ILA 观测信号
    output wire         debug_r1_valid,
    output wire         debug_r2_valid,
    output wire         debug_wr_valid,
    output wire         debug_arvalid_r,
    output wire         debug_wvalid_r,
    output wire [ 3:0]  debug_r1_id,
    output wire [ 7:0]  debug_r1_addr_hi,
    output wire         debug_wr_buf_valid,
    output wire         debug_awvalid_r,
    output wire         debug_cache_data_wr,
    output wire         debug_cache_data_req,
    output wire         debug_wr_req
);
wire        clk;
wire reset;
assign clk = aclk;
assign reset = ~aresetn;

//to cache
reg  [ 3:0] rid_r;
reg         rlast_r;
reg         arvalid_r;
reg  [ 3:0] arid_r;
reg         wr_buffer_valid;
// Bug10: buffer AW params alongside write data so deferred AW can fire
reg  [31:0] wr_buf_addr;
reg  [ 7:0] wr_buf_len;
reg         wr_buf_burst;
reg  [ 3:0] wr_buf_strb;
reg  [ 2:0] wr_buf_size;

// rid_r/rlast_r are managed entirely in the ar/r always block below.

// Bug3 fix: rd_rdy uses internal state, not arready (avoids circular dependency)
// Bug6 fix: also gate on *_already_pending — don't signal "ready" while an old
// response for the same cache is still draining in r1/r2.  Otherwise the cache
// enters REFILL and consumes phantom ret_valid from the draining response.
assign cache_inst_rd_rdy   = ~arvalid_r && ~busy && ~(cache_data_req & ~cache_data_wr) && ~icache_already_pending;
assign cache_inst_ret_last = rlast_r & (rid_r == 4'b0);

assign cache_data_rd_rdy   = ~arvalid_r && ~busy && ~dcache_already_pending;
assign cache_data_ret_last = rlast_r & (rid_r == 4'b1);
// Treat wr_rdy as "no outstanding write" so CACOP writeback can wait until
// the AXI B response has drained before software starts a DMA that reads RAM.
assign cache_data_wr_rdy   = ~wr_buffer_valid & ~wr_valid & ~awvalid_r &
                             ~wvalid_r & ~bready_r;
assign cache_inst_wr_rdy   = 1'b1;  // ICache never writes

// AXI AWSIZE must match the effective MMIO store width.  Some board devices
// such as the SPI controller reject a byte-lane write if it is tagged as a
// word-size transfer even when WSTRB is one-hot.
function [2:0] single_write_size;
    input [3:0] strb;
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
    input [7:0] len;
    input [3:0] strb;
    begin
        data_write_size = (len != 8'b0) ? 3'b010 : single_write_size(strb);
    end
endfunction

//burst for chche line
reg [127:0] wr_buffer;
reg         wr_burst;
reg [  3:0] wr_cnt; // meanwhile plays a role as wr_we
reg         do_wr;
reg         do_rd;
reg         wr_last;

// ar
reg [31:0]  araddr_r ;
reg [ 2:0]  arsize_r ;
reg [ 7:0]  arlen_r  ;
//r_r
reg         rready_r ;
reg [31:0]  r1_addr;
reg [31:0]  r2_addr;
reg [31:0]  r1_rdata ;
reg [31:0]  r2_rdata ;
reg         r1_data_ok_r;
reg         r2_data_ok_r;
reg [ 3:0]  r1_id;
reg         r1_valid;
reg [ 3:0]  r2_id;
reg         r2_valid;
reg [ 7:0]  r1_len;
reg [ 7:0]  r2_len;
reg         r1_filled_after_r2;  // Bug5: track fill order for same-ID routing
//aw_r
reg [31:0]  awaddr_r ;
reg [ 2:0]  awsize_r ;
reg         awvalid_r;
reg [ 7:0]  awlen_r;
//w_r
reg [ 3:0]  wstrb_r  ;
reg         wvalid_r ;
//b_r
reg         bready_r ;

//states
reg  wr_valid;
wire reading;
wire writing;
wire [31:0] sram_addr;
wire [ 7:0] cache_r_len;

//ar
wire r_req_d;
wire r_req_i;
wire r_req;
// Bug6 fix: prevent duplicate AXI read requests from the same cache.
// The ICache/DCache rd_req_r stays HIGH across REPLACE→REFILL, so the
// bridge could accept the same request twice into r1 and r2.  The phantom
// second response later interferes with subsequent misses.  Guard each
// request source: if a slot already holds a request with that ID, reject.
wire icache_already_pending = (r1_valid && r1_id==4'b0) || (r2_valid && r2_id==4'b0);
wire dcache_already_pending = (r1_valid && r1_id==4'b1) || (r2_valid && r2_id==4'b1);
wire read_slots_full = r1_valid & r2_valid;
wire data_read_candidate = cache_data_req & ~cache_data_wr & ~dcache_already_pending;
wire inst_read_candidate = cache_inst_req & ~cache_inst_wr & ~icache_already_pending;
wire data_read_write_conflict = wr_valid && data_read_candidate && (cache_data_rd_addr == awaddr_r);
assign r_req_d = ~read_slots_full && data_read_candidate && ~data_read_write_conflict;
assign r_req_i = ~read_slots_full && ~data_read_candidate && inst_read_candidate;
assign r_req   = r_req_d || r_req_i;
wire [ 3:0] sram_id;
wire [ 2:0] sram_size;
assign sram_id   = r_req_d ? 4'b1 : 4'b0;
assign sram_size = r_req_d ? cache_data_rd_size  // Bug17: use actual size for data reads
                 : r_req_i ? 3'b010              // ICache: always word
                           : 3'b000;
assign sram_addr = r_req_d ? cache_data_rd_addr
                 : r_req_i ? cache_inst_rd_addr
                           : 32'b0;
assign cache_r_len = r_req_d ? cache_data_rd_len
                   : r_req_i ? cache_inst_rd_len
                             : 8'b0;

//w/r states
assign reading = read_slots_full;
assign writing = ~read_slots_full && data_read_write_conflict;

assign busy = reading | writing;

// write_buffer valid
// Bug10 fix: also capture AW params so deferred AW can fire after wr_valid clears
always @(posedge clk) begin
    if(reset) begin
        wr_buffer_valid <= 1'b0;
        wr_buffer <= 128'b0;
    end
    else if(cache_data_wr_rdy & cache_data_req & cache_data_wr) begin
        wr_buffer_valid <= 1'b1;
        wr_buffer       <= cache_data_wr_data;
        wr_buf_addr     <= cache_data_wr_addr;
        wr_buf_len      <= cache_data_wr_len;
        wr_buf_burst    <= |cache_data_wr_len;
        wr_buf_strb     <= cache_data_wr_wstrb;
        wr_buf_size     <= data_write_size(cache_data_wr_len, cache_data_wr_wstrb);
    end
    // Bug12 fix: clear wr_buffer_valid at LAST W beat, not AW handshake.
    // Old code cleared at AW handshake, which let DCache overwrite wr_buffer
    // while previous write's W beats were still reading from it → data corruption.
    else if(wr_buffer_valid && wvalid_r && wready && wr_last) begin
        wr_buffer_valid <= 1'b0;
    end
end

// Bug5: same-ID response routing priority
wire same_id_r2_priority = r1_valid && r2_valid && (r1_id == r2_id) && r1_filled_after_r2;

// ar/r state
always @(posedge clk) begin
    if(reset) begin
        arvalid_r <= 1'b0;
        rready_r  <= 1'b0;
        r1_valid  <= 1'b0;
        r2_valid  <= 1'b0;
        r1_data_ok_r <= 1'b0;
        r2_data_ok_r <= 1'b0;
        arlen_r   <= 8'b0;
        r1_len    <= 8'b0;
        r2_len    <= 8'b0;
        r1_filled_after_r2 <= 1'b0;
        rid_r     <= 4'b0;
        rlast_r   <= 1'b0;
    end
    else begin
        //ar
        //2. ask for read done(r1)
        if(arvalid_r && arready && ~r1_valid) begin
            arvalid_r <= 1'b0;
            r1_valid  <= 1'b1;
            r1_addr   <= araddr_r;
            r1_id     <= arid_r;
            r1_len    <= arlen_r;
            r1_filled_after_r2 <= 1'b1;  // Bug5: r1 is newer
        end
        //2. ask for read done(r2)
        else if(arvalid_r && arready && ~r2_valid) begin
            arvalid_r <= 1'b0;
            r2_valid  <= 1'b1;
            r2_addr   <= araddr_r;
            r2_id     <= arid_r;
            r2_len    <= arlen_r;
            r1_filled_after_r2 <= 1'b0;  // Bug5: r2 is newer, r1 is older
        end
        //0. ask for read
        else if(~arvalid_r && r_req) begin // data proior than inst
            arvalid_r <= 1'b1;
            arid_r    <= sram_id;
            arsize_r  <= sram_size;
            araddr_r  <= sram_addr;
            arlen_r   <= cache_r_len;
        end
        
        //r
        // Bug5: when both slots have same ID and r1 is newer, route to r2 first
        //3.1 read done (Bug4: add r1_valid/r2_valid checks)
        if(rready_r && rvalid && r1_valid && (rid==r1_id) && !same_id_r2_priority) begin
            r1_data_ok_r <= 1'b1;
            if(rlast) begin
                rlast_r <= 1'b1;
                rid_r   <= rid;
                if(~r2_valid) begin
                    rready_r <= 1'b0;
                end
            end
            r1_rdata <= rdata;
        end
        else if(rready_r && rvalid && r2_valid && (rid==r2_id)) begin
            r2_data_ok_r <= 1'b1;
            if(rlast) begin
                rlast_r <= 1'b1;
                rid_r   <= rid;
                if(~r1_valid) begin
                    rready_r <= 1'b0;
                end
            end
            r2_rdata <= rdata;
        end
        //1. ready to read
        else if(arvalid_r && arready) begin
            rready_r <= 1'b1;
        end
        // edge case: need rready but always 0 (Bug2: add parentheses)
        else if(~rready_r && (r1_valid | r2_valid)) begin
            rready_r <= 1'b1;
        end
        
        //3.2 one clk read done
        if(r1_data_ok_r && ~(rvalid & (rid==r1_id))) begin
            r1_data_ok_r <= 1'b0;
            if(rlast_r) begin
                r1_valid <= 1'b0;
                if(~rlast | ~rvalid)  // Bug1: check rvalid before using rlast
                    rlast_r  <= 1'b0;
            end
        end
        if(r2_data_ok_r && ~(rvalid & (rid==r2_id))) begin
            r2_data_ok_r <= 1'b0;
            if(rlast_r) begin
                r2_valid <= 1'b0;
                if(~rlast | ~rvalid)  // Bug1: check rvalid before using rlast
                    rlast_r  <= 1'b0;
            end
        end
    end
end
//ar
assign data_sram_addr_ok = ((arid_r==4'b1) && (arvalid_r & arready)) || awvalid_r & awready;

//r
assign data_sram_data_ok = (r1_valid && (r1_id==4'b1)) ? r1_data_ok_r
                         : (r2_valid && (r2_id==4'b1)) ? r2_data_ok_r
                         : (bid == 4'b1)               ? bready_r && bvalid
                                                       : 1'b0;

assign cache_data_ret_valid = (r1_valid && (r1_id==4'b1)) ? r1_data_ok_r
                            : (r2_valid && (r2_id==4'b1)) ? r2_data_ok_r
                                                          : 1'b0;
                                          //: awvalid_r && awready;
assign cache_inst_ret_valid = (r1_valid && (r1_id==4'b0)) ? r1_data_ok_r
                            : (r2_valid && (r2_id==4'b0)) ? r2_data_ok_r
                                                          : 1'b0;
                                          //: awvalid_r && awready;
// Bug6 fix: ret_data MUX must mirror ret_valid MUX (check ID, not just data_ok_r)
// Without this, when r1=DCache(id=1) and r2=ICache(id=0) both have data_ok,
// ICache gets r1's DCache data instead of r2's ICache data.
assign cache_data_ret_data = (r1_valid && r1_id==4'b1 && r1_data_ok_r) ? r1_rdata
                           : (r2_valid && r2_id==4'b1 && r2_data_ok_r) ? r2_rdata
                                                                       : 32'b0;
assign cache_inst_ret_data = (r1_valid && r1_id==4'b0 && r1_data_ok_r) ? r1_rdata
                           : (r2_valid && r2_id==4'b0 && r2_data_ok_r) ? r2_rdata
                                                                       : 32'b0;

//aw w b
wire wr_req_i;
wire wr_req_d;
wire wr_req;
assign wr_req_i = ~wr_valid && (cache_inst_req & cache_inst_wr);
assign wr_req_d = ~wr_valid && cache_data_wr_rdy && (cache_data_req & cache_data_wr);
assign wr_req = wr_req_d || wr_req_i;

assign debug_r1_valid       = r1_valid;
assign debug_r2_valid       = r2_valid;
assign debug_wr_valid       = wr_valid;
assign debug_arvalid_r      = arvalid_r;
assign debug_wvalid_r       = wvalid_r;
assign debug_r1_id          = r1_id;
assign debug_r1_addr_hi     = r1_addr[31:24];
assign debug_wr_buf_valid   = wr_buffer_valid;
assign debug_awvalid_r      = awvalid_r;
assign debug_cache_data_wr  = cache_data_wr;
assign debug_cache_data_req = cache_data_req;
assign debug_wr_req         = wr_req;
wire[ 2:0] wr_size;
wire[31:0] wr_addr;
reg [ 3:0] aw_strb;
wire[ 7:0] cache_w_len;
wire       aw_burst;
reg        aw_burst_r;

assign wr_size = wr_req_d ? data_write_size(cache_data_wr_len, cache_data_wr_wstrb)
               : wr_req_i ? 3'b010
                          : 3'b000;
assign wr_addr = wr_req_d ? cache_data_wr_addr
               : wr_req_i ? cache_inst_wr_addr
                          : 32'b0;

assign cache_w_len = wr_req_d ? cache_data_wr_len
                   : wr_req_i ? cache_inst_wr_len
                              : 8'b0;
assign aw_burst = |cache_w_len;

always @(posedge clk)begin
    if(reset) begin
        awvalid_r <= 1'b0;
        wvalid_r  <= 1'b0;
        bready_r  <= 1'b0;
        wr_valid  <= 1'b0;
        wr_burst  <= 1'b0;
        wr_cnt    <= 4'b0000;
        aw_strb   <= 4'b0;
    end
    else begin
        //aw w
        //writing
        if(wvalid_r && wready) begin
            if(wr_burst) begin
                case(wr_cnt)
                    4'b0001: wr_cnt <= 4'b0010;
                    4'b0010: wr_cnt <= 4'b0100;
                    4'b0100: begin
                        wr_cnt  <= 4'b1000;
                        wr_last <= 1'b1;
                    end
                    4'b1000: begin
                        wr_cnt  <= 4'b0000;
                        wr_last <= 1'b0;
                        wvalid_r<= 1'b0;
                    end
                    4'b0000: ;
                    default: begin
                        // wr_cnt是one-hot beat计数；非法编码时回到空闲计数。
                        wr_cnt  <= 4'b0000;
                        wr_last <= 1'b0;
                    end
                endcase
            end
            else begin
                wr_cnt   <= 4'b0000;
                wvalid_r <= 1'b0;
                wr_last  <= 1'b0;
            end
        end
        //ask for writing end && writing begin
        else if(awvalid_r && awready) begin
            awvalid_r <= 1'b0;
            wvalid_r  <= 1'b1;
            bready_r  <= 1'b1;
            wstrb_r   <= aw_strb;
            wr_burst  <= aw_burst_r;
            wr_cnt    <= 4'b0001;
            wr_valid  <= 1'b1;
            wr_last   <= ~aw_burst_r;
        end
        //ask for writing start
        else if(wr_req) begin
            awvalid_r <= 1'b1;
            awsize_r  <= wr_size;
            awaddr_r  <= wr_addr;
            awlen_r   <= cache_w_len;
            aw_burst_r<= aw_burst;
            aw_strb   <= cache_data_wr_wstrb;
        end
        // Bug10 fix: deferred AW — buffer was filled while previous write
        // was in W/B phase (wr_valid=1), so awvalid_r was never set.
        // Now that the previous write completed, start AW from buffered params.
        else if(wr_buffer_valid && ~wr_valid && ~awvalid_r) begin
            awvalid_r  <= 1'b1;
            awsize_r   <= wr_buf_size;
            awaddr_r   <= wr_buf_addr;
            awlen_r    <= wr_buf_len;
            aw_burst_r <= wr_buf_burst;
            aw_strb    <= wr_buf_strb;
        end

        //b
        // end of teh writing
        if(bready_r && bvalid && (bid==4'b1)) begin
            bready_r <= 1'b0;
            wr_valid <= 1'b0;
        end
    end
end

//burst for chcheline
assign arlen   = arlen_r;
assign arburst = 2'b01;
assign wlast   = wr_last;
assign awlen   = awlen_r;
assign awburst = 2'b01;


//AXI?????????????????????Q??
assign arid    = arid_r   ;
assign araddr  = araddr_r ;
assign arsize  = arsize_r ;
assign arvalid = arvalid_r;
assign rready  = rready_r ;
assign awaddr  = awaddr_r ;
assign awsize  = awsize_r ;
assign awvalid = awvalid_r;
assign wdata   = wr_cnt[0] ? wr_buffer[ 31: 0]
               : wr_cnt[1] ? wr_buffer[ 63:32]
               : wr_cnt[2] ? wr_buffer[ 95:64]
               : wr_cnt[3] ? wr_buffer[127:96]
                           : 32'h0000;
assign wstrb   = wstrb_r  ;
assign wvalid  = wvalid_r ;
assign bready  = bready_r ;

// DEBUG: bridge trace for ICache requests
// Track when ICache has a pending request and bridge state
assign arlock  = 2'b0;
assign arcache = 4'b0;
assign arprot  = 3'b0;
assign awid    = 4'b1;
assign awlock  = 2'b0;
assign awcache = 4'b0;
assign awprot  = 3'b0;
assign wid     = 4'b1;

endmodule
