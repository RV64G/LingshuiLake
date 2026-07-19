`timescale 1ns/1ps

module cache_request_identity_tb;
reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;

reg valid = 1'b0;
reg op = 1'b0;
reg [7:0] index = 8'b0;
reg [19:0] tag = 20'h12345;
reg [3:0] offset = 4'hc;
reg [3:0] wstrb = 4'b0;
reg [31:0] wdata = 32'b0;
reg [15:0] generation = 16'b0;
reg request_is_llsc = 1'b0;
reg kill_valid = 1'b0;
reg [15:0] kill_generation = 16'b0;
wire addr_ok;
wire data_ok;
wire cpu_data_ok;
wire [31:0] rdata;
wire rd_req;
wire [31:0] rd_addr;
reg rd_rdy = 1'b0;
reg ret_valid = 1'b0;
reg ret_last = 1'b0;
reg [31:0] ret_data = 32'b0;
wire wr_req;

cache dut(
    .clk(clk), .resetn(resetn),
    .valid(valid), .op(op), .index(index), .tag(tag), .offset(offset),
    .wstrb(wstrb), .wdata(wdata),
    .request_generation(generation),
    .request_kill_valid(kill_valid),
    .request_kill_generation(kill_generation),
    .trace_pc(32'h1c001000), .trace_vaddr(32'h8000000c),
    .trace_flush_generation(16'b0),
    .request_size(2'b10), .request_load_unsigned(1'b0),
    .request_is_llsc(request_is_llsc),
    .addr_ok(addr_ok), .data_ok(data_ok), .cpu_data_ok(cpu_data_ok),
    .maint_data_ok(), .rdata(rdata), .rdata_next(), .rdata_next_valid(),
    .cacop_valid(1'b0), .cacop_op(2'b0), .cacop_stall(), .ibar_flush(1'b0),
    .rd_req(rd_req), .rd_addr(rd_addr), .rd_rdy(rd_rdy),
    .ret_valid(ret_valid), .ret_last(ret_last), .ret_data(ret_data),
    .wr_req(wr_req), .wr_addr(), .wr_wstrb(), .wr_data(), .wr_rdy(1'b1),
    .perf_miss(), .perf_load_miss(), .perf_store_miss(), .writeback_pending()
);

task automatic tick;
    begin
        @(posedge clk);
        #1;
    end
endtask

task automatic wait_for_addr_ok;
    integer timeout;
    begin
        timeout = 0;
        while (!addr_ok && timeout < 400) begin
            tick();
            timeout = timeout + 1;
        end
        if (!addr_ok)
            $fatal(1, "timeout waiting for addr_ok");
    end
endtask

task automatic send_beat(input [31:0] value, input last);
    begin
        repeat (2) tick();
        ret_data = value;
        ret_last = last;
        ret_valid = 1'b1;
        tick();
        ret_valid = 1'b0;
        ret_last = 1'b0;
    end
endtask

integer timeout;
reg saw_internal_complete;
reg saw_cpu_response;
reg [31:0] response_data;
initial begin
    repeat (4) tick();
    resetn = 1'b1;
    wait_for_addr_ok();

    generation = 16'd7;
    valid = 1'b1;
    tick();
    valid = 1'b0;

    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h12345000)
        $fatal(1, "miss did not issue the expected refill");

    repeat (3) tick();
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;

    kill_generation = 16'd7;
    kill_valid = 1'b1;
    tick();
    kill_valid = 1'b0;

    send_beat(32'h11111111, 1'b0);
    send_beat(32'h22222222, 1'b0);
    send_beat(32'h33333333, 1'b0);
    send_beat(32'h44444444, 1'b1);

    saw_internal_complete = data_ok;
    saw_cpu_response = cpu_data_ok;
    repeat (8) begin
        saw_internal_complete = saw_internal_complete | data_ok;
        saw_cpu_response = saw_cpu_response | cpu_data_ok;
        tick();
    end
    if (!saw_internal_complete)
        $fatal(1, "killed fill did not complete internally");
    if (saw_cpu_response)
        $fatal(1, "killed fill leaked cpu_data_ok");

    generation = 16'd8;
    valid = 1'b1;
    wait_for_addr_ok();
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!cpu_data_ok && timeout < 12) begin
        tick();
        timeout = timeout + 1;
    end
    if (!cpu_data_ok)
        $fatal(1, "installed line did not hit after killed fill");
    if (rdata != 32'h44444444)
        $fatal(1, "hit returned %08x instead of critical word", rdata);

    tick();
    wait_for_addr_ok();
    index = 8'h01;
    tag = 20'h34567;
    offset = 4'h0;
    generation = 16'd9;
    valid = 1'b1;
    tick();
    valid = 1'b0;

    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h34567010)
        $fatal(1, "different-set setup miss did not issue expected refill");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'haaaaaaaa, 1'b0);
    send_beat(32'hbbbbbbbb, 1'b0);
    send_beat(32'hcccccccc, 1'b0);
    send_beat(32'hdddddddd, 1'b1);
    repeat (8) tick();

    wait_for_addr_ok();
    index = 8'h00;
    tag = 20'h23456;
    offset = 4'h0;
    generation = 16'd10;
    valid = 1'b1;
    tick();
    valid = 1'b0;

    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h23456000)
        $fatal(1, "second miss did not issue the expected refill");
    if (dut.mshr_victim_way != 1'b1)
        $fatal(1, "second same-set miss did not select empty way1");

    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h55555555, 1'b0);
`ifdef MYCPU_DISABLE_DCACHE_EARLY_RESTART
    if (cpu_data_ok)
        $fatal(1, "disabled early restart responded on critical beat");
