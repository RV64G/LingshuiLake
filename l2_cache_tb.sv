`timescale 1ns/1ps

module l2_cache_tb;

localparam integer L2_LINE_BYTES = 32;
localparam integer DIRTY_WRITE_BURSTS = L2_LINE_BYTES / 16;

reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;

reg inst_req = 1'b0;
reg [31:0] inst_addr = 32'b0;
wire inst_rdy;
wire inst_valid;
wire inst_last;
wire [31:0] inst_data;

reg data_req = 1'b0;
reg data_wr = 1'b0;
reg [7:0] data_rd_len = 8'h03;
reg [31:0] data_rd_addr = 32'b0;
reg [2:0] data_rd_size = 3'b010;
wire data_rd_rdy;
wire data_valid;
wire data_last;
wire [31:0] data_data;
reg [7:0] data_wr_len = 8'h03;
reg [31:0] data_wr_addr = 32'b0;
reg [3:0] data_wstrb = 4'hf;
reg [127:0] data_wdata = 128'b0;
wire data_wr_rdy;

reg cacop_valid = 1'b0;
reg [1:0] cacop_op = 2'b0;
reg [31:0] cacop_addr = 32'b0;
wire cacop_ready;
wire cacop_done;

wire mem_req;
wire mem_wr;
wire [7:0] mem_rd_len;
wire [31:0] mem_rd_addr;
wire [2:0] mem_rd_size;
reg mem_rd_rdy = 1'b0;
reg mem_ret_valid = 1'b0;
reg mem_ret_last = 1'b0;
reg [31:0] mem_ret_data = 32'b0;
wire [7:0] mem_wr_len;
wire [31:0] mem_wr_addr;
wire [3:0] mem_wr_wstrb;
wire [127:0] mem_wr_data;
reg mem_wr_rdy = 1'b1;
reg mem_data_addr_ok = 1'b0;
reg mem_data_data_ok = 1'b0;
wire uncached_addr_ok;
wire uncached_data_ok;
l2_cache #(.CAPACITY_BYTES(256), .LINE_BYTES(L2_LINE_BYTES)) dut (
    .clk(clk), .resetn(resetn),
    .inst_req(inst_req), .inst_rd_addr(inst_addr), .inst_rd_rdy(inst_rdy),
    .inst_ret_valid(inst_valid), .inst_ret_last(inst_last), .inst_ret_data(inst_data),
    .inst_wr_rdy(),
    .data_req(data_req), .data_wr(data_wr), .data_rd_len(data_rd_len),
    .data_rd_addr(data_rd_addr), .data_rd_size(data_rd_size),
    .data_rd_rdy(data_rd_rdy), .data_ret_valid(data_valid),
    .data_ret_last(data_last), .data_ret_data(data_data),
    .data_wr_len(data_wr_len), .data_wr_addr(data_wr_addr),
    .data_wr_wstrb(data_wstrb), .data_wr_data(data_wdata), .data_wr_rdy(data_wr_rdy),
    .cacop_valid(cacop_valid), .cacop_op(cacop_op), .cacop_addr(cacop_addr),
    .cacop_ready(cacop_ready), .cacop_done(cacop_done),
    .mem_req(mem_req), .mem_wr(mem_wr), .mem_rd_len(mem_rd_len),
    .mem_rd_addr(mem_rd_addr), .mem_rd_size(mem_rd_size), .mem_rd_rdy(mem_rd_rdy),
    .mem_ret_valid(mem_ret_valid), .mem_ret_last(mem_ret_last),
    .mem_ret_data(mem_ret_data), .mem_wr_len(mem_wr_len), .mem_wr_addr(mem_wr_addr),
    .mem_wr_wstrb(mem_wr_wstrb), .mem_wr_data(mem_wr_data), .mem_wr_rdy(mem_wr_rdy),
    .mem_data_addr_ok(mem_data_addr_ok), .mem_data_data_ok(mem_data_data_ok),
    .uncached_addr_ok(uncached_addr_ok), .uncached_data_ok(uncached_data_ok)
);

integer read_count = 0;
integer write_count = 0;
integer read_delay = 0;
integer read_beat = 0;
reg read_active = 1'b0;
reg [31:0] read_base = 32'b0;
reg [7:0] read_len = 8'b0;
reg [31:0] last_read_addr = 32'b0;
reg [2:0] last_read_size = 3'b0;
reg immediate_read_response = 1'b0;
integer write_busy = 0;
reg [31:0] last_write_addr = 32'b0;
reg [127:0] last_write_data = 128'b0;
reg [7:0] last_write_len = 8'b0;
reg [3:0] last_write_strb = 4'b0;
function automatic [31:0] memory_word;
    input [31:0] address;
    input integer beat;
    begin
        memory_word = {address[31:4], 4'b0} + beat * 32'h4 + 32'h5100_0000;
    end
endfunction

always @(posedge clk) begin
    mem_ret_valid <= 1'b0;
    mem_ret_last <= 1'b0;
    mem_data_addr_ok <= 1'b0;
    mem_data_data_ok <= 1'b0;

    if (!resetn) begin
        mem_rd_rdy <= 1'b0;
        read_active <= 1'b0;
        read_delay <= 0;
        read_beat <= 0;
        mem_wr_rdy <= 1'b1;
        write_busy <= 0;
    end else begin
        if (immediate_read_response && mem_req && !mem_wr && mem_rd_rdy) begin
            mem_data_addr_ok <= 1'b1;
            last_read_addr <= mem_rd_addr;
            last_read_size <= mem_rd_size;
            read_count <= read_count + 1;
            mem_rd_rdy <= 1'b0;
        end else if (!read_active && mem_req && !mem_wr && !mem_rd_rdy) begin
            mem_rd_rdy <= 1'b1;
        end else if (!read_active && mem_req && !mem_wr && mem_rd_rdy) begin
            read_active <= 1'b1;
            mem_data_addr_ok <= 1'b1;
            read_base <= mem_rd_addr;
            read_len <= mem_rd_len;
            last_read_addr <= mem_rd_addr;
            last_read_size <= mem_rd_size;
            read_delay <= 2;
            read_beat <= 0;
            read_count <= read_count + 1;
            mem_rd_rdy <= 1'b0;
        end else if (read_active && read_delay != 0) begin
            read_delay <= read_delay - 1;
        end else if (read_active) begin
            mem_ret_valid <= 1'b1;
            mem_ret_data <= read_len == 0 ? read_base + 32'h5100_0000
                                          : memory_word(read_base, read_beat);
            mem_ret_last <= read_beat == read_len;
            mem_data_data_ok <= read_beat == read_len;
            if (read_beat == read_len) begin
                read_active <= 1'b0;
                read_beat <= 0;
            end else begin
                read_beat <= read_beat + 1;
            end
        end

        if (mem_req && mem_wr && mem_wr_rdy) begin
            write_count <= write_count + 1;
            mem_data_addr_ok <= 1'b1;
            last_write_addr <= mem_wr_addr;
            last_write_data <= mem_wr_data;
            last_write_len <= mem_wr_len;
            last_write_strb <= mem_wr_wstrb;
            mem_wr_rdy <= 1'b0;
            write_busy <= 3;
        end else if (!mem_wr_rdy && write_busy != 0) begin
            write_busy <= write_busy - 1;
        end else if (!mem_wr_rdy) begin
            mem_wr_rdy <= 1'b1;
            mem_data_data_ok <= 1'b1;
        end
    end
end

task automatic check_ok;
    input condition;
    input [8*80-1:0] message;
    begin
        if (!condition) begin
            $display("FAIL: %0s", message);
            $fatal(1);
        end
    end
endtask

task automatic issue_inst_read;
    input [31:0] address;
    output [127:0] line;
    integer beat;
    begin
        @(negedge clk);
        inst_addr = address;
        inst_req = 1'b1;
        while (!inst_rdy) @(negedge clk);
        @(negedge clk);
        inst_req = 1'b0;
        beat = 0;
        line = 128'b0;
        while (beat < 4) begin
            @(posedge clk);
            if (inst_valid) begin
                line[beat*32 +: 32] = inst_data;
                check_ok(inst_last == (beat == 3), "instruction response last mismatch");
                beat = beat + 1;
            end
        end
    end
endtask

task automatic issue_data_read;
    input [31:0] address;
    input [7:0] length;
    output [127:0] line;
    integer beats;
    integer beat;
    begin
        @(negedge clk);
        data_rd_addr = address;
        data_rd_len = length;
        data_rd_size = length == 0 ? 3'b000 : 3'b010;
        data_wr = 1'b0;
        data_req = 1'b1;
        while (!data_rd_rdy) @(negedge clk);
        @(negedge clk);
        data_req = 1'b0;
        beats = length + 1;
        beat = 0;
        line = 128'b0;
        while (beat < beats) begin
            @(posedge clk);
            if (data_valid) begin
                line[beat*32 +: 32] = data_data;
                check_ok(data_last == (beat == beats-1), "data response last mismatch");
                beat = beat + 1;
            end
        end
    end
endtask

task automatic issue_immediate_data_read;
    input [31:0] address;
    output [31:0] word;
    begin
        immediate_read_response = 1'b1;
        @(negedge clk);
        data_rd_addr = address;
        data_rd_len = 8'h00;
        data_rd_size = 3'b000;
        data_wr = 1'b0;
        data_req = 1'b1;
        while (!data_rd_rdy) @(negedge clk);
        @(negedge clk);
        data_req = 1'b0;
        while (!(mem_req && !mem_wr && mem_rd_rdy)) @(negedge clk);
        mem_ret_valid = 1'b1;
        mem_ret_last = 1'b1;
        mem_ret_data = address + 32'h5100_0000;
        @(posedge clk);
        @(negedge clk);
        mem_ret_valid = 1'b0;
        mem_ret_last = 1'b0;
        immediate_read_response = 1'b0;
        while (!data_valid) @(negedge clk);
        word = data_data;
    end
endtask

task automatic issue_data_write;
    input [31:0] address;
    input [7:0] length;
    input [127:0] line;
    input [3:0] strb;
    begin
        @(negedge clk);
        data_wr_addr = address;
        data_wr_len = length;
        data_wdata = line;
        data_wstrb = strb;
        data_wr = 1'b1;
        data_req = 1'b1;
        while (!data_wr_rdy) @(negedge clk);
        @(negedge clk);
        data_req = 1'b0;
        data_wr = 1'b0;
        while (data_wr_rdy) @(negedge clk);
        while (!data_wr_rdy) @(negedge clk);
    end
endtask

task automatic issue_cacop;
    input [1:0] operation;
    input [31:0] address;
    begin
        @(negedge clk);
        cacop_op = operation;
        cacop_addr = address;
        cacop_valid = 1'b1;
        while (!cacop_ready) @(negedge clk);
        @(negedge clk);
        cacop_valid = 1'b0;
        while (!cacop_done) @(posedge clk);
    end
endtask

reg [127:0] line;
reg [127:0] line2;
reg [127:0] dirty_lines [0:3];
integer before_reads;
integer before_writes;
integer i;

initial begin
    repeat (3) @(posedge clk);
    resetn = 1'b1;
    while (!inst_rdy) @(posedge clk);

    before_reads = read_count;
    issue_inst_read(32'h0000_0000, line);
    check_ok(read_count == before_reads + 1, "cold instruction miss did not reach memory");
    check_ok(line[31:0] == memory_word(32'h0, 0), "cold refill word mismatch");

    before_reads = read_count;
    issue_data_read(32'h0000_0000, 8'h03, line2);
    check_ok(read_count == before_reads, "unified data lookup missed instruction-filled line");
    check_ok(line2 == line, "unified I/D hit returned different line");

    line2 = 128'h44444444_33333333_22222222_11111111;
    issue_data_write(32'h0000_0000, 8'h03, line2, 4'hf);
    before_reads = read_count;
    issue_inst_read(32'h0000_0000, line);
    check_ok(read_count == before_reads, "L1 writeback line was not allocated in L2");
    check_ok(line == line2, "L1 writeback data was not visible to instruction lookup");

    for (i = 0; i < 4; i = i + 1) begin
        dirty_lines[i] = {4{32'h9000_0000 + i}};
        issue_data_write(i * 32'h40, 8'h03, dirty_lines[i], 4'hf);
    end
    before_writes = write_count;
    issue_inst_read(32'h0000_0100, line);
    check_ok(write_count == before_writes + DIRTY_WRITE_BURSTS,
             "dirty L2 replacement did not write memory");
    check_ok(last_write_len == 8'h03 && last_write_strb == 4'hf,
           "dirty replacement did not issue full-line write");

    line2 = 128'hdddddddd_cccccccc_bbbbbbbb_aaaaaaaa;
    issue_data_write(32'h0000_0010, 8'h03, line2, 4'hf);
    before_writes = write_count;
    issue_cacop(2'b10, 32'h0000_0010);
    check_ok(write_count == before_writes + DIRTY_WRITE_BURSTS,
             "CACOP did not write back dirty hit");
    before_reads = read_count;
    issue_inst_read(32'h0000_0010, line);
    check_ok(read_count == before_reads + 1, "CACOP did not invalidate L2 hit");

    line2 = 128'h33333333_22222222_11111111_00000000;
    issue_data_write(32'h0000_0020, 8'h03, line2, 4'hf);
    before_reads = read_count;
    before_writes = write_count;
    issue_data_read(32'h0000_0020, 8'h00, line);
    check_ok(write_count == before_writes + DIRTY_WRITE_BURSTS
             && read_count == before_reads + 1,
           "uncached read did not drain a dirty L2 alias");
    check_ok(last_write_addr == 32'h0000_0020 + L2_LINE_BYTES - 16
             && last_write_len == 8'h03,
           "uncached read alias did not issue a full-line writeback");

    line2 = 128'h77777777_66666666_55555555_44444444;
    issue_data_write(32'h0000_0030, 8'h03, line2, 4'hf);
    before_writes = write_count;
    issue_data_write(32'h0000_0030, 8'h00, {96'b0, 32'h89ab_cdef}, 4'hf);
    check_ok(write_count == before_writes + DIRTY_WRITE_BURSTS + 1,
           "uncached write did not drain a dirty L2 alias before bypass");
    check_ok(last_write_addr == 32'h0000_0030 && last_write_len == 0,
           "uncached write alias did not preserve the bypass request");

    before_reads = read_count;
    issue_data_read(32'h1fe0_0003, 8'h00, line);
    check_ok(read_count == before_reads + 1 && last_read_size == 3'b000,
           "uncached byte read was not bypassed with original size");

    before_writes = write_count;
    issue_data_write(32'h1fe0_0004, 8'h00, {96'b0, 32'h1234_5678}, 4'b0001);
    check_ok(write_count == before_writes + 1, "uncached write was not bypassed");
    check_ok(last_write_addr == 32'h1fe0_0004 && last_write_len == 0
           && last_write_strb == 4'b0001 && last_write_data[31:0] == 32'h1234_5678,
           "uncached write payload changed");

    before_reads = read_count;
    issue_data_read(32'h1fe8_0000, 8'h00, line);
    check_ok(last_read_addr == 32'h1fe8_0000 && last_read_size == 3'b000,
           "first consecutive MMIO byte read changed address or size");
    issue_data_read(32'h1fe8_0001, 8'h00, line2);
    check_ok(read_count == before_reads + 2 && last_read_addr == 32'h1fe8_0001,
           "second consecutive MMIO byte read was lost or replayed");
    check_ok(line[31:0] != line2[31:0],
           "consecutive MMIO byte reads reused a stale response");

    before_reads = read_count;
    issue_immediate_data_read(32'h1fe7_0100, line[31:0]);
    check_ok(read_count == before_reads + 1
             && line[31:0] == 32'h70e7_0100,
             "same-cycle MMIO read response was lost");

    $display("PASS: l2_cache directed tests");
    $finish;
end

initial begin
    #200000;
    $fatal(1, "timeout");
end

endmodule
