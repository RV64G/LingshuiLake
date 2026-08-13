// 统一L2 Cache：64KiB、四路、32B缓存行和Tree-PLRU替换。

`ifndef MYCPU_L2_CACHE_SV
`define MYCPU_L2_CACHE_SV

module l2_cache #(                                                                                  // 定义 l2_cache 模块。
    parameter integer CAPACITY_BYTES = 64 * 1024,                                                   // 定义本模块使用的常量或状态编码。
    parameter integer WAYS = 4,                                                                     // 定义本模块使用的常量或状态编码。
    parameter integer LINE_BYTES = 16                                                               // 定义本模块使用的常量或状态编码。
)(
    input  wire         clk,                                                                        // 声明模块端口 clk。
    input  wire         resetn,                                                                     // 声明模块端口 resetn。

    input  wire         inst_req,                                                                   // 声明模块端口 inst_req。
    input  wire [31:0]  inst_rd_addr,                                                               // 声明模块端口 inst_rd_addr。
    output wire         inst_rd_rdy,                                                                // 声明模块端口 inst_rd_rdy。
    output wire         inst_ret_valid,                                                             // 声明模块端口 inst_ret_valid。
    output wire         inst_ret_last,                                                              // 声明模块端口 inst_ret_last。
    output wire [31:0]  inst_ret_data,                                                              // 声明模块端口 inst_ret_data。
    output wire         inst_wr_rdy,                                                                // 声明模块端口 inst_wr_rdy。

    input  wire         data_req,                                                                   // 声明模块端口 data_req。
    input  wire         data_wr,                                                                    // 声明模块端口 data_wr。
    input  wire [7:0]   data_rd_len,                                                                // 声明模块端口 data_rd_len。
    input  wire [31:0]  data_rd_addr,                                                               // 声明模块端口 data_rd_addr。
    input  wire [2:0]   data_rd_size,                                                               // 声明模块端口 data_rd_size。
    output wire         data_rd_rdy,                                                                // 声明模块端口 data_rd_rdy。
    output wire         data_ret_valid,                                                             // 声明模块端口 data_ret_valid。
    output wire         data_ret_last,                                                              // 声明模块端口 data_ret_last。
    output wire [31:0]  data_ret_data,                                                              // 声明模块端口 data_ret_data。
    input  wire [7:0]   data_wr_len,                                                                // 声明模块端口 data_wr_len。
    input  wire [31:0]  data_wr_addr,                                                               // 声明模块端口 data_wr_addr。
    input  wire [3:0]   data_wr_wstrb,                                                              // 声明模块端口 data_wr_wstrb。
    input  wire [127:0] data_wr_data,                                                               // 声明模块端口 data_wr_data。
    output wire         data_wr_rdy,                                                                // 声明模块端口 data_wr_rdy。

    input  wire         cacop_valid,                                                                // 声明模块端口 cacop_valid。
    input  wire [1:0]   cacop_op,                                                                   // 声明模块端口 cacop_op。
    input  wire [31:0]  cacop_addr,                                                                 // 声明模块端口 cacop_addr。
    output wire         cacop_ready,                                                                // 声明模块端口 cacop_ready。
    output reg          cacop_done,                                                                 // 声明模块端口 cacop_done。

    output wire         mem_req,                                                                    // 声明模块端口 mem_req。
    output wire         mem_wr,                                                                     // 声明模块端口 mem_wr。
    output wire [7:0]   mem_rd_len,                                                                 // 声明模块端口 mem_rd_len。
    output wire [31:0]  mem_rd_addr,                                                                // 声明模块端口 mem_rd_addr。
    output wire [2:0]   mem_rd_size,                                                                // 声明模块端口 mem_rd_size。
    input  wire         mem_rd_rdy,                                                                 // 声明模块端口 mem_rd_rdy。
    input  wire         mem_ret_valid,                                                              // 声明模块端口 mem_ret_valid。
    input  wire         mem_ret_last,                                                               // 声明模块端口 mem_ret_last。
    input  wire [31:0]  mem_ret_data,                                                               // 声明模块端口 mem_ret_data。
    output wire [7:0]   mem_wr_len,                                                                 // 声明模块端口 mem_wr_len。
    output wire [31:0]  mem_wr_addr,                                                                // 声明模块端口 mem_wr_addr。
    output wire [3:0]   mem_wr_wstrb,                                                               // 声明模块端口 mem_wr_wstrb。
    output wire [127:0] mem_wr_data,                                                                // 声明模块端口 mem_wr_data。
    input  wire         mem_wr_rdy,                                                                 // 声明模块端口 mem_wr_rdy。
    input  wire         mem_data_addr_ok,                                                           // 声明模块端口 mem_data_addr_ok。
    input  wire         mem_data_data_ok,                                                           // 声明模块端口 mem_data_data_ok。
    output wire         uncached_addr_ok,                                                           // 声明模块端口 uncached_addr_ok。
    output wire         uncached_data_ok                                                            // 声明模块端口 uncached_data_ok。
);

// ============================================================================
// 1. 几何参数和替换策略
// ============================================================================
localparam integer SETS = CAPACITY_BYTES / (WAYS * LINE_BYTES);                                     // 定义本模块使用的常量或状态编码。
localparam integer INDEX_BITS = $clog2(SETS);                                                       // 定义本模块使用的常量或状态编码。
localparam integer OFFSET_BITS = $clog2(LINE_BYTES);                                                // 定义本模块使用的常量或状态编码。
localparam integer LINE_BITS = LINE_BYTES * 8;                                                      // 定义本模块使用的常量或状态编码。
localparam integer LINE_BEATS = LINE_BYTES / 4;                                                     // 定义本模块使用的常量或状态编码。
localparam integer BEAT_BITS = $clog2(LINE_BEATS);                                                  // 定义本模块使用的常量或状态编码。
localparam integer TAG_BITS = 32 - INDEX_BITS - OFFSET_BITS;                                        // 定义本模块使用的常量或状态编码。
localparam [INDEX_BITS-1:0] LAST_SET = SETS - 1;                                                    // 定义本模块使用的常量或状态编码。
localparam [BEAT_BITS-1:0] LAST_BEAT = LINE_BEATS - 1;                                              // 定义本模块使用的常量或状态编码。
localparam [7:0] MEM_LINE_LEN = LINE_BEATS - 1;                                                     // 定义本模块使用的常量或状态编码。

initial begin
    if (WAYS != 4 || (LINE_BYTES != 16 && LINE_BYTES != 32)                                         // 条件成立时执行该分支。
        || (SETS & (SETS - 1)) != 0)
        $error("l2_cache requires four ways, 16/32-byte lines and power-of-two sets");
end

