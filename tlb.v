`include "mycpu.h"
`timescale 1ns / 1ps

module tlb #(
    parameter TLBNUM = 32
)(
    input  wire                         clk,
    // search port 0 (inst)
    input  wire [18:0]                  s0_vppn,
    input  wire                         s0_va_bit12,
    input  wire [ 9:0]                  s0_asid,
    output wire                         s0_found,
    output wire [19:0]                  s0_ppn,
    output wire [ 5:0]                  s0_ps,
    output wire [ 1:0]                  s0_plv,
    output wire [ 1:0]                  s0_mat,
    output wire                         s0_d,
    output wire                         s0_v,
    output wire [$clog2(TLBNUM)-1:0]    s0_index,

    // search port 1 (data/TLBSRCH)
    input  wire [18:0]                  s1_vppn,
    input  wire                         s1_va_bit12,
    input  wire [ 9:0]                  s1_asid,
    output wire                         s1_found,
    output wire [19:0]                  s1_ppn,
    output wire [ 5:0]                  s1_ps,
    output wire [ 1:0]                  s1_plv,
    output wire [ 1:0]                  s1_mat,
    output wire                         s1_d,
    output wire                         s1_v,
    output wire [$clog2(TLBNUM)-1:0]    s1_index,

    // search port 2 (EX data)
    input  wire [18:0]                  s2_vppn,
    input  wire                         s2_va_bit12,
    input  wire [ 9:0]                  s2_asid,
    output wire                         s2_found,
    output wire [19:0]                  s2_ppn,
    output wire [ 5:0]                  s2_ps,
    output wire [ 1:0]                  s2_plv,
    output wire [ 1:0]                  s2_mat,
    output wire                         s2_d,
    output wire                         s2_v,
    output wire [$clog2(TLBNUM)-1:0]    s2_index,

    // invtlb
    input  wire                         invtlb_valid,
    input  wire [ 4:0]                  invtlb_op,
    input  wire [ 9:0]                  invtlb_asid,
    input  wire [18:0]                  invtlb_vppn,

    // write port
    input  wire                         we,
    input  wire                         w_e,
    input  wire [18:0]                  w_vppn,
    input  wire [ 5:0]                  w_ps,
    input  wire [ 9:0]                  w_asid,
    input  wire                         w_g,
    input  wire [19:0]                  w_ppn0,
    input  wire [ 1:0]                  w_plv0,
    input  wire [ 1:0]                  w_mat0,
    input  wire                         w_d0,
    input  wire                         w_v0,
    input  wire [19:0]                  w_ppn1,
    input  wire [ 1:0]                  w_plv1,
    input  wire [ 1:0]                  w_mat1,
    input  wire                         w_d1,
    input  wire                         w_v1,
    input  wire [$clog2(TLBNUM)-1:0]    w_index,

    // read port
    output wire                         r_e,
    output wire [18:0]                  r_vppn,
    output wire [ 5:0]                  r_ps,
    output wire [ 9:0]                  r_asid,
    output wire                         r_g,
    output wire [19:0]                  r_ppn0,
    output wire [ 1:0]                  r_plv0,
    output wire [ 1:0]                  r_mat0,
    output wire                         r_d0,
    output wire                         r_v0,
    output wire [19:0]                  r_ppn1,
    output wire [ 1:0]                  r_plv1,
    output wire [ 1:0]                  r_mat1,
    output wire                         r_d1,
    output wire                         r_v1,
    input  wire [$clog2(TLBNUM)-1:0]    r_index
);

