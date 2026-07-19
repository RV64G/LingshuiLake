module l2_cache #(
    parameter integer CAPACITY_BYTES = 64 * 1024,
    parameter integer WAYS = 4,
    parameter integer LINE_BYTES = 16
)(
    input  wire         clk,
    input  wire         resetn,

    input  wire         inst_req,
    input  wire [31:0]  inst_rd_addr,
    output wire         inst_rd_rdy,
    output wire         inst_ret_valid,
    output wire         inst_ret_last,
    output wire [31:0]  inst_ret_data,
    output wire         inst_wr_rdy,

    input  wire         data_req,
    input  wire         data_wr,
    input  wire [7:0]   data_rd_len,
    input  wire [31:0]  data_rd_addr,
    input  wire [2:0]   data_rd_size,
    output wire         data_rd_rdy,
    output wire         data_ret_valid,
    output wire         data_ret_last,
    output wire [31:0]  data_ret_data,
    input  wire [7:0]   data_wr_len,
    input  wire [31:0]  data_wr_addr,
    input  wire [3:0]   data_wr_wstrb,
    input  wire [127:0] data_wr_data,
    output wire         data_wr_rdy,

    input  wire         cacop_valid,
    input  wire [1:0]   cacop_op,
    input  wire [31:0]  cacop_addr,
    output wire         cacop_ready,
    output reg          cacop_done,

    output wire         mem_req,
    output wire         mem_wr,
    output wire [7:0]   mem_rd_len,
    output wire [31:0]  mem_rd_addr,
    output wire [2:0]   mem_rd_size,
    input  wire         mem_rd_rdy,
    input  wire         mem_ret_valid,
    input  wire         mem_ret_last,
    input  wire [31:0]  mem_ret_data,
    output wire [7:0]   mem_wr_len,
    output wire [31:0]  mem_wr_addr,
    output wire [3:0]   mem_wr_wstrb,
    output wire [127:0] mem_wr_data,
    input  wire         mem_wr_rdy,
    input  wire         mem_data_addr_ok,
    input  wire         mem_data_data_ok,
    output wire         uncached_addr_ok,
    output wire         uncached_data_ok
);

localparam integer SETS = CAPACITY_BYTES / (WAYS * LINE_BYTES);
localparam integer INDEX_BITS = $clog2(SETS);
localparam integer TAG_BITS = 32 - INDEX_BITS - 4;
localparam [INDEX_BITS-1:0] LAST_SET = SETS - 1;

`ifdef MYCPU_CACHE_REPL_SRRIP
localparam bit USE_SRRIP = 1'b1;
`else
localparam bit USE_SRRIP = 1'b0;
`endif
`ifdef MYCPU_CACHE_REPL_DRRIP
localparam bit USE_DRRIP = 1'b1;
`else
localparam bit USE_DRRIP = 1'b0;
`endif
localparam bit USE_RRIP = USE_SRRIP || USE_DRRIP;

initial begin
    if (WAYS != 4 || LINE_BYTES != 16 || (SETS & (SETS - 1)) != 0)
        $error("l2_cache v1 requires four ways, 16-byte lines and power-of-two sets");
    if (USE_SRRIP && USE_DRRIP)
        $error("select only one L2 RRIP replacement policy");
`ifdef MYCPU_CACHE_REPL_PLRU
    if (USE_RRIP)
        $error("PLRU cannot be combined with an L2 RRIP replacement policy");
`endif
end

localparam [4:0] S_INIT          = 5'd0;
localparam [4:0] S_IDLE          = 5'd1;
localparam [4:0] S_LOOKUP        = 5'd2;
localparam [4:0] S_RESPONSE      = 5'd3;
localparam [4:0] S_MEM_WB_REQ    = 5'd4;
localparam [4:0] S_MEM_WB_WAIT   = 5'd5;
localparam [4:0] S_MEM_RD_REQ    = 5'd6;
localparam [4:0] S_MEM_REFILL    = 5'd7;
localparam [4:0] S_UC_RD_REQ     = 5'd8;
localparam [4:0] S_UC_RD_WAIT    = 5'd9;
localparam [4:0] S_UC_WR_REQ     = 5'd10;
localparam [4:0] S_UC_WR_WAIT    = 5'd11;
localparam [4:0] S_MAINT_LOOKUP  = 5'd12;
localparam [4:0] S_UC_WR_LOOKUP  = 5'd13;
localparam [4:0] S_UC_RD_LOOKUP  = 5'd14;

