`ifndef MYCPU_L2_CACHE_SV
`define MYCPU_L2_CACHE_SV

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

// ============================================================================
// 1. 几何参数和替换策略
// ============================================================================
localparam integer SETS = CAPACITY_BYTES / (WAYS * LINE_BYTES);
localparam integer INDEX_BITS = $clog2(SETS);
localparam integer OFFSET_BITS = $clog2(LINE_BYTES);
localparam integer LINE_BITS = LINE_BYTES * 8;
localparam integer LINE_BEATS = LINE_BYTES / 4;
localparam integer BEAT_BITS = $clog2(LINE_BEATS);
localparam integer TAG_BITS = 32 - INDEX_BITS - OFFSET_BITS;
localparam [INDEX_BITS-1:0] LAST_SET = SETS - 1;
localparam [BEAT_BITS-1:0] LAST_BEAT = LINE_BEATS - 1;
localparam [7:0] MEM_LINE_LEN = LINE_BEATS - 1;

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
    if (WAYS != 4 || (LINE_BYTES != 16 && LINE_BYTES != 32)
        || (SETS & (SETS - 1)) != 0)
        $error("l2_cache requires four ways, 16/32-byte lines and power-of-two sets");
    if (USE_SRRIP && USE_DRRIP)
        $error("select only one L2 RRIP replacement policy");
`ifdef MYCPU_CACHE_REPL_PLRU
    if (USE_RRIP)
        $error("PLRU cannot be combined with an L2 RRIP replacement policy");
`endif
end

// ============================================================================
// 2. 阻塞式主状态机
// ============================================================================
// wb_action记录脏行写回完成后的唯一后继，避免 refill、维护和uncached请求
// 各自复制一套写回状态。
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

// ============================================================================
// 3. Tag/Data阵列和当前请求
// ============================================================================
reg [3:0] valid_bits [0:SETS-1];
reg [3:0] dirty_bits [0:SETS-1];
reg [2:0] plru_bits [0:SETS-1];
reg [7:0] rrpv_bits [0:SETS-1];
reg [9:0] drrip_psel;
reg [4:0] brrip_counter;

wire [TAG_BITS-1:0] tag_out0;
wire [TAG_BITS-1:0] tag_out1;
wire [TAG_BITS-1:0] tag_out2;
wire [TAG_BITS-1:0] tag_out3;
wire [LINE_BITS-1:0] data_out0;
wire [LINE_BITS-1:0] data_out1;
wire [LINE_BITS-1:0] data_out2;
wire [LINE_BITS-1:0] data_out3;

reg [31:0] req_addr;
reg        req_source_data;
reg        req_is_writeback;
reg [127:0] req_write_data;
reg [1:0] req_maint_op;
reg [1:0] req_way;
reg       req_replacement_full;
reg [1:0] response_beat;
reg [127:0] response_line;
reg [BEAT_BITS-1:0] refill_beat;
reg [255:0] refill_line;
reg [31:0] victim_addr;
reg [255:0] victim_data;
reg [2:0] wb_action;
reg wb_seen_busy;
reg wb_second_half;

reg [2:0] uc_size;
reg [3:0] uc_wstrb;
reg [31:0] uc_write_word;

wire [INDEX_BITS-1:0] req_index =
    req_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
wire [TAG_BITS-1:0] req_tag = req_addr[31:INDEX_BITS+OFFSET_BITS];

wire idle = state == S_IDLE;
wire data_write_waiting = data_req && data_wr;
wire data_read_waiting = data_req && !data_wr;

