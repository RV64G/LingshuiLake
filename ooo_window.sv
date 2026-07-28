`timescale 1ns/1ps
`include "ooo_backend_types.svh"

// 轻量乱序窗口把ROB、rename map和整数IQ放在同一模块中。第一版结果直接保存在
// ROB，不建立大型多端口物理寄存器堆；源操作数在dispatch时捕获值或ROB tag，
// completion广播再唤醒等待项。
module ooo_window (
    input  wire                 clk,
    input  wire                 reset,

    input  ooo_dispatch_uop_t   dispatch0,
    input  ooo_dispatch_uop_t   dispatch1,
    output wire                 dispatch_ready,
    output ooo_rob_tag_t        dispatch0_tag,
    output ooo_rob_tag_t        dispatch1_tag,

    output ooo_issue_uop_t      issue0,
    output ooo_issue_uop_t      issue1,
    input  wire                 issue0_ready,
    input  wire                 issue1_ready,

    input  ooo_completion_t     completion0,
    input  ooo_completion_t     completion1,

    // 分支在EX确认误判时只清除更年轻项；异常/ERTN在提交点使用global_flush。
    input  wire                 branch_flush,
    input  ooo_rob_tag_t        branch_tag,
    input  wire                 global_flush,

    output ooo_commit_t         commit0,
    output ooo_commit_t         commit1,
    input  wire                 commit0_ready,
    input  wire                 commit1_ready,

    output wire [4:0]           rob_count,
    output wire [3:0]           iq_count,
    output wire [3:0]           lsq_count,
    output ooo_rob_tag_t        rob_head_tag
);

reg [OOO_ROB_IDX_W-1:0] rob_head;
reg [OOO_ROB_IDX_W-1:0] rob_tail;
reg [4:0]               rob_count_r;

reg                     rob_valid       [0:OOO_ROB_ENTRIES-1];
reg                     rob_complete    [0:OOO_ROB_ENTRIES-1];
reg [OOO_ROB_GEN_W-1:0] rob_generation  [0:OOO_ROB_ENTRIES-1];
reg                     rob_dst_we      [0:OOO_ROB_ENTRIES-1];
reg [4:0]               rob_dst         [0:OOO_ROB_ENTRIES-1];
reg                     rob_serializing [0:OOO_ROB_ENTRIES-1];
ms_to_ws_bus_t          rob_result      [0:OOO_ROB_ENTRIES-1];

// 每个可能产生恢复的分支保存rename map快照。提交旧生产者时同步清理快照，
// 避免误判恢复把已经提交的ROB tag重新放回当前map。
reg                     checkpoint_valid [0:OOO_ROB_ENTRIES-1];
reg                     checkpoint_map_valid
                                         [0:OOO_ROB_ENTRIES-1][0:31];
reg [OOO_ROB_IDX_W-1:0] checkpoint_map_tag
                                         [0:OOO_ROB_ENTRIES-1][0:31];
reg [OOO_ROB_GEN_W-1:0] checkpoint_map_gen
                                         [0:OOO_ROB_ENTRIES-1][0:31];

reg                     map_valid [0:31];
reg [OOO_ROB_IDX_W-1:0] map_tag   [0:31];
reg [OOO_ROB_GEN_W-1:0] map_gen   [0:31];

reg                     iq_valid      [0:OOO_IQ_ENTRIES-1];
reg                     iq_reserved   [0:OOO_IQ_ENTRIES-1];
ooo_rob_tag_t           iq_tag        [0:OOO_IQ_ENTRIES-1];
ds_to_es_bus_t          iq_pipe       [0:OOO_IQ_ENTRIES-1];
reg                     iq_src1_ready [0:OOO_IQ_ENTRIES-1];
reg [31:0]              iq_src1_value [0:OOO_IQ_ENTRIES-1];
ooo_rob_tag_t           iq_src1_tag   [0:OOO_IQ_ENTRIES-1];
reg                     iq_src2_ready [0:OOO_IQ_ENTRIES-1];
reg [31:0]              iq_src2_value [0:OOO_IQ_ENTRIES-1];
ooo_rob_tag_t           iq_src2_tag   [0:OOO_IQ_ENTRIES-1];
reg                     iq_simple_alu [0:OOO_IQ_ENTRIES-1];
reg                     iq_memory     [0:OOO_IQ_ENTRIES-1];
reg                     iq_store      [0:OOO_IQ_ENTRIES-1];
reg                     iq_branch     [0:OOO_IQ_ENTRIES-1];
reg                     iq_serializing[0:OOO_IQ_ENTRIES-1];

// 选择级只登记IQ索引，下一拍再用稳定索引读取完整流水包。reserved项仍占用IQ，
// 直到EX真正接收才释放，避免大型年龄选择网络和操作数MUX串在同一拍。
reg                     issue_pending0_valid;
reg                     issue_pending1_valid;
reg [OOO_IQ_IDX_W-1:0] issue_pending0_index;
reg [OOO_IQ_IDX_W-1:0] issue_pending1_index;

