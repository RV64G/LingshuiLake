`timescale 1ns/1ps
`include "ooo_backend_types.svh"

// 将现有“完整slot0 + simple ALU slot1”流水包转换为两条独立uop。
// EX/MEM仍负责全部LoongArch语义，ROB只接管依赖调度、完成暂存和顺序提交。
module ooo_backend_adapter (
    input  wire                clk,
    input  wire                reset,

    input  wire                decode_valid,
    input  ds_to_es_bus_t      decode_pipe,
    output wire                decode_ready,

    output wire                execute_valid,
    output ds_to_es_bus_t      execute_pipe,
    input  wire                execute_ready,

    input  wire                complete_valid,
    input  ms_to_ws_bus_t      complete_pipe,

    input  wire                branch_flush,
    input  wire [11:0]         branch_tag_raw,
    input  wire                global_flush,

    output wire                commit_valid,
    output ms_to_ws_bus_t      commit_pipe,
    input  wire                commit_ready,

    output wire [4:0]          rob_count,
    output wire [3:0]          iq_count
);

ooo_dispatch_uop_t dispatch0;
ooo_dispatch_uop_t dispatch1;
ooo_issue_uop_t issue0;
ooo_issue_uop_t issue1;
ooo_completion_t completion0;
ooo_completion_t completion1;
ooo_commit_t commit0;
ooo_commit_t commit1;
ooo_rob_tag_t dispatch0_tag;
ooo_rob_tag_t dispatch1_tag;
ooo_rob_tag_t branch_tag;
ooo_rob_tag_t rob_head_tag;
wire [3:0] lsq_count_unused;

wire decode_branch = decode_pipe.br_op.uncond_pc | decode_pipe.br_op.beq
                   | decode_pipe.br_op.bne | decode_pipe.br_op.blt
                   | decode_pipe.br_op.bge | decode_pipe.br_op.bltu
                   | decode_pipe.br_op.bgeu | decode_pipe.br_op.jirl;
wire decode_memory = decode_pipe.res_from_mem | decode_pipe.mem_we
                   | decode_pipe.inst_ll_w | decode_pipe.inst_sc_w
                   | decode_pipe.inst_cacop;
wire decode_system = decode_pipe.csr_we | decode_pipe.result_from_csr
                   | decode_pipe.is_csr_rstat | decode_pipe.is_cnt_inst
                   | decode_pipe.inst_ibar | decode_pipe.idle
                   | decode_pipe.ex | decode_pipe.ertn_flush;
`ifndef MYCPU_DISABLE_TLB_MMU
wire decode_tlb = decode_pipe.invtlb | decode_pipe.is_tlbfill
                | decode_pipe.is_tlbwr | decode_pipe.we_tlbidx
                | decode_pipe.we_tlbehi | decode_pipe.we_tlbelo0
                | decode_pipe.we_tlbelo1 | decode_pipe.we_asid;
`else
wire decode_tlb = 1'b0;
`endif

always @(*) begin
    dispatch0 = '0;
    dispatch0.valid = decode_valid;
    dispatch0.pipe = decode_pipe;
    dispatch0.pipe.slot1_valid = 1'b0;
    dispatch0.pipe.slot1_ooo_tag = 12'b0;
    dispatch0.src1_uses_reg = decode_pipe.src1_uses_reg;
    dispatch0.src1_arch = decode_pipe.src1_arch;
    dispatch0.src1_arch_value = decode_pipe.src1_value;
    dispatch0.src2_uses_reg = decode_pipe.src2_uses_reg;
    dispatch0.src2_arch = decode_pipe.src2_arch;
    dispatch0.src2_arch_value = decode_pipe.src2_value;
    dispatch0.simple_alu = !decode_memory && !decode_branch
                         && !decode_system && !decode_tlb
                         && (decode_pipe.md_alu_op == 7'b0);
    dispatch0.memory = decode_memory;
    dispatch0.store = decode_pipe.mem_we | decode_pipe.inst_sc_w;
    dispatch0.branch = decode_branch;
    dispatch0.serializing = decode_system | decode_tlb;

    dispatch1 = '0;
    dispatch1.valid = decode_valid && decode_pipe.slot1_valid;
    dispatch1.pipe.slot1_valid = 1'b0;
`ifdef SIMULATION
    dispatch1.pipe.inst = decode_pipe.slot1_inst;