// ============================================================================
// 4. 请求仲裁和外设单拍队列
// ============================================================================
// NAND/APB与SPI的连续单拍访问必须锁存请求内容，直到下游真正接收并返回。
// 普通uncached请求仍走主状态机，避免改变已验证的UART等地址窗口行为。
wire data_write_is_mmio = data_write_waiting && data_wr_len == 8'h00
                        && (data_wr_addr[31:16] == 16'h1fe7
                            || data_wr_addr[31:16] == 16'h1fe8);
wire data_read_is_mmio = data_read_waiting && data_rd_len == 8'h00
                       && (data_rd_addr[31:16] == 16'h1fe7
                           || data_rd_addr[31:16] == 16'h1fe8);
reg direct_mmio_read_pending;
reg direct_mmio_write_pending;
reg direct_mmio_read_issued;
reg direct_mmio_write_issued;
reg [31:0] direct_mmio_read_addr;
reg [2:0] direct_mmio_read_size;
reg [31:0] direct_mmio_write_addr;
reg [3:0] direct_mmio_write_wstrb;
reg [127:0] direct_mmio_write_data;
reg direct_mmio_read_response_valid;
reg direct_mmio_read_response_last;
reg [31:0] direct_mmio_read_response_data;
reg direct_mmio_write_response_valid;
wire direct_mmio_busy = direct_mmio_read_pending || direct_mmio_write_pending;
wire direct_mmio_read_accept = idle && !direct_mmio_busy && !cacop_valid
                             && data_read_is_mmio;
wire direct_mmio_write_accept = idle && !direct_mmio_busy && !cacop_valid
                              && data_write_is_mmio;
wire direct_mmio_read_req = direct_mmio_read_pending && !direct_mmio_read_issued;
wire direct_mmio_write_req = direct_mmio_write_pending && !direct_mmio_write_issued;
wire direct_mmio_req = direct_mmio_read_req || direct_mmio_write_req;
wire accept_data_write = idle && !direct_mmio_busy && !cacop_valid && data_write_waiting
                       && !data_write_is_mmio;
wire accept_data_read = idle && !direct_mmio_busy && !cacop_valid && !data_write_waiting
                      && data_read_waiting && !data_read_is_mmio;
wire accept_inst_read = idle && !direct_mmio_busy && !cacop_valid && !data_req && inst_req;
reg cacop_ready_r;

assign cacop_ready = cacop_ready_r;
assign data_wr_rdy = idle && !direct_mmio_busy && !cacop_valid;
assign data_rd_rdy = idle && !direct_mmio_busy && !cacop_valid
                   && !data_write_waiting;
assign inst_rd_rdy = idle && !direct_mmio_busy && !cacop_valid && !data_req;
assign inst_wr_rdy = 1'b1;

wire [INDEX_BITS-1:0] incoming_index =
    cacop_valid ? cacop_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS]
                                              : data_req
                                                ? (data_wr
                                                   ? data_wr_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS]
                                                   : data_rd_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS])
                                                : inst_rd_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
wire [INDEX_BITS-1:0] array_read_index = idle ? incoming_index : req_index;
reg line_write_enable;
reg [INDEX_BITS-1:0] line_write_index;
reg [1:0] line_write_way;
reg [TAG_BITS-1:0] line_write_tag;
reg [LINE_BITS-1:0] line_write_data;