// ============================================================================
// 2. 阻塞式主状态机
// ============================================================================
// wb_action记录脏行写回完成后的唯一后继，避免 refill、维护和uncached请求
// 各自复制一套写回状态。
localparam [4:0] S_INIT          = 5'd0;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_IDLE          = 5'd1;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_LOOKUP        = 5'd2;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_RESPONSE      = 5'd3;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_MEM_WB_REQ    = 5'd4;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_MEM_WB_WAIT   = 5'd5;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_MEM_RD_REQ    = 5'd6;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_MEM_REFILL    = 5'd7;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_RD_REQ     = 5'd8;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_RD_WAIT    = 5'd9;                                                            // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_WR_REQ     = 5'd10;                                                           // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_WR_WAIT    = 5'd11;                                                           // 定义本模块使用的常量或状态编码。
localparam [4:0] S_MAINT_LOOKUP  = 5'd12;                                                           // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_WR_LOOKUP  = 5'd13;                                                           // 定义本模块使用的常量或状态编码。
localparam [4:0] S_UC_RD_LOOKUP  = 5'd14;                                                           // 定义本模块使用的常量或状态编码。

localparam [2:0] WB_THEN_REFILL   = 3'd0;                                                           // 定义本模块使用的常量或状态编码。
localparam [2:0] WB_THEN_INSTALL  = 3'd1;                                                           // 定义本模块使用的常量或状态编码。
localparam [2:0] WB_THEN_MAINT    = 3'd2;                                                           // 定义本模块使用的常量或状态编码。
localparam [2:0] WB_THEN_UC_WRITE = 3'd3;                                                           // 定义本模块使用的常量或状态编码。
localparam [2:0] WB_THEN_UC_READ  = 3'd4;                                                           // 定义本模块使用的常量或状态编码。

reg [4:0] state;                                                                                    // 声明内部信号 state。
reg [INDEX_BITS-1:0] init_index;                                                                    // 声明内部信号 init_index。

// ============================================================================
// 3. Tag/Data阵列和当前请求
// ============================================================================
reg [3:0] valid_bits [0:SETS-1];                                                                    // 声明内部信号 valid_bits。
reg [3:0] dirty_bits [0:SETS-1];                                                                    // 声明内部信号 dirty_bits。
reg [2:0] plru_bits [0:SETS-1];                                                                     // 声明内部信号 plru_bits。

wire [TAG_BITS-1:0] tag_out0;                                                                       // 声明内部信号 tag_out0。
wire [TAG_BITS-1:0] tag_out1;                                                                       // 声明内部信号 tag_out1。
wire [TAG_BITS-1:0] tag_out2;                                                                       // 声明内部信号 tag_out2。
wire [TAG_BITS-1:0] tag_out3;                                                                       // 声明内部信号 tag_out3。
wire [LINE_BITS-1:0] data_out0;                                                                     // 声明内部信号 data_out0。
wire [LINE_BITS-1:0] data_out1;                                                                     // 声明内部信号 data_out1。
wire [LINE_BITS-1:0] data_out2;                                                                     // 声明内部信号 data_out2。
wire [LINE_BITS-1:0] data_out3;                                                                     // 声明内部信号 data_out3。

reg [31:0] req_addr;                                                                                // 声明内部信号 req_addr。
reg        req_source_data;                                                                         // 声明内部信号 req_source_data。
reg        req_is_writeback;                                                                        // 声明内部信号 req_is_writeback。
reg [127:0] req_write_data;                                                                         // 声明内部信号 req_write_data。
reg [1:0] req_maint_op;                                                                             // 声明内部信号 req_maint_op。
reg [1:0] req_way;                                                                                  // 声明内部信号 req_way。
reg [1:0] response_beat;                                                                            // 声明内部信号 response_beat。
reg [127:0] response_line;                                                                          // 声明内部信号 response_line。
reg [BEAT_BITS-1:0] refill_beat;                                                                    // 声明内部信号 refill_beat。
reg [255:0] refill_line;                                                                            // 声明内部信号 refill_line。
reg [31:0] victim_addr;                                                                             // 声明内部信号 victim_addr。
reg [255:0] victim_data;                                                                            // 声明内部信号 victim_data。
reg [2:0] wb_action;                                                                                // 声明内部信号 wb_action。
reg wb_seen_busy;                                                                                   // 声明内部信号 wb_seen_busy。
reg wb_second_half;                                                                                 // 声明内部信号 wb_second_half。

reg [2:0] uc_size;                                                                                  // 声明内部信号 uc_size。
reg [3:0] uc_wstrb;                                                                                 // 声明内部信号 uc_wstrb。
reg [31:0] uc_write_word;                                                                           // 声明内部信号 uc_write_word。

wire [INDEX_BITS-1:0] req_index =                                                                   // 声明内部信号 req_index。
    req_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
wire [TAG_BITS-1:0] req_tag = req_addr[31:INDEX_BITS+OFFSET_BITS];                                  // 声明内部信号 req_tag、req_addr。

wire idle = state == S_IDLE;                                                                        // 声明内部信号 idle、state、S_IDLE。
wire data_write_waiting = data_req && data_wr;                                                      // 声明内部信号 data_write_waiting、data_req、data_wr。
wire data_read_waiting = data_req && !data_wr;                                                      // 声明内部信号 data_read_waiting、data_req、data_wr。