`endif
    dispatch1.pipe.alu_op = decode_pipe.slot1_alu_op;
    dispatch1.pipe.gr_we = decode_pipe.slot1_rf_we;
    dispatch1.pipe.dest = decode_pipe.slot1_rf_waddr;
    dispatch1.pipe.src1_value = decode_pipe.slot1_alu_src1;
    dispatch1.pipe.src2_value = decode_pipe.slot1_alu_src2;
    dispatch1.pipe.pc = decode_pipe.slot1_pc;
    dispatch1.src1_uses_reg = decode_pipe.slot1_src1_uses_reg;
    dispatch1.src1_arch = decode_pipe.slot1_src1_arch;
    dispatch1.src1_arch_value = decode_pipe.slot1_alu_src1;
    dispatch1.src2_uses_reg = decode_pipe.slot1_src2_uses_reg;
    dispatch1.src2_arch = decode_pipe.slot1_src2_arch;
    dispatch1.src2_arch_value = decode_pipe.slot1_alu_src2;
    dispatch1.simple_alu = 1'b1;
end

always @(*) begin
    execute_pipe = issue0.pipe;
    execute_pipe.ooo_tag = {issue0.tag.generation, issue0.tag.index};
    execute_pipe.slot1_valid = issue1.valid;
    execute_pipe.slot1_ooo_tag = {issue1.tag.generation, issue1.tag.index};
    execute_pipe.slot1_pc = issue1.pipe.pc;
`ifdef SIMULATION
    execute_pipe.slot1_inst = issue1.pipe.inst;
`else
    execute_pipe.slot1_inst = 32'b0;
`endif
    execute_pipe.slot1_rf_we = issue1.pipe.gr_we;
    execute_pipe.slot1_rf_waddr = issue1.pipe.dest;
    execute_pipe.slot1_alu_op = issue1.pipe.alu_op;
    execute_pipe.slot1_alu_src1 = issue1.pipe.src1_is_pc
                                ? issue1.pipe.pc : issue1.pipe.src1_value;
    execute_pipe.slot1_alu_src2 = issue1.pipe.src2_is_imm
                                ? issue1.pipe.imm : issue1.pipe.src2_value;
    execute_pipe.slot1_src1_from_slot0 = 1'b0;
    execute_pipe.slot1_src2_from_slot0 = 1'b0;
end
assign execute_valid = issue0.valid;

always @(*) begin
    completion0 = '0;
    completion0.valid = complete_valid;
    completion0.tag = {complete_pipe.ooo_tag[11:4], complete_pipe.ooo_tag[3:0]};
    completion0.pipe = complete_pipe;
    completion0.pipe.slot1_valid = 1'b0;

    completion1 = '0;
    completion1.valid = complete_valid && complete_pipe.slot1_valid;
    completion1.tag = {complete_pipe.slot1_ooo_tag[11:4],
                       complete_pipe.slot1_ooo_tag[3:0]};
    completion1.pipe.pc = complete_pipe.slot1_pc;
`ifdef SIMULATION
    completion1.pipe.inst = complete_pipe.slot1_inst;
`endif
    completion1.pipe.gr_we = complete_pipe.slot1_rf_we;
    completion1.pipe.dest = complete_pipe.slot1_rf_waddr;
    completion1.pipe.final_result = complete_pipe.slot1_rf_wdata;
end

always @(*) begin
    commit_pipe = commit0.pipe;
    commit_pipe.slot1_valid = commit1.valid;
    commit_pipe.slot1_ooo_tag = {commit1.tag.generation, commit1.tag.index};
    commit_pipe.slot1_pc = commit1.pipe.pc;
`ifdef SIMULATION
    commit_pipe.slot1_inst = commit1.pipe.inst;
`else
    commit_pipe.slot1_inst = 32'b0;
`endif
    commit_pipe.slot1_rf_we = commit1.pipe.gr_we;
    commit_pipe.slot1_rf_waddr = commit1.pipe.dest;
    commit_pipe.slot1_rf_wdata = commit1.pipe.final_result;
end
assign commit_valid = commit0.valid;

assign branch_tag = {branch_tag_raw[11:4], branch_tag_raw[3:0]};

ooo_window u_ooo_window (
    .clk             (clk),
    .reset           (reset),
    .dispatch0       (dispatch0),
    .dispatch1       (dispatch1),
    .dispatch_ready  (decode_ready),
    .dispatch0_tag   (dispatch0_tag),
    .dispatch1_tag   (dispatch1_tag),
    .issue0          (issue0),
    .issue1          (issue1),
    .issue0_ready    (execute_ready),
    .issue1_ready    (execute_ready),
    .completion0     (completion0),
    .completion1     (completion1),
    .branch_flush    (branch_flush),
    .branch_tag      (branch_tag),
    .global_flush    (global_flush),
    .commit0         (commit0),
    .commit1         (commit1),
    .commit0_ready   (commit_ready),
    .commit1_ready   (commit_ready),
    .rob_count       (rob_count),
    .iq_count        (iq_count),
    .lsq_count       (lsq_count_unused),
    .rob_head_tag    (rob_head_tag)
);

endmodule