localparam OOO_LSQ_ENTRIES = 8;
reg                     lsq_valid [0:OOO_LSQ_ENTRIES-1];
ooo_rob_tag_t           lsq_tag   [0:OOO_LSQ_ENTRIES-1];
reg                     lsq_store [0:OOO_LSQ_ENTRIES-1];
reg [3:0]               lsq_count_r;
reg [2:0]               lsq_free;
reg                     lsq_free_found;

integer i;
integer j;
integer k;

wire dispatch1_valid = dispatch0.valid && dispatch1.valid;
wire [1:0] dispatch_num = {1'b0, dispatch0.valid}
                        + {1'b0, dispatch1_valid};

reg [3:0] iq_count_r;
reg [OOO_IQ_IDX_W-1:0] iq_free0;
reg [OOO_IQ_IDX_W-1:0] iq_free1;
reg       iq_free0_found;
reg       iq_free1_found;
reg       rob_has_serializing;

always @(*) begin
    iq_count_r = 4'b0;
    iq_free0 = '0;
    iq_free1 = '0;
    iq_free0_found = 1'b0;
    iq_free1_found = 1'b0;
    rob_has_serializing = 1'b0;
    for (i = 0; i < OOO_ROB_ENTRIES; i = i + 1)
        if (rob_valid[i] && rob_serializing[i])
            rob_has_serializing = 1'b1;
    for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
        if (iq_valid[i])
            iq_count_r = iq_count_r + 1'b1;
        else if (!iq_free0_found) begin
            iq_free0 = i[OOO_IQ_IDX_W-1:0];
            iq_free0_found = 1'b1;
        end
        else if (!iq_free1_found) begin
            iq_free1 = i[OOO_IQ_IDX_W-1:0];
            iq_free1_found = 1'b1;
        end
    end
end

always @(*) begin
    lsq_count_r = 4'b0;
    lsq_free = 3'b0;
    lsq_free_found = 1'b0;
    for (i = 0; i < OOO_LSQ_ENTRIES; i = i + 1) begin
        if (lsq_valid[i])
            lsq_count_r = lsq_count_r + 1'b1;
        else if (!lsq_free_found) begin
            lsq_free = i[2:0];
            lsq_free_found = 1'b1;
        end
    end
end

wire [4:0] requested_rob_count = rob_count_r + {{3{1'b0}}, dispatch_num};
wire rob_has_space = (requested_rob_count <= OOO_ROB_ENTRIES);
wire iq_has_space = !dispatch0.valid
                  || (iq_free0_found && (!dispatch1_valid || iq_free1_found));
wire lsq_has_space = !dispatch0.memory || lsq_free_found;
// 有效分支恢复在时序块中优先于正常dispatch，同拍不会写入年轻项。这里不再把
// EX级branch_flush串进rename数据路径，避免重复门控形成EX到IQ的长组合反馈。
assign dispatch_ready = !global_flush
                      && rob_has_space && iq_has_space && lsq_has_space
                      && !rob_has_serializing
                      && (!dispatch0.serializing || (rob_count_r == 0));
wire dispatch_fire0 = dispatch_ready && dispatch0.valid;
wire dispatch_fire1 = dispatch_ready && dispatch1_valid;
wire [1:0] dispatch_fire_num = {1'b0, dispatch_fire0}
                             + {1'b0, dispatch_fire1};

wire [OOO_ROB_IDX_W-1:0] dispatch1_index = rob_tail + 1'b1;
assign dispatch0_tag.index = rob_tail;
assign dispatch0_tag.generation = rob_generation[rob_tail] + 1'b1;
assign dispatch1_tag.index = dispatch1_index;
assign dispatch1_tag.generation = rob_generation[dispatch1_index] + 1'b1;

assign rob_count = rob_count_r;
assign iq_count = iq_count_r;
assign lsq_count = lsq_count_r;
assign rob_head_tag.index = rob_head;
assign rob_head_tag.generation = rob_generation[rob_head];

function automatic tag_equal;
    input ooo_rob_tag_t lhs;
    input ooo_rob_tag_t rhs;
    begin
        tag_equal = (lhs.index == rhs.index)
                 && (lhs.generation == rhs.generation);
    end
endfunction

function automatic [OOO_ROB_IDX_W-1:0] rob_age;
    input [OOO_ROB_IDX_W-1:0] tag_index;
    begin
        rob_age = tag_index - rob_head;
    end
endfunction

wire completion0_live = completion0.valid
                      && rob_valid[completion0.tag.index]
                      && (rob_generation[completion0.tag.index]
                          == completion0.tag.generation);
wire completion1_live = completion1.valid
                      && rob_valid[completion1.tag.index]
                      && (rob_generation[completion1.tag.index]
                          == completion1.tag.generation);

// Rename查询在dispatch拍直接旁路同拍completion。slot1查询还要看到slot0刚分配的
// 目的映射，从而正确建立同包RAW，而不是读取旧架构值。
reg                     d0_src1_ready;
reg [31:0]              d0_src1_value;
ooo_rob_tag_t           d0_src1_tag;
reg                     d0_src2_ready;
reg [31:0]              d0_src2_value;
ooo_rob_tag_t           d0_src2_tag;
reg                     d1_src1_ready;
reg [31:0]              d1_src1_value;
ooo_rob_tag_t           d1_src1_tag;
reg                     d1_src2_ready;
reg [31:0]              d1_src2_value;
ooo_rob_tag_t           d1_src2_tag;

task automatic resolve_source;
    input                  uses_reg;
    input [4:0]            arch;
    input [31:0]           arch_value;
    input                  map_v;
    input ooo_rob_tag_t    mapped_tag;
    output reg             ready;
    output reg [31:0]      value;
    output ooo_rob_tag_t   source_tag;
    begin
        ready = 1'b1;
        value = arch_value;
        source_tag = mapped_tag;
        if (uses_reg && (arch != 5'b0) && map_v) begin
            ready = 1'b0;
            if (completion0_live && tag_equal(completion0.tag, mapped_tag)) begin
                ready = 1'b1;
                value = completion0.pipe.final_result;
            end
            else if (completion1_live && tag_equal(completion1.tag, mapped_tag)) begin
                ready = 1'b1;
                value = completion1.pipe.final_result;
            end
            else if (rob_valid[mapped_tag.index]
                     && (rob_generation[mapped_tag.index] == mapped_tag.generation)
                     && rob_complete[mapped_tag.index]) begin
                ready = 1'b1;
                value = rob_result[mapped_tag.index].final_result;
            end
        end
    end
endtask

reg d1_src1_map_valid;
reg d1_src2_map_valid;
ooo_rob_tag_t d1_src1_map_tag;
ooo_rob_tag_t d1_src2_map_tag;

always @(*) begin
    d1_src1_map_valid = map_valid[dispatch1.src1_arch];
    d1_src1_map_tag.index = map_tag[dispatch1.src1_arch];
    d1_src1_map_tag.generation = map_gen[dispatch1.src1_arch];
    d1_src2_map_valid = map_valid[dispatch1.src2_arch];
    d1_src2_map_tag.index = map_tag[dispatch1.src2_arch];
    d1_src2_map_tag.generation = map_gen[dispatch1.src2_arch];

    if (dispatch_fire0 && dispatch0.pipe.gr_we
        && (dispatch0.pipe.dest != 5'b0)
        && (dispatch1.src1_arch == dispatch0.pipe.dest)) begin
        d1_src1_map_valid = 1'b1;
        d1_src1_map_tag = dispatch0_tag;
    end
    if (dispatch_fire0 && dispatch0.pipe.gr_we
        && (dispatch0.pipe.dest != 5'b0)
        && (dispatch1.src2_arch == dispatch0.pipe.dest)) begin
        d1_src2_map_valid = 1'b1;
        d1_src2_map_tag = dispatch0_tag;
    end

    resolve_source(dispatch0.src1_uses_reg, dispatch0.src1_arch,
                   dispatch0.src1_arch_value, map_valid[dispatch0.src1_arch],
                   {map_gen[dispatch0.src1_arch], map_tag[dispatch0.src1_arch]},
                   d0_src1_ready, d0_src1_value, d0_src1_tag);
    resolve_source(dispatch0.src2_uses_reg, dispatch0.src2_arch,
                   dispatch0.src2_arch_value, map_valid[dispatch0.src2_arch],
                   {map_gen[dispatch0.src2_arch], map_tag[dispatch0.src2_arch]},
                   d0_src2_ready, d0_src2_value, d0_src2_tag);
    resolve_source(dispatch1.src1_uses_reg, dispatch1.src1_arch,
                   dispatch1.src1_arch_value, d1_src1_map_valid,
                   d1_src1_map_tag,
                   d1_src1_ready, d1_src1_value, d1_src1_tag);
    resolve_source(dispatch1.src2_uses_reg, dispatch1.src2_arch,
                   dispatch1.src2_arch_value, d1_src2_map_valid,
                   d1_src2_map_tag,
                   d1_src2_ready, d1_src2_value, d1_src2_tag);
end

// ready项按ROB年龄选择。串行/访存项只有到ROB头部才可发射，保证第一版不会让
// MMIO、store或系统副作用越过更老指令。
reg       select0_found;
reg       select1_found;
reg [OOO_IQ_IDX_W-1:0] select0;
reg [OOO_IQ_IDX_W-1:0] select1;
reg [3:0] select0_age;
reg [3:0] select1_age;
reg       candidate_ready;
reg [3:0] candidate_age;
reg [31:0] candidate_addr;
reg        candidate_has_older_store;
reg        candidate_early_load;

always @(*) begin
    select0_found = 1'b0;
    select1_found = 1'b0;
    select0 = '0;
    select1 = '0;
    select0_age = 4'hf;
    select1_age = 4'hf;

    for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
        candidate_age = rob_age(iq_tag[i].index);
        candidate_addr = iq_src1_value[i] + iq_pipe[i].imm;
        candidate_has_older_store = 1'b0;
        for (j = 0; j < OOO_LSQ_ENTRIES; j = j + 1)
            if (lsq_valid[j] && lsq_store[j]
                && (rob_age(lsq_tag[j].index) < candidate_age))
                candidate_has_older_store = 1'b1;
        candidate_early_load = 1'b0;
`ifdef RUN_PERF_TEST
`ifdef MYCPU_DISABLE_TLB_MMU
        // PERF no-MMU配置中0x1xxxxxxx是普通cached DDR；其余地址可能是MMIO。
        candidate_early_load = iq_memory[i] && !iq_store[i]
                             && iq_pipe[i].res_from_mem
                             && !iq_pipe[i].inst_ll_w
                             && (candidate_addr[31:28] == 4'h1)
                             && !candidate_has_older_store;
`endif
`endif
        candidate_ready = iq_valid[i] && !iq_reserved[i]
                        && iq_src1_ready[i] && iq_src2_ready[i]
                        && (!(iq_serializing[i] || iq_memory[i] || iq_store[i])
                            || candidate_early_load
                            || (iq_tag[i].index == rob_head
                                && iq_tag[i].generation
                                   == rob_generation[rob_head]));
        if (candidate_ready
            && (!select0_found || (candidate_age < select0_age))) begin
            select0_found = 1'b1;
            select0 = i[OOO_IQ_IDX_W-1:0];
            select0_age = candidate_age;
        end
    end

    for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
        candidate_age = rob_age(iq_tag[i].index);
        candidate_ready = iq_valid[i] && !iq_reserved[i]
                        && iq_src1_ready[i] && iq_src2_ready[i]
                        && iq_simple_alu[i] && !iq_memory[i]
                        && !iq_store[i] && !iq_branch[i]
                        && !iq_serializing[i]
                        && (i[OOO_IQ_IDX_W-1:0] != select0);
        if (candidate_ready && select0_found
            && !(iq_serializing[select0] || iq_memory[select0]
                 || iq_store[select0])
            && (!select1_found || (candidate_age < select1_age))) begin
            select1_found = 1'b1;
            select1 = i[OOO_IQ_IDX_W-1:0];
            select1_age = candidate_age;
        end
    end
end

always @(*) begin
    issue0 = '0;
    issue1 = '0;
    if (issue_pending0_valid && !branch_flush && !global_flush) begin
        issue0.valid = 1'b1;
        issue0.tag = iq_tag[issue_pending0_index];
        issue0.pipe = iq_pipe[issue_pending0_index];
        issue0.pipe.src1_value = iq_src1_value[issue_pending0_index];
        issue0.pipe.src2_value = iq_src2_value[issue_pending0_index];
`ifndef MYCPU_DISABLE_TLB_MMU
        // INVTLB的ASID/VPPN在原顺序ID里由寄存器值预先展开。乱序等待后必须
        // 用IQ最终捕获值重建，不能继续使用进入dispatch寄存级时的旧快照。
        issue0.pipe.invtlb_asid = iq_src1_value[issue_pending0_index][9:0];
        issue0.pipe.invtlb_vppn = iq_src2_value[issue_pending0_index][31:13];
`endif
    end
    if (issue_pending1_valid && !branch_flush && !global_flush) begin
        issue1.valid = 1'b1;
        issue1.tag = iq_tag[issue_pending1_index];
        issue1.pipe = iq_pipe[issue_pending1_index];
        issue1.pipe.src1_value = iq_src1_value[issue_pending1_index];
        issue1.pipe.src2_value = iq_src2_value[issue_pending1_index];
    end
end

wire issue_fire0 = issue0.valid && issue0_ready;
wire issue_fire1 = issue1.valid && issue1_ready && issue_fire0;
wire issue_select_ready = !issue_pending0_valid
                       || (issue_fire0
                           && (!issue_pending1_valid || issue_fire1));
wire issue_select_fire = issue_select_ready && select0_found
                       && !branch_flush && !global_flush;

wire commit0_available = !branch_flush && !global_flush
                       && (rob_count_r != 0) && rob_valid[rob_head]
                       && rob_complete[rob_head];
wire [OOO_ROB_IDX_W-1:0] rob_head1 = rob_head + 1'b1;
wire commit1_available = (rob_count_r > 1) && commit0_available
                       && !rob_serializing[rob_head]
                       && !rob_serializing[rob_head1]
                       && rob_valid[rob_head1] && rob_complete[rob_head1]
                       && (rob_result[rob_head1].pc
                           == (rob_result[rob_head].pc + 32'd4))
                       && !(rob_dst_we[rob_head] && rob_dst_we[rob_head1]
                            && (rob_dst[rob_head] != 5'd0)
                            && (rob_dst[rob_head] == rob_dst[rob_head1]));
always @(*) begin
    commit0 = '0;
    commit1 = '0;
    if (commit0_available) begin
        commit0.valid = 1'b1;
        commit0.tag.index = rob_head;
        commit0.tag.generation = rob_generation[rob_head];
        commit0.pipe = rob_result[rob_head];
    end
    if (commit1_available) begin
        commit1.valid = 1'b1;
        commit1.tag.index = rob_head1;
        commit1.tag.generation = rob_generation[rob_head1];
        commit1.pipe = rob_result[rob_head1];
    end
end

wire commit_fire0 = commit0.valid && commit0_ready;
wire commit_fire1 = commit1.valid && commit1_ready && commit_fire0;
wire [1:0] commit_num = {1'b0, commit_fire0} + {1'b0, commit_fire1};

wire branch_tag_live = branch_flush
                     && rob_valid[branch_tag.index]
                     && (rob_generation[branch_tag.index] == branch_tag.generation)
                     && checkpoint_valid[branch_tag.index];
wire [4:0] branch_keep_count = {1'b0, rob_age(branch_tag.index)} + 1'b1;

always @(posedge clk) begin
    if (reset || global_flush) begin
        rob_head <= 0;
        rob_tail <= 0;
        rob_count_r <= 0;
        for (i = 0; i < OOO_ROB_ENTRIES; i = i + 1) begin
            rob_valid[i] <= 1'b0;
            rob_complete[i] <= 1'b0;
            // global flush提升全部槽位代数，使冲刷前的迟到completion永久失配。
            rob_generation[i] <= reset ? 0 : rob_generation[i] + 1'b1;
            rob_dst_we[i] <= 1'b0;
            rob_dst[i] <= 0;
            rob_serializing[i] <= 1'b0;
            rob_result[i] <= '0;
            checkpoint_valid[i] <= 1'b0;
            for (j = 0; j < 32; j = j + 1) begin
                checkpoint_map_valid[i][j] <= 1'b0;
                checkpoint_map_tag[i][j] <= 0;
                checkpoint_map_gen[i][j] <= 0;
            end
        end
        for (i = 0; i < 32; i = i + 1) begin
            map_valid[i] <= 1'b0;
            map_tag[i] <= 0;
            map_gen[i] <= 0;
        end
        for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
            iq_valid[i] <= 1'b0;
            iq_reserved[i] <= 1'b0;
            iq_tag[i] <= '0;
            iq_pipe[i] <= '0;
            iq_src1_ready[i] <= 1'b0;
            iq_src1_value[i] <= 0;
            iq_src1_tag[i] <= '0;
            iq_src2_ready[i] <= 1'b0;
            iq_src2_value[i] <= 0;
            iq_src2_tag[i] <= '0;
            iq_simple_alu[i] <= 1'b0;
            iq_memory[i] <= 1'b0;
            iq_store[i] <= 1'b0;
            iq_branch[i] <= 1'b0;
            iq_serializing[i] <= 1'b0;
        end
        issue_pending0_valid <= 1'b0;
        issue_pending1_valid <= 1'b0;
        issue_pending0_index <= '0;
        issue_pending1_index <= '0;
        for (i = 0; i < OOO_LSQ_ENTRIES; i = i + 1) begin
            lsq_valid[i] <= 1'b0;
            lsq_tag[i] <= '0;
            lsq_store[i] <= 1'b0;
        end
    end
    else if (branch_tag_live) begin
        rob_tail <= branch_tag.index + 1'b1;
        rob_count_r <= branch_keep_count;
        for (i = 0; i < OOO_ROB_ENTRIES; i = i + 1) begin
            if (rob_valid[i] && (rob_age(i[3:0]) > rob_age(branch_tag.index))) begin
                rob_valid[i] <= 1'b0;
                rob_complete[i] <= 1'b0;
                checkpoint_valid[i] <= 1'b0;
            end
        end
        for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
            if (iq_valid[i]
                && (rob_age(iq_tag[i].index) > rob_age(branch_tag.index))) begin
                iq_valid[i] <= 1'b0;
                iq_reserved[i] <= 1'b0;
            end
        end
        if (issue_pending0_valid
            && (rob_age(iq_tag[issue_pending0_index].index)
                > rob_age(branch_tag.index)))
            issue_pending0_valid <= 1'b0;
        if (issue_pending1_valid
            && (rob_age(iq_tag[issue_pending1_index].index)
                > rob_age(branch_tag.index)))
            issue_pending1_valid <= 1'b0;
        for (i = 0; i < OOO_LSQ_ENTRIES; i = i + 1) begin
            if (lsq_valid[i]
                && (rob_age(lsq_tag[i].index) > rob_age(branch_tag.index)))
                lsq_valid[i] <= 1'b0;
        end
        for (i = 0; i < 32; i = i + 1) begin
            map_valid[i] <= checkpoint_map_valid[branch_tag.index][i];
            map_tag[i] <= checkpoint_map_tag[branch_tag.index][i];
            map_gen[i] <= checkpoint_map_gen[branch_tag.index][i];
        end
        if (completion0_live) begin
            rob_complete[completion0.tag.index] <= 1'b1;
            rob_result[completion0.tag.index] <= completion0.pipe;
        end
        if (completion1_live) begin
            rob_complete[completion1.tag.index] <= 1'b1;
            rob_result[completion1.tag.index] <= completion1.pipe;
        end
        for (i = 0; i < OOO_LSQ_ENTRIES; i = i + 1) begin
            if (lsq_valid[i]
                && ((completion0_live && tag_equal(lsq_tag[i], completion0.tag))
                    || (completion1_live
                        && tag_equal(lsq_tag[i], completion1.tag))))
                lsq_valid[i] <= 1'b0;
        end
        for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
            if (iq_valid[i]
                && (rob_age(iq_tag[i].index) <= rob_age(branch_tag.index))) begin
                if (!iq_src1_ready[i] && completion0_live
                    && tag_equal(iq_src1_tag[i], completion0.tag)) begin
                    iq_src1_ready[i] <= 1'b1;
                    iq_src1_value[i] <= completion0.pipe.final_result;
                end
                else if (!iq_src1_ready[i] && completion1_live
                         && tag_equal(iq_src1_tag[i], completion1.tag)) begin
                    iq_src1_ready[i] <= 1'b1;
                    iq_src1_value[i] <= completion1.pipe.final_result;
                end
                if (!iq_src2_ready[i] && completion0_live
                    && tag_equal(iq_src2_tag[i], completion0.tag)) begin
                    iq_src2_ready[i] <= 1'b1;
                    iq_src2_value[i] <= completion0.pipe.final_result;
                end
                else if (!iq_src2_ready[i] && completion1_live
                         && tag_equal(iq_src2_tag[i], completion1.tag)) begin
                    iq_src2_ready[i] <= 1'b1;
                    iq_src2_value[i] <= completion1.pipe.final_result;
                end
            end
        end
    end
    else begin
        if (commit_fire0) begin
            rob_valid[rob_head] <= 1'b0;
            rob_complete[rob_head] <= 1'b0;
            checkpoint_valid[rob_head] <= 1'b0;
            if (rob_dst_we[rob_head] && (rob_dst[rob_head] != 0)
                && map_valid[rob_dst[rob_head]]
                && (map_tag[rob_dst[rob_head]] == rob_head)
                && (map_gen[rob_dst[rob_head]] == rob_generation[rob_head]))
                map_valid[rob_dst[rob_head]] <= 1'b0;
        end
        if (commit_fire1) begin
            rob_valid[rob_head1] <= 1'b0;
            rob_complete[rob_head1] <= 1'b0;
            checkpoint_valid[rob_head1] <= 1'b0;
            if (rob_dst_we[rob_head1] && (rob_dst[rob_head1] != 0)
                && map_valid[rob_dst[rob_head1]]
                && (map_tag[rob_dst[rob_head1]] == rob_head1)
                && (map_gen[rob_dst[rob_head1]] == rob_generation[rob_head1]))
                map_valid[rob_dst[rob_head1]] <= 1'b0;
        end
        if (commit_fire0)
            rob_head <= rob_head + {{(OOO_ROB_IDX_W-2){1'b0}}, commit_num};

        // 已提交映射也必须从所有仍存活的分支快照中消失。
        for (i = 0; i < OOO_ROB_ENTRIES; i = i + 1) begin
            if (checkpoint_valid[i]) begin
                if (commit_fire0 && rob_dst_we[rob_head]
                    && (rob_dst[rob_head] != 0)
                    && checkpoint_map_valid[i][rob_dst[rob_head]]
                    && (checkpoint_map_tag[i][rob_dst[rob_head]] == rob_head)
                    && (checkpoint_map_gen[i][rob_dst[rob_head]]
                        == rob_generation[rob_head]))
                    checkpoint_map_valid[i][rob_dst[rob_head]] <= 1'b0;
                if (commit_fire1 && rob_dst_we[rob_head1]
                    && (rob_dst[rob_head1] != 0)
                    && checkpoint_map_valid[i][rob_dst[rob_head1]]
                    && (checkpoint_map_tag[i][rob_dst[rob_head1]] == rob_head1)
                    && (checkpoint_map_gen[i][rob_dst[rob_head1]]
                        == rob_generation[rob_head1]))
                    checkpoint_map_valid[i][rob_dst[rob_head1]] <= 1'b0;
            end
        end

        if (completion0_live) begin
            rob_complete[completion0.tag.index] <= 1'b1;
            rob_result[completion0.tag.index] <= completion0.pipe;
        end
        if (completion1_live) begin
            rob_complete[completion1.tag.index] <= 1'b1;
            rob_result[completion1.tag.index] <= completion1.pipe;
        end
        for (i = 0; i < OOO_LSQ_ENTRIES; i = i + 1) begin
            if (lsq_valid[i]
                && ((completion0_live && tag_equal(lsq_tag[i], completion0.tag))
                    || (completion1_live
                        && tag_equal(lsq_tag[i], completion1.tag))))
                lsq_valid[i] <= 1'b0;
        end

        if (issue_fire0) begin
            iq_valid[issue_pending0_index] <= 1'b0;
            iq_reserved[issue_pending0_index] <= 1'b0;
            issue_pending0_valid <= 1'b0;
            if (issue_fire1) begin
                iq_valid[issue_pending1_index] <= 1'b0;
                iq_reserved[issue_pending1_index] <= 1'b0;
                issue_pending1_valid <= 1'b0;
            end
            else if (issue_pending1_valid) begin
                // slot1未被接收时顺延为下一拍slot0，保持IQ所有权不变。
                issue_pending0_valid <= 1'b1;
                issue_pending0_index <= issue_pending1_index;
                issue_pending1_valid <= 1'b0;
            end
        end
        if (issue_select_fire) begin
            issue_pending0_valid <= 1'b1;
            issue_pending0_index <= select0;
            iq_reserved[select0] <= 1'b1;
            issue_pending1_valid <= select1_found;
            issue_pending1_index <= select1;
            if (select1_found)
                iq_reserved[select1] <= 1'b1;
        end

        // 广播只唤醒tag和generation都匹配的源，迟到响应不能污染复用后的ROB槽。
        for (i = 0; i < OOO_IQ_ENTRIES; i = i + 1) begin
            if (iq_valid[i]) begin
                if (!iq_src1_ready[i] && completion0_live
                    && tag_equal(iq_src1_tag[i], completion0.tag)) begin
                    iq_src1_ready[i] <= 1'b1;
                    iq_src1_value[i] <= completion0.pipe.final_result;
                end
                else if (!iq_src1_ready[i] && completion1_live
                         && tag_equal(iq_src1_tag[i], completion1.tag)) begin
                    iq_src1_ready[i] <= 1'b1;
                    iq_src1_value[i] <= completion1.pipe.final_result;
                end
                if (!iq_src2_ready[i] && completion0_live
                    && tag_equal(iq_src2_tag[i], completion0.tag)) begin
                    iq_src2_ready[i] <= 1'b1;
                    iq_src2_value[i] <= completion0.pipe.final_result;
                end
                else if (!iq_src2_ready[i] && completion1_live
                         && tag_equal(iq_src2_tag[i], completion1.tag)) begin
                    iq_src2_ready[i] <= 1'b1;
                    iq_src2_value[i] <= completion1.pipe.final_result;
                end
            end
        end

        if (dispatch_fire0) begin
            rob_valid[dispatch0_tag.index] <= 1'b1;
            rob_complete[dispatch0_tag.index] <= 1'b0;
            rob_generation[dispatch0_tag.index] <= dispatch0_tag.generation;
            rob_dst_we[dispatch0_tag.index] <= dispatch0.pipe.gr_we;
            rob_dst[dispatch0_tag.index] <= dispatch0.pipe.dest;
            rob_serializing[dispatch0_tag.index] <= dispatch0.serializing;
            checkpoint_valid[dispatch0_tag.index] <= dispatch0.branch;

            iq_valid[iq_free0] <= 1'b1;
            iq_tag[iq_free0] <= dispatch0_tag;
            iq_pipe[iq_free0] <= dispatch0.pipe;
            iq_src1_ready[iq_free0] <= d0_src1_ready;
            iq_src1_value[iq_free0] <= d0_src1_value;
            iq_src1_tag[iq_free0] <= d0_src1_tag;
            iq_src2_ready[iq_free0] <= d0_src2_ready;
            iq_src2_value[iq_free0] <= d0_src2_value;
            iq_src2_tag[iq_free0] <= d0_src2_tag;
            iq_simple_alu[iq_free0] <= dispatch0.simple_alu;
            iq_memory[iq_free0] <= dispatch0.memory;
            iq_store[iq_free0] <= dispatch0.store;
            iq_branch[iq_free0] <= dispatch0.branch;
            iq_serializing[iq_free0] <= dispatch0.serializing;
            if (dispatch0.memory) begin
                lsq_valid[lsq_free] <= 1'b1;
                lsq_tag[lsq_free] <= dispatch0_tag;
                lsq_store[lsq_free] <= dispatch0.store;
            end

            if (dispatch0.pipe.gr_we && (dispatch0.pipe.dest != 0)) begin
                map_valid[dispatch0.pipe.dest] <= 1'b1;
                map_tag[dispatch0.pipe.dest] <= dispatch0_tag.index;
                map_gen[dispatch0.pipe.dest] <= dispatch0_tag.generation;
            end

            if (dispatch0.branch) begin
                for (j = 0; j < 32; j = j + 1) begin
                    checkpoint_map_valid[dispatch0_tag.index][j] <= map_valid[j];
                    checkpoint_map_tag[dispatch0_tag.index][j] <= map_tag[j];
                    checkpoint_map_gen[dispatch0_tag.index][j] <= map_gen[j];
                    // 快照读取的是本拍提交前的map；已提交且未被新rename覆盖的映射
                    // 必须在这里显式删除，避免恢复后重新指向失效ROB项。
                    if (commit_fire0 && rob_dst_we[rob_head]
                        && (rob_dst[rob_head] == j[4:0])
                        && map_valid[j] && (map_tag[j] == rob_head)
                        && (map_gen[j] == rob_generation[rob_head]))
                        checkpoint_map_valid[dispatch0_tag.index][j] <= 1'b0;
                    if (commit_fire1 && rob_dst_we[rob_head1]
                        && (rob_dst[rob_head1] == j[4:0])
                        && map_valid[j] && (map_tag[j] == rob_head1)
                        && (map_gen[j] == rob_generation[rob_head1]))
                        checkpoint_map_valid[dispatch0_tag.index][j] <= 1'b0;
                end
                if (dispatch0.pipe.gr_we && (dispatch0.pipe.dest != 0)) begin
                    checkpoint_map_valid[dispatch0_tag.index][dispatch0.pipe.dest] <= 1'b1;
                    checkpoint_map_tag[dispatch0_tag.index][dispatch0.pipe.dest]
                        <= dispatch0_tag.index;
                    checkpoint_map_gen[dispatch0_tag.index][dispatch0.pipe.dest]
                        <= dispatch0_tag.generation;
                end
            end
        end

        if (dispatch_fire1) begin
            rob_valid[dispatch1_tag.index] <= 1'b1;
            rob_complete[dispatch1_tag.index] <= 1'b0;
            rob_generation[dispatch1_tag.index] <= dispatch1_tag.generation;
            rob_dst_we[dispatch1_tag.index] <= dispatch1.pipe.gr_we;
            rob_dst[dispatch1_tag.index] <= dispatch1.pipe.dest;
            rob_serializing[dispatch1_tag.index] <= dispatch1.serializing;
            checkpoint_valid[dispatch1_tag.index] <= dispatch1.branch;

            iq_valid[iq_free1] <= 1'b1;
            iq_tag[iq_free1] <= dispatch1_tag;
            iq_pipe[iq_free1] <= dispatch1.pipe;
            iq_src1_ready[iq_free1] <= d1_src1_ready;
            iq_src1_value[iq_free1] <= d1_src1_value;
            iq_src1_tag[iq_free1] <= d1_src1_tag;
            iq_src2_ready[iq_free1] <= d1_src2_ready;
            iq_src2_value[iq_free1] <= d1_src2_value;
            iq_src2_tag[iq_free1] <= d1_src2_tag;
            iq_simple_alu[iq_free1] <= dispatch1.simple_alu;
            iq_memory[iq_free1] <= dispatch1.memory;
            iq_store[iq_free1] <= dispatch1.store;
            iq_branch[iq_free1] <= dispatch1.branch;
            iq_serializing[iq_free1] <= dispatch1.serializing;

            if (dispatch1.pipe.gr_we && (dispatch1.pipe.dest != 0)) begin
                map_valid[dispatch1.pipe.dest] <= 1'b1;
                map_tag[dispatch1.pipe.dest] <= dispatch1_tag.index;
                map_gen[dispatch1.pipe.dest] <= dispatch1_tag.generation;
            end

            if (dispatch1.branch) begin
                for (k = 0; k < 32; k = k + 1) begin
                    checkpoint_map_valid[dispatch1_tag.index][k] <= map_valid[k];
                    checkpoint_map_tag[dispatch1_tag.index][k] <= map_tag[k];
                    checkpoint_map_gen[dispatch1_tag.index][k] <= map_gen[k];
                    if (commit_fire0 && rob_dst_we[rob_head]
                        && (rob_dst[rob_head] == k[4:0])
                        && map_valid[k] && (map_tag[k] == rob_head)
                        && (map_gen[k] == rob_generation[rob_head]))
                        checkpoint_map_valid[dispatch1_tag.index][k] <= 1'b0;
                    if (commit_fire1 && rob_dst_we[rob_head1]
                        && (rob_dst[rob_head1] == k[4:0])
                        && map_valid[k] && (map_tag[k] == rob_head1)
                        && (map_gen[k] == rob_generation[rob_head1]))
                        checkpoint_map_valid[dispatch1_tag.index][k] <= 1'b0;
                end
                if (dispatch_fire0 && dispatch0.pipe.gr_we
                    && (dispatch0.pipe.dest != 0)) begin
                    checkpoint_map_valid[dispatch1_tag.index][dispatch0.pipe.dest]
                        <= 1'b1;
                    checkpoint_map_tag[dispatch1_tag.index][dispatch0.pipe.dest]
                        <= dispatch0_tag.index;
                    checkpoint_map_gen[dispatch1_tag.index][dispatch0.pipe.dest]
                        <= dispatch0_tag.generation;
                end
                if (dispatch1.pipe.gr_we && (dispatch1.pipe.dest != 0)) begin
                    checkpoint_map_valid[dispatch1_tag.index][dispatch1.pipe.dest]
                        <= 1'b1;
                    checkpoint_map_tag[dispatch1_tag.index][dispatch1.pipe.dest]
                        <= dispatch1_tag.index;
                    checkpoint_map_gen[dispatch1_tag.index][dispatch1.pipe.dest]
                        <= dispatch1_tag.generation;
                end
            end
        end

        if (dispatch_fire0)
            rob_tail <= rob_tail + {{(OOO_ROB_IDX_W-2){1'b0}},
                                    dispatch_fire_num};
        rob_count_r <= rob_count_r + {{3{1'b0}}, dispatch_fire_num}
                                  - {{3{1'b0}}, commit_num};
    end
end

`ifdef SIMULATION
always @(posedge clk) begin
    if (!reset && !global_flush) begin
        if (dispatch1.valid && !dispatch0.valid)
            $fatal(1, "OOO dispatch1 cannot be valid without dispatch0");
        if (completion0.valid && !completion0_live)
            $display("OOO drop stale completion0 tag=%0d gen=%0d",
                     completion0.tag.index, completion0.tag.generation);
        if (completion1.valid && !completion1_live)
            $display("OOO drop stale completion1 tag=%0d gen=%0d",
                     completion1.tag.index, completion1.tag.generation);
        if (branch_flush && !branch_tag_live)
            $fatal(1, "OOO branch recovery tag is stale or has no checkpoint");
        if (commit_fire1 && !commit_fire0)
            $fatal(1, "OOO younger commit without older commit");
    end
end
`endif

endmodule
