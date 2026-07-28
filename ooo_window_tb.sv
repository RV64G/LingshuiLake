`timescale 1ns/1ps
`include "ooo_backend_types.svh"

module ooo_window_tb;

reg clk;
reg reset;
ooo_dispatch_uop_t dispatch0;
ooo_dispatch_uop_t dispatch1;
wire dispatch_ready;
ooo_rob_tag_t dispatch0_tag;
ooo_rob_tag_t dispatch1_tag;
ooo_issue_uop_t issue0;
ooo_issue_uop_t issue1;
reg issue0_ready;
reg issue1_ready;
ooo_completion_t completion0;
ooo_completion_t completion1;
reg branch_flush;
ooo_rob_tag_t branch_tag;
reg global_flush;
ooo_commit_t commit0;
ooo_commit_t commit1;
reg commit0_ready;
reg commit1_ready;
wire [4:0] rob_count;
wire [3:0] iq_count;
wire [3:0] lsq_count;
ooo_rob_tag_t rob_head_tag;

ooo_rob_tag_t tag_a;
ooo_rob_tag_t tag_b;
ooo_rob_tag_t tag_producer;
ooo_rob_tag_t tag_consumer;
ooo_rob_tag_t tag_branch;
ooo_rob_tag_t tag_young;
ooo_rob_tag_t tag_stale;
ooo_rob_tag_t tag_new;

ooo_window dut(
    .clk(clk),
    .reset(reset),
    .dispatch0(dispatch0),
    .dispatch1(dispatch1),
    .dispatch_ready(dispatch_ready),
    .dispatch0_tag(dispatch0_tag),
    .dispatch1_tag(dispatch1_tag),
    .issue0(issue0),
    .issue1(issue1),
    .issue0_ready(issue0_ready),
    .issue1_ready(issue1_ready),
    .completion0(completion0),
    .completion1(completion1),
    .branch_flush(branch_flush),
    .branch_tag(branch_tag),
    .global_flush(global_flush),
    .commit0(commit0),
    .commit1(commit1),
    .commit0_ready(commit0_ready),
    .commit1_ready(commit1_ready),
    .rob_count(rob_count),
    .iq_count(iq_count),
    .lsq_count(lsq_count),
    .rob_head_tag(rob_head_tag)
);

initial clk = 1'b0;
always #5 clk = ~clk;

task automatic tick;
    begin
        @(posedge clk);
        #1;
    end
endtask

task automatic clear_inputs;
    begin
        dispatch0 = '0;
        dispatch1 = '0;
        completion0 = '0;
        completion1 = '0;
        issue0_ready = 1'b0;
        issue1_ready = 1'b0;
        commit0_ready = 1'b0;
        commit1_ready = 1'b0;
        branch_flush = 1'b0;
        branch_tag = '0;
        global_flush = 1'b0;
    end
endtask

task automatic make_uop;
    output ooo_dispatch_uop_t uop;
    input [31:0] pc;
    input        dst_we;
    input [4:0]  dst;
    input        src1_uses_reg;
    input [4:0]  src1_arch;
    input [31:0] src1_value;
    input        src2_uses_reg;
    input [4:0]  src2_arch;
    input [31:0] src2_value;
    input        simple_alu;
    input        branch;
    input        serializing;
    begin
        uop = '0;
        uop.valid = 1'b1;
        uop.pipe.pc = pc;
        uop.pipe.gr_we = dst_we;
        uop.pipe.dest = dst;
        uop.src1_uses_reg = src1_uses_reg;
        uop.src1_arch = src1_arch;
        uop.src1_arch_value = src1_value;
        uop.src2_uses_reg = src2_uses_reg;
        uop.src2_arch = src2_arch;
        uop.src2_arch_value = src2_value;
        uop.simple_alu = simple_alu;
        uop.branch = branch;
        uop.serializing = serializing;
    end
endtask

