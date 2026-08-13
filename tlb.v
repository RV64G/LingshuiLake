// 全相联TLB：提供取指、数据和管理查询端口以及写入/失效操作。

`include "mycpu.h"
`timescale 1ns / 1ps

module tlb #(                                                                                       // 定义 tlb 模块。
    parameter TLBNUM = 32                                                                           // 定义本模块使用的常量或状态编码。
)(
    input  wire                         clk,                                                        // 声明模块端口 clk。

    // search port 0：IF取指地址翻译，返回完整表项属性。
    input  wire [18:0]                  s0_vppn,                                                    // 声明模块端口 s0_vppn。
    input  wire                         s0_va_bit12,                                                // 声明模块端口 s0_va_bit12。
    input  wire [ 9:0]                  s0_asid,                                                    // 声明模块端口 s0_asid。
    output wire                         s0_found,                                                   // 声明模块端口 s0_found。
    output wire [19:0]                  s0_ppn,                                                     // 声明模块端口 s0_ppn。
    output wire [ 5:0]                  s0_ps,                                                      // 声明模块端口 s0_ps。
    output wire [ 1:0]                  s0_plv,                                                     // 声明模块端口 s0_plv。
    output wire [ 1:0]                  s0_mat,                                                     // 声明模块端口 s0_mat。
    output wire                         s0_d,                                                       // 声明模块端口 s0_d。
    output wire                         s0_v,                                                       // 声明模块端口 s0_v。
    output wire [$clog2(TLBNUM)-1:0]    s0_index,                                                   // 声明模块端口 s0_index。

    // search port 1：TLBSRCH只需要命中位和索引，不需要PPN/权限等结果字段。
    input  wire [18:0]                  s1_vppn,                                                    // 声明模块端口 s1_vppn。
    input  wire [ 9:0]                  s1_asid,                                                    // 声明模块端口 s1_asid。
    output wire                         s1_found,                                                   // 声明模块端口 s1_found。
    output wire [$clog2(TLBNUM)-1:0]    s1_index,                                                   // 声明模块端口 s1_index。

    // search port 2：EX数据地址翻译，返回完整表项属性。
    input  wire [18:0]                  s2_vppn,                                                    // 声明模块端口 s2_vppn。
    input  wire                         s2_va_bit12,                                                // 声明模块端口 s2_va_bit12。
    input  wire [ 9:0]                  s2_asid,                                                    // 声明模块端口 s2_asid。
    output wire                         s2_found,                                                   // 声明模块端口 s2_found。
    output wire [19:0]                  s2_ppn,                                                     // 声明模块端口 s2_ppn。
    output wire [ 5:0]                  s2_ps,                                                      // 声明模块端口 s2_ps。
    output wire [ 1:0]                  s2_plv,                                                     // 声明模块端口 s2_plv。
    output wire [ 1:0]                  s2_mat,                                                     // 声明模块端口 s2_mat。
    output wire                         s2_d,                                                       // 声明模块端口 s2_d。
    output wire                         s2_v,                                                       // 声明模块端口 s2_v。
    output wire [$clog2(TLBNUM)-1:0]    s2_index,                                                   // 声明模块端口 s2_index。

    // write port
    input  wire                         we,                                                         // 声明模块端口 we。
    input  wire [$clog2(TLBNUM)-1:0]    w_index,                                                    // 声明模块端口 w_index。
    input  wire                         w_e,                                                        // 声明模块端口 w_e。
    input  wire [18:0]                  w_vppn,                                                     // 声明模块端口 w_vppn。
    input  wire [ 5:0]                  w_ps,                                                       // 声明模块端口 w_ps。
    input  wire [ 9:0]                  w_asid,                                                     // 声明模块端口 w_asid。
    input  wire                         w_g,                                                        // 声明模块端口 w_g。
    input  wire [19:0]                  w_ppn0,                                                     // 声明模块端口 w_ppn0。
    input  wire [ 1:0]                  w_plv0,                                                     // 声明模块端口 w_plv0。
    input  wire [ 1:0]                  w_mat0,                                                     // 声明模块端口 w_mat0。
    input  wire                         w_d0,                                                       // 声明模块端口 w_d0。
    input  wire                         w_v0,                                                       // 声明模块端口 w_v0。
    input  wire [19:0]                  w_ppn1,                                                     // 声明模块端口 w_ppn1。
    input  wire [ 1:0]                  w_plv1,                                                     // 声明模块端口 w_plv1。
    input  wire [ 1:0]                  w_mat1,                                                     // 声明模块端口 w_mat1。
    input  wire                         w_d1,                                                       // 声明模块端口 w_d1。
    input  wire                         w_v1,                                                       // 声明模块端口 w_v1。

    // read port
    input  wire [$clog2(TLBNUM)-1:0]    r_index,                                                    // 声明模块端口 r_index。
    output wire                         r_e,                                                        // 声明模块端口 r_e。
    output wire [18:0]                  r_vppn,                                                     // 声明模块端口 r_vppn。
    output wire [ 5:0]                  r_ps,                                                       // 声明模块端口 r_ps。
    output wire [ 9:0]                  r_asid,                                                     // 声明模块端口 r_asid。
    output wire                         r_g,                                                        // 声明模块端口 r_g。
    output wire [19:0]                  r_ppn0,                                                     // 声明模块端口 r_ppn0。
    output wire [ 1:0]                  r_plv0,                                                     // 声明模块端口 r_plv0。
    output wire [ 1:0]                  r_mat0,                                                     // 声明模块端口 r_mat0。
    output wire                         r_d0,                                                       // 声明模块端口 r_d0。
    output wire                         r_v0,                                                       // 声明模块端口 r_v0。
    output wire [19:0]                  r_ppn1,                                                     // 声明模块端口 r_ppn1。
    output wire [ 1:0]                  r_plv1,                                                     // 声明模块端口 r_plv1。
    output wire [ 1:0]                  r_mat1,                                                     // 声明模块端口 r_mat1。
    output wire                         r_d1,                                                       // 声明模块端口 r_d1。
    output wire                         r_v1,                                                       // 声明模块端口 r_v1。

    // invalid port
    input  wire                         invtlb_valid,                                               // 声明模块端口 invtlb_valid。
    input  wire [ 4:0]                  invtlb_op,                                                  // 声明模块端口 invtlb_op。
    input  wire [ 9:0]                  invtlb_asid,                                                // 声明模块端口 invtlb_asid。
    input  wire [18:0]                  invtlb_vppn                                                 // 声明模块端口 invtlb_vppn。
);