tlb_entry #(.TLBNUM(TLBNUM)) u_tlb_entry (
    .clk         (clk          ),

    .s0_vppn     (s0_vppn     ),
    .s0_odd_page (s0_va_bit12 ),
    .s0_asid     (s0_asid     ),
    .s0_found    (s0_found    ),
    .s0_ppn      (s0_ppn      ),
    .s0_ps       (s0_ps       ),
    .s0_plv      (s0_plv      ),
    .s0_mat      (s0_mat      ),
    .s0_d        (s0_d        ),
    .s0_v        (s0_v        ),
    .s0_index    (s0_index    ),

    .s1_vppn     (s1_vppn     ),
    .s1_odd_page (s1_va_bit12 ),
    .s1_asid     (s1_asid     ),
    .s1_found    (s1_found    ),
    .s1_ppn      (s1_ppn      ),
    .s1_ps       (s1_ps       ),
    .s1_plv      (s1_plv      ),
    .s1_mat      (s1_mat      ),
    .s1_d        (s1_d        ),
    .s1_v        (s1_v        ),
    .s1_index    (s1_index    ),

    .s2_vppn     (s2_vppn     ),
    .s2_odd_page (s2_va_bit12 ),
    .s2_asid     (s2_asid     ),
    .s2_found    (s2_found    ),
    .s2_ppn      (s2_ppn      ),
    .s2_ps       (s2_ps       ),
    .s2_plv      (s2_plv      ),
    .s2_mat      (s2_mat      ),
    .s2_d        (s2_d        ),
    .s2_v        (s2_v        ),
    .s2_index    (s2_index    ),

    .we          (we           ),
    .w_index     (w_index      ),
    .w_e         (w_e          ),
    .w_vppn      (w_vppn       ),
    .w_ps        (w_ps         ),
    .w_asid      (w_asid       ),
    .w_g         (w_g          ),
    .w_ppn0      (w_ppn0       ),
    .w_plv0      (w_plv0       ),
    .w_mat0      (w_mat0       ),
    .w_d0        (w_d0         ),
    .w_v0        (w_v0         ),
    .w_ppn1      (w_ppn1       ),
    .w_plv1      (w_plv1       ),
    .w_mat1      (w_mat1       ),
    .w_d1        (w_d1         ),
    .w_v1        (w_v1         ),

    .r_index     (r_index      ),
    .r_e         (r_e          ),
    .r_vppn      (r_vppn       ),
    .r_ps        (r_ps         ),
    .r_asid      (r_asid       ),
    .r_g         (r_g          ),
    .r_ppn0      (r_ppn0       ),
    .r_plv0      (r_plv0       ),
    .r_mat0      (r_mat0       ),
    .r_d0        (r_d0         ),
    .r_v0        (r_v0         ),
    .r_ppn1      (r_ppn1       ),
    .r_plv1      (r_plv1       ),
    .r_mat1      (r_mat1       ),
    .r_d1        (r_d1         ),
    .r_v1        (r_v1         ),

    .inv_en      (invtlb_valid ),
    .inv_op      (invtlb_op    ),
    .inv_asid    (invtlb_asid  ),
    .inv_vppn    (invtlb_vppn  )
);

endmodule

module tlb_entry #(
    parameter TLBNUM = 32
)(
    input  wire                         clk,

    // search port 0
    input  wire [18:0]                  s0_vppn,
    input  wire                         s0_odd_page,
    input  wire [ 9:0]                  s0_asid,
    output wire                         s0_found,
    output wire [19:0]                  s0_ppn,
    output wire [ 5:0]                  s0_ps,
    output wire [ 1:0]                  s0_plv,
    output wire [ 1:0]                  s0_mat,
    output wire                         s0_d,
    output wire                         s0_v,
    output wire [$clog2(TLBNUM)-1:0]    s0_index,

    // search port 1
    input  wire [18:0]                  s1_vppn,
    input  wire                         s1_odd_page,
    input  wire [ 9:0]                  s1_asid,
    output wire                         s1_found,
    output wire [19:0]                  s1_ppn,
    output wire [ 5:0]                  s1_ps,
    output wire [ 1:0]                  s1_plv,
    output wire [ 1:0]                  s1_mat,
    output wire                         s1_d,
    output wire                         s1_v,
    output wire [$clog2(TLBNUM)-1:0]    s1_index,

    // search port 2
    input  wire [18:0]                  s2_vppn,
    input  wire                         s2_odd_page,
    input  wire [ 9:0]                  s2_asid,
    output wire                         s2_found,
    output wire [19:0]                  s2_ppn,
    output wire [ 5:0]                  s2_ps,
    output wire [ 1:0]                  s2_plv,
    output wire [ 1:0]                  s2_mat,
    output wire                         s2_d,
    output wire                         s2_v,
    output wire [$clog2(TLBNUM)-1:0]    s2_index,

    // write port
    input  wire                         we,
    input  wire [$clog2(TLBNUM)-1:0]    w_index,
    input  wire                         w_e,
    input  wire [18:0]                  w_vppn,
    input  wire [ 5:0]                  w_ps,
    input  wire [ 9:0]                  w_asid,
    input  wire                         w_g,
    input  wire [19:0]                  w_ppn0,
    input  wire [ 1:0]                  w_plv0,
    input  wire [ 1:0]                  w_mat0,
    input  wire                         w_d0,
    input  wire                         w_v0,
    input  wire [19:0]                  w_ppn1,
    input  wire [ 1:0]                  w_plv1,
    input  wire [ 1:0]                  w_mat1,
    input  wire                         w_d1,
    input  wire                         w_v1,

    // read port
    input  wire [$clog2(TLBNUM)-1:0]    r_index,
    output wire                         r_e,
    output wire [18:0]                  r_vppn,
    output wire [ 5:0]                  r_ps,
    output wire [ 9:0]                  r_asid,
    output wire                         r_g,
    output wire [19:0]                  r_ppn0,
    output wire [ 1:0]                  r_plv0,
    output wire [ 1:0]                  r_mat0,
    output wire                         r_d0,
    output wire                         r_v0,
    output wire [19:0]                  r_ppn1,
    output wire [ 1:0]                  r_plv1,
    output wire [ 1:0]                  r_mat1,
    output wire                         r_d1,
    output wire                         r_v1,

    // invalid port
    input  wire                         inv_en,
    input  wire [ 4:0]                  inv_op,
    input  wire [ 9:0]                  inv_asid,
    input  wire [18:0]                  inv_vppn
);