`else
    if (!cpu_data_ok)
        $fatal(1, "critical beat was not returned through registered response path");
    if (rdata != 32'h55555555)
        $fatal(1, "early restart returned %08x instead of critical word", rdata);

`ifndef MYCPU_DISABLE_DCACHE_HIT_UNDER_MISS
    index = 8'h00;
    tag = 20'h99999;
    offset = 4'h0;
    generation = 16'd11;
    valid = 1'b1;
    repeat (3) begin
        tick();
        if (addr_ok)
            $fatal(1, "same-set request was accepted during refill tail");
    end

    index = 8'h01;
    tag = 20'h34567;
    offset = 4'h0;
    generation = 16'd12;
    wait_for_addr_ok();
    if (!dut.mshr_valid || dut.mshr_received_mask != 4'b0001)
        $fatal(1, "different-set hit was not accepted during refill tail");
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!cpu_data_ok && timeout < 8) begin
        tick();
        timeout = timeout + 1;
    end
    if (!cpu_data_ok || rdata != 32'haaaaaaaa)
        $fatal(1, "hit-under-miss returned data_ok=%0d data=%08x", cpu_data_ok, rdata);
`endif
`endif

`ifdef MYCPU_DISABLE_DCACHE_EARLY_RESTART
    send_beat(32'h66666666, 1'b0);
`else
`ifdef MYCPU_ENABLE_DCACHE_MISS_MERGE
    index = 8'h00;
    tag = 20'h23456;
    offset = 4'h0;
    generation = 16'd13;
    valid = 1'b1;
    wait_for_addr_ok();
    if (!dut.mshr_valid || dut.mshr_received_mask != 4'b0001)
        $fatal(1, "returned-word secondary load was not merged");
    tick();
    if (!cpu_data_ok || rdata != 32'h55555555)
        $fatal(1, "returned-word secondary response incorrect data_ok=%0d data=%08x",
               cpu_data_ok, rdata);

    offset = 4'h4;
    generation = 16'd14;
    wait_for_addr_ok();
    tick();
    valid = 1'b0;
    kill_generation = 16'd14;
    kill_valid = 1'b1;
    tick();
    kill_valid = 1'b0;
    if (cpu_data_ok)
        $fatal(1, "killed secondary waiter produced a response");

    generation = 16'd15;
    valid = 1'b1;
    wait_for_addr_ok();
    tick();
    valid = 1'b0;
    repeat (2) begin
        tick();
        if (cpu_data_ok)
            $fatal(1, "secondary load responded before requested beat");
    end
    send_beat(32'h66666666, 1'b0);
    if (!cpu_data_ok || rdata != 32'h66666666)
        $fatal(1, "secondary load response incorrect data_ok=%0d data=%08x",
               cpu_data_ok, rdata);
`else
    send_beat(32'h66666666, 1'b0);
`endif
`endif
    send_beat(32'h77777777, 1'b0);
    send_beat(32'h88888888, 1'b1);

`ifdef MYCPU_DISABLE_DCACHE_EARLY_RESTART
    saw_cpu_response = cpu_data_ok;
    response_data = rdata;
    repeat (8) begin
        if (cpu_data_ok) begin
            saw_cpu_response = 1'b1;
            response_data = rdata;
        end
        tick();
    end
    if (!saw_cpu_response)
        $fatal(1, "way1 refill did not produce cpu_data_ok");
    if (response_data != 32'h55555555)
        $fatal(1, "way1 refill returned %08x instead of critical word", response_data);
`else
    if (cpu_data_ok)
        $fatal(1, "early-restarted miss responded again at fill completion");
    repeat (8) begin
        tick();
        if (cpu_data_ok)
            $fatal(1, "early-restarted miss produced a duplicate response");
    end
`endif

    wait_for_addr_ok();
    index = 8'h02;
    tag = 20'h45678;
    offset = 4'h0;
    generation = 16'd16;
    request_is_llsc = 1'b1;
    valid = 1'b1;
    tick();
    valid = 1'b0;
    request_is_llsc = 1'b0;
    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h45678020)
        $fatal(1, "LL miss did not issue expected refill");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h12345678, 1'b0);
    if (cpu_data_ok)
        $fatal(1, "LL miss used early restart");
    send_beat(32'h23456789, 1'b0);
    send_beat(32'h3456789a, 1'b0);
    send_beat(32'h456789ab, 1'b1);
    saw_cpu_response = cpu_data_ok;
    response_data = rdata;
    repeat (8) begin
        if (cpu_data_ok) begin
            saw_cpu_response = 1'b1;
            response_data = rdata;
        end
        tick();
    end
    if (!saw_cpu_response || response_data != 32'h12345678)
        $fatal(1, "LL miss completion response incorrect data_ok=%0d data=%08x",
               saw_cpu_response, response_data);

`ifdef MYCPU_ENABLE_DCACHE_MULTI_MSHR
    wait_for_addr_ok();
    index = 8'h04;
    tag = 20'h56789;
    offset = 4'h0;
    generation = 16'd17;
    valid = 1'b1;
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h56789040)
        $fatal(1, "primary multi-MSHR miss did not issue expected refill");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h0a0a0a0a, 1'b0);
    if (!cpu_data_ok || rdata != 32'h0a0a0a0a)
        $fatal(1, "primary multi-MSHR miss did not early respond");

    index = 8'h05;
    tag = 20'h6789a;
    generation = 16'd18;
    valid = 1'b1;
    wait_for_addr_ok();
    tick();
    valid = 1'b0;
    if (!dut.mshr1_valid || dut.mshr1_received_mask != 4'b0000)
        $fatal(1, "second MSHR was not queued cleanly");
    if (rd_req)
        $fatal(1, "queued MSHR issued AR before primary fill completed");

    send_beat(32'h0b0b0b0b, 1'b0);
    send_beat(32'h0c0c0c0c, 1'b0);
    send_beat(32'h0d0d0d0d, 1'b1);
    timeout = 0;
    while (!rd_req && timeout < 80) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h6789a050)
        $fatal(1, "queued MSHR was not replayed after primary install");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h1a1a1a1a, 1'b0);
    if (!cpu_data_ok || rdata != 32'h1a1a1a1a)
        $fatal(1, "replayed MSHR did not return its critical word");
    send_beat(32'h1b1b1b1b, 1'b0);
    send_beat(32'h1c1c1c1c, 1'b0);
    send_beat(32'h1d1d1d1d, 1'b1);
    repeat (8) tick();
`endif

    tick();
    $display("CACHE_REQUEST_IDENTITY_PASS");
    $finish;
end

initial begin
    #10000;
    $fatal(1, "global timeout");
end
endmodule