l2_way_array #(.DEPTH(SETS), .ADDR_BITS(INDEX_BITS), .TAG_BITS(TAG_BITS),
               .DATA_BITS(LINE_BITS)) way_array0(
    .clk(clk), .read_addr(array_read_index), .read_tag(tag_out0), .read_data(data_out0),
    .write_enable(line_write_enable && line_write_way == 2'd0),
    .write_addr(line_write_index), .write_tag(line_write_tag), .write_data(line_write_data)
);
l2_way_array #(.DEPTH(SETS), .ADDR_BITS(INDEX_BITS), .TAG_BITS(TAG_BITS),
               .DATA_BITS(LINE_BITS)) way_array1(
    .clk(clk), .read_addr(array_read_index), .read_tag(tag_out1), .read_data(data_out1),
    .write_enable(line_write_enable && line_write_way == 2'd1),
    .write_addr(line_write_index), .write_tag(line_write_tag), .write_data(line_write_data)
);
l2_way_array #(.DEPTH(SETS), .ADDR_BITS(INDEX_BITS), .TAG_BITS(TAG_BITS),
               .DATA_BITS(LINE_BITS)) way_array2(
    .clk(clk), .read_addr(array_read_index), .read_tag(tag_out2), .read_data(data_out2),
    .write_enable(line_write_enable && line_write_way == 2'd2),
    .write_addr(line_write_index), .write_tag(line_write_tag), .write_data(line_write_data)
);
l2_way_array #(.DEPTH(SETS), .ADDR_BITS(INDEX_BITS), .TAG_BITS(TAG_BITS),
               .DATA_BITS(LINE_BITS)) way_array3(
    .clk(clk), .read_addr(array_read_index), .read_tag(tag_out3), .read_data(data_out3),
    .write_enable(line_write_enable && line_write_way == 2'd3),
    .write_addr(line_write_index), .write_tag(line_write_tag), .write_data(line_write_data)
);

// ============================================================================
// 5. 命中、victim和替换状态
// ============================================================================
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

function automatic [LINE_BITS-1:0] way_data;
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

function automatic [127:0] select_l1_line;
    input [255:0] line;
    input half;
    begin
        if (LINE_BYTES == 32 && half)
            select_l1_line = line[255:128];
        else
            select_l1_line = line[127:0];
    end
endfunction

function automatic [255:0] merge_l1_line;
    input [255:0] line;
    input [127:0] update;
    input half;
    reg [255:0] merged;
    begin
        merged = line;
        if (LINE_BYTES == 32 && half)
            merged[255:128] = update;
        else
            merged[127:0] = update;
        merge_l1_line = merged;
    end
endfunction

wire [255:0] lookup_line = way_data(lookup_hit_way);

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

task automatic mark_line;
    input [INDEX_BITS-1:0] index;
    input [1:0] way;
    input dirty_value;
    begin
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

// ============================================================================
// 6. 上下游响应和写回后继
// ============================================================================
wire response_valid = state == S_RESPONSE;
`ifdef MYCPU_ENABLE_L2_EARLY_RESPONSE
wire l2_early_response_enabled = LINE_BYTES == 32;
wire refill_early_response_valid = l2_early_response_enabled
                                && state == S_MEM_REFILL
                                && !req_is_writeback
                                && mem_ret_valid
                                && (refill_beat[BEAT_BITS-1] == req_addr[4]);
wire refill_early_response_last = refill_early_response_valid
                               && (refill_beat[1:0] == 2'b11);
`else
wire l2_early_response_enabled = 1'b0;
wire refill_early_response_valid = 1'b0;
wire refill_early_response_last = 1'b0;
`endif
assign inst_ret_valid = (response_valid || refill_early_response_valid)
                     && !req_source_data;
assign data_ret_valid = ((response_valid || refill_early_response_valid)
                      && req_source_data)
                      || (state == S_UC_RD_WAIT && mem_ret_valid)
                      || direct_mmio_read_response_valid;
assign inst_ret_last = inst_ret_valid && (refill_early_response_valid
                                        ? refill_early_response_last
                                        : response_beat == 2'd3);
assign data_ret_last = (refill_early_response_valid && req_source_data)
                     ? refill_early_response_last
                     : (response_valid && req_source_data) ? response_beat == 2'd3
                     : (state == S_UC_RD_WAIT) ? mem_ret_last
                     : direct_mmio_read_response_valid
                       ? direct_mmio_read_response_last : 1'b0;
assign inst_ret_data = refill_early_response_valid ? mem_ret_data
                                                   : response_line[response_beat*32 +: 32];
assign data_ret_data = (refill_early_response_valid && req_source_data)
                     ? mem_ret_data
                     : (response_valid && req_source_data)
                     ? response_line[response_beat*32 +: 32]
                     : direct_mmio_read_response_valid
                       ? direct_mmio_read_response_data : mem_ret_data;

assign mem_req = direct_mmio_req || (state == S_MEM_WB_REQ) || (state == S_MEM_RD_REQ)
              || (state == S_UC_RD_REQ) || (state == S_UC_WR_REQ);
assign mem_wr = direct_mmio_write_req || (state == S_MEM_WB_REQ)
              || (state == S_UC_WR_REQ);
assign mem_rd_len = direct_mmio_read_req ? 8'h00
                  : state == S_MEM_RD_REQ ? MEM_LINE_LEN : 8'h00;
assign mem_rd_addr = direct_mmio_read_req ? direct_mmio_read_addr
                   : state == S_MEM_RD_REQ
                     ? {req_addr[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} : req_addr;
assign mem_rd_size = direct_mmio_read_req ? direct_mmio_read_size
                   : state == S_MEM_RD_REQ ? 3'b010 : uc_size;
assign mem_wr_len = direct_mmio_write_req ? 8'h00
                  : state == S_MEM_WB_REQ ? 8'h03 : 8'h00;
assign mem_wr_addr = direct_mmio_write_req ? direct_mmio_write_addr
                   : state == S_MEM_WB_REQ
                     ? victim_addr + (wb_second_half ? 32'd16 : 32'd0) : req_addr;
assign mem_wr_wstrb = direct_mmio_write_req ? direct_mmio_write_wstrb
                    : state == S_MEM_WB_REQ ? 4'hf : uc_wstrb;
assign mem_wr_data = direct_mmio_write_req ? direct_mmio_write_data
                   : state == S_MEM_WB_REQ
                     ? (wb_second_half ? victim_data[255:128] : victim_data[127:0])
                     : {96'b0, uc_write_word};
assign uncached_addr_ok = mem_data_addr_ok
                        && (direct_mmio_read_pending || direct_mmio_write_pending
                            || state == S_UC_RD_REQ || state == S_UC_RD_WAIT
                            || state == S_UC_WR_REQ || state == S_UC_WR_WAIT);
assign uncached_data_ok = (mem_data_data_ok
                        && (state == S_UC_RD_WAIT || state == S_UC_WR_WAIT))
                        || direct_mmio_read_response_valid
                        || direct_mmio_write_response_valid;

wire [1:0] replacement_way = USE_RRIP
                           ? choose_rrip_victim(valid_bits[req_index], rrpv_bits[req_index])
                           : choose_victim(valid_bits[req_index], plru_bits[req_index]);
wire replacement_dirty = valid_bits[req_index][replacement_way]
                       && dirty_bits[req_index][replacement_way];
wire [31:0] replacement_addr =
    {way_tag(replacement_way), req_index, {OFFSET_BITS{1'b0}}};

wire maint_hit_mode = req_maint_op == 2'b10;
wire [1:0] maint_way = maint_hit_mode ? lookup_hit_way : req_addr[1:0];
wire maint_present = maint_hit_mode ? lookup_hit : valid_bits[req_index][maint_way];
wire maint_writeback = req_maint_op != 2'b00 && maint_present
                     && dirty_bits[req_index][maint_way];

// ============================================================================
// 7. 回填完成和阵列写入口
// ============================================================================
// 最后一拍数据与此前各拍拼成完整line；metadata和data在同一拍安装。
wire refill_complete = state == S_MEM_REFILL && mem_ret_valid
                     && (mem_ret_last || refill_beat == LAST_BEAT);
reg [255:0] refill_complete_line;
always @(*) begin
    refill_complete_line = refill_line;
    refill_complete_line[refill_beat*32 +: 32] = mem_ret_data;
end

wire [255:0] refill_install_line =
    req_is_writeback
    ? merge_l1_line(refill_complete_line, req_write_data, req_addr[4])
    : refill_complete_line;

`ifndef SYNTHESIS
// 这些计数器只用于仿真归因，不进入FPGA网表，也不改变L2对外接口。
reg        perf_dump_enabled;
reg [63:0] perf_cycle_cnt;
reg [63:0] perf_busy_cycle_cnt;
reg [63:0] perf_inst_accept_cnt;
reg [63:0] perf_data_read_accept_cnt;
reg [63:0] perf_data_write_accept_cnt;
reg [63:0] perf_inst_blocked_by_data_cnt;
reg [63:0] perf_inst_blocked_busy_cnt;
reg [63:0] perf_data_blocked_busy_cnt;
reg [63:0] perf_inst_hit_cnt;
reg [63:0] perf_inst_miss_cnt;
reg [63:0] perf_data_read_hit_cnt;
reg [63:0] perf_data_read_miss_cnt;
reg [63:0] perf_data_writeback_hit_cnt;
reg [63:0] perf_data_writeback_miss_cnt;
reg [63:0] perf_dirty_evict_cnt;
reg [63:0] perf_adjacent_miss_cnt;
reg [63:0] perf_lookup_cycle_cnt;
reg [63:0] perf_response_cycle_cnt;
reg [63:0] perf_mem_read_req_cycle_cnt;
reg [63:0] perf_mem_read_req_wait_cnt;
reg [63:0] perf_mem_refill_cycle_cnt;
reg [63:0] perf_mem_refill_wait_cnt;
reg [63:0] perf_mem_write_req_cycle_cnt;
reg [63:0] perf_mem_write_req_wait_cnt;
reg [63:0] perf_mem_write_wait_cycle_cnt;
reg [31:4] perf_last_miss_line;
reg        perf_last_miss_valid;

initial perf_dump_enabled = $test$plusargs("MYCPU_DUMP_PERF");

always @(posedge clk) begin
    if (!resetn) begin
        perf_cycle_cnt <= 64'b0;
        perf_busy_cycle_cnt <= 64'b0;
        perf_inst_accept_cnt <= 64'b0;
        perf_data_read_accept_cnt <= 64'b0;
        perf_data_write_accept_cnt <= 64'b0;
        perf_inst_blocked_by_data_cnt <= 64'b0;
        perf_inst_blocked_busy_cnt <= 64'b0;
        perf_data_blocked_busy_cnt <= 64'b0;
        perf_inst_hit_cnt <= 64'b0;
        perf_inst_miss_cnt <= 64'b0;
        perf_data_read_hit_cnt <= 64'b0;
        perf_data_read_miss_cnt <= 64'b0;
        perf_data_writeback_hit_cnt <= 64'b0;
        perf_data_writeback_miss_cnt <= 64'b0;
        perf_dirty_evict_cnt <= 64'b0;
        perf_adjacent_miss_cnt <= 64'b0;
        perf_lookup_cycle_cnt <= 64'b0;
        perf_response_cycle_cnt <= 64'b0;
        perf_mem_read_req_cycle_cnt <= 64'b0;
        perf_mem_read_req_wait_cnt <= 64'b0;
        perf_mem_refill_cycle_cnt <= 64'b0;
        perf_mem_refill_wait_cnt <= 64'b0;
        perf_mem_write_req_cycle_cnt <= 64'b0;
        perf_mem_write_req_wait_cnt <= 64'b0;
        perf_mem_write_wait_cycle_cnt <= 64'b0;
        perf_last_miss_line <= 28'b0;
        perf_last_miss_valid <= 1'b0;
    end else begin
        perf_cycle_cnt <= perf_cycle_cnt + 64'b1;
        if (!idle)
            perf_busy_cycle_cnt <= perf_busy_cycle_cnt + 64'b1;
        if (accept_inst_read)
            perf_inst_accept_cnt <= perf_inst_accept_cnt + 64'b1;
        if (accept_data_read)
            perf_data_read_accept_cnt <= perf_data_read_accept_cnt + 64'b1;
        if (accept_data_write)
            perf_data_write_accept_cnt <= perf_data_write_accept_cnt + 64'b1;
        if (idle && inst_req && data_req)
            perf_inst_blocked_by_data_cnt <= perf_inst_blocked_by_data_cnt + 64'b1;
        if (!idle && inst_req)
            perf_inst_blocked_busy_cnt <= perf_inst_blocked_busy_cnt + 64'b1;
        if (!idle && data_req)
            perf_data_blocked_busy_cnt <= perf_data_blocked_busy_cnt + 64'b1;

        if (state == S_LOOKUP) begin
            perf_lookup_cycle_cnt <= perf_lookup_cycle_cnt + 64'b1;
            if (!req_source_data) begin
                if (lookup_hit)
                    perf_inst_hit_cnt <= perf_inst_hit_cnt + 64'b1;
                else
                    perf_inst_miss_cnt <= perf_inst_miss_cnt + 64'b1;
            end else if (req_is_writeback) begin
                if (lookup_hit)
                    perf_data_writeback_hit_cnt <= perf_data_writeback_hit_cnt + 64'b1;
                else
                    perf_data_writeback_miss_cnt <= perf_data_writeback_miss_cnt + 64'b1;
            end else begin
                if (lookup_hit)
                    perf_data_read_hit_cnt <= perf_data_read_hit_cnt + 64'b1;
                else
                    perf_data_read_miss_cnt <= perf_data_read_miss_cnt + 64'b1;
            end
            if (!lookup_hit) begin
                if (replacement_dirty)
                    perf_dirty_evict_cnt <= perf_dirty_evict_cnt + 64'b1;
                if (perf_last_miss_valid
                    && ((req_addr[31:4] == perf_last_miss_line + 28'b1)
                        || (perf_last_miss_line == req_addr[31:4] + 28'b1)))
                    perf_adjacent_miss_cnt <= perf_adjacent_miss_cnt + 64'b1;
                perf_last_miss_line <= req_addr[31:4];
                perf_last_miss_valid <= 1'b1;
            end
        end

        if (state == S_RESPONSE)
            perf_response_cycle_cnt <= perf_response_cycle_cnt + 64'b1;
        if (state == S_MEM_RD_REQ) begin
            perf_mem_read_req_cycle_cnt <= perf_mem_read_req_cycle_cnt + 64'b1;
            if (!mem_rd_rdy)
                perf_mem_read_req_wait_cnt <= perf_mem_read_req_wait_cnt + 64'b1;
        end
        if (state == S_MEM_REFILL) begin
            perf_mem_refill_cycle_cnt <= perf_mem_refill_cycle_cnt + 64'b1;
            if (!mem_ret_valid)
                perf_mem_refill_wait_cnt <= perf_mem_refill_wait_cnt + 64'b1;
        end
        if (state == S_MEM_WB_REQ) begin
            perf_mem_write_req_cycle_cnt <= perf_mem_write_req_cycle_cnt + 64'b1;
            if (!mem_wr_rdy)
                perf_mem_write_req_wait_cnt <= perf_mem_write_req_wait_cnt + 64'b1;
        end
        if (state == S_MEM_WB_WAIT)
            perf_mem_write_wait_cycle_cnt <= perf_mem_write_wait_cycle_cnt + 64'b1;
    end
end

final begin
    if (perf_dump_enabled) begin
        $display("MYCPU_L2_PERF cycle=%0d", perf_cycle_cnt);
        $display("MYCPU_L2_PERF busy_cycle=%0d", perf_busy_cycle_cnt);
        $display("MYCPU_L2_PERF inst_accept=%0d", perf_inst_accept_cnt);
        $display("MYCPU_L2_PERF data_read_accept=%0d", perf_data_read_accept_cnt);
        $display("MYCPU_L2_PERF data_write_accept=%0d", perf_data_write_accept_cnt);
        $display("MYCPU_L2_PERF inst_blocked_by_data=%0d", perf_inst_blocked_by_data_cnt);
        $display("MYCPU_L2_PERF inst_blocked_busy=%0d", perf_inst_blocked_busy_cnt);
        $display("MYCPU_L2_PERF data_blocked_busy=%0d", perf_data_blocked_busy_cnt);
        $display("MYCPU_L2_PERF inst_hit=%0d", perf_inst_hit_cnt);
        $display("MYCPU_L2_PERF inst_miss=%0d", perf_inst_miss_cnt);
        $display("MYCPU_L2_PERF data_read_hit=%0d", perf_data_read_hit_cnt);
        $display("MYCPU_L2_PERF data_read_miss=%0d", perf_data_read_miss_cnt);
        $display("MYCPU_L2_PERF data_writeback_hit=%0d", perf_data_writeback_hit_cnt);
        $display("MYCPU_L2_PERF data_writeback_miss=%0d", perf_data_writeback_miss_cnt);
        $display("MYCPU_L2_PERF dirty_evict=%0d", perf_dirty_evict_cnt);
        $display("MYCPU_L2_PERF adjacent_16B_miss=%0d", perf_adjacent_miss_cnt);
        $display("MYCPU_L2_PERF lookup_cycle=%0d", perf_lookup_cycle_cnt);
        $display("MYCPU_L2_PERF response_cycle=%0d", perf_response_cycle_cnt);
        $display("MYCPU_L2_PERF mem_read_req_cycle=%0d", perf_mem_read_req_cycle_cnt);
        $display("MYCPU_L2_PERF mem_read_req_wait=%0d", perf_mem_read_req_wait_cnt);
        $display("MYCPU_L2_PERF mem_refill_cycle=%0d", perf_mem_refill_cycle_cnt);
        $display("MYCPU_L2_PERF mem_refill_wait=%0d", perf_mem_refill_wait_cnt);
        $display("MYCPU_L2_PERF mem_write_req_cycle=%0d", perf_mem_write_req_cycle_cnt);
        $display("MYCPU_L2_PERF mem_write_req_wait=%0d", perf_mem_write_req_wait_cnt);
        $display("MYCPU_L2_PERF mem_write_wait_cycle=%0d", perf_mem_write_wait_cycle_cnt);
    end
end
`endif

always @(*) begin
    line_write_enable = 1'b0;
    line_write_index = req_index;
    line_write_way = req_way;
    line_write_tag = req_tag;
    line_write_data = merge_l1_line(lookup_line,
                                    req_write_data, req_addr[4]);

    if (state == S_LOOKUP && lookup_hit && req_is_writeback) begin
        line_write_enable = 1'b1;
        line_write_way = lookup_hit_way;
    end else if (state == S_LOOKUP && !lookup_hit && !replacement_dirty
                 && req_is_writeback && LINE_BYTES == 16) begin
        line_write_enable = 1'b1;
        line_write_way = replacement_way;
        line_write_data = req_write_data;
    end else if (state == S_MEM_WB_WAIT && wb_seen_busy && mem_wr_rdy
                 && wb_action == WB_THEN_INSTALL && LINE_BYTES == 16) begin
        line_write_enable = 1'b1;
        line_write_data = req_write_data;
    end else if (refill_complete) begin
        line_write_enable = 1'b1;
        line_write_data = refill_install_line;
    end
end

// ============================================================================
// 8. 时序状态更新
// ============================================================================
always @(posedge clk) begin
    if (!resetn) begin
        state <= S_INIT;
        init_index <= {INDEX_BITS{1'b0}};
        cacop_ready_r <= 1'b0;
        cacop_done <= 1'b0;
        response_beat <= 2'b0;
        refill_beat <= {BEAT_BITS{1'b0}};
        wb_seen_busy <= 1'b0;
        wb_second_half <= 1'b0;
        req_replacement_full <= 1'b0;
        direct_mmio_read_pending <= 1'b0;
        direct_mmio_write_pending <= 1'b0;
        direct_mmio_read_issued <= 1'b0;
        direct_mmio_write_issued <= 1'b0;
        direct_mmio_read_addr <= 32'b0;
        direct_mmio_read_size <= 3'b0;
        direct_mmio_write_addr <= 32'b0;
        direct_mmio_write_wstrb <= 4'b0;
        direct_mmio_write_data <= 128'b0;
        direct_mmio_read_response_valid <= 1'b0;
        direct_mmio_read_response_last <= 1'b0;
        direct_mmio_read_response_data <= 32'b0;
        direct_mmio_write_response_valid <= 1'b0;
        drrip_psel <= 10'd512;
        brrip_counter <= 5'd0;
    end else begin
        cacop_done <= 1'b0;
        direct_mmio_read_response_valid <= 1'b0;
        direct_mmio_write_response_valid <= 1'b0;
        cacop_ready_r <= idle
                      && !direct_mmio_busy
                      && !(cacop_valid && cacop_ready_r)
                      && !direct_mmio_read_accept
                      && !direct_mmio_write_accept
                      && !accept_data_write
                      && !accept_data_read
                      && !accept_inst_read;
        if (direct_mmio_read_accept) begin
            direct_mmio_read_pending <= 1'b1;
            direct_mmio_read_issued <= 1'b0;
            direct_mmio_read_addr <= data_rd_addr;
            direct_mmio_read_size <= data_rd_size;
        end else begin
            if (direct_mmio_read_req && mem_rd_rdy)
                direct_mmio_read_issued <= 1'b1;
            if (direct_mmio_read_pending && mem_ret_valid) begin
                direct_mmio_read_response_valid <= 1'b1;
                direct_mmio_read_response_last <= mem_ret_last;
                direct_mmio_read_response_data <= mem_ret_data;
                if (mem_ret_last) begin
                    direct_mmio_read_pending <= 1'b0;
                    direct_mmio_read_issued <= 1'b0;
                end
            end
        end
        if (direct_mmio_write_accept) begin
            direct_mmio_write_pending <= 1'b1;
            direct_mmio_write_issued <= 1'b0;
            direct_mmio_write_addr <= data_wr_addr;
            direct_mmio_write_wstrb <= data_wr_wstrb;
            direct_mmio_write_data <= data_wr_data;
        end else begin
            if (direct_mmio_write_req && mem_wr_rdy)
                direct_mmio_write_issued <= 1'b1;
            if (direct_mmio_write_pending && mem_data_data_ok) begin
                direct_mmio_write_pending <= 1'b0;
                direct_mmio_write_issued <= 1'b0;
                direct_mmio_write_response_valid <= 1'b1;
            end
        end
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
                if (cacop_valid && cacop_ready_r) begin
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
                        mark_line(req_index, lookup_hit_way, 1'b1);
                        state <= S_IDLE;
                    end else begin
                        response_line <= select_l1_line(way_data(lookup_hit_way),
                                                       req_addr[4]);
                        response_beat <= 2'b0;
                        state <= S_RESPONSE;
                    end
                end else begin
                    req_way <= replacement_way;
                    req_replacement_full <= &valid_bits[req_index];
                    if (replacement_dirty) begin
                        victim_addr <= replacement_addr;
                        victim_data <= way_data(replacement_way);
                        wb_action <= req_is_writeback && LINE_BYTES == 16
                                   ? WB_THEN_INSTALL : WB_THEN_REFILL;
                        wb_second_half <= 1'b0;
                        state <= S_MEM_WB_REQ;
                    end else if (req_is_writeback && LINE_BYTES == 16) begin
                        mark_line(req_index, replacement_way, 1'b1);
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
                    if (LINE_BYTES == 32 && !wb_second_half) begin
                        wb_second_half <= 1'b1;
                        state <= S_MEM_WB_REQ;
                    end else if (wb_action == WB_THEN_REFILL) begin
                        wb_second_half <= 1'b0;
                        state <= S_MEM_RD_REQ;
                    end else if (wb_action == WB_THEN_INSTALL) begin
                        wb_second_half <= 1'b0;
                        mark_line(req_index, req_way, 1'b1);
                        replacement_install(req_index, req_way, req_replacement_full, 1'b1);
                        state <= S_IDLE;
                    end else if (wb_action == WB_THEN_UC_WRITE) begin
                        wb_second_half <= 1'b0;
                        state <= S_UC_WR_REQ;
                    end else if (wb_action == WB_THEN_UC_READ) begin
                        wb_second_half <= 1'b0;
                        state <= S_UC_RD_REQ;
                    end else begin
                        wb_second_half <= 1'b0;
                        cacop_done <= 1'b1;
                        state <= S_IDLE;
                    end
                end
            end

            S_MEM_RD_REQ: begin
                if (mem_rd_rdy) begin
                    refill_beat <= {BEAT_BITS{1'b0}};
                    refill_line <= 256'b0;
                    state <= S_MEM_REFILL;
                end
            end

            S_MEM_REFILL: begin
                if (mem_ret_valid) begin
                    if (refill_beat != LAST_BEAT)
                        refill_line[refill_beat*32 +: 32] <= mem_ret_data;
                    if (mem_ret_last || refill_beat == LAST_BEAT) begin
                        replacement_install(req_index, req_way, req_replacement_full,
                                            req_is_writeback);
                        mark_line(req_index, req_way, req_is_writeback);
                        if (req_is_writeback) begin
                            state <= S_IDLE;
                        end else if (l2_early_response_enabled) begin
                            state <= S_IDLE;
                        end else begin
                            response_line <= select_l1_line(refill_complete_line,
                                                           req_addr[4]);
                            response_beat <= 2'b0;
                            state <= S_RESPONSE;
                        end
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
                    victim_addr <= {req_tag, req_index, {OFFSET_BITS{1'b0}}};
                    victim_data <= way_data(lookup_hit_way);
                    valid_bits[req_index][lookup_hit_way] <= 1'b0;
                    dirty_bits[req_index][lookup_hit_way] <= 1'b0;
                    wb_action <= WB_THEN_UC_READ;
                    wb_second_half <= 1'b0;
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
                        victim_addr <= {req_tag, req_index, {OFFSET_BITS{1'b0}}};
                        victim_data <= way_data(lookup_hit_way);
                        wb_action <= WB_THEN_UC_WRITE;
                        wb_second_half <= 1'b0;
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
                    victim_addr <= {way_tag(maint_way), req_index,
                                    {OFFSET_BITS{1'b0}}};
                    victim_data <= way_data(maint_way);
                    valid_bits[req_index][maint_way] <= 1'b0;
                    dirty_bits[req_index][maint_way] <= 1'b0;
                    wb_action <= WB_THEN_MAINT;
                    wb_second_half <= 1'b0;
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

// ============================================================================
// 9. 单路同步Tag/Data RAM
// ============================================================================
// tag和line合并存储，保证Vivado能够推断BRAM；四路实例共享读索引，
// 仅被选中的一路接受写入。
module l2_way_array #(
    parameter integer DEPTH = 1024,
    parameter integer ADDR_BITS = 10,
    parameter integer TAG_BITS = 18,
    parameter integer DATA_BITS = 128
)(
    input  wire                 clk,
    input  wire [ADDR_BITS-1:0] read_addr,
    output reg  [TAG_BITS-1:0]  read_tag,
    output reg  [DATA_BITS-1:0] read_data,
    input  wire                 write_enable,
    input  wire [ADDR_BITS-1:0] write_addr,
    input  wire [TAG_BITS-1:0]  write_tag,
    input  wire [DATA_BITS-1:0] write_data
);

(* ram_style = "block" *) reg [TAG_BITS+DATA_BITS-1:0] storage [0:DEPTH-1];

always @(posedge clk) begin
    {read_tag, read_data} <= storage[read_addr];
    if (write_enable)
        storage[write_addr] <= {write_tag, write_data};
end

endmodule

`endif
