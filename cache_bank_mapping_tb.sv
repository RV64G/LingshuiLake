`timescale 1ns/1ps

module cache_bank_mapping_tb;
reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;

reg valid = 1'b0;
reg op = 1'b0;
reg [7:0] index = 8'h5a;
reg [19:0] tag = 20'h13579;
reg [3:0] offset = 4'b0;
reg [3:0] wstrb = 4'b0;
reg [31:0] wdata = 32'b0;
reg [15:0] generation = 16'b0;
wire addr_ok;
wire cpu_data_ok;
wire [31:0] rdata;
wire rd_req;
wire [31:0] rd_addr;
reg rd_rdy = 1'b0;
reg ret_valid = 1'b0;
reg ret_last = 1'b0;
reg [31:0] ret_data = 32'b0;

cache dut(
    .clk(clk), .resetn(resetn),
    .valid(valid), .op(op), .index(index), .tag(tag), .offset(offset),
    .wstrb(wstrb), .wdata(wdata), .request_generation(generation),
    .request_kill_valid(1'b0), .request_kill_generation(16'b0),
    .trace_pc(32'h1c003000), .trace_vaddr(32'h800005a0),
    .trace_flush_generation(16'b0), .request_size(2'b10),
    .request_load_unsigned(1'b0), .request_is_llsc(1'b0),
    .addr_ok(addr_ok), .data_ok(), .cpu_data_ok(cpu_data_ok),
    .maint_data_ok(), .rdata(rdata), .rdata_next(), .rdata_next_valid(),
    .cacop_valid(1'b0), .cacop_op(2'b0), .cacop_stall(), .ibar_flush(1'b0),
    .rd_req(rd_req), .rd_addr(rd_addr), .rd_rdy(rd_rdy),
    .ret_valid(ret_valid), .ret_last(ret_last), .ret_data(ret_data),
    .wr_req(), .wr_addr(), .wr_wstrb(), .wr_data(), .wr_rdy(1'b1),
    .perf_miss(), .perf_load_miss(), .perf_store_miss(), .writeback_pending()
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
            $fatal(1, "timeout waiting for addr_ok state=%0d", dut.main_state);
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

task automatic issue_hit(
    input request_op,
    input [3:0] request_offset,
    input [3:0] request_wstrb,
    input [31:0] request_wdata,
    output [31:0] response_data
);
    integer timeout;
    begin
        op = request_op;
        offset = request_offset;
        wstrb = request_wstrb;
        wdata = request_wdata;
        generation = generation + 16'b1;
        valid = 1'b1;
        wait_addr_ok();
        tick();
        valid = 1'b0;

        timeout = 0;
        while (!cpu_data_ok && timeout < 40) begin
            if (rd_req)
                $fatal(1, "bank access unexpectedly missed offset=%0h", request_offset);
            tick();
            timeout = timeout + 1;
        end
        if (!cpu_data_ok)
            $fatal(1, "bank access did not complete offset=%0h", request_offset);
        response_data = rdata;
        tick();
    end
endtask

task automatic expect_load(input [3:0] request_offset, input [31:0] expected);
    reg [31:0] actual;
    begin
        issue_hit(1'b0, request_offset, 4'b0, 32'b0, actual);
        if (actual !== expected)
            $fatal(1, "offset=%0h returned %08x expected %08x",
                   request_offset, actual, expected);
    end
endtask

task automatic store_hit(
    input [3:0] request_offset,
    input [3:0] request_wstrb,
    input [31:0] request_wdata
);
    reg [31:0] ignored;
    begin
        issue_hit(1'b1, request_offset, request_wstrb, request_wdata, ignored);
    end
endtask

integer timeout;
initial begin
    repeat (4) tick();
    resetn = 1'b1;
    wait_addr_ok();

    // Install one line with a unique value in each 32-bit word bank.
    generation = 16'd1;
    op = 1'b0;
    offset = 4'h0;
    valid = 1'b1;
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!rd_req && timeout < 40) begin
        tick();
        timeout = timeout + 1;
    end
    if (!rd_req || rd_addr != 32'h135795a0)
        $fatal(1, "unexpected refill request addr=%08x", rd_addr);
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    send_beat(32'h11000011, 1'b0);
    send_beat(32'h22000022, 1'b0);
    send_beat(32'h33000033, 1'b0);
    send_beat(32'h44000044, 1'b1);
    wait_addr_ok();

    expect_load(4'h0, 32'h11000011);
    expect_load(4'h4, 32'h22000022);
    expect_load(4'h8, 32'h33000033);
    expect_load(4'hc, 32'h44000044);

    // Verify each bank's independent byte-write mask and that neighbors stay intact.
    store_hit(4'h0, 4'b1111, 32'ha0a0a0a0);
    store_hit(4'h4, 4'b0011, 32'hbbbb1234);
    store_hit(4'h8, 4'b0100, 32'h00cc0000);
    store_hit(4'hc, 4'b1001, 32'hdd0000ee);

    expect_load(4'h0, 32'ha0a0a0a0);
    expect_load(4'h4, 32'h22001234);
    expect_load(4'h8, 32'h33cc0033);
    expect_load(4'hc, 32'hdd0000ee);

    $display("CACHE_BANK_MAPPING_PASS");
    $finish;
end

initial begin
    #20000;
    $fatal(1, "global timeout");
end
endmodule