// ============================================================================
// 4. 请求仲裁和外设单拍队列
// ============================================================================
// NAND/APB与SPI的连续单拍访问必须锁存请求内容，直到下游真正接收并返回。
// 普通uncached请求仍走主状态机，避免改变已验证的UART等地址窗口行为。
wire data_write_is_mmio = data_write_waiting && data_wr_len == 8'h00                                // 声明内部信号 data_write_waiting、data_wr_len、h00。
                        && (data_wr_addr[31:16] == 16'h1fe7
                            || data_wr_addr[31:16] == 16'h1fe8);
wire data_read_is_mmio = data_read_waiting && data_rd_len == 8'h00                                  // 声明内部信号 data_read_waiting、data_rd_len、h00。
                       && (data_rd_addr[31:16] == 16'h1fe7
                           || data_rd_addr[31:16] == 16'h1fe8);
reg direct_mmio_read_pending;                                                                       // 声明内部信号 direct_mmio_read_pending。
reg direct_mmio_write_pending;                                                                      // 声明内部信号 direct_mmio_write_pending。
reg direct_mmio_read_issued;                                                                        // 声明内部信号 direct_mmio_read_issued。
reg direct_mmio_write_issued;                                                                       // 声明内部信号 direct_mmio_write_issued。
reg [31:0] direct_mmio_read_addr;                                                                   // 声明内部信号 direct_mmio_read_addr。
reg [2:0] direct_mmio_read_size;                                                                    // 声明内部信号 direct_mmio_read_size。
reg [31:0] direct_mmio_write_addr;                                                                  // 声明内部信号 direct_mmio_write_addr。
reg [3:0] direct_mmio_write_wstrb;                                                                  // 声明内部信号 direct_mmio_write_wstrb。
reg [127:0] direct_mmio_write_data;                                                                 // 声明内部信号 direct_mmio_write_data。
reg direct_mmio_read_response_valid;                                                                // 声明内部信号 direct_mmio_read_response_valid。
reg direct_mmio_read_response_last;                                                                 // 声明内部信号 direct_mmio_read_response_last。
reg [31:0] direct_mmio_read_response_data;                                                          // 声明内部信号 direct_mmio_read_response_data。
reg direct_mmio_write_response_valid;                                                               // 声明内部信号 direct_mmio_write_response_valid。
wire direct_mmio_busy = direct_mmio_read_pending || direct_mmio_write_pending;                      // 声明内部信号 direct_mmio_busy、direct_mmio_read_pending、direct_mmio_write_pending。
wire direct_mmio_read_accept = idle && !direct_mmio_busy && !cacop_valid                            // 声明内部信号 idle、direct_mmio_busy、cacop_valid。
                             && data_read_is_mmio;
wire direct_mmio_write_accept = idle && !direct_mmio_busy && !cacop_valid                           // 声明内部信号 idle、direct_mmio_busy、cacop_valid。
                              && data_write_is_mmio;
wire direct_mmio_read_req = direct_mmio_read_pending && !direct_mmio_read_issued;                   // 声明内部信号 direct_mmio_read_req、direct_mmio_read_pending、direct_mmio_read_issued。
wire direct_mmio_write_req = direct_mmio_write_pending && !direct_mmio_write_issued;                // 声明内部信号 direct_mmio_write_req、direct_mmio_write_pending、direct_mmio_write_issued。
wire direct_mmio_req = direct_mmio_read_req || direct_mmio_write_req;                               // 声明内部信号 direct_mmio_req、direct_mmio_read_req、direct_mmio_write_req。
wire accept_data_write = idle && !direct_mmio_busy && !cacop_valid && data_write_waiting            // 声明内部信号 direct_mmio_busy、cacop_valid、data_write_waiting。
                       && !data_write_is_mmio;
wire accept_data_read = idle && !direct_mmio_busy && !cacop_valid && !data_write_waiting            // 声明内部信号 direct_mmio_busy、cacop_valid、data_write_waiting。
                      && data_read_waiting && !data_read_is_mmio;
wire accept_inst_read = idle && !direct_mmio_busy && !cacop_valid && !data_req && inst_req;         // 声明内部信号 cacop_valid、data_req、inst_req。
reg cacop_ready_r;                                                                                  // 声明内部信号 cacop_ready_r。

assign cacop_ready = cacop_ready_r;                                                                 // 组合生成 cacop_ready。
assign data_wr_rdy = idle && !direct_mmio_busy && !cacop_valid;                                     // 组合生成 data_wr_rdy。
assign data_rd_rdy = idle && !direct_mmio_busy && !cacop_valid                                      // 组合生成 data_rd_rdy。
                   && !data_write_waiting;
assign inst_rd_rdy = idle && !direct_mmio_busy && !cacop_valid && !data_req;                        // 组合生成 inst_rd_rdy。
assign inst_wr_rdy = 1'b1;                                                                          // 组合生成 inst_wr_rdy。

wire [INDEX_BITS-1:0] incoming_index =                                                              // 声明内部信号 incoming_index。
    cacop_valid ? cacop_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS]
                                              : data_req
                                                ? (data_wr
                                                   ? data_wr_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS]
                                                   : data_rd_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS])
                                                : inst_rd_addr[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
wire [INDEX_BITS-1:0] array_read_index = idle ? incoming_index : req_index;                         // 声明内部信号 idle、incoming_index、req_index。
reg line_write_enable;                                                                              // 声明内部信号 line_write_enable。
reg [INDEX_BITS-1:0] line_write_index;                                                              // 声明内部信号 line_write_index。
reg [1:0] line_write_way;                                                                           // 声明内部信号 line_write_way。
reg [TAG_BITS-1:0] line_write_tag;                                                                  // 声明内部信号 line_write_tag。
reg [LINE_BITS-1:0] line_write_data;                                                                // 声明内部信号 line_write_data。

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
wire [3:0] lookup_hits = {valid_bits[req_index][3] && tag_out3 == req_tag,                          // 声明内部信号 valid_bits、tag_out3、req_tag。
                          valid_bits[req_index][2] && tag_out2 == req_tag,
                          valid_bits[req_index][1] && tag_out1 == req_tag,
                          valid_bits[req_index][0] && tag_out0 == req_tag};
wire lookup_hit = |lookup_hits;                                                                     // 声明内部信号 lookup_hit、lookup_hits。
wire [1:0] lookup_hit_way = lookup_hits[0] ? 2'd0                                                   // 声明内部信号 lookup_hit_way、lookup_hits、d0。
                               : lookup_hits[1] ? 2'd1
                               : lookup_hits[2] ? 2'd2 : 2'd3;

function automatic [1:0] choose_victim;
    input [3:0] valid;                                                                              // 声明模块端口 valid。
    input [2:0] plru;                                                                               // 声明模块端口 plru。
    begin
        if (!valid[0]) choose_victim = 2'd0;                                                        // 条件成立时执行该分支。
        else if (!valid[1]) choose_victim = 2'd1;                                                   // 条件成立时执行该分支。
        else if (!valid[2]) choose_victim = 2'd2;                                                   // 条件成立时执行该分支。
        else if (!valid[3]) choose_victim = 2'd3;                                                   // 条件成立时执行该分支。
        else if (!plru[0]) choose_victim = plru[1] ? 2'd1 : 2'd0;                                   // 条件成立时执行该分支。
        else choose_victim = plru[2] ? 2'd3 : 2'd2;
    end
endfunction

function automatic [2:0] touch_plru;
    input [2:0] old_plru;                                                                           // 声明模块端口 old_plru。
    input [1:0] way;                                                                                // 声明模块端口 way。
    reg [2:0] next_plru;                                                                            // 声明内部信号 next_plru。
    begin
        next_plru = old_plru;                                                                       // 在当前组合过程设置 next_plru。
        case (way)                                                                                  // 按 way 选择处理路径。
            2'd0: begin next_plru[0] = 1'b1; next_plru[1] = 1'b1; end
            2'd1: begin next_plru[0] = 1'b1; next_plru[1] = 1'b0; end
            2'd2: begin next_plru[0] = 1'b0; next_plru[2] = 1'b1; end
            default: begin next_plru[0] = 1'b0; next_plru[2] = 1'b0; end
        endcase
        touch_plru = next_plru;                                                                     // 在当前组合过程设置 touch_plru。
    end
endfunction

function automatic [LINE_BITS-1:0] way_data;
    input [1:0] way;                                                                                // 声明模块端口 way。
    begin
        case (way)                                                                                  // 按 way 选择处理路径。
            2'd0: way_data = data_out0;
            2'd1: way_data = data_out1;
            2'd2: way_data = data_out2;
            default: way_data = data_out3;
        endcase
    end
endfunction

function automatic [127:0] select_l1_line;
    input [255:0] line;                                                                             // 声明模块端口 line。
    input half;                                                                                     // 声明模块端口 half。
    begin
        if (LINE_BYTES == 32 && half)                                                               // 条件成立时执行该分支。
            select_l1_line = line[255:128];                                                         // 在当前组合过程设置 select_l1_line。
        else
            select_l1_line = line[127:0];                                                           // 在当前组合过程设置 select_l1_line。
    end
endfunction

function automatic [255:0] merge_l1_line;
    input [255:0] line;                                                                             // 声明模块端口 line。
    input [127:0] update;                                                                           // 声明模块端口 update。
    input half;                                                                                     // 声明模块端口 half。
    reg [255:0] merged;                                                                             // 声明内部信号 merged。
    begin
        merged = line;                                                                              // 在当前组合过程设置 merged。
        if (LINE_BYTES == 32 && half)                                                               // 条件成立时执行该分支。
            merged[255:128] = update;                                                               // 在当前组合过程设置 merged[255:128]。
        else
            merged[127:0] = update;                                                                 // 在当前组合过程设置 merged[127:0]。
        merge_l1_line = merged;                                                                     // 在当前组合过程设置 merge_l1_line。
    end
endfunction

wire [255:0] lookup_line = way_data(lookup_hit_way);                                                // 声明内部信号 lookup_line、way_data、lookup_hit_way。

function automatic [TAG_BITS-1:0] way_tag;
    input [1:0] way;                                                                                // 声明模块端口 way。
    begin
        case (way)                                                                                  // 按 way 选择处理路径。
            2'd0: way_tag = tag_out0;
            2'd1: way_tag = tag_out1;
            2'd2: way_tag = tag_out2;
            default: way_tag = tag_out3;
        endcase
    end
endfunction

task automatic mark_line;
    input [INDEX_BITS-1:0] index;                                                                   // 声明模块端口 index。
    input [1:0] way;                                                                                // 声明模块端口 way。
    input dirty_value;                                                                              // 声明模块端口 dirty_value。
    begin
        valid_bits[index][way] <= 1'b1;                                                             // 时钟沿更新 valid_bits[index][way]。
        dirty_bits[index][way] <= dirty_value;                                                      // 时钟沿更新 dirty_bits[index][way]。
    end
endtask

task automatic replacement_touch;
    input [INDEX_BITS-1:0] index;                                                                   // 声明模块端口 index。
    input [1:0] way;                                                                                // 声明模块端口 way。
    begin
        plru_bits[index] <= touch_plru(plru_bits[index], way);                                      // 时钟沿更新 plru_bits[index]。
    end
endtask

task automatic replacement_install;
    input [INDEX_BITS-1:0] index;                                                                   // 声明模块端口 index。
    input [1:0] way;                                                                                // 声明模块端口 way。
    begin
        plru_bits[index] <= touch_plru(plru_bits[index], way);                                      // 时钟沿更新 plru_bits[index]。
    end
endtask

// ============================================================================
// 6. 上下游响应和写回后继
// ============================================================================
wire response_valid = state == S_RESPONSE;                                                          // 声明内部信号 response_valid、state、S_RESPONSE。
wire l2_early_response_enabled = LINE_BYTES == 32;                                                  // 声明内部信号 l2_early_response_enabled、LINE_BYTES。
wire refill_early_response_valid = l2_early_response_enabled                                        // 声明内部信号 refill_early_response_valid、l2_early_response_enabled。
                                && state == S_MEM_REFILL
                                && !req_is_writeback
                                && mem_ret_valid
                                && (refill_beat[BEAT_BITS-1] == req_addr[4]);
wire refill_early_response_last = refill_early_response_valid                                       // 声明内部信号 refill_early_response_last、refill_early_response_valid。
                               && (refill_beat[1:0] == 2'b11);
assign inst_ret_valid = (response_valid || refill_early_response_valid)                             // 组合生成 inst_ret_valid。
                     && !req_source_data;
assign data_ret_valid = ((response_valid || refill_early_response_valid)                            // 组合生成 data_ret_valid。
                      && req_source_data)
                      || (state == S_UC_RD_WAIT && mem_ret_valid)
                      || direct_mmio_read_response_valid;
assign inst_ret_last = inst_ret_valid && (refill_early_response_valid                               // 组合生成 inst_ret_last。
                                        ? refill_early_response_last
                                        : response_beat == 2'd3);
assign data_ret_last = (refill_early_response_valid && req_source_data)                             // 组合生成 data_ret_last。
                     ? refill_early_response_last
                     : (response_valid && req_source_data) ? response_beat == 2'd3
                     : (state == S_UC_RD_WAIT) ? mem_ret_last
                     : direct_mmio_read_response_valid
                       ? direct_mmio_read_response_last : 1'b0;
assign inst_ret_data = refill_early_response_valid ? mem_ret_data                                   // 组合生成 inst_ret_data。
                                                   : response_line[response_beat*32 +: 32];
assign data_ret_data = (refill_early_response_valid && req_source_data)                             // 组合生成 data_ret_data。
                     ? mem_ret_data
                     : (response_valid && req_source_data)
                     ? response_line[response_beat*32 +: 32]
                     : direct_mmio_read_response_valid
                       ? direct_mmio_read_response_data : mem_ret_data;

assign mem_req = direct_mmio_req || (state == S_MEM_WB_REQ) || (state == S_MEM_RD_REQ)              // 组合生成 mem_req。
              || (state == S_UC_RD_REQ) || (state == S_UC_WR_REQ);
assign mem_wr = direct_mmio_write_req || (state == S_MEM_WB_REQ)                                    // 组合生成 mem_wr。
              || (state == S_UC_WR_REQ);
assign mem_rd_len = direct_mmio_read_req ? 8'h00                                                    // 组合生成 mem_rd_len。
                  : state == S_MEM_RD_REQ ? MEM_LINE_LEN : 8'h00;
assign mem_rd_addr = direct_mmio_read_req ? direct_mmio_read_addr                                   // 组合生成 mem_rd_addr。
                   : state == S_MEM_RD_REQ
                     ? {req_addr[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}} : req_addr;
assign mem_rd_size = direct_mmio_read_req ? direct_mmio_read_size                                   // 组合生成 mem_rd_size。
                   : state == S_MEM_RD_REQ ? 3'b010 : uc_size;
assign mem_wr_len = direct_mmio_write_req ? 8'h00                                                   // 组合生成 mem_wr_len。
                  : state == S_MEM_WB_REQ ? 8'h03 : 8'h00;
assign mem_wr_addr = direct_mmio_write_req ? direct_mmio_write_addr                                 // 组合生成 mem_wr_addr。
                   : state == S_MEM_WB_REQ
                     ? victim_addr + (wb_second_half ? 32'd16 : 32'd0) : req_addr;
assign mem_wr_wstrb = direct_mmio_write_req ? direct_mmio_write_wstrb                               // 组合生成 mem_wr_wstrb。
                    : state == S_MEM_WB_REQ ? 4'hf : uc_wstrb;
assign mem_wr_data = direct_mmio_write_req ? direct_mmio_write_data                                 // 组合生成 mem_wr_data。
                   : state == S_MEM_WB_REQ
                     ? (wb_second_half ? victim_data[255:128] : victim_data[127:0])
                     : {96'b0, uc_write_word};
assign uncached_addr_ok = mem_data_addr_ok                                                          // 组合生成 uncached_addr_ok。
                        && (direct_mmio_read_pending || direct_mmio_write_pending
                            || state == S_UC_RD_REQ || state == S_UC_RD_WAIT
                            || state == S_UC_WR_REQ || state == S_UC_WR_WAIT);
assign uncached_data_ok = (mem_data_data_ok                                                         // 组合生成 uncached_data_ok。
                        && (state == S_UC_RD_WAIT || state == S_UC_WR_WAIT))
                        || direct_mmio_read_response_valid
                        || direct_mmio_write_response_valid;

wire [1:0] replacement_way = choose_victim(valid_bits[req_index], plru_bits[req_index]);            // 声明内部信号 choose_victim、valid_bits、plru_bits。
wire replacement_dirty = valid_bits[req_index][replacement_way]                                     // 声明内部信号 replacement_dirty、valid_bits。
                       && dirty_bits[req_index][replacement_way];
wire [31:0] replacement_addr =                                                                      // 声明内部信号 replacement_addr。
    {way_tag(replacement_way), req_index, {OFFSET_BITS{1'b0}}};

wire maint_hit_mode = req_maint_op == 2'b10;                                                        // 声明内部信号 maint_hit_mode、req_maint_op、b10。
wire [1:0] maint_way = maint_hit_mode ? lookup_hit_way : req_addr[1:0];                             // 声明内部信号 maint_hit_mode、lookup_hit_way、req_addr。
wire maint_present = maint_hit_mode ? lookup_hit : valid_bits[req_index][maint_way];                // 声明内部信号 maint_hit_mode、lookup_hit、valid_bits。
wire maint_writeback = req_maint_op != 2'b00 && maint_present                                       // 声明内部信号 req_maint_op、b00、maint_present。
                     && dirty_bits[req_index][maint_way];

// ============================================================================
// 7. 回填完成和阵列写入口
// ============================================================================
// 最后一拍数据与此前各拍拼成完整line；metadata和data在同一拍安装。
wire refill_complete = state == S_MEM_REFILL && mem_ret_valid                                       // 声明内部信号 state、S_MEM_REFILL、mem_ret_valid。
                     && (mem_ret_last || refill_beat == LAST_BEAT);
reg [255:0] refill_complete_line;                                                                   // 声明内部信号 refill_complete_line。
always @(*) begin                                                                                   // 组合计算本段控制与数据。
    refill_complete_line = refill_line;                                                             // 在当前组合过程设置 refill_complete_line。
    refill_complete_line[refill_beat*32 +: 32] = mem_ret_data;
end

wire [255:0] refill_install_line =                                                                  // 声明内部信号 refill_install_line。
    req_is_writeback
    ? merge_l1_line(refill_complete_line, req_write_data, req_addr[4])
    : refill_complete_line;


always @(*) begin                                                                                   // 组合计算本段控制与数据。
    line_write_enable = 1'b0;                                                                       // 在当前组合过程设置 line_write_enable。
    line_write_index = req_index;                                                                   // 在当前组合过程设置 line_write_index。
    line_write_way = req_way;                                                                       // 在当前组合过程设置 line_write_way。
    line_write_tag = req_tag;                                                                       // 在当前组合过程设置 line_write_tag。
    line_write_data = merge_l1_line(lookup_line,                                                    // 在当前组合过程设置 line_write_data。
                                    req_write_data, req_addr[4]);

    if (state == S_LOOKUP && lookup_hit && req_is_writeback) begin                                  // 条件成立时执行该分支。
        line_write_enable = 1'b1;                                                                   // 在当前组合过程设置 line_write_enable。
        line_write_way = lookup_hit_way;                                                            // 在当前组合过程设置 line_write_way。
    end else if (state == S_LOOKUP && !lookup_hit && !replacement_dirty
                 && req_is_writeback && LINE_BYTES == 16) begin
        line_write_enable = 1'b1;                                                                   // 在当前组合过程设置 line_write_enable。
        line_write_way = replacement_way;                                                           // 在当前组合过程设置 line_write_way。
        line_write_data = req_write_data;                                                           // 在当前组合过程设置 line_write_data。
    end else if (state == S_MEM_WB_WAIT && wb_seen_busy && mem_wr_rdy
                 && wb_action == WB_THEN_INSTALL && LINE_BYTES == 16) begin
        line_write_enable = 1'b1;                                                                   // 在当前组合过程设置 line_write_enable。
        line_write_data = req_write_data;                                                           // 在当前组合过程设置 line_write_data。
    end else if (refill_complete) begin
        line_write_enable = 1'b1;                                                                   // 在当前组合过程设置 line_write_enable。
        line_write_data = refill_install_line;                                                      // 在当前组合过程设置 line_write_data。
    end
end

// ============================================================================
// 8. 时序状态更新
// ============================================================================
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!resetn) begin                                                                              // 条件成立时执行该分支。
        state <= S_INIT;                                                                            // 时钟沿更新 state。
        init_index <= {INDEX_BITS{1'b0}};                                                           // 时钟沿更新 init_index。
        cacop_ready_r <= 1'b0;                                                                      // 时钟沿更新 cacop_ready_r。
        cacop_done <= 1'b0;                                                                         // 时钟沿更新 cacop_done。
        response_beat <= 2'b0;                                                                      // 时钟沿更新 response_beat。
        refill_beat <= {BEAT_BITS{1'b0}};                                                           // 时钟沿更新 refill_beat。
        wb_seen_busy <= 1'b0;                                                                       // 时钟沿更新 wb_seen_busy。
        wb_second_half <= 1'b0;                                                                     // 时钟沿更新 wb_second_half。
        direct_mmio_read_pending <= 1'b0;                                                           // 时钟沿更新 direct_mmio_read_pending。
        direct_mmio_write_pending <= 1'b0;                                                          // 时钟沿更新 direct_mmio_write_pending。
        direct_mmio_read_issued <= 1'b0;                                                            // 时钟沿更新 direct_mmio_read_issued。
        direct_mmio_write_issued <= 1'b0;                                                           // 时钟沿更新 direct_mmio_write_issued。
        direct_mmio_read_addr <= 32'b0;                                                             // 时钟沿更新 direct_mmio_read_addr。
        direct_mmio_read_size <= 3'b0;                                                              // 时钟沿更新 direct_mmio_read_size。
        direct_mmio_write_addr <= 32'b0;                                                            // 时钟沿更新 direct_mmio_write_addr。
        direct_mmio_write_wstrb <= 4'b0;                                                            // 时钟沿更新 direct_mmio_write_wstrb。
        direct_mmio_write_data <= 128'b0;                                                           // 时钟沿更新 direct_mmio_write_data。
        direct_mmio_read_response_valid <= 1'b0;                                                    // 时钟沿更新 direct_mmio_read_response_valid。
        direct_mmio_read_response_last <= 1'b0;                                                     // 时钟沿更新 direct_mmio_read_response_last。
        direct_mmio_read_response_data <= 32'b0;                                                    // 时钟沿更新 direct_mmio_read_response_data。
        direct_mmio_write_response_valid <= 1'b0;                                                   // 时钟沿更新 direct_mmio_write_response_valid。
    end else begin
        cacop_done <= 1'b0;                                                                         // 时钟沿更新 cacop_done。
        direct_mmio_read_response_valid <= 1'b0;                                                    // 时钟沿更新 direct_mmio_read_response_valid。
        direct_mmio_write_response_valid <= 1'b0;                                                   // 时钟沿更新 direct_mmio_write_response_valid。
        cacop_ready_r <= idle                                                                       // 时钟沿更新 cacop_ready_r。
                      && !direct_mmio_busy
                      && !(cacop_valid && cacop_ready_r)
                      && !direct_mmio_read_accept
                      && !direct_mmio_write_accept
                      && !accept_data_write
                      && !accept_data_read
                      && !accept_inst_read;
        if (direct_mmio_read_accept) begin                                                          // 条件成立时执行该分支。
            direct_mmio_read_pending <= 1'b1;                                                       // 时钟沿更新 direct_mmio_read_pending。
            direct_mmio_read_issued <= 1'b0;                                                        // 时钟沿更新 direct_mmio_read_issued。
            direct_mmio_read_addr <= data_rd_addr;                                                  // 时钟沿更新 direct_mmio_read_addr。
            direct_mmio_read_size <= data_rd_size;                                                  // 时钟沿更新 direct_mmio_read_size。
        end else begin
            if (direct_mmio_read_req && mem_rd_rdy)                                                 // 条件成立时执行该分支。
                direct_mmio_read_issued <= 1'b1;                                                    // 时钟沿更新 direct_mmio_read_issued。
            if (direct_mmio_read_pending && mem_ret_valid) begin                                    // 条件成立时执行该分支。
                direct_mmio_read_response_valid <= 1'b1;                                            // 时钟沿更新 direct_mmio_read_response_valid。
                direct_mmio_read_response_last <= mem_ret_last;                                     // 时钟沿更新 direct_mmio_read_response_last。
                direct_mmio_read_response_data <= mem_ret_data;                                     // 时钟沿更新 direct_mmio_read_response_data。
                if (mem_ret_last) begin                                                             // 条件成立时执行该分支。
                    direct_mmio_read_pending <= 1'b0;                                               // 时钟沿更新 direct_mmio_read_pending。
                    direct_mmio_read_issued <= 1'b0;                                                // 时钟沿更新 direct_mmio_read_issued。
                end
            end
        end
        if (direct_mmio_write_accept) begin                                                         // 条件成立时执行该分支。
            direct_mmio_write_pending <= 1'b1;                                                      // 时钟沿更新 direct_mmio_write_pending。
            direct_mmio_write_issued <= 1'b0;                                                       // 时钟沿更新 direct_mmio_write_issued。
            direct_mmio_write_addr <= data_wr_addr;                                                 // 时钟沿更新 direct_mmio_write_addr。
            direct_mmio_write_wstrb <= data_wr_wstrb;                                               // 时钟沿更新 direct_mmio_write_wstrb。
            direct_mmio_write_data <= data_wr_data;                                                 // 时钟沿更新 direct_mmio_write_data。
        end else begin
            if (direct_mmio_write_req && mem_wr_rdy)                                                // 条件成立时执行该分支。
                direct_mmio_write_issued <= 1'b1;                                                   // 时钟沿更新 direct_mmio_write_issued。
            if (direct_mmio_write_pending && mem_data_data_ok) begin                                // 条件成立时执行该分支。
                direct_mmio_write_pending <= 1'b0;                                                  // 时钟沿更新 direct_mmio_write_pending。
                direct_mmio_write_issued <= 1'b0;                                                   // 时钟沿更新 direct_mmio_write_issued。
                direct_mmio_write_response_valid <= 1'b1;                                           // 时钟沿更新 direct_mmio_write_response_valid。
            end
        end
        case (state)                                                                                // 按 state 选择处理路径。
            S_INIT: begin
                valid_bits[init_index] <= 4'b0;                                                     // 时钟沿更新 valid_bits[init_index]。
                dirty_bits[init_index] <= 4'b0;                                                     // 时钟沿更新 dirty_bits[init_index]。
                plru_bits[init_index] <= 3'b0;                                                      // 时钟沿更新 plru_bits[init_index]。
                if (init_index == LAST_SET) begin                                                   // 条件成立时执行该分支。
                    init_index <= {INDEX_BITS{1'b0}};                                               // 时钟沿更新 init_index。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
                end else begin
                    init_index <= init_index + 1'b1;                                                // 时钟沿更新 init_index。
                end
            end

            S_IDLE: begin
                if (cacop_valid && cacop_ready_r) begin                                             // 条件成立时执行该分支。
                    req_addr <= cacop_addr;                                                         // 时钟沿更新 req_addr。
                    req_maint_op <= cacop_op;                                                       // 时钟沿更新 req_maint_op。
                    state <= S_MAINT_LOOKUP;                                                        // 时钟沿更新 state。
                end else if (accept_data_write) begin
                    req_addr <= data_wr_addr;                                                       // 时钟沿更新 req_addr。
                    req_source_data <= 1'b1;                                                        // 时钟沿更新 req_source_data。
                    req_write_data <= data_wr_data;                                                 // 时钟沿更新 req_write_data。
                    uc_size <= 3'b010;                                                              // 时钟沿更新 uc_size。
                    uc_wstrb <= data_wr_wstrb;                                                      // 时钟沿更新 uc_wstrb。
                    uc_write_word <= data_wr_data[31:0];                                            // 时钟沿更新 uc_write_word。
                    if (data_wr_len == 8'h03) begin                                                 // 条件成立时执行该分支。
                        req_is_writeback <= 1'b1;                                                   // 时钟沿更新 req_is_writeback。
                        state <= S_LOOKUP;                                                          // 时钟沿更新 state。
                    end else begin
                        req_is_writeback <= 1'b0;                                                   // 时钟沿更新 req_is_writeback。
                        state <= S_UC_WR_LOOKUP;                                                    // 时钟沿更新 state。
                    end
                end else if (accept_data_read) begin
                    req_addr <= data_rd_addr;                                                       // 时钟沿更新 req_addr。
                    req_source_data <= 1'b1;                                                        // 时钟沿更新 req_source_data。
                    req_is_writeback <= 1'b0;                                                       // 时钟沿更新 req_is_writeback。
                    uc_size <= data_rd_size;                                                        // 时钟沿更新 uc_size。
                    if (data_rd_len == 8'h03)                                                       // 条件成立时执行该分支。
                        state <= S_LOOKUP;                                                          // 时钟沿更新 state。
                    else
                        state <= S_UC_RD_LOOKUP;                                                    // 时钟沿更新 state。
                end else if (accept_inst_read) begin
                    req_addr <= inst_rd_addr;                                                       // 时钟沿更新 req_addr。
                    req_source_data <= 1'b0;                                                        // 时钟沿更新 req_source_data。
                    req_is_writeback <= 1'b0;                                                       // 时钟沿更新 req_is_writeback。
                    state <= S_LOOKUP;                                                              // 时钟沿更新 state。
                end
            end

            S_LOOKUP: begin
                if (lookup_hit) begin                                                               // 条件成立时执行该分支。
                    replacement_touch(req_index, lookup_hit_way);
                    if (req_is_writeback) begin                                                     // 条件成立时执行该分支。
                        mark_line(req_index, lookup_hit_way, 1'b1);
                        state <= S_IDLE;                                                            // 时钟沿更新 state。
                    end else begin
                        response_line <= select_l1_line(way_data(lookup_hit_way),                   // 时钟沿更新 response_line。
                                                       req_addr[4]);
                        response_beat <= 2'b0;                                                      // 时钟沿更新 response_beat。
                        state <= S_RESPONSE;                                                        // 时钟沿更新 state。
                    end
                end else begin
                    req_way <= replacement_way;                                                     // 时钟沿更新 req_way。
                    if (replacement_dirty) begin                                                    // 条件成立时执行该分支。
                        victim_addr <= replacement_addr;                                            // 时钟沿更新 victim_addr。
                        victim_data <= way_data(replacement_way);                                   // 时钟沿更新 victim_data。
                        wb_action <= req_is_writeback && LINE_BYTES == 16                           // 时钟沿更新 wb_action。
                                   ? WB_THEN_INSTALL : WB_THEN_REFILL;
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_MEM_WB_REQ;                                                      // 时钟沿更新 state。
                    end else if (req_is_writeback && LINE_BYTES == 16) begin
                        mark_line(req_index, replacement_way, 1'b1);
                        replacement_install(req_index, replacement_way);
                        state <= S_IDLE;                                                            // 时钟沿更新 state。
                    end else begin
                        state <= S_MEM_RD_REQ;                                                      // 时钟沿更新 state。
                    end
                end
            end

            S_RESPONSE: begin
                if (response_beat == 2'd3) begin                                                    // 条件成立时执行该分支。
                    response_beat <= 2'b0;                                                          // 时钟沿更新 response_beat。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
                end else begin
                    response_beat <= response_beat + 1'b1;                                          // 时钟沿更新 response_beat。
                end
            end

            S_MEM_WB_REQ: begin
                if (mem_wr_rdy) begin                                                               // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b0;                                                           // 时钟沿更新 wb_seen_busy。
                    state <= S_MEM_WB_WAIT;                                                         // 时钟沿更新 state。
                end
            end

            S_MEM_WB_WAIT: begin
                if (!mem_wr_rdy)                                                                    // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b1;                                                           // 时钟沿更新 wb_seen_busy。
                if (wb_seen_busy && mem_wr_rdy) begin                                               // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b0;                                                           // 时钟沿更新 wb_seen_busy。
                    if (LINE_BYTES == 32 && !wb_second_half) begin                                  // 条件成立时执行该分支。
                        wb_second_half <= 1'b1;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_MEM_WB_REQ;                                                      // 时钟沿更新 state。
                    end else if (wb_action == WB_THEN_REFILL) begin
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_MEM_RD_REQ;                                                      // 时钟沿更新 state。
                    end else if (wb_action == WB_THEN_INSTALL) begin
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        mark_line(req_index, req_way, 1'b1);
                        replacement_install(req_index, req_way);
                        state <= S_IDLE;                                                            // 时钟沿更新 state。
                    end else if (wb_action == WB_THEN_UC_WRITE) begin
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_UC_WR_REQ;                                                       // 时钟沿更新 state。
                    end else if (wb_action == WB_THEN_UC_READ) begin
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_UC_RD_REQ;                                                       // 时钟沿更新 state。
                    end else begin
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        cacop_done <= 1'b1;                                                         // 时钟沿更新 cacop_done。
                        state <= S_IDLE;                                                            // 时钟沿更新 state。
                    end
                end
            end

            S_MEM_RD_REQ: begin
                if (mem_rd_rdy) begin                                                               // 条件成立时执行该分支。
                    refill_beat <= {BEAT_BITS{1'b0}};                                               // 时钟沿更新 refill_beat。
                    refill_line <= 256'b0;                                                          // 时钟沿更新 refill_line。
                    state <= S_MEM_REFILL;                                                          // 时钟沿更新 state。
                end
            end

            S_MEM_REFILL: begin
                if (mem_ret_valid) begin                                                            // 条件成立时执行该分支。
                    if (refill_beat != LAST_BEAT)                                                   // 条件成立时执行该分支。
                        refill_line[refill_beat*32 +: 32] <= mem_ret_data;
                    if (mem_ret_last || refill_beat == LAST_BEAT) begin                             // 条件成立时执行该分支。
                        replacement_install(req_index, req_way);
                        mark_line(req_index, req_way, req_is_writeback);
                        if (req_is_writeback) begin                                                 // 条件成立时执行该分支。
                            state <= S_IDLE;                                                        // 时钟沿更新 state。
                        end else if (l2_early_response_enabled) begin
                            state <= S_IDLE;                                                        // 时钟沿更新 state。
                        end else begin
                            response_line <= select_l1_line(refill_complete_line,                   // 时钟沿更新 response_line。
                                                           req_addr[4]);
                            response_beat <= 2'b0;                                                  // 时钟沿更新 response_beat。
                            state <= S_RESPONSE;                                                    // 时钟沿更新 state。
                        end
                    end else begin
                        refill_beat <= refill_beat + 1'b1;                                          // 时钟沿更新 refill_beat。
                    end
                end
            end

            S_UC_RD_REQ: begin
                if (mem_rd_rdy)                                                                     // 条件成立时执行该分支。
                    state <= S_UC_RD_WAIT;                                                          // 时钟沿更新 state。
            end

            S_UC_RD_LOOKUP: begin
                if (lookup_hit && dirty_bits[req_index][lookup_hit_way]) begin                      // 条件成立时执行该分支。
                    victim_addr <= {req_tag, req_index, {OFFSET_BITS{1'b0}}};                       // 时钟沿更新 victim_addr。
                    victim_data <= way_data(lookup_hit_way);                                        // 时钟沿更新 victim_data。
                    valid_bits[req_index][lookup_hit_way] <= 1'b0;                                  // 时钟沿更新 valid_bits[req_index][lookup_hit_way]。
                    dirty_bits[req_index][lookup_hit_way] <= 1'b0;                                  // 时钟沿更新 dirty_bits[req_index][lookup_hit_way]。
                    wb_action <= WB_THEN_UC_READ;                                                   // 时钟沿更新 wb_action。
                    wb_second_half <= 1'b0;                                                         // 时钟沿更新 wb_second_half。
                    state <= S_MEM_WB_REQ;                                                          // 时钟沿更新 state。
                end else begin
                    state <= S_UC_RD_REQ;                                                           // 时钟沿更新 state。
                end
            end

            S_UC_RD_WAIT: begin
                if (mem_ret_valid && mem_ret_last)                                                  // 条件成立时执行该分支。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
            end

            S_UC_WR_REQ: begin
                if (mem_wr_rdy) begin                                                               // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b0;                                                           // 时钟沿更新 wb_seen_busy。
                    state <= S_UC_WR_WAIT;                                                          // 时钟沿更新 state。
                end
            end

            S_UC_WR_LOOKUP: begin
                if (lookup_hit) begin                                                               // 条件成立时执行该分支。
                    valid_bits[req_index][lookup_hit_way] <= 1'b0;                                  // 时钟沿更新 valid_bits[req_index][lookup_hit_way]。
                    dirty_bits[req_index][lookup_hit_way] <= 1'b0;                                  // 时钟沿更新 dirty_bits[req_index][lookup_hit_way]。
                    if (dirty_bits[req_index][lookup_hit_way]) begin                                // 条件成立时执行该分支。
                        victim_addr <= {req_tag, req_index, {OFFSET_BITS{1'b0}}};                   // 时钟沿更新 victim_addr。
                        victim_data <= way_data(lookup_hit_way);                                    // 时钟沿更新 victim_data。
                        wb_action <= WB_THEN_UC_WRITE;                                              // 时钟沿更新 wb_action。
                        wb_second_half <= 1'b0;                                                     // 时钟沿更新 wb_second_half。
                        state <= S_MEM_WB_REQ;                                                      // 时钟沿更新 state。
                    end else begin
                        state <= S_UC_WR_REQ;                                                       // 时钟沿更新 state。
                    end
                end else begin
                    state <= S_UC_WR_REQ;                                                           // 时钟沿更新 state。
                end
            end

            S_UC_WR_WAIT: begin
                if (!mem_wr_rdy)                                                                    // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b1;                                                           // 时钟沿更新 wb_seen_busy。
                if (wb_seen_busy && mem_wr_rdy) begin                                               // 条件成立时执行该分支。
                    wb_seen_busy <= 1'b0;                                                           // 时钟沿更新 wb_seen_busy。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
                end
            end

            S_MAINT_LOOKUP: begin
                if (!maint_present) begin                                                           // 条件成立时执行该分支。
                    cacop_done <= 1'b1;                                                             // 时钟沿更新 cacop_done。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
                end else if (maint_writeback) begin
                    victim_addr <= {way_tag(maint_way), req_index,                                  // 时钟沿更新 victim_addr。
                                    {OFFSET_BITS{1'b0}}};
                    victim_data <= way_data(maint_way);                                             // 时钟沿更新 victim_data。
                    valid_bits[req_index][maint_way] <= 1'b0;                                       // 时钟沿更新 valid_bits[req_index][maint_way]。
                    dirty_bits[req_index][maint_way] <= 1'b0;                                       // 时钟沿更新 dirty_bits[req_index][maint_way]。
                    wb_action <= WB_THEN_MAINT;                                                     // 时钟沿更新 wb_action。
                    wb_second_half <= 1'b0;                                                         // 时钟沿更新 wb_second_half。
                    state <= S_MEM_WB_REQ;                                                          // 时钟沿更新 state。
                end else begin
                    valid_bits[req_index][maint_way] <= 1'b0;                                       // 时钟沿更新 valid_bits[req_index][maint_way]。
                    dirty_bits[req_index][maint_way] <= 1'b0;                                       // 时钟沿更新 dirty_bits[req_index][maint_way]。
                    cacop_done <= 1'b1;                                                             // 时钟沿更新 cacop_done。
                    state <= S_IDLE;                                                                // 时钟沿更新 state。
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
module l2_way_array #(                                                                              // 定义 l2_way_array 模块。
    parameter integer DEPTH = 1024,                                                                 // 定义本模块使用的常量或状态编码。
    parameter integer ADDR_BITS = 10,                                                               // 定义本模块使用的常量或状态编码。
    parameter integer TAG_BITS = 18,                                                                // 定义本模块使用的常量或状态编码。
    parameter integer DATA_BITS = 128                                                               // 定义本模块使用的常量或状态编码。
)(
    input  wire                 clk,                                                                // 声明模块端口 clk。
    input  wire [ADDR_BITS-1:0] read_addr,                                                          // 声明模块端口 read_addr。
    output reg  [TAG_BITS-1:0]  read_tag,                                                           // 声明模块端口 read_tag。
    output reg  [DATA_BITS-1:0] read_data,                                                          // 声明模块端口 read_data。
    input  wire                 write_enable,                                                       // 声明模块端口 write_enable。
    input  wire [ADDR_BITS-1:0] write_addr,                                                         // 声明模块端口 write_addr。
    input  wire [TAG_BITS-1:0]  write_tag,                                                          // 声明模块端口 write_tag。
    input  wire [DATA_BITS-1:0] write_data                                                          // 声明模块端口 write_data。
);

(* ram_style = "block" *) reg [TAG_BITS+DATA_BITS-1:0] storage [0:DEPTH-1];

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    {read_tag, read_data} <= storage[read_addr];
    if (write_enable)                                                                               // 条件成立时执行该分支。
        storage[write_addr] <= {write_tag, write_data};                                             // 时钟沿更新 storage[write_addr]。
end

endmodule

`endif