localparam [2:0] WB_THEN_REFILL   = 3'd0;
localparam [2:0] WB_THEN_INSTALL  = 3'd1;
localparam [2:0] WB_THEN_MAINT    = 3'd2;
localparam [2:0] WB_THEN_UC_WRITE = 3'd3;
localparam [2:0] WB_THEN_UC_READ  = 3'd4;

reg [4:0] state;
reg [INDEX_BITS-1:0] init_index;

reg [TAG_BITS-1:0] tag_way0 [0:SETS-1];
reg [TAG_BITS-1:0] tag_way1 [0:SETS-1];
reg [TAG_BITS-1:0] tag_way2 [0:SETS-1];
reg [TAG_BITS-1:0] tag_way3 [0:SETS-1];
reg [127:0] data_way0 [0:SETS-1];
reg [127:0] data_way1 [0:SETS-1];
reg [127:0] data_way2 [0:SETS-1];
reg [127:0] data_way3 [0:SETS-1];
reg [3:0] valid_bits [0:SETS-1];
reg [3:0] dirty_bits [0:SETS-1];
reg [2:0] plru_bits [0:SETS-1];
reg [7:0] rrpv_bits [0:SETS-1];
reg [9:0] drrip_psel;
reg [4:0] brrip_counter;

reg [TAG_BITS-1:0] tag_out0;
reg [TAG_BITS-1:0] tag_out1;
reg [TAG_BITS-1:0] tag_out2;
reg [TAG_BITS-1:0] tag_out3;
reg [127:0] data_out0;
reg [127:0] data_out1;
reg [127:0] data_out2;
reg [127:0] data_out3;

reg [31:0] req_addr;
reg        req_source_data;
reg        req_is_writeback;
reg [127:0] req_write_data;
reg [1:0] req_maint_op;
reg [1:0] req_way;
reg       req_replacement_full;
reg [1:0] response_beat;
reg [127:0] response_line;
reg [1:0] refill_beat;
reg [95:0] refill_line;

reg [31:0] victim_addr;
reg [127:0] victim_data;
reg [2:0] wb_action;
reg wb_seen_busy;

reg [2:0] uc_size;
reg [3:0] uc_wstrb;
reg [31:0] uc_write_word;

wire [INDEX_BITS-1:0] req_index = req_addr[INDEX_BITS+3:4];
wire [TAG_BITS-1:0] req_tag = req_addr[31:INDEX_BITS+4];

wire idle = state == S_IDLE;
wire data_write_waiting = data_req && data_wr;
wire data_read_waiting = data_req && !data_wr;
wire accept_data_write = idle && !cacop_valid && data_write_waiting;
wire accept_data_read = idle && !cacop_valid && !data_write_waiting && data_read_waiting;
wire accept_inst_read = idle && !cacop_valid && !data_req && inst_req;

assign cacop_ready = idle;
assign data_wr_rdy = idle && !cacop_valid;
assign data_rd_rdy = idle && !cacop_valid && !data_write_waiting;
assign inst_rd_rdy = idle && !cacop_valid && !data_req;
assign inst_wr_rdy = 1'b1;

wire [INDEX_BITS-1:0] incoming_index = cacop_valid ? cacop_addr[INDEX_BITS+3:4]
                                              : data_req
                                                ? (data_wr ? data_wr_addr[INDEX_BITS+3:4]
                                                           : data_rd_addr[INDEX_BITS+3:4])
                                                : inst_rd_addr[INDEX_BITS+3:4];
