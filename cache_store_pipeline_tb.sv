`timescale 1ns/1ps

module cache_store_pipeline_tb;
reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;
reg valid = 1'b0;
reg op = 1'b0;
reg [7:0] index = 8'h24;
reg [19:0] tag = 20'h12345;
reg [3:0] offset = 4'h0;
reg [3:0] wstrb = 4'hf;
reg [31:0] wdata = 32'b0;
wire addr_ok;
wire cpu_data_ok;
wire [31:0] rdata;
wire rd_req;
reg rd_rdy = 1'b0;
reg ret_valid = 1'b0;
reg ret_last = 1'b0;
reg [31:0] ret_data = 32'b0;

cache dut(
    .clk(clk), .resetn(resetn), .valid(valid), .op(op), .index(index),
    .tag(tag), .offset(offset), .wstrb(wstrb), .wdata(wdata),
    .request_generation(16'b0), .request_kill_valid(1'b0),
    .request_kill_generation(16'b0), .trace_pc(32'b0), .trace_vaddr(32'b0),
    .trace_flush_generation(16'b0), .request_size(2'b10),
    .request_load_unsigned(1'b0), .request_is_llsc(1'b0),
    .addr_ok(addr_ok), .data_ok(), .cpu_data_ok(cpu_data_ok),
    .maint_data_ok(), .rdata(rdata), .rdata_next(), .rdata_next_valid(),
    .cacop_valid(1'b0), .cacop_op(2'b0), .cacop_stall(), .ibar_flush(1'b0),
    .rd_req(rd_req), .rd_addr(), .rd_rdy(rd_rdy), .ret_valid(ret_valid),
    .ret_last(ret_last), .ret_data(ret_data), .wr_req(), .wr_addr(),
    .wr_wstrb(), .wr_data(), .wr_rdy(1'b1), .perf_miss(), .perf_load_miss(),
    .perf_store_miss(), .writeback_pending()
);

task automatic tick;
    begin @(posedge clk); #1; end
endtask

task automatic beat(input [31:0] value, input last);
    begin
        ret_data = value;
        ret_last = last;
        ret_valid = 1'b1;
        tick();
        ret_valid = 1'b0;
        ret_last = 1'b0;
    end
endtask

integer timeout;
initial begin
    repeat (4) tick();
    resetn = 1'b1;
    while (!addr_ok) tick();
    valid = 1'b1;
    tick();
    valid = 1'b0;
    timeout = 0;
    while (!rd_req && timeout < 40) begin tick(); timeout = timeout + 1; end
    if (!rd_req) $fatal(1, "refill request timeout");
    rd_rdy = 1'b1;
    tick();
    rd_rdy = 1'b0;
    beat(32'h11223344, 1'b0);
    beat(32'h55667788, 1'b0);
    beat(32'h99aabbcc, 1'b0);
    beat(32'hddeeff00, 1'b1);
    repeat (8) tick();

    op = 1'b1;
    wdata = 32'haaaaaaaa;
    valid = 1'b1;
    while (!addr_ok) tick();
    tick();
    offset = 4'h4;
    wdata = 32'hbbbbbbbb;
    #1;
    if (!addr_ok) $fatal(1, "second store was not accepted with first store hit");
    tick();
    valid = 1'b0;
    repeat (4) tick();

    op = 1'b0;
    offset = 4'h0;
    valid = 1'b1;
    while (!addr_ok) tick();
    tick();
    valid = 1'b0;
    while (!cpu_data_ok) tick();
    if (rdata != 32'haaaaaaaa) $fatal(1, "first store mismatch %08x", rdata);
    repeat (2) tick();
    offset = 4'h4;
    valid = 1'b1;
    while (!addr_ok) tick();
    tick();
    valid = 1'b0;
    while (!cpu_data_ok) tick();
    if (rdata != 32'hbbbbbbbb) $fatal(1, "second store mismatch %08x", rdata);
    $display("CACHE_STORE_PIPELINE_PASS");
    $finish;
end
endmodule
