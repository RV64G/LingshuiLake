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


module cache #(
    parameter IS_ICACHE = 0
)(
    input  wire         clk,
    input  wire         resetn,
    //to CPU
    input  wire         valid,
    input  wire         op,
    input  wire [ 7:0]  index,
    input  wire [19:0]  tag,
    input  wire [ 3:0]  offset,
    input  wire [ 3:0]  wstrb,
    input  wire [31:0]  wdata,
    output wire         addr_ok,
    output wire         data_ok,
    output wire [31:0]  rdata,
    //CACOP
    input  wire         cacop_valid,
    input  wire [ 1:0]  cacop_op,
    output wire         cacop_stall,
    //IBAR full icache invalidation (only used when IS_ICACHE=1)
    input  wire         ibar_flush,

    //to AXI
    output wire         rd_req,
    output wire [ 2:0]  rd_type,
    output wire [31:0]  rd_addr,
    input  wire         rd_rdy,
    input  wire         ret_valid,
    input  wire         ret_last,
    input  wire [31:0]  ret_data,
    output wire         wr_req,
    output wire [ 2:0]  wr_type,
    output wire [31:0]  wr_addr,
    output wire [ 3:0]  wr_wstrb,
    output wire[127:0]  wr_data,
    input  wire         wr_rdy,

    // ILA 观测信号
    output wire [ 3:0]  dbg_main_state,
    output wire         dbg_write_state,
    output wire         dbg_read_out,
    output wire [ 3:0]  dbg_cacop_mode_r,
    output wire         dbg_addr_ok,
    output wire         dbg_data_ok,
    output wire         dbg_cacop_valid_in,
    output wire         dbg_cache_hit,
    output wire         dbg_way0_hit,
    output wire         dbg_way1_hit,
    output wire         dbg_way0_dirty,
    output wire         dbg_way1_dirty,
    output wire         dbg_inv_needs_wr,
    output wire         dbg_wr_req_raw,
    output wire [31:0]  dbg_wr_addr,
    output wire         dbg_cacop_tlb_inv_dirty,
    output wire         dbg_cacop_dir_inv_dirty,
    output wire         dbg_pending_way0_dirty,
    output wire         dbg_pending_way1_dirty
    );
wire        reset;
assign reset = ~resetn;

reg         addr_ok_r;
reg         data_ok_r;
reg         data_ok_f;
reg         data_ok_w;
reg         rd_req_r;

assign addr_ok = addr_ok_r;
// data_ok from three sources: main FSM hit (r), refill/cacop complete (f), write hit (w)
assign data_ok = data_ok_r | data_ok_f | data_ok_w;

// cache status
parameter [3:0] IDLE    = 4'b0000;
parameter [3:0] LOOKUP  = 4'b0001;
parameter [3:0] MISS    = 4'b0010;
parameter [3:0] REPLACE = 4'b0100;
parameter [3:0] WBWAIT  = 4'b0101; // wait for dirty CACOP writeback completion
parameter [3:0] REFILL  = 4'b1000;
parameter [3:0] INIT    = 4'b0011; // CACOP-INIT
parameter [3:0] PREINV  = 4'b0111; // CACOP-INV-step1
parameter [3:0] INV     = 4'b1111; // CACOP-INV-step2
parameter [3:0] IFLUSH  = 4'b1011; // IBAR full icache invalidation
parameter       WR_IDLE = 1'b0;
parameter       WR_WRT  = 1'b1;
wire        way0_hit;
wire        way1_hit;
wire        cache_hit;
reg  [ 3:0] main_state;
reg  [ 3:0] main_next_state;
reg         write_state;
reg         write_next_state;
wire        write_stall;

wire [ 3:0] cacop_mode; // 0001:init; 0010:index inv/wb; 0100:hit inv/wb
wire [ 3:0] cacop_mode_f;
reg  [ 3:0] cacop_mode_r;
wire        cacop_req_f;
wire        cacop_write_stall;