wire [INDEX_BITS-1:0] array_read_index = idle ? incoming_index : req_index;

always @(posedge clk) begin
    tag_out0  <= tag_way0[array_read_index];
    tag_out1  <= tag_way1[array_read_index];
    tag_out2  <= tag_way2[array_read_index];
    tag_out3  <= tag_way3[array_read_index];
    data_out0 <= data_way0[array_read_index];
    data_out1 <= data_way1[array_read_index];
    data_out2 <= data_way2[array_read_index];
    data_out3 <= data_way3[array_read_index];
end

wire [3:0] lookup_hits = {valid_bits[req_index][3] && tag_out3 == req_tag,
                          valid_bits[req_index][2] && tag_out2 == req_tag,
                          valid_bits[req_index][1] && tag_out1 == req_tag,
                          valid_bits[req_index][0] && tag_out0 == req_tag};
wire lookup_hit = |lookup_hits;
wire [1:0] lookup_hit_way = lookup_hits[0] ? 2'd0
                               : lookup_hits[1] ? 2'd1
                               : lookup_hits[2] ? 2'd2 : 2'd3;

function automatic [1:0] choose_victim;
    input [3:0] valid;
    input [2:0] plru;
    begin
        if (!valid[0]) choose_victim = 2'd0;
        else if (!valid[1]) choose_victim = 2'd1;
        else if (!valid[2]) choose_victim = 2'd2;
        else if (!valid[3]) choose_victim = 2'd3;
        else if (!plru[0]) choose_victim = plru[1] ? 2'd1 : 2'd0;
        else choose_victim = plru[2] ? 2'd3 : 2'd2;
    end
endfunction

function automatic [1:0] choose_rrip_victim;
    input [3:0] valid;
    input [7:0] rrpv;
    reg [1:0] max_value;
    begin
        if (!valid[0]) choose_rrip_victim = 2'd0;
        else if (!valid[1]) choose_rrip_victim = 2'd1;
        else if (!valid[2]) choose_rrip_victim = 2'd2;
        else if (!valid[3]) choose_rrip_victim = 2'd3;
        else begin
            max_value = rrpv[1:0];
            if (rrpv[3:2] > max_value) max_value = rrpv[3:2];
            if (rrpv[5:4] > max_value) max_value = rrpv[5:4];
            if (rrpv[7:6] > max_value) max_value = rrpv[7:6];
            if (rrpv[1:0] == max_value) choose_rrip_victim = 2'd0;
            else if (rrpv[3:2] == max_value) choose_rrip_victim = 2'd1;
            else if (rrpv[5:4] == max_value) choose_rrip_victim = 2'd2;
            else choose_rrip_victim = 2'd3;
        end
    end
endfunction

function automatic [1:0] saturating_add_rrpv;
    input [1:0] value;
    input [1:0] increment;
    reg [2:0] sum;
    begin
        sum = value + increment;
        saturating_add_rrpv = sum > 3 ? 2'd3 : sum[1:0];
    end
endfunction

function automatic [2:0] touch_plru;
    input [2:0] old_plru;
    input [1:0] way;
    reg [2:0] next_plru;
    begin
        next_plru = old_plru;
        case (way)
            2'd0: begin next_plru[0] = 1'b1; next_plru[1] = 1'b1; end
            2'd1: begin next_plru[0] = 1'b1; next_plru[1] = 1'b0; end
            2'd2: begin next_plru[0] = 1'b0; next_plru[2] = 1'b1; end
            default: begin next_plru[0] = 1'b0; next_plru[2] = 1'b0; end
        endcase
        touch_plru = next_plru;
    end
endfunction

function automatic [127:0] way_data;
    input [1:0] way;
    begin
        case (way)
            2'd0: way_data = data_out0;
            2'd1: way_data = data_out1;
            2'd2: way_data = data_out2;
            default: way_data = data_out3;
        endcase
    end
endfunction