localparam IDX_WIDTH = $clog2(TLBNUM);

reg        tlb_e    [TLBNUM-1:0];
reg [18:0] tlb_vppn [TLBNUM-1:0];
reg [ 5:0] tlb_ps   [TLBNUM-1:0];
reg [ 9:0] tlb_asid [TLBNUM-1:0];
reg        tlb_g    [TLBNUM-1:0];
reg [19:0] tlb_ppn0 [TLBNUM-1:0];
reg [ 1:0] tlb_plv0 [TLBNUM-1:0];
reg [ 1:0] tlb_mat0 [TLBNUM-1:0];
reg        tlb_d0   [TLBNUM-1:0];
reg        tlb_v0   [TLBNUM-1:0];
reg [19:0] tlb_ppn1 [TLBNUM-1:0];
reg [ 1:0] tlb_plv1 [TLBNUM-1:0];
reg [ 1:0] tlb_mat1 [TLBNUM-1:0];
reg        tlb_d1   [TLBNUM-1:0];
reg        tlb_v1   [TLBNUM-1:0];

function page_match;
    input [ 5:0] ps;
    input [18:0] lookup_vppn;
    input [18:0] entry_vppn;
begin
    page_match = (ps == 6'd12) ? (lookup_vppn       == entry_vppn      )
                               : (lookup_vppn[18:9] == entry_vppn[18:9]);
end
endfunction

function odd_page;
    input [ 5:0] ps;
    input        vppn_bit8;
    input        va_bit12;
begin
    odd_page = (ps == 6'd12) ? va_bit12 : vppn_bit8;
end
endfunction

function inv_match;
    input [ 4:0] op;
    input        entry_e;
    input        entry_g;
    input [ 9:0] entry_asid;
    input [ 5:0] entry_ps;
    input [18:0] entry_vppn;
    input [ 9:0] lookup_asid;
    input [18:0] lookup_vppn;
    reg          same_asid;
    reg          same_vppn;
begin
    same_asid = (entry_asid == lookup_asid);
    same_vppn = page_match(entry_ps, lookup_vppn, entry_vppn);

    // INVTLB按op选择失效范围：
    //   0/1: 所有有效项；2: 全局项；3: 非全局项；
    //   4: 非全局且ASID匹配；5: 非全局且ASID/VPPN都匹配；
    //   6: 全局或ASID匹配，并且VPPN匹配。其他op在ID阶段报INE。
    case (op)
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

reg                         s0_found_r;
reg [IDX_WIDTH-1:0]         s0_index_r;
reg [19:0]                  s0_ppn_r;
reg [ 5:0]                  s0_ps_r;
reg [ 1:0]                  s0_plv_r;
reg [ 1:0]                  s0_mat_r;
reg                         s0_d_r;
reg                         s0_v_r;

reg                         s1_found_r;
reg [IDX_WIDTH-1:0]         s1_index_r;
reg [19:0]                  s1_ppn_r;
reg [ 5:0]                  s1_ps_r;
reg [ 1:0]                  s1_plv_r;
reg [ 1:0]                  s1_mat_r;
reg                         s1_d_r;
reg                         s1_v_r;

reg                         s2_found_r;
reg [IDX_WIDTH-1:0]         s2_index_r;
reg [19:0]                  s2_ppn_r;
reg [ 5:0]                  s2_ps_r;
reg [ 1:0]                  s2_plv_r;
reg [ 1:0]                  s2_mat_r;
reg                         s2_d_r;
reg                         s2_v_r;

integer search_i;
always @(*) begin
    s0_found_r = 1'b0;
    s0_index_r = {IDX_WIDTH{1'b0}};
    s0_ppn_r   = 20'b0;
    s0_ps_r    = 6'b0;
    s0_plv_r   = 2'b0;
    s0_mat_r   = 2'b0;
    s0_d_r     = 1'b0;
    s0_v_r     = 1'b0;

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]
         && page_match(tlb_ps[search_i], s0_vppn, tlb_vppn[search_i])
         && ((s0_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s0_found_r = 1'b1;
            s0_index_r = search_i[IDX_WIDTH-1:0];
            s0_ps_r    = tlb_ps[search_i];
            if (odd_page(tlb_ps[search_i], s0_vppn[8], s0_odd_page)) begin
                s0_ppn_r = tlb_ppn1[search_i];
                s0_plv_r = tlb_plv1[search_i];
                s0_mat_r = tlb_mat1[search_i];
                s0_d_r   = tlb_d1[search_i];
                s0_v_r   = tlb_v1[search_i];
            end else begin
                s0_ppn_r = tlb_ppn0[search_i];
                s0_plv_r = tlb_plv0[search_i];
                s0_mat_r = tlb_mat0[search_i];
                s0_d_r   = tlb_d0[search_i];
                s0_v_r   = tlb_v0[search_i];
            end
        end
    end

    s1_found_r = 1'b0;
    s1_index_r = {IDX_WIDTH{1'b0}};
    s1_ppn_r   = 20'b0;
    s1_ps_r    = 6'b0;
    s1_plv_r   = 2'b0;
    s1_mat_r   = 2'b0;
    s1_d_r     = 1'b0;
    s1_v_r     = 1'b0;

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]
         && page_match(tlb_ps[search_i], s1_vppn, tlb_vppn[search_i])
         && ((s1_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s1_found_r = 1'b1;
            s1_index_r = search_i[IDX_WIDTH-1:0];
            s1_ps_r    = tlb_ps[search_i];
            if (odd_page(tlb_ps[search_i], s1_vppn[8], s1_odd_page)) begin
                s1_ppn_r = tlb_ppn1[search_i];
                s1_plv_r = tlb_plv1[search_i];
                s1_mat_r = tlb_mat1[search_i];
                s1_d_r   = tlb_d1[search_i];
                s1_v_r   = tlb_v1[search_i];
            end else begin
                s1_ppn_r = tlb_ppn0[search_i];
                s1_plv_r = tlb_plv0[search_i];
                s1_mat_r = tlb_mat0[search_i];
                s1_d_r   = tlb_d0[search_i];
                s1_v_r   = tlb_v0[search_i];
            end
        end
    end

    s2_found_r = 1'b0;
    s2_index_r = {IDX_WIDTH{1'b0}};
    s2_ppn_r   = 20'b0;
    s2_ps_r    = 6'b0;
    s2_plv_r   = 2'b0;
    s2_mat_r   = 2'b0;
    s2_d_r     = 1'b0;
    s2_v_r     = 1'b0;

    for (search_i = 0; search_i < TLBNUM; search_i = search_i + 1) begin
        if (tlb_e[search_i]
         && page_match(tlb_ps[search_i], s2_vppn, tlb_vppn[search_i])
         && ((s2_asid == tlb_asid[search_i]) || tlb_g[search_i])) begin
            s2_found_r = 1'b1;
            s2_index_r = search_i[IDX_WIDTH-1:0];
            s2_ps_r    = tlb_ps[search_i];
            if (odd_page(tlb_ps[search_i], s2_vppn[8], s2_odd_page)) begin
                s2_ppn_r = tlb_ppn1[search_i];
                s2_plv_r = tlb_plv1[search_i];
                s2_mat_r = tlb_mat1[search_i];
                s2_d_r   = tlb_d1[search_i];
                s2_v_r   = tlb_v1[search_i];
            end else begin
                s2_ppn_r = tlb_ppn0[search_i];
                s2_plv_r = tlb_plv0[search_i];
                s2_mat_r = tlb_mat0[search_i];
                s2_d_r   = tlb_d0[search_i];
                s2_v_r   = tlb_v0[search_i];
            end
        end
    end
end

assign s0_found = s0_found_r;
assign s0_index = s0_index_r;
assign s0_ppn   = s0_ppn_r;
assign s0_ps    = s0_ps_r;
assign s0_plv   = s0_plv_r;
assign s0_mat   = s0_mat_r;
assign s0_d     = s0_d_r;
assign s0_v     = s0_v_r;

assign s1_found = s1_found_r;
assign s1_index = s1_index_r;
assign s1_ppn   = s1_ppn_r;
assign s1_ps    = s1_ps_r;
assign s1_plv   = s1_plv_r;
assign s1_mat   = s1_mat_r;
assign s1_d     = s1_d_r;
assign s1_v     = s1_v_r;

assign s2_found = s2_found_r;
assign s2_index = s2_index_r;
assign s2_ppn   = s2_ppn_r;
assign s2_ps    = s2_ps_r;
assign s2_plv   = s2_plv_r;
assign s2_mat   = s2_mat_r;
assign s2_d     = s2_d_r;
assign s2_v     = s2_v_r;

assign r_e    = tlb_e   [r_index];
assign r_vppn = tlb_vppn[r_index];
assign r_ps   = tlb_ps  [r_index];
assign r_asid = tlb_asid[r_index];
assign r_g    = tlb_g   [r_index];
assign r_ppn0 = tlb_ppn0[r_index];
assign r_plv0 = tlb_plv0[r_index];
assign r_mat0 = tlb_mat0[r_index];
assign r_d0   = tlb_d0  [r_index];
assign r_v0   = tlb_v0  [r_index];
assign r_ppn1 = tlb_ppn1[r_index];
assign r_plv1 = tlb_plv1[r_index];
assign r_mat1 = tlb_mat1[r_index];
assign r_d1   = tlb_d1  [r_index];
assign r_v1   = tlb_v1  [r_index];

integer write_i;
always @(posedge clk) begin
    if (we) begin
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
    end else if (inv_en) begin
        for (write_i = 0; write_i < TLBNUM; write_i = write_i + 1) begin
            if (inv_match(inv_op,
                          tlb_e[write_i],
                          tlb_g[write_i],
                          tlb_asid[write_i],
                          tlb_ps[write_i],
                          tlb_vppn[write_i],
                          inv_asid,
                          inv_vppn)) begin
                tlb_e[write_i] <= 1'b0;
            end
        end
    end
end

endmodule

module tlb_commit #(
    parameter INDEX_W = `TLB_IDX_W
)(
    input  wire                  tlbwr_en,
    input  wire                  tlbfill_en,
    input  wire [INDEX_W-1:0]    tlbfill_index,

    input  wire [31:0]           csr_tlbidx,
    input  wire [31:0]           csr_tlbehi,
    input  wire [31:0]           csr_tlbelo0,
    input  wire [31:0]           csr_tlbelo1,
    input  wire [31:0]           csr_asid,
    input  wire [31:0]           csr_estat,

    output wire                  we,
    output wire [INDEX_W-1:0]    w_index,
    output wire                  w_e,
    output wire [18:0]           w_vppn,
    output wire [ 5:0]           w_ps,
    output wire [ 9:0]           w_asid,
    output wire                  w_g,
    output wire [19:0]           w_ppn0,
    output wire [ 1:0]           w_plv0,
    output wire [ 1:0]           w_mat0,
    output wire                  w_d0,
    output wire                  w_v0,
    output wire [19:0]           w_ppn1,
    output wire [ 1:0]           w_plv1,
    output wire [ 1:0]           w_mat1,
    output wire                  w_d1,
    output wire                  w_v1
);

wire is_refill = (csr_estat[21:16] == 6'h3f);

assign we      = tlbwr_en | tlbfill_en;
assign w_index = tlbfill_en ? tlbfill_index : csr_tlbidx[INDEX_W-1:0];
assign w_e     = we && (is_refill || !csr_tlbidx[31]);
assign w_vppn  = csr_tlbehi[31:13];
assign w_ps    = csr_tlbidx[29:24];
assign w_asid  = csr_asid[9:0];
assign w_g     = csr_tlbelo0[6] & csr_tlbelo1[6];
assign w_ppn0  = csr_tlbelo0[27:8];
assign w_plv0  = csr_tlbelo0[3:2];
assign w_mat0  = csr_tlbelo0[5:4];
assign w_d0    = csr_tlbelo0[1];
assign w_v0    = csr_tlbelo0[0];
assign w_ppn1  = csr_tlbelo1[27:8];
assign w_plv1  = csr_tlbelo1[3:2];
assign w_mat1  = csr_tlbelo1[5:4];
assign w_d1    = csr_tlbelo1[1];
assign w_v1    = csr_tlbelo1[0];

endmodule
