`timescale 1ns/1ps

module cache_writeback_buffer_tb;
reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;

reg valid = 1'b0;
reg op = 1'b0;
reg [7:0] index = 8'h20;
reg [19:0] tag = 20'b0;
reg [3:0] offset = 4'b0;
reg [3:0] wstrb = 4'hf;
reg [31:0] wdata = 32'b0;
reg [15:0] generation = 16'b0;
wire addr_ok;
wire cpu_data_ok;
wire rd_req;
wire [31:0] rd_addr;
reg rd_rdy = 1'b0;
reg ret_valid = 1'b0;
reg ret_last = 1'b0;
reg [31:0] ret_data = 32'b0;
wire wr_req;
wire [31:0] wr_addr;
wire [127:0] wr_data;
reg wr_rdy = 1'b1;
reg cacop_valid = 1'b0;
reg [1:0] cacop_op = 2'b0;
wire maint_data_ok;
integer stage = 0;

cache dut(
    .clk(clk), .resetn(resetn),
    .valid(valid), .op(op), .index(index), .tag(tag), .offset(offset),
    .wstrb(wstrb), .wdata(wdata), .request_generation(generation),
    .request_kill_valid(1'b0), .request_kill_generation(16'b0),
    .trace_pc(32'h1c002000), .trace_vaddr(32'h80000000),
    .trace_flush_generation(16'b0), .request_size(2'b10),
    .request_load_unsigned(1'b0), .request_is_llsc(1'b0),
    .addr_ok(addr_ok), .data_ok(), .cpu_data_ok(cpu_data_ok),
    .maint_data_ok(maint_data_ok), .rdata(), .rdata_next(), .rdata_next_valid(),
    .cacop_valid(cacop_valid), .cacop_op(cacop_op), .cacop_stall(), .ibar_flush(1'b0),
    .rd_req(rd_req), .rd_addr(rd_addr), .rd_rdy(rd_rdy),
    .ret_valid(ret_valid), .ret_last(ret_last), .ret_data(ret_data),
    .wr_req(wr_req), .wr_addr(wr_addr), .wr_wstrb(), .wr_data(wr_data),
    .wr_rdy(wr_rdy), .perf_miss(), .perf_load_miss(), .perf_store_miss(),
    .writeback_pending()
);

task automatic tick;
    begin
        @(posedge clk);
        #1;
    end
endtask

task automatic wait_addr_ok;
    integer timeout;
    begin
        timeout = 0;
        while (!addr_ok && timeout < 400) begin
            tick();
            timeout = timeout + 1;
        end
        if (!addr_ok)
            $fatal(1, "timeout waiting for addr_ok stage=%0d state=%0d mshr=%0d wb=%0d/%0d",
                   stage, dut.main_state, dut.mshr_valid,
                   dut.eviction_buffer_valid, dut.eviction_buffer_sent);
    end
endtask

task automatic send_beat(input [31:0] value, input last);
    begin
        ret_data = value;
        ret_last = last;
        ret_valid = 1'b1;
        tick();
        ret_valid = 1'b0;
        ret_last = 1'b0;
        tick();
    end
endtask

task automatic drain_eviction_buffer;
    integer timeout;
    begin
        timeout = 0;
        while (dut.eviction_buffer_valid && timeout < 20) begin
            wr_rdy = 1'b1;
            tick();
            wr_rdy = 1'b0;
            tick();
            timeout = timeout + 1;
        end
        if (dut.eviction_buffer_valid)
            $fatal(1, "timeout draining intermediate dirty eviction");
    end
endtask

task automatic fill_line(
    input request_op,
    input [19:0] request_tag,
    input [31:0] store_data,
    input [15:0] request_generation
);
    integer timeout;
    begin
        op = request_op;
        tag = request_tag;
        wdata = store_data;
        generation = request_generation;
        valid = 1'b1;
        wait_addr_ok();
        tick();
        valid = 1'b0;
        timeout = 0;
        while (!rd_req && timeout < 100) begin
            tick();
            timeout = timeout + 1;
        end
        if (!rd_req || rd_addr != {request_tag, index, 4'b0})
            $fatal(1, "unexpected refill request addr=%08x", rd_addr);
        rd_rdy = 1'b1;
        tick();
        rd_rdy = 1'b0;
        send_beat(32'h10000000 | {16'b0, request_generation}, 1'b0);
        send_beat(32'h20000000 | {16'b0, request_generation}, 1'b0);
        send_beat(32'h30000000 | {16'b0, request_generation}, 1'b0);
        send_beat(32'h40000000 | {16'b0, request_generation}, 1'b1);
        repeat (8) tick();
    end
endtask

integer timeout;
reg [31:0] saved_wr_addr;
reg [127:0] saved_wr_data;
initial begin
    repeat (4) tick();
    resetn = 1'b1;
    wait_addr_ok();

    // Fill both ways in one set with dirty store-miss lines.
    stage = 1;
    fill_line(1'b1, 20'h11111, 32'haaaaaaaa, 16'd1);
    stage = 2;
    fill_line(1'b1, 20'h22222, 32'hbbbbbbbb, 16'd2);

    // A third line must evict a dirty victim.  Block AXI writes and verify that
    // the demand read still starts from the buffered snapshot.
    stage = 3;
    wr_rdy = 1'b0;
    op = 1'b0;
    tag = 20'h33333;
    generation = 16'd3;
    valid = 1'b1;
    wait_addr_ok();
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h33333200)
        $fatal(1, "demand refill waited for blocked writeback");
    if (!wr_req || !dut.eviction_buffer_valid || dut.eviction_buffer_sent)
        $fatal(1, "dirty victim was not retained in the eviction buffer");
    saved_wr_addr = wr_addr;
    saved_wr_data = wr_data;
    if (saved_wr_addr != 32'h11111200 && saved_wr_addr != 32'h22222200)
        $fatal(1, "wrong dirty victim address %08x", saved_wr_addr);

    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h33330000, 1'b0);
    send_beat(32'h33330001, 1'b0);
    send_beat(32'h33330002, 1'b0);
    send_beat(32'h33330003, 1'b1);
    repeat (8) begin
        if (wr_addr != saved_wr_addr || wr_data != saved_wr_data)
            $fatal(1, "eviction buffer payload changed while AXI write stalled");
        tick();
    end

    // A miss to the buffered line may enter LOOKUP but cannot issue AR before
    // the old dirty data reaches memory.
    stage = 4;
    tag = saved_wr_addr[31:12];
    generation = 16'd4;
    valid = 1'b1;
    wait_addr_ok();
    tick();
    valid = 1'b0;
    repeat (6) begin
        if (rd_req)
            $fatal(1, "same-line refill bypassed pending dirty writeback");
        tick();
    end

    wr_rdy = 1'b1;
    tick();
    if (!dut.eviction_buffer_sent)
        $fatal(1, "writeback handshake did not mark buffer sent");
    wr_rdy = 1'b0;
    repeat (3) tick();
    if (!dut.eviction_buffer_valid || wr_req)
        $fatal(1, "sent writeback was not retained until completion");
    wr_rdy = 1'b1;
    tick();
    wr_rdy = 1'b0;

    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != saved_wr_addr)
        $fatal(1, "same-line miss did not resume after writeback completion");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h51515151, 1'b0);
    send_beat(32'h52525252, 1'b0);
    send_beat(32'h53535353, 1'b0);
    send_beat(32'h54545454, 1'b1);
    repeat (8) tick();

    // Exact LRU may select the other dirty setup line while refilling the
    // original victim.  Drain that independent eviction before testing CACOP
    // ownership, so an older wr_req cannot be mistaken for the CACOP request.
    drain_eviction_buffer();

    // Dirty the refilled line, then verify CACOP uses the same retained buffer
    // and does not report maintenance completion before the B response drains.
    stage = 5;
    op = 1'b1;
    wdata = 32'hdeadbeef;
    valid = 1'b1;
    wait_addr_ok();
    tick();
    valid = 1'b0;
    repeat (6) tick();

    stage = 6;
    wr_rdy = 1'b0;
    cacop_op = 2'b10;
    cacop_valid = 1'b1;
    wait_addr_ok();
    tick();
    cacop_valid = 1'b0;
    timeout = 0;
    while (!wr_req && timeout < 40) begin
        if (maint_data_ok)
            $fatal(1, "dirty CACOP completed before writeback request");
        tick();
        timeout = timeout + 1;
    end
    if (!wr_req || wr_addr != saved_wr_addr || !dut.eviction_buffer_maint)
        $fatal(1, "CACOP did not retain the dirty line in the shared buffer");
    wr_rdy = 1'b1;
    tick();
    wr_rdy = 1'b0;
    repeat (3) begin
        if (maint_data_ok)
            $fatal(1, "dirty CACOP completed before write response");
        tick();
    end
    wr_rdy = 1'b1;
    tick();
    timeout = 0;
    while (!maint_data_ok && timeout < 20) begin
        tick();
        timeout = timeout + 1;
    end
    if (!maint_data_ok)
        $fatal(1, "dirty CACOP did not complete after write response");

    $display("CACHE_WRITEBACK_BUFFER_PASS");
    $finish;
end

initial begin
    #20000;
    $fatal(1, "global timeout");
end
endmodule