function automatic [TAG_BITS-1:0] way_tag;
    input [1:0] way;
    begin
        case (way)
            2'd0: way_tag = tag_out0;
            2'd1: way_tag = tag_out1;
            2'd2: way_tag = tag_out2;
            default: way_tag = tag_out3;
        endcase
    end
endfunction

task automatic write_line;
    input [INDEX_BITS-1:0] index;
    input [1:0] way;
    input [TAG_BITS-1:0] tag_value;
    input [127:0] line_value;
    input dirty_value;
    begin
        case (way)
            2'd0: begin tag_way0[index] <= tag_value; data_way0[index] <= line_value; end
            2'd1: begin tag_way1[index] <= tag_value; data_way1[index] <= line_value; end
            2'd2: begin tag_way2[index] <= tag_value; data_way2[index] <= line_value; end
            default: begin tag_way3[index] <= tag_value; data_way3[index] <= line_value; end
        endcase
        valid_bits[index][way] <= 1'b1;
        dirty_bits[index][way] <= dirty_value;
    end
endtask

task automatic replacement_touch;
    input [INDEX_BITS-1:0] index;
    input [1:0] way;
    begin
        if (USE_RRIP)
            rrpv_bits[index][way*2 +: 2] <= 2'd0;
        else
            plru_bits[index] <= touch_plru(plru_bits[index], way);
    end
endtask

