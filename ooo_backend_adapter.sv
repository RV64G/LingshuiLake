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
wire window_dispatch_ready;
reg  dispatch_pending_valid;
reg  commit_side_effect_pending;
ds_to_es_bus_t dispatch_pipe_r;

wire decode_branch = dispatch_pipe_r.br_op.uncond_pc | dispatch_pipe_r.br_op.beq
                   | dispatch_pipe_r.br_op.bne | dispatch_pipe_r.br_op.blt
                   | dispatch_pipe_r.br_op.bge | dispatch_pipe_r.br_op.bltu
                   | dispatch_pipe_r.br_op.bgeu | dispatch_pipe_r.br_op.jirl;
wire decode_memory = dispatch_pipe_r.res_from_mem | dispatch_pipe_r.mem_we
                   | dispatch_pipe_r.inst_ll_w | dispatch_pipe_r.inst_sc_w
                   | dispatch_pipe_r.inst_cacop;
wire decode_system = dispatch_pipe_r.csr_we | dispatch_pipe_r.result_from_csr
                   | dispatch_pipe_r.is_csr_rstat | dispatch_pipe_r.is_cnt_inst
                   | dispatch_pipe_r.inst_ibar | dispatch_pipe_r.idle
                   | dispatch_pipe_r.ex | dispatch_pipe_r.ertn_flush;
`ifndef MYCPU_DISABLE_TLB_MMU
wire decode_tlb = dispatch_pipe_r.invtlb | dispatch_pipe_r.is_tlbfill
                | dispatch_pipe_r.is_tlbwr | dispatch_pipe_r.we_tlbidx
                | dispatch_pipe_r.we_tlbehi | dispatch_pipe_r.we_tlbelo0
                | dispatch_pipe_r.we_tlbelo1 | dispatch_pipe_r.we_asid;
`else
wire decode_tlb = 1'b0;
`endif

wire dispatch_pending_serializing = decode_system | decode_tlb;
wire decode_input_system = decode_pipe.csr_we | decode_pipe.result_from_csr
                         | decode_pipe.is_csr_rstat | decode_pipe.is_cnt_inst
                         | decode_pipe.inst_ibar | decode_pipe.idle
                         | decode_pipe.ex | decode_pipe.ertn_flush;
`ifndef MYCPU_DISABLE_TLB_MMU
wire decode_input_tlb = decode_pipe.invtlb | decode_pipe.is_tlbfill
                      | decode_pipe.is_tlbwr | decode_pipe.we_tlbidx
                      | decode_pipe.we_tlbehi | decode_pipe.we_tlbelo0
                      | decode_pipe.we_tlbelo1 | decode_pipe.we_asid;
`else
wire decode_input_tlb = 1'b0;
`endif
wire decode_input_serializing = decode_input_system | decode_input_tlb;
wire dispatch_dequeue = dispatch_pending_valid && window_dispatch_ready;
// 普通指令允许在旧包进入window的同拍装入新包，维持每拍一包吞吐。CSR/TLB等
// 串行指令只能在ROB和寄存级都为空时锁存，避免提前保存旧的CSR/TLB状态。
wire dispatch_input_ready = window_dispatch_ready
                         && !commit_side_effect_pending
                         && (!decode_input_serializing
                             || (!dispatch_pending_valid
                                 && (rob_count == 0)))
                         && (!dispatch_pending_valid
                             || !dispatch_pending_serializing);
assign decode_ready = dispatch_input_ready && !branch_flush && !global_flush;
wire dispatch_capture = decode_valid && decode_ready;
wire adapter_commit0_fire = commit0.valid && commit_ready;
wire adapter_commit1_fire = commit1.valid && commit_ready
                          && adapter_commit0_fire;
ds_to_es_bus_t dispatch_capture_pipe;

