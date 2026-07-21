`timescale 1ns/1ps

module cache_exact_lru_tb;
reg clk = 1'b0;
reg resetn = 1'b0;
always #5 clk = ~clk;

reg valid = 1'b0;
reg [7:0] index = 8'h35;
reg [19:0] tag = 20'b0;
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
    .clk(clk), .resetn(resetn), .valid(valid), .op(1'b0),
    .index(index), .tag(tag), .offset(4'b0), .wstrb(4'b0), .wdata(32'b0),
    .request_generation(generation), .request_kill_valid(1'b0),
    .request_kill_generation(16'b0), .trace_pc(32'h1c003000),
    .trace_vaddr(32'h80000350), .trace_flush_generation(16'b0),
    .request_size(2'b10), .request_load_unsigned(1'b0),
    .request_is_llsc(1'b0), .addr_ok(addr_ok), .data_ok(),
    .cpu_data_ok(cpu_data_ok), .maint_data_ok(), .rdata(rdata),
    .rdata_next(), .rdata_next_valid(), .cacop_valid(1'b0),
    .cacop_op(2'b0), .cacop_stall(), .ibar_flush(1'b0),
    .rd_req(rd_req), .rd_addr(rd_addr), .rd_rdy(rd_rdy),
    .ret_valid(ret_valid), .ret_last(ret_last), .ret_data(ret_data),
    .wr_req(), .wr_addr(), .wr_wstrb(), .wr_data(), .wr_rdy(1'b1),
    .perf_miss(), .perf_load_miss(), .perf_store_miss(),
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
            $fatal(1, "timeout waiting for addr_ok");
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

task automatic fill_line(
    input [19:0] request_tag,
    input [15:0] request_generation,
    input expected_way,
    input check_way,
    input [31:0] first_word
);
    integer timeout;
    begin
        tag = request_tag;
        generation = request_generation;
        valid = 1'b1;
        wait_addr_ok();
        tick();
        valid = 1'b0;
        timeout = 0;
        while (!rd_req && timeout < 80) begin
            tick();
            timeout = timeout + 1;
        end
        if (!rd_req || rd_addr != {request_tag, index, 4'b0})
            $fatal(1, "unexpected refill address %08x", rd_addr);
        if (check_way && dut.mshr_victim_way != expected_way)
            $fatal(1, "victim way %0d, expected %0d",
                   dut.mshr_victim_way, expected_way);
        rd_rdy = 1'b1;
        tick();
        rd_rdy = 1'b0;
        send_beat(first_word, 1'b0);
        send_beat(first_word + 1, 1'b0);
        send_beat(first_word + 2, 1'b0);
        send_beat(first_word + 3, 1'b1);
        repeat (8) tick();
    end
endtask

task automatic hit_line(
    input [19:0] request_tag,
    input [15:0] request_generation,
    input [31:0] expected_data
);
    integer timeout;
    begin
        tag = request_tag;
        generation = request_generation;
        valid = 1'b1;
        wait_addr_ok();
        tick();
        valid = 1'b0;
        timeout = 0;
        while (!cpu_data_ok && timeout < 20) begin
            tick();
            timeout = timeout + 1;
        end
        if (!cpu_data_ok || rdata != expected_data)
            $fatal(1, "hit response data_ok=%0d data=%08x expected=%08x",
                   cpu_data_ok, rdata, expected_data);
        tick();
    end
endtask

initial begin
    repeat (4) tick();
    resetn = 1'b1;
    wait_addr_ok();

    fill_line(20'h11111, 16'd1, 1'b0, 1'b1, 32'h11110000);
    fill_line(20'h22222, 16'd2, 1'b1, 1'b1, 32'h22220000);

`ifdef MYCPU_ENABLE_EXACT_LRU
    if (!dut.exact_lru_enabled || dut.lru_mru_way[index] != 1'b1)
        $fatal(1, "second fill did not mark way1 MRU");
    hit_line(20'h11111, 16'd3, 32'h11110000);
    if (dut.lru_mru_way[index] != 1'b0)
        $fatal(1, "way0 hit did not update MRU state");
    fill_line(20'h33333, 16'd4, 1'b1, 1'b1, 32'h33330000);
    hit_line(20'h33333, 16'd5, 32'h33330000);
    if (dut.lru_mru_way[index] != 1'b1)
        $fatal(1, "way1 hit did not update MRU state");
    fill_line(20'h44444, 16'd6, 1'b0, 1'b1, 32'h44440000);
`else
    if (dut.exact_lru_enabled || dut.lru_mru_way != 256'b0)
        $fatal(1, "default build retained active exact-LRU state");
`endif

    $display("CACHE_EXACT_LRU_PASS");
    $finish;
end

initial begin
    #20000;
    $fatal(1, "global timeout");
end
endmodule