task automatic replacement_install;
    input [INDEX_BITS-1:0] index;
    input [1:0] way;
    input full_set;
    input hot_insert;
    reg [1:0] maximum;
    reg [1:0] increment;
    reg [1:0] insertion;
    reg use_brrip;
    begin
        if (!USE_RRIP) begin
            plru_bits[index] <= touch_plru(plru_bits[index], way);
        end else begin
            maximum = rrpv_bits[index][1:0];
            if (rrpv_bits[index][3:2] > maximum) maximum = rrpv_bits[index][3:2];
            if (rrpv_bits[index][5:4] > maximum) maximum = rrpv_bits[index][5:4];
            if (rrpv_bits[index][7:6] > maximum) maximum = rrpv_bits[index][7:6];
            increment = full_set ? 2'd3 - maximum : 2'd0;
            insertion = hot_insert ? 2'd0 : 2'd2;
            if (USE_DRRIP && !hot_insert) begin
                use_brrip = ((index % 32) == 1)
                          || (((index % 32) != 0) && drrip_psel[9]);
                if (use_brrip && brrip_counter != 5'd0)
                    insertion = 2'd3;
                if ((index % 32) == 0)
                    drrip_psel <= drrip_psel == 10'h3ff ? drrip_psel
                                                        : drrip_psel + 1'b1;
                else if ((index % 32) == 1)
                    drrip_psel <= drrip_psel == 10'h000 ? drrip_psel
                                                        : drrip_psel - 1'b1;
                brrip_counter <= brrip_counter + 1'b1;
            end
            rrpv_bits[index][1:0] <= way == 2'd0 ? insertion
                : saturating_add_rrpv(rrpv_bits[index][1:0], increment);
            rrpv_bits[index][3:2] <= way == 2'd1 ? insertion
                : saturating_add_rrpv(rrpv_bits[index][3:2], increment);
            rrpv_bits[index][5:4] <= way == 2'd2 ? insertion
                : saturating_add_rrpv(rrpv_bits[index][5:4], increment);
            rrpv_bits[index][7:6] <= way == 2'd3 ? insertion
                : saturating_add_rrpv(rrpv_bits[index][7:6], increment);
        end
    end
endtask

wire response_valid = state == S_RESPONSE;
assign inst_ret_valid = response_valid && !req_source_data;
assign data_ret_valid = (response_valid && req_source_data)
                      || (state == S_UC_RD_WAIT && mem_ret_valid);
assign inst_ret_last = inst_ret_valid && response_beat == 2'd3;
assign data_ret_last = (response_valid && req_source_data) ? response_beat == 2'd3
                     : (state == S_UC_RD_WAIT) ? mem_ret_last : 1'b0;
assign inst_ret_data = response_line[response_beat*32 +: 32];
assign data_ret_data = (response_valid && req_source_data)
                     ? response_line[response_beat*32 +: 32]
                     : mem_ret_data;

assign mem_req = (state == S_MEM_WB_REQ) || (state == S_MEM_RD_REQ)
              || (state == S_UC_RD_REQ) || (state == S_UC_WR_REQ);
assign mem_wr = (state == S_MEM_WB_REQ) || (state == S_UC_WR_REQ);
assign mem_rd_len = state == S_MEM_RD_REQ ? 8'h03 : 8'h00;
assign mem_rd_addr = state == S_MEM_RD_REQ ? {req_addr[31:4], 4'b0} : req_addr;
assign mem_rd_size = state == S_MEM_RD_REQ ? 3'b010 : uc_size;
assign mem_wr_len = state == S_MEM_WB_REQ ? 8'h03 : 8'h00;
assign mem_wr_addr = state == S_MEM_WB_REQ ? victim_addr : req_addr;
assign mem_wr_wstrb = state == S_MEM_WB_REQ ? 4'hf : uc_wstrb;
assign mem_wr_data = state == S_MEM_WB_REQ ? victim_data : {96'b0, uc_write_word};
assign uncached_addr_ok = mem_data_addr_ok
                        && (state == S_UC_RD_REQ || state == S_UC_RD_WAIT
                            || state == S_UC_WR_REQ || state == S_UC_WR_WAIT);
assign uncached_data_ok = mem_data_data_ok
                        && (state == S_UC_RD_WAIT || state == S_UC_WR_WAIT);

wire [1:0] replacement_way = USE_RRIP
                           ? choose_rrip_victim(valid_bits[req_index], rrpv_bits[req_index])
                           : choose_victim(valid_bits[req_index], plru_bits[req_index]);
wire replacement_dirty = valid_bits[req_index][replacement_way]
                       && dirty_bits[req_index][replacement_way];
wire [31:0] replacement_addr = {way_tag(replacement_way), req_index, 4'b0};

wire maint_hit_mode = req_maint_op == 2'b10;
wire [1:0] maint_way = maint_hit_mode ? lookup_hit_way : req_addr[1:0];
wire maint_present = maint_hit_mode ? lookup_hit : valid_bits[req_index][maint_way];
wire maint_writeback = req_maint_op != 2'b00 && maint_present
                     && dirty_bits[req_index][maint_way];

always @(posedge clk) begin
    if (!resetn) begin
        state <= S_INIT;
        init_index <= {INDEX_BITS{1'b0}};
        cacop_done <= 1'b0;
        response_beat <= 2'b0;
        refill_beat <= 2'b0;
        wb_seen_busy <= 1'b0;
        req_replacement_full <= 1'b0;
        drrip_psel <= 10'd512;
        brrip_counter <= 5'd0;
    end else begin
        cacop_done <= 1'b0;
        case (state)
            S_INIT: begin
                valid_bits[init_index] <= 4'b0;
                dirty_bits[init_index] <= 4'b0;
                plru_bits[init_index] <= 3'b0;
                rrpv_bits[init_index] <= 8'hff;
                if (init_index == LAST_SET) begin
                    init_index <= {INDEX_BITS{1'b0}};
                    state <= S_IDLE;
                end else begin
                    init_index <= init_index + 1'b1;
                end
            end

            S_IDLE: begin
                if (cacop_valid) begin
                    req_addr <= cacop_addr;
                    req_maint_op <= cacop_op;
                    state <= S_MAINT_LOOKUP;
                end else if (accept_data_write) begin
                    req_addr <= data_wr_addr;
                    req_source_data <= 1'b1;
                    req_write_data <= data_wr_data;
                    uc_size <= 3'b010;
                    uc_wstrb <= data_wr_wstrb;
                    uc_write_word <= data_wr_data[31:0];
                    if (data_wr_len == 8'h03) begin
                        req_is_writeback <= 1'b1;
                        state <= S_LOOKUP;
                    end else begin
                        req_is_writeback <= 1'b0;
                        state <= S_UC_WR_LOOKUP;
                    end
                end else if (accept_data_read) begin
                    req_addr <= data_rd_addr;
                    req_source_data <= 1'b1;
                    req_is_writeback <= 1'b0;
                    uc_size <= data_rd_size;
                    if (data_rd_len == 8'h03)
                        state <= S_LOOKUP;
                    else
                        state <= S_UC_RD_LOOKUP;
                end else if (accept_inst_read) begin
                    req_addr <= inst_rd_addr;
                    req_source_data <= 1'b0;
                    req_is_writeback <= 1'b0;
                    state <= S_LOOKUP;
                end
            end

            S_LOOKUP: begin
                if (lookup_hit) begin
                    replacement_touch(req_index, lookup_hit_way);
                    if (req_is_writeback) begin
                        write_line(req_index, lookup_hit_way, req_tag, req_write_data, 1'b1);
                        state <= S_IDLE;
                    end else begin
                        response_line <= way_data(lookup_hit_way);
                        response_beat <= 2'b0;
                        state <= S_RESPONSE;
                    end
                end else begin
                    req_way <= replacement_way;
                    req_replacement_full <= &valid_bits[req_index];
                    if (replacement_dirty) begin
                        victim_addr <= replacement_addr;
                        victim_data <= way_data(replacement_way);
                        wb_action <= req_is_writeback ? WB_THEN_INSTALL : WB_THEN_REFILL;
                        state <= S_MEM_WB_REQ;
                    end else if (req_is_writeback) begin
                        write_line(req_index, replacement_way, req_tag, req_write_data, 1'b1);
                        replacement_install(req_index, replacement_way,
                                            &valid_bits[req_index], 1'b1);
                        state <= S_IDLE;
                    end else begin
                        state <= S_MEM_RD_REQ;
                    end
                end
            end

            S_RESPONSE: begin
                if (response_beat == 2'd3) begin
                    response_beat <= 2'b0;
                    state <= S_IDLE;
                end else begin
                    response_beat <= response_beat + 1'b1;
                end
            end

            S_MEM_WB_REQ: begin
                if (mem_wr_rdy) begin
                    wb_seen_busy <= 1'b0;
                    state <= S_MEM_WB_WAIT;
                end
            end

            S_MEM_WB_WAIT: begin
                if (!mem_wr_rdy)
                    wb_seen_busy <= 1'b1;
                if (wb_seen_busy && mem_wr_rdy) begin
                    wb_seen_busy <= 1'b0;
                    if (wb_action == WB_THEN_REFILL) begin
                        state <= S_MEM_RD_REQ;
                    end else if (wb_action == WB_THEN_INSTALL) begin
                        write_line(req_index, req_way, req_tag, req_write_data, 1'b1);
                        replacement_install(req_index, req_way, req_replacement_full, 1'b1);
                        state <= S_IDLE;
                    end else if (wb_action == WB_THEN_UC_WRITE) begin
                        state <= S_UC_WR_REQ;
                    end else if (wb_action == WB_THEN_UC_READ) begin
                        state <= S_UC_RD_REQ;
                    end else begin
                        cacop_done <= 1'b1;
                        state <= S_IDLE;
                    end
                end
            end

            S_MEM_RD_REQ: begin
                if (mem_rd_rdy) begin
                    refill_beat <= 2'b0;
                    refill_line <= 96'b0;
                    state <= S_MEM_REFILL;
                end
            end

            S_MEM_REFILL: begin
                if (mem_ret_valid) begin
                    if (refill_beat != 2'd3)
                        refill_line[refill_beat*32 +: 32] <= mem_ret_data;
                    if (mem_ret_last || refill_beat == 2'd3) begin
                        case (refill_beat)
                            2'd0: response_line <= {96'b0, mem_ret_data};
                            2'd1: response_line <= {64'b0, mem_ret_data, refill_line[31:0]};
                            2'd2: response_line <= {32'b0, mem_ret_data, refill_line[63:0]};
                            default: response_line <= {mem_ret_data, refill_line[95:0]};
                        endcase
                        replacement_install(req_index, req_way, req_replacement_full, 1'b0);
                        case (refill_beat)
                            2'd0: write_line(req_index, req_way, req_tag,
                                             {96'b0, mem_ret_data}, 1'b0);
                            2'd1: write_line(req_index, req_way, req_tag,
                                             {64'b0, mem_ret_data, refill_line[31:0]}, 1'b0);
                            2'd2: write_line(req_index, req_way, req_tag,
                                             {32'b0, mem_ret_data, refill_line[63:0]}, 1'b0);
                            default: write_line(req_index, req_way, req_tag,
                                                {mem_ret_data, refill_line[95:0]}, 1'b0);
                        endcase
                        response_beat <= 2'b0;
                        state <= S_RESPONSE;
                    end else begin
                        refill_beat <= refill_beat + 1'b1;
                    end
                end
            end

            S_UC_RD_REQ: begin
                if (mem_rd_rdy)
                    state <= S_UC_RD_WAIT;
            end

            S_UC_RD_LOOKUP: begin
                if (lookup_hit && dirty_bits[req_index][lookup_hit_way]) begin
                    victim_addr <= {req_tag, req_index, 4'b0};
                    victim_data <= way_data(lookup_hit_way);
                    valid_bits[req_index][lookup_hit_way] <= 1'b0;
                    dirty_bits[req_index][lookup_hit_way] <= 1'b0;
                    wb_action <= WB_THEN_UC_READ;
                    state <= S_MEM_WB_REQ;
                end else begin
                    state <= S_UC_RD_REQ;
                end
            end

            S_UC_RD_WAIT: begin
                if (mem_ret_valid && mem_ret_last)
                    state <= S_IDLE;
            end

            S_UC_WR_REQ: begin
                if (mem_wr_rdy) begin
                    wb_seen_busy <= 1'b0;
                    state <= S_UC_WR_WAIT;
                end
            end

            S_UC_WR_LOOKUP: begin
                if (lookup_hit) begin
                    valid_bits[req_index][lookup_hit_way] <= 1'b0;
                    dirty_bits[req_index][lookup_hit_way] <= 1'b0;
                    if (dirty_bits[req_index][lookup_hit_way]) begin
                        victim_addr <= {req_tag, req_index, 4'b0};
                        victim_data <= way_data(lookup_hit_way);
                        wb_action <= WB_THEN_UC_WRITE;
                        state <= S_MEM_WB_REQ;
                    end else begin
                        state <= S_UC_WR_REQ;
                    end
                end else begin
                    state <= S_UC_WR_REQ;
                end
            end

            S_UC_WR_WAIT: begin
                if (!mem_wr_rdy)
                    wb_seen_busy <= 1'b1;
                if (wb_seen_busy && mem_wr_rdy) begin
                    wb_seen_busy <= 1'b0;
                    state <= S_IDLE;
                end
            end

            S_MAINT_LOOKUP: begin
                if (!maint_present) begin
                    cacop_done <= 1'b1;
                    state <= S_IDLE;
                end else if (maint_writeback) begin
                    victim_addr <= {way_tag(maint_way), req_index, 4'b0};
                    victim_data <= way_data(maint_way);
                    valid_bits[req_index][maint_way] <= 1'b0;
                    dirty_bits[req_index][maint_way] <= 1'b0;
                    wb_action <= WB_THEN_MAINT;
                    state <= S_MEM_WB_REQ;
                end else begin
                    valid_bits[req_index][maint_way] <= 1'b0;
                    dirty_bits[req_index][maint_way] <= 1'b0;
                    cacop_done <= 1'b1;
                    state <= S_IDLE;
                end
            end

            default: state <= S_INIT;
        endcase
    end
end

endmodule