assign cacop_mode_f = cacop_valid ? ((cacop_op == 2'b00) ? 4'b0001
                                    :(cacop_op == 2'b01) ? 4'b0010
                                    :(cacop_op == 2'b10) ? 4'b0100
                                      /*2'b11*/          : 4'b0010)
                                  : 4'b0000;
assign cacop_req_f        = |cacop_mode_f;
assign cacop_write_stall  = cacop_req_f && (write_state == WR_WRT);
assign cacop_mode   = cacop_mode_f | cacop_mode_r;
assign cacop_stall  = ~(main_state == IDLE || main_state == INIT || main_state == INV
                        || main_state == IFLUSH);

// IBAR flush counter (iterates through all 256 indices to clear icache)
reg [8:0] ibar_flush_cnt; // 9 bits: counts 0..255, bit[8]=1 means done
wire      ibar_flushing = (main_state == IFLUSH);
reg       reset_flush_pending;

// CPU input signal
reg         rq_op;
reg  [ 7:0] rq_index;
reg  [19:0] rq_tag;
reg  [ 3:0] rq_offset;
reg  [ 3:0] rq_wstrb;
reg  [31:0] rq_wdata;
reg         read_out; //stall one clk in LOOKUP, to read new data to ways

assign dbg_main_state     = main_state;
assign dbg_write_state    = write_state;
assign dbg_read_out       = read_out;
assign dbg_cacop_mode_r   = cacop_mode_r;
assign dbg_addr_ok        = addr_ok;
assign dbg_data_ok        = data_ok;
assign dbg_cacop_valid_in = cacop_valid;
assign dbg_cache_hit      = cache_hit;

// cache output data
reg  [19:0] way0_tag;
reg  [19:0] way1_tag;
reg  [31:0] way0_data;
reg  [31:0] way1_data;
reg         way0_d;
reg         way1_d;
reg         way0_v;
reg         way1_v;

// write_buffer
reg         wb_way;
reg  [ 1:0] wb_bank;
reg  [ 7:0] wb_index;
reg  [ 3:0] wb_wstrb;
reg  [31:0] wb_wdata;

// current data with cache
wire [ 7:0] crt_index;
reg  [ 7:0] crt_index_r;

wire [20:0] crt_tagv0_in;
wire [20:0] crt_tagv0_out;
wire        crt_tagv0_we;

wire [20:0] crt_tagv1_in;
wire [20:0] crt_tagv1_out;
wire        crt_tagv1_we;

wire        crt_d0_in;
wire        crt_d0_out;
wire        crt_d0_we;

wire        crt_d1_in;
wire        crt_d1_out;
wire        crt_d1_we;

wire        w_d0_b0;
wire        w_d0_b1;
wire        w_d0_b2;
wire        w_d0_b3;
wire        w_d1_b0;
wire        w_d1_b1;
wire        w_d1_b2;
wire        w_d1_b3;

wire [31:0] crt_data0_b0_in;
wire [31:0] crt_data0_b1_in;
wire [31:0] crt_data0_b2_in;
wire [31:0] crt_data0_b3_in;

wire [31:0] crt_data1_b0_in;
wire [31:0] crt_data1_b1_in;
wire [31:0] crt_data1_b2_in;
wire [31:0] crt_data1_b3_in;

wire [31:0] crt_data0_b0_out;
wire [31:0] crt_data0_b1_out;
wire [31:0] crt_data0_b2_out;
wire [31:0] crt_data0_b3_out;

wire [31:0] crt_data1_b0_out;
wire [31:0] crt_data1_b1_out;
wire [31:0] crt_data1_b2_out;
wire [31:0] crt_data1_b3_out;

wire [ 3:0] crt_data0_b0_wstrb;
wire [ 3:0] crt_data0_b1_wstrb;
wire [ 3:0] crt_data0_b2_wstrb;
wire [ 3:0] crt_data0_b3_wstrb;

wire [ 3:0] crt_data1_b0_wstrb;
wire [ 3:0] crt_data1_b1_wstrb;
wire [ 3:0] crt_data1_b2_wstrb;
wire [ 3:0] crt_data1_b3_wstrb;

wire        f_d0_b0;
wire        f_d0_b1;
wire        f_d0_b2;
wire        f_d0_b3;
wire        f_d1_b0;
wire        f_d1_b1;
wire        f_d1_b2;
wire        f_d1_b3;

wire        need_write_back;
wire        lfsr_en;
wire        random_way;
wire        replace_way;
reg         replace_way_r;
reg  [ 3:0] refill_bank_we;
wire [31:0] refill_wdata_wr;
reg  [31:0] refill_wdata;

reg         init_tagv0_we;
reg         init_tagv1_we;

// hazard: addr_ok must NOT depend on valid (breaks combinational loop);
// write_stall is computed purely from address/op, independent of valid.
assign write_stall = ((main_state == LOOKUP) & rq_op
                     & ~op & (index == rq_index)
                     & (rq_offset[3:2] == offset[3:2]))
                  || ((write_state == WR_WRT)
                     & ~op & (index == wb_index)
                     & (wb_bank[1:0] == offset[3:2]));

// main state machine
// main_state register merged into Block C (sequential FSM block) below
// to avoid Verilator evaluation-order issues between separate always blocks
    // state control
always @(*) begin
    main_next_state = main_state;
    addr_ok_r       = 1'b0;
    data_ok_r       = 1'b0;
    init_tagv0_we   = 1'b0;
    init_tagv1_we   = 1'b0;
    case (main_state)
        IDLE:   begin
            if(reset_flush_pending || (ibar_flush & IS_ICACHE))begin
                main_next_state = IFLUSH;
            end
            else if(cacop_req_f)begin
                // 等待上一拍写命中真正落到 data/tag/dirty RAM 后再执行 CACOP。
                // 否则紧跟 store 的 hit-writeback 可能把旧 cache line 写回 DDR。
                if(!cacop_write_stall) begin
                    if(cacop_mode_f[0]) begin
                        main_next_state = INIT;
                    end
                    else begin
                        main_next_state = LOOKUP;
                    end
                    addr_ok_r = 1'b1;
                end
            end
            else if(~write_stall) begin
                addr_ok_r       = 1'b1;
                if(valid) begin
                    main_next_state = LOOKUP;
                end
            end
        end
        LOOKUP: begin
            //cache miss
            if(read_out && (cacop_mode_r[1] | cacop_mode_r[2])) begin
                main_next_state = PREINV;
            end
            else if(read_out & ~cache_hit) begin
                main_next_state = MISS;
            end
            //this is not write & next comes & has read out
            else if(read_out & cache_hit & ~rq_op & ~write_stall & ~cacop_valid) begin
                addr_ok_r       = 1'b1;  // ready regardless of valid
                if(valid) begin
                    main_next_state = LOOKUP;  // stay in LOOKUP only if new req arrives
                end else begin
                    main_next_state = IDLE;    // no new request, return to IDLE
                end
            end
            //everything done
            else if(read_out) begin
                main_next_state = IDLE;
            end
            //not read out yet
            else begin
                main_next_state = LOOKUP;
            end
            
            if(read_out & cache_hit & ~rq_op & ~(cacop_mode_r[1] | cacop_mode_r[2]))begin
                data_ok_r = 1'b1;
            end
        end
        INIT:   begin
            main_next_state = IDLE;
            init_tagv0_we = ~rq_offset[0];
            init_tagv1_we = rq_offset[0];
            data_ok_r = 1'b1;
        end
        IFLUSH: begin
            // Clear both ways at current counter index
            init_tagv0_we = 1'b1;
            init_tagv1_we = 1'b1;
            if (ibar_flush_cnt[8]) begin
                main_next_state = IDLE;
            end
        end
        MISS:   begin
            if(wr_rdy | ~need_write_back) begin
                main_next_state = REPLACE;
            end
        end
        PREINV: begin
            main_next_state = INV;
            
            if(cacop_mode_r[1]) begin
                init_tagv0_we = ~rq_offset[0];
                init_tagv1_we = rq_offset[0];
            end
            else begin
                if(way0_hit) begin
                    init_tagv0_we = 1'b1;
                end
                else if(way1_hit) begin
                    init_tagv1_we = 1'b1;
                end
            end
        end
        REPLACE:begin
            // Bug6 fix: removed "|| ret_valid" — phantom ret_valid from duplicate
            // AXI requests (caused by rd_req_r persisting across REPLACE→REFILL)
            // could trigger premature REFILL without sending a real read request.
            if(rd_rdy) begin
                main_next_state  = REFILL;
            end
        end
        INV:    begin
            if(inv_needs_wr) begin
                if(wr_rdy) begin
                    main_next_state = WBWAIT;
                end
            end
            else begin
                main_next_state = IDLE;
                data_ok_r       = 1'b1;
            end
        end
        WBWAIT: begin
            if(wr_rdy) begin
                main_next_state = IDLE;
                data_ok_r       = 1'b1;
            end
        end
        REFILL: begin
            // Use refill_bank_we for state transition instead of ret_last.
            // refill_bank_we uses __Vdly (stable during Verilator multi-pass
            // evaluation), preventing REFILL→IDLE within a single clock edge
            // which would clear data_ok_f before the IF stage consumes rdata.
            if(refill_bank_we == 4'b1000) begin
                main_next_state = IDLE;
            end
        end
        default: begin
            // 非法状态自恢复；正常状态枚举不会走到这里。
            main_next_state = IDLE;
        end
    endcase
end
    // operations
always @(posedge clk) begin
    if(reset) begin
        main_state <=  IDLE;
        rq_op     <=  1'b0;
        rq_index  <=  8'b0;
        rq_tag    <= 20'b0;
        rq_offset <=  4'b0;
        rq_wstrb  <=  4'b0;
        rq_wdata  <= 32'b0;
        way0_tag  <= 20'b0;
        way0_v    <=  1'b0;
        way0_data <= 32'b0;
        way0_d    <=  1'b0;
        way1_tag  <= 20'b0;
        way1_v    <=  1'b0;
        way1_data <= 32'b0;
        way1_d    <=  1'b0;
        rd_req_r  <=  1'b0;
        data_ok_f <=  1'b0;
        cacop_mode_r <= 4'b0;
        ibar_flush_cnt <= 9'd0;
        reset_flush_pending <= 1'b1; // Both I$ and D$ auto-sweep tagv on reset
    end
    else begin
        case (main_state)
            IDLE:   begin
                data_ok_f <= 1'b0;
                if(reset_flush_pending || (ibar_flush & IS_ICACHE)) begin
                    ibar_flush_cnt <= 9'd0;
                end
                rq_op     <= op;
                rq_index  <= index;
                rq_tag    <= tag;
                rq_offset <= offset;
                rq_wstrb  <= wstrb;
                rq_wdata  <= wdata;
                // NOTE: Do NOT clear way_data/way_v/way_tag/way_d here.
                // Multi-pass evaluation can process REFILL then IDLE
                // in the same clock edge, clearing data set by REFILL
                // before it is consumed. LOOKUP always overwrites these
                // from bank RAM output, so stale values are harmless.
                read_out  <=  1'b0;
                refill_bank_we <=  4'b0000;
                refill_wdata   <= 32'h0000;
                cacop_mode_r   <= cacop_mode_f;
                // IBAR flush: reset counter when entering IFLUSH
                if (ibar_flush & IS_ICACHE)
                    ibar_flush_cnt <= 9'd0;
            end
            LOOKUP: begin
                if(~read_out) begin
                    if(crt_index_r == rq_index) begin
                        read_out  <= 1'b1;
                        way0_tag  <= crt_tagv0_out[19:0];
                        way0_v    <= crt_tagv0_out[  20];
                        way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out
                                   : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                   : (rq_offset[3:2] == 2'b10) ? crt_data0_b2_out
                                 /*(rq_offset[3:2] == 2'b11)*/ : crt_data0_b3_out;
                        way0_d    <= crt_d0_out;
                        
                        way1_tag  <= crt_tagv1_out[19:0];
                        way1_v    <= crt_tagv1_out[  20];
                        way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out
                                   : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                   : (rq_offset[3:2] == 2'b10) ? crt_data1_b2_out
                                 /*(rq_offset[3:2] == 2'b11)*/ : crt_data1_b3_out;
                        way1_d    <= crt_d1_out;
                    end
                end
                // next is LOOKUP & this is not write & this is not cacop
                else if(read_out & cache_hit & valid && ~write_stall & ~rq_op & ~(cacop_mode_r[1] | cacop_mode_r[2])) begin 
                    rq_op     <= op;
                    rq_index  <= index;
                    rq_tag    <= tag;
                    rq_offset <= offset;
                    rq_wstrb  <= wstrb;
                    rq_wdata  <= wdata;
                    way0_tag  <= 20'b0;
                    way0_v    <=  1'b0;
                    way0_data <= 32'b0;
                    way0_d    <=  1'b0;
                    way1_tag  <= 20'b0;
                    way1_v    <=  1'b0;
                    way1_data <= 32'b0;
                    way1_d    <=  1'b0;
                    read_out  <=  1'b0;
                end
            end
            INIT:   begin
            end
            MISS:   begin
                replace_way_r <= replace_way;
            end
            PREINV: begin
                
            end
            REPLACE:begin
                refill_bank_we <= 4'b0000;
                rd_req_r       <= 1'b1;
                // Bug6 fix: removed ret_valid early-data handling in REPLACE.
                // Previously, phantom ret_valid from a prior duplicate request
                // would set bank_we=0001 and clear rd_req_r, causing the cache
                // to enter REFILL thinking it already received beat 0, while
                // never sending its own AXI read request → permanent stall.
            end
            INV:    begin
                if(!inv_needs_wr)
                    data_ok_f <= 1'b1;
            end
            WBWAIT: begin
                if(wr_rdy)
                    data_ok_f <= 1'b1;
            end
            IFLUSH: begin
                // Use the same sweep for software IBAR and for reset-time cleanup
                // so a soft reset also starts from clean tag/valid state.
                if (ibar_flush_cnt[8]) begin
                    ibar_flush_cnt <= 9'd0;
                    reset_flush_pending <= 1'b0;
                end else begin
                    ibar_flush_cnt <= ibar_flush_cnt + 9'd1;
                end
            end
            REFILL: begin
                // Bug6 fix: rd_req_r is cleared when first beat arrives (ret_valid).
                // Duplicate AXI requests are prevented at the bridge level via
                // icache_already_pending / dcache_already_pending guards.
                if(ret_valid) rd_req_r <= 1'b0;
                // load
                way0_tag  <= crt_tagv0_out[19:0];
                way0_v    <= crt_tagv0_out[  20];
                way0_d    <= crt_d0_out;
                
                way1_tag  <= crt_tagv1_out[19:0];
                way1_v    <= crt_tagv1_out[  20];
                way1_d    <= crt_d1_out;
                // refresh cache & store
                case(refill_bank_we)
                    4'b0000: begin
                        if(ret_valid) begin
                            refill_bank_we <= 4'b0001;
                            if(rq_op && (rq_offset[3:2] == 2'b00)) begin
                                refill_wdata <= refill_wdata_wr;
                            end
                            else begin
                                refill_wdata   <= ret_data;
                            end
                        end
                    end
                    4'b0001: begin
                        if(ret_valid) begin
                            refill_bank_we <= 4'b0010;
                            if(rq_op && (rq_offset[3:2] == 2'b01)) begin
                                refill_wdata <= refill_wdata_wr;
                            end
                            else begin
                                refill_wdata   <= ret_data;
                            end
                        end
                    end
                    4'b0010: begin
                        if(ret_valid) begin
                            refill_bank_we <= 4'b0100;
                            if(rq_op && (rq_offset[3:2] == 2'b10)) begin
                                refill_wdata <= refill_wdata_wr;
                            end
                            else begin
                                refill_wdata   <= ret_data;
                            end
                        end
                    end
                    4'b0100: begin
                        if(ret_valid) begin
                            refill_bank_we <= 4'b1000;
                            data_ok_f <= 1'b1;
                            if(rq_op && (rq_offset[3:2] == 2'b11)) begin
                                refill_wdata <= refill_wdata_wr;
                                
                                way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out
                                           : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (way0_hit)                ? refill_wdata_wr
                                                                       : crt_data0_b3_out;
                                way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out
                                           : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (way1_hit)                ? refill_wdata_wr
                                                                       : crt_data1_b3_out;
                            end
                            else begin
                                refill_wdata   <= ret_data;
                                
                                way0_data <= (rq_offset[3:2] == 2'b00) ? crt_data0_b0_out
                                           : (rq_offset[3:2] == 2'b01) ? crt_data0_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (way0_hit)                ? ret_data
                                                                       : crt_data0_b3_out;
                                way1_data <= (rq_offset[3:2] == 2'b00) ? crt_data1_b0_out
                                           : (rq_offset[3:2] == 2'b01) ? crt_data1_b1_out
                                           : (rq_offset[3:2] == 2'b10) ? refill_wdata
             /*(rq_offset[3:2] == 2'b11)*/ : (way1_hit)                ? ret_data
                                                                       : crt_data1_b3_out;
                            end
                        end
                    end
                    4'b1000:begin
                            refill_bank_we <=  4'b0000;
                            refill_wdata   <= 32'h0000;
                            // Clear data_ok_f before REFILL→IDLE transition to
                            // prevent stale data_ok during Verilator multi-pass
                            // eval. Previously icache-only; now unconditional to
                            // also fix dcache double-commit after csrxchg CRMD.
                            data_ok_f <= 1'b0;
                    end
                    default: begin
                            // refill_bank_we只允许0000/0001/0010/0100/1000；
                            // 非法编码丢弃当前refill进度，避免卡在REFILL。
                            refill_bank_we <= 4'b0000;
                            refill_wdata   <= 32'h0000;
                            data_ok_f      <= 1'b0;
                    end
                endcase
            end
            default: begin
                // main_state非法时，组合FSM会把下一状态拉回IDLE。
            end
        endcase
        // State transition at end of block — ensures case() above reads OLD main_state
        main_state <= main_next_state;
    end
end
always @(posedge clk) begin
    if(reset) begin
        write_state <= WR_IDLE;
    end
    else begin
        write_state <= write_next_state;
    end
end
    // state control
always @(*) begin
    write_next_state = write_state;
    if(reset) begin
        data_ok_w = 1'b0;
        write_next_state = WR_IDLE;
    end
    else begin
        case(write_state)
            WR_IDLE: begin
                data_ok_w = 1'b0;
                if(rq_op & cache_hit & read_out & (main_state == LOOKUP)) begin
                    write_next_state = WR_WRT;
                end
            end
            WR_WRT:  begin
                data_ok_w = 1'b1;
                if(rq_op & cache_hit & read_out & (main_state == LOOKUP)) begin
                    write_next_state = WR_WRT;
                end
                else begin
                    write_next_state = WR_IDLE;
                end
            end
        endcase
    end
end
    // operations
always @(posedge clk) begin
    if(~reset) begin
        case(write_state)
            WR_IDLE: begin
                //data_ok_w <= 1'b0;
                wb_way   <= way1_hit; // 1: way1; 0: way0
                wb_bank  <= rq_offset[3:2];
                wb_index <= rq_index;
                wb_wstrb <= rq_wstrb;
                wb_wdata <= rq_wdata;
            end
            WR_WRT:  begin
                //data_ok_w <= 1'b1;
                //next WR_WRT reset
                if(rq_op & cache_hit & (main_state == LOOKUP)) begin
                    wb_way   <= way1_hit; // 1: way1; 0: way0
                    wb_bank  <= rq_offset[3:2];
                    wb_index <= rq_index;
                    wb_wstrb <= rq_wstrb;
                    wb_wdata <= rq_wdata;
                end
            end
        endcase
    end
end

//lookup
assign cache_hit = (way0_hit | way1_hit);
assign way0_hit  = way0_v && (way0_tag == rq_tag);
assign way1_hit  = way1_v && (way1_tag == rq_tag);
assign rdata = way1_hit ? way1_data : way0_data;

assign crt_index = ibar_flushing             ? ibar_flush_cnt[7:0]
                 : (write_state == WR_WRT)    ? wb_index
                                              : rq_index;
always @(posedge clk) begin
    if(reset) begin
        crt_index_r <= 8'b0;
    end
    else begin
        crt_index_r <= crt_index;
    end
end


//miss & PREINV
assign lfsr_en = (main_state == MISS);
random_index #(.WIDTH       (1),
               .LFSR_WIDTH  (8)
)replace_way_select(
    .clk            (clk        ),
    .reset          (reset      ),
    .en             (lfsr_en    ),
    .random_index   (random_way )
);

assign replace_way = ~way0_v ? 1'b0
                   : ~way1_v ? 1'b1
                             : random_way;

// Dirty way detection.  Match theirCPU's behavior by considering a hit write
// still resident in the write buffer as dirty for a following CACOP lookup.
wire pending_way0_dirty = (write_state == WR_WRT) && !wb_way && (wb_index == rq_index);
wire pending_way1_dirty = (write_state == WR_WRT) &&  wb_way && (wb_index == rq_index);
wire way0_dirty = way0_v & (way0_d | pending_way0_dirty);
wire way1_dirty = way1_v & (way1_d | pending_way1_dirty);

// Full cache line address and data for each way
wire [31:0]  way0_line_addr = {way0_tag, rq_index, 4'b0};
wire [31:0]  way1_line_addr = {way1_tag, rq_index, 4'b0};
wire [127:0] way0_line_data = {crt_data0_b3_out, crt_data0_b2_out, crt_data0_b1_out, crt_data0_b0_out};
wire [127:0] way1_line_data = {crt_data1_b3_out, crt_data1_b2_out, crt_data1_b1_out, crt_data1_b0_out};

// Cacop dirty-line detection (shared by PREINV and INV states)
wire cacop_tlb_inv_dirty = cacop_mode_r[2] && ((way0_hit & way0_dirty) || (way1_hit & way1_dirty));
wire cacop_dir_inv_dirty = cacop_mode_r[1] && (rq_offset[0] ? way1_dirty : way0_dirty);

// MISS: writeback needed if the eviction victim is dirty
// PREINV: writeback needed if cacop invalidates a dirty line
wire miss_needs_wb   = (main_state == MISS) & (replace_way ? way1_dirty : way0_dirty);
wire preinv_needs_wb = (main_state == PREINV) && (cacop_tlb_inv_dirty || cacop_dir_inv_dirty);
assign need_write_back = miss_needs_wb || preinv_needs_wb;

// REPLACE/INV: issue AXI write for dirty eviction/invalidation
wire replace_way_r_dirty = replace_way_r ? way1_dirty : way0_dirty;
wire replace_needs_wr = (main_state == REPLACE) & replace_way_r_dirty;
wire inv_needs_wr     = (main_state == INV) && (cacop_tlb_inv_dirty || cacop_dir_inv_dirty);
assign wr_req  = replace_needs_wr || inv_needs_wr;
assign wr_type = 3'b100; // cache line burst

// Writeback address: {tag, index, 4'b0} of evicted/invalidated way
wire [31:0] replace_wb_addr = replace_way_r ? way1_line_addr : way0_line_addr;
wire [31:0] cacop_wb_addr   = cacop_mode_r[2] ? (way0_hit ? way0_line_addr : way1_line_addr)
                            : cacop_mode_r[1] ? (rq_offset[0] ? way1_line_addr : way0_line_addr)
                                              : 32'b0;
assign wr_addr = (main_state == REPLACE) ? replace_wb_addr
               : (main_state == INV)     ? cacop_wb_addr
                                         : 32'b0;
assign wr_wstrb = 4'hf;

// Writeback data: full cache line of evicted/invalidated way
wire [127:0] replace_wb_data = replace_way_r ? way1_line_data : way0_line_data;
wire [127:0] cacop_wb_data   = cacop_mode_r[2] ? (way0_hit ? way0_line_data : way1_line_data)
                             : cacop_mode_r[1] ? (rq_offset[0] ? way1_line_data : way0_line_data)
                                               : 128'b0;
assign wr_data = (main_state == REPLACE) ? replace_wb_data
               : (main_state == INV)     ? cacop_wb_data
                                         : 128'b0;

assign dbg_way0_hit              = way0_hit;
assign dbg_way1_hit              = way1_hit;
assign dbg_way0_dirty            = way0_dirty;
assign dbg_way1_dirty            = way1_dirty;
assign dbg_inv_needs_wr          = inv_needs_wr;
assign dbg_wr_req_raw            = wr_req;
assign dbg_wr_addr               = wr_addr;
assign dbg_cacop_tlb_inv_dirty   = cacop_tlb_inv_dirty;
assign dbg_cacop_dir_inv_dirty   = cacop_dir_inv_dirty;
assign dbg_pending_way0_dirty    = pending_way0_dirty;
assign dbg_pending_way1_dirty    = pending_way1_dirty;

//refill
assign rd_req  = rd_req_r;
assign rd_type = 3'b100; // cache line burst
assign rd_addr = {rq_tag, rq_index, 4'b0};

// Byte-enable merge: blend CPU write data with AXI refill data per wstrb bits
assign refill_wdata_wr = {(({8{rq_wstrb[3]}} & rq_wdata[31:24]) | ({8{~rq_wstrb[3]}} & ret_data[31:24])),
                          (({8{rq_wstrb[2]}} & rq_wdata[23:16]) | ({8{~rq_wstrb[2]}} & ret_data[23:16])),
                          (({8{rq_wstrb[1]}} & rq_wdata[15: 8]) | ({8{~rq_wstrb[1]}} & ret_data[15: 8])),
                          (({8{rq_wstrb[0]}} & rq_wdata[ 7: 0]) | ({8{~rq_wstrb[0]}} & ret_data[ 7: 0]))};

assign f_d0_b0 = (~replace_way_r & refill_bank_we[0]);
assign f_d0_b1 = (~replace_way_r & refill_bank_we[1]);
assign f_d0_b2 = (~replace_way_r & refill_bank_we[2]);
assign f_d0_b3 = (~replace_way_r & refill_bank_we[3]);
assign f_d1_b0 = ( replace_way_r & refill_bank_we[0]);
assign f_d1_b1 = ( replace_way_r & refill_bank_we[1]);
assign f_d1_b2 = ( replace_way_r & refill_bank_we[2]);
assign f_d1_b3 = ( replace_way_r & refill_bank_we[3]);

assign crt_tagv0_in = init_tagv0_we ? 21'b0
                                    : {1'b1, rq_tag};
assign crt_tagv1_in = init_tagv1_we ? 21'b0
                                    : {1'b1, rq_tag};
assign crt_tagv0_we = (main_state  == REFILL) &~replace_way_r
                   || init_tagv0_we;
assign crt_tagv1_we = (main_state  == REFILL) & replace_way_r
                   || init_tagv1_we;

//wr
assign crt_d0_in = (write_state == WR_WRT) || (main_state == REFILL) & rq_op;
assign crt_d0_we = (write_state == WR_WRT) & ~wb_way
                || (main_state  == REFILL) & ~replace_way_r;
assign crt_d1_in = (write_state == WR_WRT) || (main_state == REFILL) & rq_op;
assign crt_d1_we = (write_state == WR_WRT) & wb_way
                || (main_state  == REFILL) & replace_way_r;
assign crt_data1_b0_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data1_b1_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data1_b2_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data1_b3_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data0_b0_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data0_b1_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data0_b2_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;
assign crt_data0_b3_in = (write_state == WR_WRT) ? wb_wdata
                                                 : refill_wdata;

assign w_d0_b0 = ((write_state == WR_WRT) &~wb_way & (wb_bank == 2'b00));
assign w_d0_b1 = ((write_state == WR_WRT) &~wb_way & (wb_bank == 2'b01));
assign w_d0_b2 = ((write_state == WR_WRT) &~wb_way & (wb_bank == 2'b10));
assign w_d0_b3 = ((write_state == WR_WRT) &~wb_way & (wb_bank == 2'b11));
assign w_d1_b0 = ((write_state == WR_WRT) & wb_way & (wb_bank == 2'b00));
assign w_d1_b1 = ((write_state == WR_WRT) & wb_way & (wb_bank == 2'b01));
assign w_d1_b2 = ((write_state == WR_WRT) & wb_way & (wb_bank == 2'b10));
assign w_d1_b3 = ((write_state == WR_WRT) & wb_way & (wb_bank == 2'b11));

assign crt_data0_b0_wstrb = w_d0_b0 ? wb_wstrb
                          : f_d0_b0 ? 4'b1111
                                    : 4'b0;
assign crt_data0_b1_wstrb = w_d0_b1 ? wb_wstrb
                          : f_d0_b1 ? 4'b1111
                                    : 4'b0;
assign crt_data0_b2_wstrb = w_d0_b2 ? wb_wstrb
                          : f_d0_b2 ? 4'b1111
                                    : 4'b0;
assign crt_data0_b3_wstrb = w_d0_b3 ? wb_wstrb
                          : f_d0_b3 ? 4'b1111
                                    : 4'b0;
assign crt_data1_b0_wstrb = w_d1_b0 ? wb_wstrb
                          : f_d1_b0 ? 4'b1111
                                    : 4'b0;
assign crt_data1_b1_wstrb = w_d1_b1 ? wb_wstrb
                          : f_d1_b1 ? 4'b1111
                                    : 4'b0;
assign crt_data1_b2_wstrb = w_d1_b2 ? wb_wstrb
                          : f_d1_b2 ? 4'b1111
                                    : 4'b0;
assign crt_data1_b3_wstrb = w_d1_b3 ? wb_wstrb
                          : f_d1_b3 ? 4'b1111
                                    : 4'b0;

// storage module
//tag[19:0]/v[20]
TAGV_RAM cache_TAGV0(
    .clka   (clk            ),
    .addra  (crt_index      ),
    .dina   (crt_tagv0_in   ),
    .douta  (crt_tagv0_out  ),
    .wea    (crt_tagv0_we   )
);
TAGV_RAM cache_TAGV1(
    .clka   (clk            ),
    .addra  (crt_index      ),
    .dina   (crt_tagv1_in   ),
    .douta  (crt_tagv1_out  ),
    .wea    (crt_tagv1_we   )
);

// cache dirty bit array
cache_dirty_array cache_D0(
    .clk    (clk            ),
    .reset  (reset          ),
    .addr   (crt_index      ),
    .din    (crt_d0_in      ),
    .dout   (crt_d0_out     ),
    .we     (crt_d0_we      )
);
cache_dirty_array cache_D1(
    .clk    (clk            ),
    .reset  (reset          ),
    .addr   (crt_index      ),
    .din    (crt_d1_in      ),
    .dout   (crt_d1_out     ),
    .we     (crt_d1_we      )
);

//data bank
DATA_BANK_RAM cache_DATA0_B0(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data0_b0_in    ),
    .douta  (crt_data0_b0_out   ),
    .wea    (crt_data0_b0_wstrb )
    
);
DATA_BANK_RAM cache_DATA0_B1(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data0_b1_in    ),
    .douta  (crt_data0_b1_out   ),
    .wea    (crt_data0_b1_wstrb )
);
DATA_BANK_RAM cache_DATA0_B2(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data0_b2_in    ),
    .douta  (crt_data0_b2_out   ),
    .wea    (crt_data0_b2_wstrb )
);
DATA_BANK_RAM cache_DATA0_B3(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data0_b3_in    ),
    .douta  (crt_data0_b3_out   ),
    .wea    (crt_data0_b3_wstrb )
);

DATA_BANK_RAM cache_DATA1_B0(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data1_b0_in    ),
    .douta  (crt_data1_b0_out   ),
    .wea    (crt_data1_b0_wstrb )
);
DATA_BANK_RAM cache_DATA1_B1(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data1_b1_in    ),
    .douta  (crt_data1_b1_out   ),
    .wea    (crt_data1_b1_wstrb )
);
DATA_BANK_RAM cache_DATA1_B2(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data1_b2_in    ),
    .douta  (crt_data1_b2_out   ),
    .wea    (crt_data1_b2_wstrb )
);
DATA_BANK_RAM cache_DATA1_B3(
    .clka   (clk                ),
    .addra  (crt_index          ),
    .dina   (crt_data1_b3_in    ),
    .douta  (crt_data1_b3_out   ),
    .wea    (crt_data1_b3_wstrb )
);

endmodule

// Cache 脏位阵列，只记录每个 cache 行是否被写脏；不是通用寄存器堆。
module cache_dirty_array(
    input  wire       clk,
    input  wire       reset,
    input  wire [7:0] addr,
    input  wire       din,
    input  wire       we,
    output wire       dout
);

reg [255:0] D;

always @(posedge clk) begin
    if (reset) begin
        D <= 256'b0;
    end
    else if (we) begin
        D[addr] <= din;
    end
end

assign dout = D[addr];

endmodule
