module sram_axi_bridge_blocking(
    input  wire         aclk      ,
    input  wire         aresetn   ,

    input  wire         cache_inst_req       ,
    input  wire         cache_inst_wr        ,
    input  wire [ 7:0]  cache_inst_rd_len    ,
    input  wire [31:0]  cache_inst_rd_addr   ,
    output wire         cache_inst_rd_rdy    ,
    output wire         cache_inst_ret_valid ,
    output wire         cache_inst_ret_last  ,
    output wire [31:0]  cache_inst_ret_data  ,
    input  wire [ 7:0]  cache_inst_wr_len    ,
    input  wire [31:0]  cache_inst_wr_addr   ,
    input  wire [ 3:0]  cache_inst_wr_wstrb  ,
    input  wire [127:0] cache_inst_wr_data   ,
    output wire         cache_inst_wr_rdy    ,

    input  wire         cache_data_req       ,
    input  wire         cache_data_wr        ,
    input  wire [ 7:0]  cache_data_rd_len    ,
    input  wire [31:0]  cache_data_rd_addr   ,
    input  wire [ 2:0]  cache_data_rd_size   ,
    output wire         cache_data_rd_rdy    ,
    output wire         cache_data_ret_valid ,
    output wire         cache_data_ret_last  ,
    output wire [31:0]  cache_data_ret_data  ,
    input  wire [ 7:0]  cache_data_wr_len    ,
    input  wire [31:0]  cache_data_wr_addr   ,
    input  wire [ 3:0]  cache_data_wr_wstrb  ,
    input  wire [127:0] cache_data_wr_data   ,
    output wire         cache_data_wr_rdy    ,

    output wire         data_sram_addr_ok    ,
    output wire         data_sram_data_ok    ,
    output wire         busy                 ,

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

    input  wire [ 3:0]  rid       ,
    input  wire [31:0]  rdata     ,
    input  wire [ 1:0]  rresp     ,
    input  wire         rlast     ,
    input  wire         rvalid    ,
    output wire         rready    ,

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

    output wire [ 3:0]  wid       ,
    output wire [31:0]  wdata     ,
    output wire [ 3:0]  wstrb     ,
    output wire         wlast     ,
    output wire         wvalid    ,
    input  wire         wready    ,

    input  wire [ 3:0]  bid       ,
    input  wire [ 1:0]  bresp     ,
    input  wire         bvalid    ,
    output wire         bready    ,

    output wire         debug_r1_valid      ,
    output wire         debug_r2_valid      ,
    output wire         debug_wr_valid      ,
    output wire         debug_arvalid_r     ,
    output wire         debug_wvalid_r      ,
    output wire [ 3:0]  debug_r1_id         ,
    output wire [ 7:0]  debug_r1_addr_hi    ,
    output wire         debug_wr_buf_valid  ,
    output wire         debug_awvalid_r     ,
    output wire         debug_cache_data_wr ,
    output wire         debug_cache_data_req,
    output wire         debug_wr_req
);

localparam [2:0] ST_IDLE       = 3'd0;
localparam [2:0] ST_READ_ADDR  = 3'd1;
localparam [2:0] ST_READ_DATA  = 3'd2;
localparam [2:0] ST_WRITE_ADDR = 3'd3;
localparam [2:0] ST_WRITE_DATA = 3'd4;
localparam [2:0] ST_WRITE_RESP = 3'd5;

reg [2:0]   state;
reg         arvalid_r;
reg [3:0]   arid_r;
reg [31:0]  araddr_r;
reg [7:0]   arlen_r;
reg [2:0]   arsize_r;
reg         rready_r;
reg         awvalid_r;
reg [31:0]  awaddr_r;
reg [7:0]   awlen_r;
reg [2:0]   awsize_r;
reg         wvalid_r;
reg         bready_r;
reg [7:0]   write_beat;

reg         pending_is_data;
reg         pending_is_write;
reg [3:0]   pending_id;
reg [31:0]  pending_addr;
reg [7:0]   pending_len;
reg [127:0] pending_wdata;
reg [3:0]   pending_wstrb;