task automatic make_completion;
    output ooo_completion_t completion;
    input ooo_rob_tag_t tag;
    input [31:0] pc;
    input [4:0] dst;
    input [31:0] value;
    begin
        completion = '0;
        completion.valid = 1'b1;
        completion.tag = tag;
        completion.pipe.pc = pc;
        completion.pipe.gr_we = (dst != 0);
        completion.pipe.dest = dst;
        completion.pipe.final_result = value;
    end
endtask

task automatic check_condition;
    input condition;
    input [8*96-1:0] message;
    begin
        if (!condition)
            $fatal(1, "OOO directed test failed: %0s", message);
    end
endtask

initial begin
    clear_inputs();
    reset = 1'b1;
    repeat (3) tick();
    reset = 1'b0;
    tick();

    // 两条独立ALU应同拍分配和发射；年轻项先完成时不得越过ROB头提交。
    make_uop(dispatch0, 32'h1000, 1'b1, 5'd1,
             1'b0, 0, 32'd10, 1'b0, 0, 32'd20, 1'b1, 1'b0, 1'b0);
    make_uop(dispatch1, 32'h1004, 1'b1, 5'd2,
             1'b0, 0, 32'd30, 1'b0, 0, 32'd40, 1'b1, 1'b0, 1'b0);
    #1;
    check_condition(dispatch_ready, "initial dual dispatch should be ready");
    tag_a = dispatch0_tag;
    tag_b = dispatch1_tag;
    tick();
    dispatch0 = '0;
    dispatch1 = '0;
    check_condition(rob_count == 2 && iq_count == 2, "dual dispatch count");
    tick();
    check_condition(issue0.valid && issue1.valid, "independent ALUs should dual issue");
    issue0_ready = 1'b1;
    issue1_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    issue1_ready = 1'b0;
    check_condition(iq_count == 0, "dual issue should remove both IQ entries");

    make_completion(completion0, tag_b, 32'h1004, 5'd2, 32'h2222);
    tick();
    completion0 = '0;
    check_condition(!commit0.valid, "younger completion must not commit first");

    make_completion(completion0, tag_a, 32'h1000, 5'd1, 32'h1111);
    tick();
    completion0 = '0;
    check_condition(commit0.valid && commit1.valid, "two completed head entries should commit");
    check_condition(commit0.pipe.final_result == 32'h1111, "older commit value");
    check_condition(commit1.pipe.final_result == 32'h2222, "younger commit value");
    commit0_ready = 1'b1;
    commit1_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;
    commit1_ready = 1'b0;
    check_condition(rob_count == 0, "dual commit should empty ROB");

    // slot1读取slot0目的寄存器时必须形成ROB tag依赖，并由completion广播唤醒。
    make_uop(dispatch0, 32'h2000, 1'b1, 5'd3,
             1'b0, 0, 32'd1, 1'b0, 0, 32'd2, 1'b1, 1'b0, 1'b0);
    make_uop(dispatch1, 32'h2004, 1'b1, 5'd4,
             1'b1, 5'd3, 32'hdeadbeef,
             1'b0, 0, 32'd4, 1'b1, 1'b0, 1'b0);
    #1;
    tag_producer = dispatch0_tag;
    tag_consumer = dispatch1_tag;
    tick();
    dispatch0 = '0;
    dispatch1 = '0;
    tick();
    check_condition(issue0.valid && !issue1.valid, "RAW consumer must wait");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_producer, 32'h2000, 5'd3, 32'h12345678);
    tick();
    completion0 = '0;
    tick();
    check_condition(issue0.valid, "RAW consumer should wake after completion");
    check_condition(issue0.tag == tag_consumer, "woken consumer tag");
    check_condition(issue0.pipe.src1_value == 32'h12345678, "broadcast operand value");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_consumer, 32'h2004, 5'd4, 32'h1234567c);
    tick();
    completion0 = '0;
    commit0_ready = 1'b1;
    commit1_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;
    commit1_ready = 1'b0;
    check_condition(rob_count == 0, "RAW pair should retire");

    // 分支快照必须排除同包年轻slot1；误判后r6重新读取架构值而不是被杀tag。
    make_uop(dispatch0, 32'h3000, 1'b0, 0,
             1'b0, 0, 0, 1'b0, 0, 0, 1'b0, 1'b1, 1'b0);
    make_uop(dispatch1, 32'h3004, 1'b1, 5'd6,
             1'b0, 0, 0, 1'b0, 0, 0, 1'b1, 1'b0, 1'b0);
    #1;
    tag_branch = dispatch0_tag;
    tag_young = dispatch1_tag;
    tick();
    dispatch0 = '0;
    dispatch1 = '0;
    tick();
    issue0_ready = 1'b1;
    issue1_ready = 1'b0;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_branch, 32'h3000, 0, 0);
    branch_flush = 1'b1;
    branch_tag = tag_branch;
    #1;
    check_condition(!issue0.valid && !issue1.valid,
           "branch flush cycle must suppress issue handshakes");
    check_condition(!commit0.valid && !commit1.valid,
           "branch flush cycle must suppress commit handshakes");
    tick();
    completion0 = '0;
    branch_flush = 1'b0;
    #1;
    check_condition(rob_count == 1, "branch recovery should keep branch only");
    check_condition(iq_count == 0, "branch recovery should remove younger IQ entry");
    check_condition(commit0.valid && commit0.tag == tag_branch,
           "branch completion must survive recovery");
    commit0_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;

    make_uop(dispatch0, 32'h4000, 1'b1, 5'd7,
             1'b1, 5'd6, 32'h66, 1'b0, 0, 0, 1'b1, 1'b0, 1'b0);
    #1;
    tag_stale = dispatch0_tag;
    tick();
    dispatch0 = '0;
    tick();
    check_condition(issue0.valid && issue0.pipe.src1_value == 32'h66,
           "flushed destination mapping must be restored");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;

    // global flush后全部generation前进，旧completion不能完成新分配的同槽指令。
    global_flush = 1'b1;
    tick();
    global_flush = 1'b0;
    make_uop(dispatch0, 32'h5000, 1'b1, 5'd8,
             1'b0, 0, 1, 1'b0, 0, 2, 1'b1, 1'b0, 1'b0);
    #1;
    tag_new = dispatch0_tag;
    check_condition(tag_new.generation != tag_stale.generation,
           "global flush must advance generation");
    tick();
    dispatch0 = '0;
    make_completion(completion0, tag_stale, 32'h4000, 5'd7, 32'hbad0bad0);
    tick();
    completion0 = '0;
    check_condition(!commit0.valid, "stale completion must not complete new ROB entry");

    // memory即使调用方漏标serializing，也只能在ROB头发射。
    global_flush = 1'b1;
    #1;
    check_condition(!issue0.valid && !issue1.valid && !commit0.valid && !commit1.valid,
           "global flush cycle must suppress all outward handshakes");
    tick();
    global_flush = 1'b0;
    make_uop(dispatch0, 32'h6000, 1'b1, 5'd9,
             1'b0, 0, 1, 1'b0, 0, 2, 1'b1, 1'b0, 1'b0);
    make_uop(dispatch1, 32'h6004, 1'b1, 5'd10,
             1'b0, 0, 3, 1'b0, 0, 4, 1'b0, 1'b0, 1'b0);
    dispatch1.memory = 1'b1;
    #1;
    tag_a = dispatch0_tag;
    tag_b = dispatch1_tag;
    tick();
    dispatch0 = '0;
    dispatch1 = '0;
    tick();
    check_condition(issue0.valid && (issue0.tag == tag_a) && !issue1.valid,
           "younger memory must not use second issue slot");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    check_condition(!issue0.valid, "memory must wait while an older ROB entry is head");
    make_completion(completion0, tag_a, 32'h6000, 5'd9, 32'h99);
    tick();
    completion0 = '0;
    check_condition(!issue0.valid, "memory must wait until the older entry commits");
    commit0_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;
    tick();
    check_condition(issue0.valid && (issue0.tag == tag_b),
           "memory may issue after reaching ROB head");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_b, 32'h6004, 5'd10, 32'haa);
    tick();
    completion0 = '0;
    commit0_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;

    // 分支与更老写回同拍分配时，快照不得保留刚提交生产者的失效映射。
    make_uop(dispatch0, 32'h7000, 1'b1, 5'd11,
             1'b0, 0, 1, 1'b0, 0, 2, 1'b1, 1'b0, 1'b0);
    #1;
    tag_producer = dispatch0_tag;
    tick();
    dispatch0 = '0;
    tick();
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_producer, 32'h7000, 5'd11, 32'h1111);
    tick();
    completion0 = '0;
    check_condition(commit0.valid, "producer should be ready to commit");
    make_uop(dispatch0, 32'h7004, 1'b0, 0,
             1'b0, 0, 0, 1'b0, 0, 0, 1'b0, 1'b1, 1'b0);
    #1;
    tag_branch = dispatch0_tag;
    commit0_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;
    dispatch0 = '0;
    tick();
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_branch, 32'h7004, 0, 0);
    branch_flush = 1'b1;
    branch_tag = tag_branch;
    tick();
    completion0 = '0;
    branch_flush = 1'b0;
    commit0_ready = 1'b1;
    tick();
    commit0_ready = 1'b0;
    make_uop(dispatch0, 32'h7008, 1'b1, 5'd12,
             1'b1, 5'd11, 32'h11, 1'b0, 0, 0, 1'b1, 1'b0, 1'b0);
    tick();
    dispatch0 = '0;
    tick();
    check_condition(issue0.valid && (issue0.pipe.src1_value == 32'h11),
           "branch recovery must not restore a same-cycle committed mapping");

`ifdef RUN_PERF_TEST
    // cached load在没有更老store时可越过未完成ALU执行，但仍须等待ROB顺序提交。
    global_flush = 1'b1;
    tick();
    global_flush = 1'b0;
    issue0_ready = 1'b0;
    make_uop(dispatch0, 32'h8000, 1'b1, 5'd13,
             1'b0, 0, 1, 1'b0, 0, 2, 1'b1, 1'b0, 1'b0);
    #1;
    tag_a = dispatch0_tag;
    tick();
    dispatch0 = '0;
    tick();
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;

    make_uop(dispatch0, 32'h8004, 1'b1, 5'd14,
             1'b0, 0, 32'h1c001000, 1'b0, 0, 0,
             1'b0, 1'b0, 1'b0);
    dispatch0.memory = 1'b1;
    dispatch0.pipe.res_from_mem = 1'b1;
    dispatch0.pipe.imm = 32'h20;
    #1;
    tag_b = dispatch0_tag;
    tick();
    dispatch0 = '0;
    check_condition(lsq_count == 1, "early load must allocate one LSQ entry");
    tick();
    check_condition(issue0.valid && (issue0.tag == tag_b),
           "cached load should bypass an incomplete older ALU");
    issue0_ready = 1'b1;
    tick();
    issue0_ready = 1'b0;
    make_completion(completion0, tag_b, 32'h8004, 5'd14, 32'h1414);
    tick();
    completion0 = '0;
    check_condition(lsq_count == 0, "load completion must release its LSQ entry");
    check_condition(!commit0.valid, "early load must not bypass ROB commit order");
    make_completion(completion0, tag_a, 32'h8000, 5'd13, 32'h1313);
    tick();
    completion0 = '0;
    check_condition(commit0.valid && commit1.valid,
           "completed early load should retire after its older ALU");
`endif

    $display("OOO_WINDOW_TB PASS");
    $finish;
end

endmodule
