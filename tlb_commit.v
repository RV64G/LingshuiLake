`include "mycpu.h"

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