wire idle_state;
wire data_write_req;
wire data_read_req;
wire inst_read_req;
wire read_fire;
wire write_last_beat;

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

assign idle_state     = (state == ST_IDLE);
assign data_write_req = cache_data_req &  cache_data_wr;
assign data_read_req  = cache_data_req & ~cache_data_wr;
assign inst_read_req  = cache_inst_req & ~cache_inst_wr;
assign read_fire      = rready_r & rvalid & (rid == pending_id);
assign write_last_beat = (write_beat == pending_len);

assign cache_data_wr_rdy = idle_state;
assign cache_inst_wr_rdy = 1'b1;
assign cache_data_rd_rdy = idle_state & ~data_write_req;
assign cache_inst_rd_rdy = idle_state & ~cache_data_req;

assign cache_data_ret_valid = read_fire &  pending_is_data;
assign cache_inst_ret_valid = read_fire & ~pending_is_data;
assign cache_data_ret_last  = cache_data_ret_valid & rlast;
assign cache_inst_ret_last  = cache_inst_ret_valid & rlast;
assign cache_data_ret_data  = rdata;
assign cache_inst_ret_data  = rdata;

assign data_sram_addr_ok = pending_is_data &
                           (((state == ST_READ_ADDR)  & arvalid_r & arready) |
                            ((state == ST_WRITE_ADDR) & awvalid_r & awready));
assign data_sram_data_ok = (pending_is_data & ~pending_is_write & read_fire) |
                           (pending_is_data &  pending_is_write & bready_r & bvalid);

assign busy = ~idle_state;

assign arid    = arid_r;
assign araddr  = araddr_r;
assign arlen   = arlen_r;
assign arsize  = arsize_r;
assign arburst = 2'b01;
assign arlock  = 2'b00;
assign arcache = 4'b0000;
assign arprot  = 3'b000;
assign arvalid = arvalid_r;
assign rready  = rready_r;

assign awid    = 4'b0001;
assign awaddr  = awaddr_r;
assign awlen   = awlen_r;
assign awsize  = awsize_r;
assign awburst = 2'b01;
assign awlock  = 2'b00;
assign awcache = 4'b0000;
assign awprot  = 3'b000;
assign awvalid = awvalid_r;