always @(*) begin
    dispatch_capture_pipe = decode_pipe;
    if (adapter_commit0_fire && commit0.pipe.gr_we
        && (commit0.pipe.dest != 5'b0)) begin
        if (decode_pipe.src1_uses_reg
            && (decode_pipe.src1_arch == commit0.pipe.dest))
            dispatch_capture_pipe.src1_value = commit0.pipe.final_result;
        if (decode_pipe.src2_uses_reg
            && (decode_pipe.src2_arch == commit0.pipe.dest))
            dispatch_capture_pipe.src2_value = commit0.pipe.final_result;
        if (decode_pipe.slot1_valid && decode_pipe.slot1_src1_uses_reg
            && (decode_pipe.slot1_src1_arch == commit0.pipe.dest))
            dispatch_capture_pipe.slot1_alu_src1 = commit0.pipe.final_result;
        if (decode_pipe.slot1_valid && decode_pipe.slot1_src2_uses_reg
            && (decode_pipe.slot1_src2_arch == commit0.pipe.dest))
            dispatch_capture_pipe.slot1_alu_src2 = commit0.pipe.final_result;
    end
    if (adapter_commit1_fire && commit1.pipe.gr_we
        && (commit1.pipe.dest != 5'b0)) begin
        if (decode_pipe.src1_uses_reg
            && (decode_pipe.src1_arch == commit1.pipe.dest))
            dispatch_capture_pipe.src1_value = commit1.pipe.final_result;
        if (decode_pipe.src2_uses_reg
            && (decode_pipe.src2_arch == commit1.pipe.dest))
            dispatch_capture_pipe.src2_value = commit1.pipe.final_result;
        if (decode_pipe.slot1_valid && decode_pipe.slot1_src1_uses_reg
            && (decode_pipe.slot1_src1_arch == commit1.pipe.dest))
            dispatch_capture_pipe.slot1_alu_src1 = commit1.pipe.final_result;
        if (decode_pipe.slot1_valid && decode_pipe.slot1_src2_uses_reg
            && (decode_pipe.slot1_src2_arch == commit1.pipe.dest))
            dispatch_capture_pipe.slot1_alu_src2 = commit1.pipe.final_result;
    end
end

always @(posedge clk) begin
    if (reset || branch_flush || global_flush) begin
        dispatch_pending_valid <= 1'b0;
        dispatch_pipe_r <= '0;
    end
    else begin
        case ({dispatch_dequeue, dispatch_capture})
            2'b10: dispatch_pending_valid <= 1'b0;
            2'b01,
            2'b11: begin
                dispatch_pending_valid <= 1'b1;
                dispatch_pipe_r <= dispatch_capture_pipe;
            end
            default: dispatch_pending_valid <= dispatch_pending_valid;
        endcase

        // 包在这里等待资源时，较老生产者可能已经提交并从rename map移除。
        // 按顺序提交值刷新架构回退值，避免之后dispatch误用进入寄存级时的旧RF值。
        if (dispatch_pending_valid && !dispatch_dequeue) begin
            if (adapter_commit0_fire && commit0.pipe.gr_we
                && (commit0.pipe.dest != 5'b0)) begin
                if (dispatch_pipe_r.src1_uses_reg
                    && (dispatch_pipe_r.src1_arch == commit0.pipe.dest))
                    dispatch_pipe_r.src1_value <= commit0.pipe.final_result;
                if (dispatch_pipe_r.src2_uses_reg
                    && (dispatch_pipe_r.src2_arch == commit0.pipe.dest))
                    dispatch_pipe_r.src2_value <= commit0.pipe.final_result;
                if (dispatch_pipe_r.slot1_valid
                    && dispatch_pipe_r.slot1_src1_uses_reg
                    && (dispatch_pipe_r.slot1_src1_arch == commit0.pipe.dest))
                    dispatch_pipe_r.slot1_alu_src1 <= commit0.pipe.final_result;
                if (dispatch_pipe_r.slot1_valid
                    && dispatch_pipe_r.slot1_src2_uses_reg
                    && (dispatch_pipe_r.slot1_src2_arch == commit0.pipe.dest))
                    dispatch_pipe_r.slot1_alu_src2 <= commit0.pipe.final_result;
            end
            if (adapter_commit1_fire && commit1.pipe.gr_we
                && (commit1.pipe.dest != 5'b0)) begin
                if (dispatch_pipe_r.src1_uses_reg
                    && (dispatch_pipe_r.src1_arch == commit1.pipe.dest))
                    dispatch_pipe_r.src1_value <= commit1.pipe.final_result;
                if (dispatch_pipe_r.src2_uses_reg
                    && (dispatch_pipe_r.src2_arch == commit1.pipe.dest))
                    dispatch_pipe_r.src2_value <= commit1.pipe.final_result;
                if (dispatch_pipe_r.slot1_valid
                    && dispatch_pipe_r.slot1_src1_uses_reg
                    && (dispatch_pipe_r.slot1_src1_arch == commit1.pipe.dest))
                    dispatch_pipe_r.slot1_alu_src1 <= commit1.pipe.final_result;
                if (dispatch_pipe_r.slot1_valid
                    && dispatch_pipe_r.slot1_src2_uses_reg
                    && (dispatch_pipe_r.slot1_src2_arch == commit1.pipe.dest))
                    dispatch_pipe_r.slot1_alu_src2 <= commit1.pipe.final_result;
            end
        end
    end
end

// ROB出队比原WB级架构副作用早一拍。任意指令送入WB后保持一拍屏障，
// 确保CSR/TLB读值不会越过LL/SC、CSR写等较老架构副作用。
always @(posedge clk) begin
    if (reset || global_flush)
        commit_side_effect_pending <= 1'b0;
    else
        commit_side_effect_pending <= adapter_commit0_fire;
end

always @(*) begin
    dispatch0 = '0;
    dispatch0.valid = dispatch_pending_valid;
    dispatch0.pipe = dispatch_pipe_r;
    dispatch0.pipe.slot1_valid = 1'b0;
    dispatch0.pipe.slot1_ooo_tag = 12'b0;
    dispatch0.src1_uses_reg = dispatch_pipe_r.src1_uses_reg;
    dispatch0.src1_arch = dispatch_pipe_r.src1_arch;
    dispatch0.src1_arch_value = dispatch_pipe_r.src1_value;
    dispatch0.src2_uses_reg = dispatch_pipe_r.src2_uses_reg;
    dispatch0.src2_arch = dispatch_pipe_r.src2_arch;
    dispatch0.src2_arch_value = dispatch_pipe_r.src2_value;
    dispatch0.simple_alu = !decode_memory && !decode_branch
                         && !decode_system && !decode_tlb
                         && (dispatch_pipe_r.md_alu_op == 7'b0);
    dispatch0.memory = decode_memory;
    dispatch0.store = dispatch_pipe_r.mem_we | dispatch_pipe_r.inst_sc_w;
    dispatch0.branch = decode_branch;
    dispatch0.serializing = decode_system | decode_tlb;

    dispatch1 = '0;
    dispatch1.valid = dispatch_pending_valid && dispatch_pipe_r.slot1_valid;
    dispatch1.pipe.slot1_valid = 1'b0;
`ifdef SIMULATION
    dispatch1.pipe.inst = dispatch_pipe_r.slot1_inst;
`endif
    dispatch1.pipe.alu_op = dispatch_pipe_r.slot1_alu_op;
    dispatch1.pipe.gr_we = dispatch_pipe_r.slot1_rf_we;
    dispatch1.pipe.dest = dispatch_pipe_r.slot1_rf_waddr;
    dispatch1.pipe.src1_value = dispatch_pipe_r.slot1_alu_src1;
    dispatch1.pipe.src2_value = dispatch_pipe_r.slot1_alu_src2;
    dispatch1.pipe.pc = dispatch_pipe_r.slot1_pc;
    dispatch1.src1_uses_reg = dispatch_pipe_r.slot1_src1_uses_reg;
    dispatch1.src1_arch = dispatch_pipe_r.slot1_src1_arch;
    dispatch1.src1_arch_value = dispatch_pipe_r.slot1_alu_src1;
    dispatch1.src2_uses_reg = dispatch_pipe_r.slot1_src2_uses_reg;
    dispatch1.src2_arch = dispatch_pipe_r.slot1_src2_arch;
    dispatch1.src2_arch_value = dispatch_pipe_r.slot1_alu_src2;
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
    .dispatch_ready  (window_dispatch_ready),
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