localparam IDX_WIDTH = $clog2(TLBNUM);                                                              // 定义本模块使用的常量或状态编码。

reg        tlb_e    [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_e。
reg [18:0] tlb_vppn [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_vppn。
reg [ 5:0] tlb_ps   [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_ps。
reg [ 9:0] tlb_asid [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_asid。
reg        tlb_g    [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_g。
reg [19:0] tlb_ppn0 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_ppn0。
reg [ 1:0] tlb_plv0 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_plv0。
reg [ 1:0] tlb_mat0 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_mat0。
reg        tlb_d0   [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_d0。
reg        tlb_v0   [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_v0。
reg [19:0] tlb_ppn1 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_ppn1。
reg [ 1:0] tlb_plv1 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_plv1。
reg [ 1:0] tlb_mat1 [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_mat1。
reg        tlb_d1   [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_d1。
reg        tlb_v1   [TLBNUM-1:0];                                                                   // 声明内部信号 tlb_v1。

function page_match;
    input [ 5:0] ps;                                                                                // 声明模块端口 ps。
    input [18:0] lookup_vppn;                                                                       // 声明模块端口 lookup_vppn。
    input [18:0] entry_vppn;                                                                        // 声明模块端口 entry_vppn。
begin
    page_match = (ps == 6'd12) ? (lookup_vppn       == entry_vppn      )
                               : (lookup_vppn[18:9] == entry_vppn[18:9]);
end
endfunction

function odd_page;
    input [ 5:0] ps;                                                                                // 声明模块端口 ps。
    input        vppn_bit8;                                                                         // 声明模块端口 vppn_bit8。
    input        va_bit12;                                                                          // 声明模块端口 va_bit12。
begin
    odd_page = (ps == 6'd12) ? va_bit12 : vppn_bit8;
end
endfunction

function inv_match;
    input [ 4:0] op;                                                                                // 声明模块端口 op。
    input        entry_e;                                                                           // 声明模块端口 entry_e。
    input        entry_g;                                                                           // 声明模块端口 entry_g。
    input [ 9:0] entry_asid;                                                                        // 声明模块端口 entry_asid。
    input [ 5:0] entry_ps;                                                                          // 声明模块端口 entry_ps。
    input [18:0] entry_vppn;                                                                        // 声明模块端口 entry_vppn。
    input [ 9:0] lookup_asid;                                                                       // 声明模块端口 lookup_asid。
    input [18:0] lookup_vppn;                                                                       // 声明模块端口 lookup_vppn。
    reg          same_asid;                                                                         // 声明内部信号 same_asid。
    reg          same_vppn;                                                                         // 声明内部信号 same_vppn。
begin
    same_asid = (entry_asid == lookup_asid);
    same_vppn = page_match(entry_ps, lookup_vppn, entry_vppn);                                      // 在当前组合过程设置 same_vppn。

    // INVTLB按op选择失效范围：
    //   0/1: 所有有效项；2: 全局项；3: 非全局项；
    //   4: 非全局且ASID匹配；5: 非全局且ASID/VPPN都匹配；
    //   6: 全局或ASID匹配，并且VPPN匹配。其他op在ID阶段报INE。
    case (op)                                                                                       // 按 op 选择处理路径。
        5'd0,
        5'd1: inv_match = entry_e;
        5'd2: inv_match = entry_e &&  entry_g;
        5'd3: inv_match = entry_e && !entry_g;
        5'd4: inv_match = entry_e && !entry_g && same_asid;
        5'd5: inv_match = entry_e && !entry_g && same_asid && same_vppn;
        5'd6: inv_match = entry_e && (entry_g || same_asid) && same_vppn;
        default: inv_match = 1'b0;
    endcase
end
endfunction

reg                         s0_found_r;                                                             // 声明内部信号 s0_found_r。
reg [IDX_WIDTH-1:0]         s0_index_r;                                                             // 声明内部信号 s0_index_r。
reg [19:0]                  s0_ppn_r;                                                               // 声明内部信号 s0_ppn_r。
reg [ 5:0]                  s0_ps_r;                                                                // 声明内部信号 s0_ps_r。
reg [ 1:0]                  s0_plv_r;                                                               // 声明内部信号 s0_plv_r。
reg [ 1:0]                  s0_mat_r;                                                               // 声明内部信号 s0_mat_r。
reg                         s0_d_r;                                                                 // 声明内部信号 s0_d_r。
reg                         s0_v_r;                                                                 // 声明内部信号 s0_v_r。

reg                         s1_found_r;                                                             // 声明内部信号 s1_found_r。
reg [IDX_WIDTH-1:0]         s1_index_r;                                                             // 声明内部信号 s1_index_r。

reg                         s2_found_r;                                                             // 声明内部信号 s2_found_r。
reg [IDX_WIDTH-1:0]         s2_index_r;                                                             // 声明内部信号 s2_index_r。
reg [19:0]                  s2_ppn_r;                                                               // 声明内部信号 s2_ppn_r。
reg [ 5:0]                  s2_ps_r;                                                                // 声明内部信号 s2_ps_r。
reg [ 1:0]                  s2_plv_r;                                                               // 声明内部信号 s2_plv_r。
reg [ 1:0]                  s2_mat_r;                                                               // 声明内部信号 s2_mat_r。
reg                         s2_d_r;                                                                 // 声明内部信号 s2_d_r。
reg                         s2_v_r;                                                                 // 声明内部信号 s2_v_r。

integer search_i;                                                                                   // 声明内部信号 integer、search_i。
always @(*) begin                                                                                   // 组合计算本段控制与数据。
    s0_found_r = 1'b0;                                                                              // 在当前组合过程设置 s0_found_r。
    s0_index_r = {IDX_WIDTH{1'b0}};                                                                 // 在当前组合过程设置 s0_index_r。
    s0_ppn_r   = 20'b0;                                                                             // 在当前组合过程设置 s0_ppn_r。
    s0_ps_r    = 6'b0;                                                                              // 在当前组合过程设置 s0_ps_r。
    s0_plv_r   = 2'b0;                                                                              // 在当前组合过程设置 s0_plv_r。
    s0_mat_r   = 2'b0;                                                                              // 在当前组合过程设置 s0_mat_r。
    s0_d_r     = 1'b0;                                                                              // 在当前组合过程设置 s0_d_r。
    s0_v_r     = 1'b0;                                                                              // 在当前组合过程设置 s0_v_r。

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]                                                                         // 条件成立时执行该分支。
         && page_match(tlb_ps[search_i], s0_vppn, tlb_vppn[search_i])
         && ((s0_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s0_found_r = 1'b1;                                                                      // 在当前组合过程设置 s0_found_r。
            s0_index_r = search_i[IDX_WIDTH-1:0];                                                   // 在当前组合过程设置 s0_index_r。
            s0_ps_r    = tlb_ps[search_i];                                                          // 在当前组合过程设置 s0_ps_r。
            if (odd_page(tlb_ps[search_i], s0_vppn[8], s0_va_bit12)) begin                          // 条件成立时执行该分支。
                s0_ppn_r = tlb_ppn1[search_i];                                                      // 在当前组合过程设置 s0_ppn_r。
                s0_plv_r = tlb_plv1[search_i];                                                      // 在当前组合过程设置 s0_plv_r。
                s0_mat_r = tlb_mat1[search_i];                                                      // 在当前组合过程设置 s0_mat_r。
                s0_d_r   = tlb_d1[search_i];                                                        // 在当前组合过程设置 s0_d_r。
                s0_v_r   = tlb_v1[search_i];                                                        // 在当前组合过程设置 s0_v_r。
            end else begin
                s0_ppn_r = tlb_ppn0[search_i];                                                      // 在当前组合过程设置 s0_ppn_r。
                s0_plv_r = tlb_plv0[search_i];                                                      // 在当前组合过程设置 s0_plv_r。
                s0_mat_r = tlb_mat0[search_i];                                                      // 在当前组合过程设置 s0_mat_r。
                s0_d_r   = tlb_d0[search_i];                                                        // 在当前组合过程设置 s0_d_r。
                s0_v_r   = tlb_v0[search_i];                                                        // 在当前组合过程设置 s0_v_r。
            end
        end
    end

    s1_found_r = 1'b0;                                                                              // 在当前组合过程设置 s1_found_r。
    s1_index_r = {IDX_WIDTH{1'b0}};                                                                 // 在当前组合过程设置 s1_index_r。

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]                                                                         // 条件成立时执行该分支。
         && page_match(tlb_ps[search_i], s1_vppn, tlb_vppn[search_i])
         && ((s1_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s1_found_r = 1'b1;                                                                      // 在当前组合过程设置 s1_found_r。
            s1_index_r = search_i[IDX_WIDTH-1:0];                                                   // 在当前组合过程设置 s1_index_r。
        end
    end

    s2_found_r = 1'b0;                                                                              // 在当前组合过程设置 s2_found_r。
    s2_index_r = {IDX_WIDTH{1'b0}};                                                                 // 在当前组合过程设置 s2_index_r。
    s2_ppn_r   = 20'b0;                                                                             // 在当前组合过程设置 s2_ppn_r。
    s2_ps_r    = 6'b0;                                                                              // 在当前组合过程设置 s2_ps_r。
    s2_plv_r   = 2'b0;                                                                              // 在当前组合过程设置 s2_plv_r。
    s2_mat_r   = 2'b0;                                                                              // 在当前组合过程设置 s2_mat_r。
    s2_d_r     = 1'b0;                                                                              // 在当前组合过程设置 s2_d_r。
    s2_v_r     = 1'b0;                                                                              // 在当前组合过程设置 s2_v_r。

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]                                                                         // 条件成立时执行该分支。
         && page_match(tlb_ps[search_i], s2_vppn, tlb_vppn[search_i])
         && ((s2_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s2_found_r = 1'b1;                                                                      // 在当前组合过程设置 s2_found_r。
            s2_index_r = search_i[IDX_WIDTH-1:0];                                                   // 在当前组合过程设置 s2_index_r。
            s2_ps_r    = tlb_ps[search_i];                                                          // 在当前组合过程设置 s2_ps_r。
            if (odd_page(tlb_ps[search_i], s2_vppn[8], s2_va_bit12)) begin                          // 条件成立时执行该分支。
                s2_ppn_r = tlb_ppn1[search_i];                                                      // 在当前组合过程设置 s2_ppn_r。
                s2_plv_r = tlb_plv1[search_i];                                                      // 在当前组合过程设置 s2_plv_r。
                s2_mat_r = tlb_mat1[search_i];                                                      // 在当前组合过程设置 s2_mat_r。
                s2_d_r   = tlb_d1[search_i];                                                        // 在当前组合过程设置 s2_d_r。
                s2_v_r   = tlb_v1[search_i];                                                        // 在当前组合过程设置 s2_v_r。
            end else begin
                s2_ppn_r = tlb_ppn0[search_i];                                                      // 在当前组合过程设置 s2_ppn_r。
                s2_plv_r = tlb_plv0[search_i];                                                      // 在当前组合过程设置 s2_plv_r。
                s2_mat_r = tlb_mat0[search_i];                                                      // 在当前组合过程设置 s2_mat_r。
                s2_d_r   = tlb_d0[search_i];                                                        // 在当前组合过程设置 s2_d_r。
                s2_v_r   = tlb_v0[search_i];                                                        // 在当前组合过程设置 s2_v_r。
            end
        end
    end
end

assign s0_found = s0_found_r;                                                                       // 组合生成 s0_found。
assign s0_index = s0_index_r;                                                                       // 组合生成 s0_index。
assign s0_ppn   = s0_ppn_r;                                                                         // 组合生成 s0_ppn。
assign s0_ps    = s0_ps_r;                                                                          // 组合生成 s0_ps。
assign s0_plv   = s0_plv_r;                                                                         // 组合生成 s0_plv。
assign s0_mat   = s0_mat_r;                                                                         // 组合生成 s0_mat。
assign s0_d     = s0_d_r;                                                                           // 组合生成 s0_d。
assign s0_v     = s0_v_r;                                                                           // 组合生成 s0_v。

assign s1_found = s1_found_r;                                                                       // 组合生成 s1_found。
assign s1_index = s1_index_r;                                                                       // 组合生成 s1_index。

assign s2_found = s2_found_r;                                                                       // 组合生成 s2_found。
assign s2_index = s2_index_r;                                                                       // 组合生成 s2_index。
assign s2_ppn   = s2_ppn_r;                                                                         // 组合生成 s2_ppn。
assign s2_ps    = s2_ps_r;                                                                          // 组合生成 s2_ps。
assign s2_plv   = s2_plv_r;                                                                         // 组合生成 s2_plv。
assign s2_mat   = s2_mat_r;                                                                         // 组合生成 s2_mat。
assign s2_d     = s2_d_r;                                                                           // 组合生成 s2_d。
assign s2_v     = s2_v_r;                                                                           // 组合生成 s2_v。

assign r_e    = tlb_e   [r_index];                                                                  // 组合生成 r_e。
assign r_vppn = tlb_vppn[r_index];                                                                  // 组合生成 r_vppn。
assign r_ps   = tlb_ps  [r_index];                                                                  // 组合生成 r_ps。
assign r_asid = tlb_asid[r_index];                                                                  // 组合生成 r_asid。
assign r_g    = tlb_g   [r_index];                                                                  // 组合生成 r_g。
assign r_ppn0 = tlb_ppn0[r_index];                                                                  // 组合生成 r_ppn0。
assign r_plv0 = tlb_plv0[r_index];                                                                  // 组合生成 r_plv0。
assign r_mat0 = tlb_mat0[r_index];                                                                  // 组合生成 r_mat0。
assign r_d0   = tlb_d0  [r_index];                                                                  // 组合生成 r_d0。
assign r_v0   = tlb_v0  [r_index];                                                                  // 组合生成 r_v0。
assign r_ppn1 = tlb_ppn1[r_index];                                                                  // 组合生成 r_ppn1。
assign r_plv1 = tlb_plv1[r_index];                                                                  // 组合生成 r_plv1。
assign r_mat1 = tlb_mat1[r_index];                                                                  // 组合生成 r_mat1。
assign r_d1   = tlb_d1  [r_index];                                                                  // 组合生成 r_d1。
assign r_v1   = tlb_v1  [r_index];                                                                  // 组合生成 r_v1。

integer write_i;                                                                                    // 声明内部信号 integer、write_i。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (we) begin                                                                                   // 条件成立时执行该分支。
        tlb_e    [w_index] <= w_e;
        tlb_vppn [w_index] <= w_vppn;
        tlb_ps   [w_index] <= w_ps;
        tlb_asid [w_index] <= w_asid;
        tlb_g    [w_index] <= w_g;
        tlb_ppn0 [w_index] <= w_ppn0;
        tlb_plv0 [w_index] <= w_plv0;
        tlb_mat0 [w_index] <= w_mat0;
        tlb_d0   [w_index] <= w_d0;
        tlb_v0   [w_index] <= w_v0;
        tlb_ppn1 [w_index] <= w_ppn1;
        tlb_plv1 [w_index] <= w_plv1;
        tlb_mat1 [w_index] <= w_mat1;
        tlb_d1   [w_index] <= w_d1;
        tlb_v1   [w_index] <= w_v1;
    end else if (invtlb_valid) begin
        for (write_i = 0; write_i < TLBNUM; write_i = write_i + 1) begin
            if (inv_match(invtlb_op,                                                                // 条件成立时执行该分支。
                          tlb_e[write_i],
                          tlb_g[write_i],
                          tlb_asid[write_i],
                          tlb_ps[write_i],
                          tlb_vppn[write_i],
                          invtlb_asid,
                          invtlb_vppn)) begin
                tlb_e[write_i] <= 1'b0;                                                             // 时钟沿更新 tlb_e[write_i]。
            end
        end
    end
end

endmodule