assign wid     = 4'b0001;
assign wdata   = (write_beat[1:0] == 2'b00) ? pending_wdata[ 31:  0] :
                 (write_beat[1:0] == 2'b01) ? pending_wdata[ 63: 32] :
                 (write_beat[1:0] == 2'b10) ? pending_wdata[ 95: 64] :
                                               pending_wdata[127: 96];
assign wstrb   = pending_wstrb;
assign wlast   = wvalid_r & write_last_beat;
assign wvalid  = wvalid_r;
assign bready  = bready_r;

assign debug_r1_valid       = (state == ST_READ_DATA);
assign debug_r2_valid       = 1'b0;
assign debug_wr_valid       = (state == ST_WRITE_DATA) | (state == ST_WRITE_RESP);
assign debug_arvalid_r      = arvalid_r;
assign debug_wvalid_r       = wvalid_r;
assign debug_r1_id          = pending_id;
assign debug_r1_addr_hi     = pending_addr[31:24];
assign debug_wr_buf_valid   = pending_is_write & ~idle_state;
assign debug_awvalid_r      = awvalid_r;
assign debug_cache_data_wr  = cache_data_wr;
assign debug_cache_data_req = cache_data_req;
assign debug_wr_req         = data_write_req;

always @(posedge aclk) begin
    if(~aresetn) begin
        state            <= ST_IDLE;
        arvalid_r        <= 1'b0;
        arid_r           <= 4'b0;
        araddr_r         <= 32'b0;
        arlen_r          <= 8'b0;
        arsize_r         <= 3'b0;
        rready_r         <= 1'b0;
        awvalid_r        <= 1'b0;
        awaddr_r         <= 32'b0;
        awlen_r          <= 8'b0;
        awsize_r         <= 3'b0;
        wvalid_r         <= 1'b0;
        bready_r         <= 1'b0;
        write_beat       <= 8'b0;
        pending_is_data  <= 1'b0;
        pending_is_write <= 1'b0;
        pending_id       <= 4'b0;
        pending_addr     <= 32'b0;
        pending_len      <= 8'b0;
        pending_wdata    <= 128'b0;
        pending_wstrb    <= 4'b0;
    end
    else begin
        case(state)
            ST_IDLE: begin
                arvalid_r <= 1'b0;
                rready_r  <= 1'b0;
                awvalid_r <= 1'b0;
                wvalid_r  <= 1'b0;
                bready_r  <= 1'b0;
                write_beat <= 8'b0;
                if(data_write_req) begin
                    state            <= ST_WRITE_ADDR;
                    pending_is_data  <= 1'b1;
                    pending_is_write <= 1'b1;
                    pending_id       <= 4'b0001;
                    pending_addr     <= cache_data_wr_addr;
                    pending_len      <= cache_data_wr_len;
                    pending_wdata    <= cache_data_wr_data;
                    pending_wstrb    <= cache_data_wr_wstrb;
                    awvalid_r        <= 1'b1;
                    awaddr_r         <= cache_data_wr_addr;
                    awlen_r          <= cache_data_wr_len;
                    awsize_r         <= data_write_size(cache_data_wr_len, cache_data_wr_wstrb);
                end
                else if(data_read_req) begin
                    state            <= ST_READ_ADDR;
                    pending_is_data  <= 1'b1;
                    pending_is_write <= 1'b0;
                    pending_id       <= 4'b0001;
                    pending_addr     <= cache_data_rd_addr;
                    pending_len      <= cache_data_rd_len;
                    arvalid_r        <= 1'b1;
                    arid_r           <= 4'b0001;
                    araddr_r         <= cache_data_rd_addr;
                    arlen_r          <= cache_data_rd_len;
                    arsize_r         <= cache_data_rd_size;
                end
                else if(inst_read_req) begin
                    state            <= ST_READ_ADDR;
                    pending_is_data  <= 1'b0;
                    pending_is_write <= 1'b0;
                    pending_id       <= 4'b0000;
                    pending_addr     <= cache_inst_rd_addr;
                    pending_len      <= cache_inst_rd_len;
                    arvalid_r        <= 1'b1;
                    arid_r           <= 4'b0000;
                    araddr_r         <= cache_inst_rd_addr;
                    arlen_r          <= cache_inst_rd_len;
                    arsize_r         <= 3'b010;
                end
            end

            ST_READ_ADDR: begin
                if(arvalid_r & arready) begin
                    arvalid_r <= 1'b0;
                    rready_r  <= 1'b1;
                    state     <= ST_READ_DATA;
                end
            end

            ST_READ_DATA: begin
                if(read_fire & rlast) begin
                    rready_r <= 1'b0;
                    state    <= ST_IDLE;
                end
            end

            ST_WRITE_ADDR: begin
                if(awvalid_r & awready) begin
                    awvalid_r  <= 1'b0;
                    wvalid_r   <= 1'b1;
                    write_beat <= 8'b0;
                    state      <= ST_WRITE_DATA;
                end
            end

            ST_WRITE_DATA: begin
                if(wvalid_r & wready) begin
                    if(write_last_beat) begin
                        wvalid_r <= 1'b0;
                        bready_r <= 1'b1;
                        state    <= ST_WRITE_RESP;
                    end
                    else begin
                        write_beat <= write_beat + 8'd1;
                    end
                end
            end

            ST_WRITE_RESP: begin
                if(bready_r & bvalid) begin
                    bready_r <= 1'b0;
                    state    <= ST_IDLE;
                end
            end

            default: begin
                state <= ST_IDLE;
            end
        endcase
    end
end

endmodule
