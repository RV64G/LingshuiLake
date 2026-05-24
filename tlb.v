`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/01/20 15:04:18
// Design Name: 
// Module Name: tlb
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module tlb #(
    parameter TLBNUM = 16
)
(
    input  wire         clk,
    //search port 0 (inst)
    input  wire[  18:0] s0_vppn         ,
    input  wire         s0_va_bit12     ,
    input  wire[   9:0] s0_asid         ,
    output wire         s0_found        ,
    output wire[  19:0] s0_ppn          ,
    output wire[   5:0] s0_ps           ,
    output wire[   1:0] s0_plv          ,
    output wire[   1:0] s0_mat          ,
    output wire         s0_d            ,
    output wire         s0_v            ,
    output wire[$clog2(TLBNUM) -1:0] s0_index,
    
    //search port 1 (data/INVTLB)
    input  wire[  18:0] s1_vppn         ,
    input  wire         s1_va_bit12     ,
    input  wire[   9:0] s1_asid         ,
    output wire         s1_found        ,
    output wire[  19:0] s1_ppn          ,
    output wire[   5:0] s1_ps           ,
    output wire[   1:0] s1_plv          ,
    output wire[   1:0] s1_mat          ,
    output wire         s1_d            ,
    output wire         s1_v            ,
    output wire[$clog2(TLBNUM) -1:0] s1_index,
    
    //invtlb
    input  wire         invtlb_valid    ,
    input  wire[   4:0] invtlb_op       ,
    
    //write port
    input  wire         we         ,
    input  wire         w_e        ,
    input  wire[  18:0] w_vppn     ,
    input  wire[   5:0] w_ps       ,
    input  wire[   9:0] w_asid     ,
    input  wire         w_g        ,
    input  wire[  19:0] w_ppn0     ,
    input  wire[   1:0] w_plv0     ,
    input  wire[   1:0] w_mat0     ,
    input  wire         w_d0       ,
    input  wire         w_v0       ,
    input  wire[  19:0] w_ppn1     ,
    input  wire[   1:0] w_plv1     ,
    input  wire[   1:0] w_mat1     ,
    input  wire         w_d1       ,
    input  wire         w_v1       ,
    input  wire[$clog2(TLBNUM) -1:0] w_index,
    
    //read port
    output wire         r_e        ,
    output wire[  18:0] r_vppn     ,
    output wire[   5:0] r_ps       ,
    output wire[   9:0] r_asid     ,
    output wire         r_g        ,
    output wire[  19:0] r_ppn0     ,
    output wire[   1:0] r_plv0     ,
    output wire[   1:0] r_mat0     ,
    output wire         r_d0       ,
    output wire         r_v0       ,
    output wire[  19:0] r_ppn1     ,
    output wire[   1:0] r_plv1     ,
    output wire[   1:0] r_mat1     ,
    output wire         r_d1       ,
    output wire         r_v1       ,
    input  wire[$clog2(TLBNUM) -1:0] r_index
    );
// table
reg [TLBNUM -1:0] tlb_e;
reg [TLBNUM -1:0] tlb_ps4MB; //1:4MB, 0:4KB
reg [       18:0] tlb_vppn [TLBNUM -1:0];
reg [        9:0] tlb_asid [TLBNUM -1:0];
reg               tlb_g    [TLBNUM -1:0];
reg [       19:0] tlb_ppn0 [TLBNUM -1:0];
reg [        1:0] tlb_plv0 [TLBNUM -1:0];
reg [        1:0] tlb_mat0 [TLBNUM -1:0];
reg               tlb_d0   [TLBNUM -1:0];
reg               tlb_v0   [TLBNUM -1:0];
reg [       19:0] tlb_ppn1 [TLBNUM -1:0];
reg [        1:0] tlb_plv1 [TLBNUM -1:0];
reg [        1:0] tlb_mat1 [TLBNUM -1:0];
reg               tlb_d1   [TLBNUM -1:0];
reg               tlb_v1   [TLBNUM -1:0];

// search0
wire [15:0] match0;

assign s0_found = |match0;

assign match0[ 0] = (s0_vppn[18:10] == tlb_vppn[ 0][18:10])
                && (tlb_ps4MB[ 0] || s0_vppn[9:0] == tlb_vppn[ 0][9:0])
                && ((s0_asid == tlb_asid[ 0]) || tlb_g[ 0]) && tlb_e[ 0];

assign match0[ 1] = (s0_vppn[18:10] == tlb_vppn[ 1][18:10])
                && (tlb_ps4MB[ 1] || s0_vppn[9:0] == tlb_vppn[ 1][9:0])
                && ((s0_asid == tlb_asid[ 1]) || tlb_g[ 1]) && tlb_e[ 1];

assign match0[ 2] = (s0_vppn[18:10] == tlb_vppn[ 2][18:10])
                && (tlb_ps4MB[ 2] || s0_vppn[9:0] == tlb_vppn[ 2][9:0])
                && ((s0_asid == tlb_asid[ 2]) || tlb_g[ 2]) && tlb_e[ 2];

assign match0[ 3] = (s0_vppn[18:10] == tlb_vppn[ 3][18:10])
                && (tlb_ps4MB[ 3] || s0_vppn[9:0] == tlb_vppn[ 3][9:0])
                && ((s0_asid == tlb_asid[ 3]) || tlb_g[ 3]) && tlb_e[ 3];

assign match0[ 4] = (s0_vppn[18:10] == tlb_vppn[ 4][18:10])
                && (tlb_ps4MB[ 4] || s0_vppn[9:0] == tlb_vppn[ 4][9:0])
                && ((s0_asid == tlb_asid[ 4]) || tlb_g[ 4]) && tlb_e[ 4];

assign match0[ 5] = (s0_vppn[18:10] == tlb_vppn[ 5][18:10])
                && (tlb_ps4MB[ 5] || s0_vppn[9:0] == tlb_vppn[ 5][9:0])
                && ((s0_asid == tlb_asid[ 5]) || tlb_g[ 5]) && tlb_e[ 5];

assign match0[ 6] = (s0_vppn[18:10] == tlb_vppn[ 6][18:10])
                && (tlb_ps4MB[ 6] || s0_vppn[9:0] == tlb_vppn[ 6][9:0])
                && ((s0_asid == tlb_asid[ 6]) || tlb_g[ 6]) && tlb_e[ 6];

assign match0[ 7] = (s0_vppn[18:10] == tlb_vppn[ 7][18:10])
                && (tlb_ps4MB[ 7] || s0_vppn[9:0] == tlb_vppn[ 7][9:0])
                && ((s0_asid == tlb_asid[ 7]) || tlb_g[ 7]) && tlb_e[ 7];

assign match0[ 8] = (s0_vppn[18:10] == tlb_vppn[ 8][18:10])
                && (tlb_ps4MB[ 8] || s0_vppn[9:0] == tlb_vppn[ 8][9:0])
                && ((s0_asid == tlb_asid[ 8]) || tlb_g[ 8]) && tlb_e[ 8];

assign match0[ 9] = (s0_vppn[18:10] == tlb_vppn[ 9][18:10])
                && (tlb_ps4MB[ 9] || s0_vppn[9:0] == tlb_vppn[ 9][9:0])
                && ((s0_asid == tlb_asid[ 9]) || tlb_g[ 9]) && tlb_e[ 9];

assign match0[10] = (s0_vppn[18:10] == tlb_vppn[10][18:10])
                && (tlb_ps4MB[10] || s0_vppn[9:0] == tlb_vppn[10][9:0])
                && ((s0_asid == tlb_asid[10]) || tlb_g[10]) && tlb_e[10];

assign match0[11] = (s0_vppn[18:10] == tlb_vppn[11][18:10])
                && (tlb_ps4MB[11] || s0_vppn[9:0] == tlb_vppn[11][9:0])
                && ((s0_asid == tlb_asid[11]) || tlb_g[11]) && tlb_e[11];

assign match0[12] = (s0_vppn[18:10] == tlb_vppn[12][18:10])
                && (tlb_ps4MB[12] || s0_vppn[9:0] == tlb_vppn[12][9:0])
                && ((s0_asid == tlb_asid[12]) || tlb_g[12]) && tlb_e[12];

assign match0[13] = (s0_vppn[18:10] == tlb_vppn[13][18:10])
                && (tlb_ps4MB[13] || s0_vppn[9:0] == tlb_vppn[13][9:0])
                && ((s0_asid == tlb_asid[13]) || tlb_g[13]) && tlb_e[13];

assign match0[14] = (s0_vppn[18:10] == tlb_vppn[14][18:10])
                && (tlb_ps4MB[14] || s0_vppn[9:0] == tlb_vppn[14][9:0])
                && ((s0_asid == tlb_asid[14]) || tlb_g[14]) && tlb_e[14];

assign match0[15] = (s0_vppn[18:10] == tlb_vppn[15][18:10])
                && (tlb_ps4MB[15] || s0_vppn[9:0] == tlb_vppn[15][9:0])
                && ((s0_asid == tlb_asid[15]) || tlb_g[15]) && tlb_e[15];

wire[  19:0] s0_ppn0;
wire[   5:0] s0_ps0 ;
wire[   1:0] s0_plv0;
wire[   1:0] s0_mat0;
wire         s0_d0  ;
wire         s0_v0  ;
assign s0_ppn0 = ({20{match0[ 0]}} & tlb_ppn0[ 0])
               | ({20{match0[ 1]}} & tlb_ppn0[ 1])
               | ({20{match0[ 2]}} & tlb_ppn0[ 2])
               | ({20{match0[ 3]}} & tlb_ppn0[ 3])
               | ({20{match0[ 4]}} & tlb_ppn0[ 4])
               | ({20{match0[ 5]}} & tlb_ppn0[ 5])
               | ({20{match0[ 6]}} & tlb_ppn0[ 6])
               | ({20{match0[ 7]}} & tlb_ppn0[ 7])
               | ({20{match0[ 8]}} & tlb_ppn0[ 8])
               | ({20{match0[ 9]}} & tlb_ppn0[ 9])
               | ({20{match0[10]}} & tlb_ppn0[10])
               | ({20{match0[11]}} & tlb_ppn0[11])
               | ({20{match0[12]}} & tlb_ppn0[12])
               | ({20{match0[13]}} & tlb_ppn0[13])
               | ({20{match0[14]}} & tlb_ppn0[14])
               | ({20{match0[15]}} & tlb_ppn0[15]);

assign s0_plv0 = ({2{match0[ 0]}} & tlb_plv0[ 0])
               | ({2{match0[ 1]}} & tlb_plv0[ 1])
               | ({2{match0[ 2]}} & tlb_plv0[ 2])
               | ({2{match0[ 3]}} & tlb_plv0[ 3])
               | ({2{match0[ 4]}} & tlb_plv0[ 4])
               | ({2{match0[ 5]}} & tlb_plv0[ 5])
               | ({2{match0[ 6]}} & tlb_plv0[ 6])
               | ({2{match0[ 7]}} & tlb_plv0[ 7])
               | ({2{match0[ 8]}} & tlb_plv0[ 8])
               | ({2{match0[ 9]}} & tlb_plv0[ 9])
               | ({2{match0[10]}} & tlb_plv0[10])
               | ({2{match0[11]}} & tlb_plv0[11])
               | ({2{match0[12]}} & tlb_plv0[12])
               | ({2{match0[13]}} & tlb_plv0[13])
               | ({2{match0[14]}} & tlb_plv0[14])
               | ({2{match0[15]}} & tlb_plv0[15]);

assign s0_mat0 = ({2{match0[ 0]}} & tlb_mat0[ 0])
               | ({2{match0[ 1]}} & tlb_mat0[ 1])
               | ({2{match0[ 2]}} & tlb_mat0[ 2])
               | ({2{match0[ 3]}} & tlb_mat0[ 3])
               | ({2{match0[ 4]}} & tlb_mat0[ 4])
               | ({2{match0[ 5]}} & tlb_mat0[ 5])
               | ({2{match0[ 6]}} & tlb_mat0[ 6])
               | ({2{match0[ 7]}} & tlb_mat0[ 7])
               | ({2{match0[ 8]}} & tlb_mat0[ 8])
               | ({2{match0[ 9]}} & tlb_mat0[ 9])
               | ({2{match0[10]}} & tlb_mat0[10])
               | ({2{match0[11]}} & tlb_mat0[11])
               | ({2{match0[12]}} & tlb_mat0[12])
               | ({2{match0[13]}} & tlb_mat0[13])
               | ({2{match0[14]}} & tlb_mat0[14])
               | ({2{match0[15]}} & tlb_mat0[15]);

assign s0_d0   = (match0[ 0] & tlb_d0[ 0])
               | (match0[ 1] & tlb_d0[ 1])
               | (match0[ 2] & tlb_d0[ 2])
               | (match0[ 3] & tlb_d0[ 3])
               | (match0[ 4] & tlb_d0[ 4])
               | (match0[ 5] & tlb_d0[ 5])
               | (match0[ 6] & tlb_d0[ 6])
               | (match0[ 7] & tlb_d0[ 7])
               | (match0[ 8] & tlb_d0[ 8])
               | (match0[ 9] & tlb_d0[ 9])
               | (match0[10] & tlb_d0[10])
               | (match0[11] & tlb_d0[11])
               | (match0[12] & tlb_d0[12])
               | (match0[13] & tlb_d0[13])
               | (match0[14] & tlb_d0[14])
               | (match0[15] & tlb_d0[15]);

assign s0_v0   = (match0[ 0] & tlb_v0[ 0])
               | (match0[ 1] & tlb_v0[ 1])
               | (match0[ 2] & tlb_v0[ 2])
               | (match0[ 3] & tlb_v0[ 3])
               | (match0[ 4] & tlb_v0[ 4])
               | (match0[ 5] & tlb_v0[ 5])
               | (match0[ 6] & tlb_v0[ 6])
               | (match0[ 7] & tlb_v0[ 7])
               | (match0[ 8] & tlb_v0[ 8])
               | (match0[ 9] & tlb_v0[ 9])
               | (match0[10] & tlb_v0[10])
               | (match0[11] & tlb_v0[11])
               | (match0[12] & tlb_v0[12])
               | (match0[13] & tlb_v0[13])
               | (match0[14] & tlb_v0[14])
               | (match0[15] & tlb_v0[15]);

wire[  19:0] s0_ppn1;
wire[   5:0] s0_ps1 ;
wire[   1:0] s0_plv1;
wire[   1:0] s0_mat1;
wire         s0_d1  ;
wire         s0_v1  ;
assign s0_ppn1 = ({20{match0[ 0]}} & tlb_ppn1[ 0])
               | ({20{match0[ 1]}} & tlb_ppn1[ 1])
               | ({20{match0[ 2]}} & tlb_ppn1[ 2])
               | ({20{match0[ 3]}} & tlb_ppn1[ 3])
               | ({20{match0[ 4]}} & tlb_ppn1[ 4])
               | ({20{match0[ 5]}} & tlb_ppn1[ 5])
               | ({20{match0[ 6]}} & tlb_ppn1[ 6])
               | ({20{match0[ 7]}} & tlb_ppn1[ 7])
               | ({20{match0[ 8]}} & tlb_ppn1[ 8])
               | ({20{match0[ 9]}} & tlb_ppn1[ 9])
               | ({20{match0[10]}} & tlb_ppn1[10])
               | ({20{match0[11]}} & tlb_ppn1[11])
               | ({20{match0[12]}} & tlb_ppn1[12])
               | ({20{match0[13]}} & tlb_ppn1[13])
               | ({20{match0[14]}} & tlb_ppn1[14])
               | ({20{match0[15]}} & tlb_ppn1[15]);

assign s0_plv1 = ({2{match0[ 0]}} & tlb_plv1[ 0])
               | ({2{match0[ 1]}} & tlb_plv1[ 1])
               | ({2{match0[ 2]}} & tlb_plv1[ 2])
               | ({2{match0[ 3]}} & tlb_plv1[ 3])
               | ({2{match0[ 4]}} & tlb_plv1[ 4])
               | ({2{match0[ 5]}} & tlb_plv1[ 5])
               | ({2{match0[ 6]}} & tlb_plv1[ 6])
               | ({2{match0[ 7]}} & tlb_plv1[ 7])
               | ({2{match0[ 8]}} & tlb_plv1[ 8])
               | ({2{match0[ 9]}} & tlb_plv1[ 9])
               | ({2{match0[10]}} & tlb_plv1[10])
               | ({2{match0[11]}} & tlb_plv1[11])
               | ({2{match0[12]}} & tlb_plv1[12])
               | ({2{match0[13]}} & tlb_plv1[13])
               | ({2{match0[14]}} & tlb_plv1[14])
               | ({2{match0[15]}} & tlb_plv1[15]);

assign s0_mat1 = ({2{match0[ 0]}} & tlb_mat1[ 0])
               | ({2{match0[ 1]}} & tlb_mat1[ 1])
               | ({2{match0[ 2]}} & tlb_mat1[ 2])
               | ({2{match0[ 3]}} & tlb_mat1[ 3])
               | ({2{match0[ 4]}} & tlb_mat1[ 4])
               | ({2{match0[ 5]}} & tlb_mat1[ 5])
               | ({2{match0[ 6]}} & tlb_mat1[ 6])
               | ({2{match0[ 7]}} & tlb_mat1[ 7])
               | ({2{match0[ 8]}} & tlb_mat1[ 8])
               | ({2{match0[ 9]}} & tlb_mat1[ 9])
               | ({2{match0[10]}} & tlb_mat1[10])
               | ({2{match0[11]}} & tlb_mat1[11])
               | ({2{match0[12]}} & tlb_mat1[12])
               | ({2{match0[13]}} & tlb_mat1[13])
               | ({2{match0[14]}} & tlb_mat1[14])
               | ({2{match0[15]}} & tlb_mat1[15]);

assign s0_d1   = (match0[ 0] & tlb_d1[ 0])
               | (match0[ 1] & tlb_d1[ 1])
               | (match0[ 2] & tlb_d1[ 2])
               | (match0[ 3] & tlb_d1[ 3])
               | (match0[ 4] & tlb_d1[ 4])
               | (match0[ 5] & tlb_d1[ 5])
               | (match0[ 6] & tlb_d1[ 6])
               | (match0[ 7] & tlb_d1[ 7])
               | (match0[ 8] & tlb_d1[ 8])
               | (match0[ 9] & tlb_d1[ 9])
               | (match0[10] & tlb_d1[10])
               | (match0[11] & tlb_d1[11])
               | (match0[12] & tlb_d1[12])
               | (match0[13] & tlb_d1[13])
               | (match0[14] & tlb_d1[14])
               | (match0[15] & tlb_d1[15]);

assign s0_v1   = (match0[ 0] & tlb_v1[ 0])
               | (match0[ 1] & tlb_v1[ 1])
               | (match0[ 2] & tlb_v1[ 2])
               | (match0[ 3] & tlb_v1[ 3])
               | (match0[ 4] & tlb_v1[ 4])
               | (match0[ 5] & tlb_v1[ 5])
               | (match0[ 6] & tlb_v1[ 6])
               | (match0[ 7] & tlb_v1[ 7])
               | (match0[ 8] & tlb_v1[ 8])
               | (match0[ 9] & tlb_v1[ 9])
               | (match0[10] & tlb_v1[10])
               | (match0[11] & tlb_v1[11])
               | (match0[12] & tlb_v1[12])
               | (match0[13] & tlb_v1[13])
               | (match0[14] & tlb_v1[14])
               | (match0[15] & tlb_v1[15]);

assign s0_ps  =  ({6{match0[ 0]}} & (tlb_ps4MB[ 0] ? 6'h16 : 6'h0c))
               | ({6{match0[ 1]}} & (tlb_ps4MB[ 1] ? 6'h16 : 6'h0c))
               | ({6{match0[ 2]}} & (tlb_ps4MB[ 2] ? 6'h16 : 6'h0c))
               | ({6{match0[ 3]}} & (tlb_ps4MB[ 3] ? 6'h16 : 6'h0c))
               | ({6{match0[ 4]}} & (tlb_ps4MB[ 4] ? 6'h16 : 6'h0c))
               | ({6{match0[ 5]}} & (tlb_ps4MB[ 5] ? 6'h16 : 6'h0c))
               | ({6{match0[ 6]}} & (tlb_ps4MB[ 6] ? 6'h16 : 6'h0c))
               | ({6{match0[ 7]}} & (tlb_ps4MB[ 7] ? 6'h16 : 6'h0c))
               | ({6{match0[ 8]}} & (tlb_ps4MB[ 8] ? 6'h16 : 6'h0c))
               | ({6{match0[ 9]}} & (tlb_ps4MB[ 9] ? 6'h16 : 6'h0c))
               | ({6{match0[10]}} & (tlb_ps4MB[10] ? 6'h16 : 6'h0c))
               | ({6{match0[11]}} & (tlb_ps4MB[11] ? 6'h16 : 6'h0c))
               | ({6{match0[12]}} & (tlb_ps4MB[12] ? 6'h16 : 6'h0c))
               | ({6{match0[13]}} & (tlb_ps4MB[13] ? 6'h16 : 6'h0c))
               | ({6{match0[14]}} & (tlb_ps4MB[14] ? 6'h16 : 6'h0c))
               | ({6{match0[15]}} & (tlb_ps4MB[15] ? 6'h16 : 6'h0c));

assign s0_ppn = s0_va_bit12 ? s0_ppn1 : s0_ppn0;
assign s0_plv = s0_va_bit12 ? s0_plv1 : s0_plv0;
assign s0_mat = s0_va_bit12 ? s0_mat1 : s0_mat0;
assign s0_d   = s0_va_bit12 ? s0_d1   : s0_d0  ;
assign s0_v   = s0_va_bit12 ? s0_v1   : s0_v0  ;
assign s0_index = ({4{match0[ 0]}} & 4'b0000)
                | ({4{match0[ 1]}} & 4'b0001)
                | ({4{match0[ 2]}} & 4'b0010)
                | ({4{match0[ 3]}} & 4'b0011)
                | ({4{match0[ 4]}} & 4'b0100)
                | ({4{match0[ 5]}} & 4'b0101)
                | ({4{match0[ 6]}} & 4'b0110)
                | ({4{match0[ 7]}} & 4'b0111)
                | ({4{match0[ 8]}} & 4'b1000)
                | ({4{match0[ 9]}} & 4'b1001)
                | ({4{match0[10]}} & 4'b1010)
                | ({4{match0[11]}} & 4'b1011)
                | ({4{match0[12]}} & 4'b1100)
                | ({4{match0[13]}} & 4'b1101)
                | ({4{match0[14]}} & 4'b1110)
                | ({4{match0[15]}} & 4'b1111);

// search1
wire [15:0] match1;

assign s1_found = |match1;

assign match1[ 0] = (s1_vppn[18:10] == tlb_vppn[ 0][18:10])
                && (tlb_ps4MB[ 0] || s1_vppn[9:0] == tlb_vppn[ 0][9:0])
                && ((s1_asid == tlb_asid[ 0]) || tlb_g[ 0]) && tlb_e[ 0];

assign match1[ 1] = (s1_vppn[18:10] == tlb_vppn[ 1][18:10])
                && (tlb_ps4MB[ 1] || s1_vppn[9:0] == tlb_vppn[ 1][9:0])
                && ((s1_asid == tlb_asid[ 1]) || tlb_g[ 1]) && tlb_e[ 1];

assign match1[ 2] = (s1_vppn[18:10] == tlb_vppn[ 2][18:10])
                && (tlb_ps4MB[ 2] || s1_vppn[9:0] == tlb_vppn[ 2][9:0])
                && ((s1_asid == tlb_asid[ 2]) || tlb_g[ 2]) && tlb_e[ 2];

assign match1[ 3] = (s1_vppn[18:10] == tlb_vppn[ 3][18:10])
                && (tlb_ps4MB[ 3] || s1_vppn[9:0] == tlb_vppn[ 3][9:0])
                && ((s1_asid == tlb_asid[ 3]) || tlb_g[ 3]) && tlb_e[ 3];

assign match1[ 4] = (s1_vppn[18:10] == tlb_vppn[ 4][18:10])
                && (tlb_ps4MB[ 4] || s1_vppn[9:0] == tlb_vppn[ 4][9:0])
                && ((s1_asid == tlb_asid[ 4]) || tlb_g[ 4]) && tlb_e[ 4];

assign match1[ 5] = (s1_vppn[18:10] == tlb_vppn[ 5][18:10])
                && (tlb_ps4MB[ 5] || s1_vppn[9:0] == tlb_vppn[ 5][9:0])
                && ((s1_asid == tlb_asid[ 5]) || tlb_g[ 5]) && tlb_e[ 5];

assign match1[ 6] = (s1_vppn[18:10] == tlb_vppn[ 6][18:10])
                && (tlb_ps4MB[ 6] || s1_vppn[9:0] == tlb_vppn[ 6][9:0])
                && ((s1_asid == tlb_asid[ 6]) || tlb_g[ 6]) && tlb_e[ 6];

assign match1[ 7] = (s1_vppn[18:10] == tlb_vppn[ 7][18:10])
                && (tlb_ps4MB[ 7] || s1_vppn[9:0] == tlb_vppn[ 7][9:0])
                && ((s1_asid == tlb_asid[ 7]) || tlb_g[ 7]) && tlb_e[ 7];

assign match1[ 8] = (s1_vppn[18:10] == tlb_vppn[ 8][18:10])
                && (tlb_ps4MB[ 8] || s1_vppn[9:0] == tlb_vppn[ 8][9:0])
                && ((s1_asid == tlb_asid[ 8]) || tlb_g[ 8]) && tlb_e[ 8];

assign match1[ 9] = (s1_vppn[18:10] == tlb_vppn[ 9][18:10])
                && (tlb_ps4MB[ 9] || s1_vppn[9:0] == tlb_vppn[ 9][9:0])
                && ((s1_asid == tlb_asid[ 9]) || tlb_g[ 9]) && tlb_e[ 9];

assign match1[10] = (s1_vppn[18:10] == tlb_vppn[10][18:10])
                && (tlb_ps4MB[10] || s1_vppn[9:0] == tlb_vppn[10][9:0])
                && ((s1_asid == tlb_asid[10]) || tlb_g[10]) && tlb_e[10];

assign match1[11] = (s1_vppn[18:10] == tlb_vppn[11][18:10])
                && (tlb_ps4MB[11] || s1_vppn[9:0] == tlb_vppn[11][9:0])
                && ((s1_asid == tlb_asid[11]) || tlb_g[11]) && tlb_e[11];

assign match1[12] = (s1_vppn[18:10] == tlb_vppn[12][18:10])
                && (tlb_ps4MB[12] || s1_vppn[9:0] == tlb_vppn[12][9:0])
                && ((s1_asid == tlb_asid[12]) || tlb_g[12]) && tlb_e[12];

assign match1[13] = (s1_vppn[18:10] == tlb_vppn[13][18:10])
                && (tlb_ps4MB[13] || s1_vppn[9:0] == tlb_vppn[13][9:0])
                && ((s1_asid == tlb_asid[13]) || tlb_g[13]) && tlb_e[13];

assign match1[14] = (s1_vppn[18:10] == tlb_vppn[14][18:10])
                && (tlb_ps4MB[14] || s1_vppn[9:0] == tlb_vppn[14][9:0])
                && ((s1_asid == tlb_asid[14]) || tlb_g[14]) && tlb_e[14];

assign match1[15] = (s1_vppn[18:10] == tlb_vppn[15][18:10])
                && (tlb_ps4MB[15] || s1_vppn[9:0] == tlb_vppn[15][9:0])
                && ((s1_asid == tlb_asid[15]) || tlb_g[15]) && tlb_e[15];

//getout1
wire[  19:0] s1_ppn0;
wire[   5:0] s1_ps0 ;
wire[   1:0] s1_plv0;
wire[   1:0] s1_mat0;
wire         s1_d0  ;
wire         s1_v0  ;
assign s1_ppn0 = ({20{match1[ 0]}} & tlb_ppn0[ 0])
               | ({20{match1[ 1]}} & tlb_ppn0[ 1])
               | ({20{match1[ 2]}} & tlb_ppn0[ 2])
               | ({20{match1[ 3]}} & tlb_ppn0[ 3])
               | ({20{match1[ 4]}} & tlb_ppn0[ 4])
               | ({20{match1[ 5]}} & tlb_ppn0[ 5])
               | ({20{match1[ 6]}} & tlb_ppn0[ 6])
               | ({20{match1[ 7]}} & tlb_ppn0[ 7])
               | ({20{match1[ 8]}} & tlb_ppn0[ 8])
               | ({20{match1[ 9]}} & tlb_ppn0[ 9])
               | ({20{match1[10]}} & tlb_ppn0[10])
               | ({20{match1[11]}} & tlb_ppn0[11])
               | ({20{match1[12]}} & tlb_ppn0[12])
               | ({20{match1[13]}} & tlb_ppn0[13])
               | ({20{match1[14]}} & tlb_ppn0[14])
               | ({20{match1[15]}} & tlb_ppn0[15]);

assign s1_plv0 = ({2{match1[ 0]}} & tlb_plv0[ 0])
               | ({2{match1[ 1]}} & tlb_plv0[ 1])
               | ({2{match1[ 2]}} & tlb_plv0[ 2])
               | ({2{match1[ 3]}} & tlb_plv0[ 3])
               | ({2{match1[ 4]}} & tlb_plv0[ 4])
               | ({2{match1[ 5]}} & tlb_plv0[ 5])
               | ({2{match1[ 6]}} & tlb_plv0[ 6])
               | ({2{match1[ 7]}} & tlb_plv0[ 7])
               | ({2{match1[ 8]}} & tlb_plv0[ 8])
               | ({2{match1[ 9]}} & tlb_plv0[ 9])
               | ({2{match1[10]}} & tlb_plv0[10])
               | ({2{match1[11]}} & tlb_plv0[11])
               | ({2{match1[12]}} & tlb_plv0[12])
               | ({2{match1[13]}} & tlb_plv0[13])
               | ({2{match1[14]}} & tlb_plv0[14])
               | ({2{match1[15]}} & tlb_plv0[15]);

assign s1_mat0 = ({2{match1[ 0]}} & tlb_mat0[ 0])
               | ({2{match1[ 1]}} & tlb_mat0[ 1])
               | ({2{match1[ 2]}} & tlb_mat0[ 2])
               | ({2{match1[ 3]}} & tlb_mat0[ 3])
               | ({2{match1[ 4]}} & tlb_mat0[ 4])
               | ({2{match1[ 5]}} & tlb_mat0[ 5])
               | ({2{match1[ 6]}} & tlb_mat0[ 6])
               | ({2{match1[ 7]}} & tlb_mat0[ 7])
               | ({2{match1[ 8]}} & tlb_mat0[ 8])
               | ({2{match1[ 9]}} & tlb_mat0[ 9])
               | ({2{match1[10]}} & tlb_mat0[10])
               | ({2{match1[11]}} & tlb_mat0[11])
               | ({2{match1[12]}} & tlb_mat0[12])
               | ({2{match1[13]}} & tlb_mat0[13])
               | ({2{match1[14]}} & tlb_mat0[14])
               | ({2{match1[15]}} & tlb_mat0[15]);

assign s1_d0   = (match1[ 0] & tlb_d0[ 0])
               | (match1[ 1] & tlb_d0[ 1])
               | (match1[ 2] & tlb_d0[ 2])
               | (match1[ 3] & tlb_d0[ 3])
               | (match1[ 4] & tlb_d0[ 4])
               | (match1[ 5] & tlb_d0[ 5])
               | (match1[ 6] & tlb_d0[ 6])
               | (match1[ 7] & tlb_d0[ 7])
               | (match1[ 8] & tlb_d0[ 8])
               | (match1[ 9] & tlb_d0[ 9])
               | (match1[10] & tlb_d0[10])
               | (match1[11] & tlb_d0[11])
               | (match1[12] & tlb_d0[12])
               | (match1[13] & tlb_d0[13])
               | (match1[14] & tlb_d0[14])
               | (match1[15] & tlb_d0[15]);

assign s1_v0   = (match1[ 0] & tlb_v0[ 0])
               | (match1[ 1] & tlb_v0[ 1])
               | (match1[ 2] & tlb_v0[ 2])
               | (match1[ 3] & tlb_v0[ 3])
               | (match1[ 4] & tlb_v0[ 4])
               | (match1[ 5] & tlb_v0[ 5])
               | (match1[ 6] & tlb_v0[ 6])
               | (match1[ 7] & tlb_v0[ 7])
               | (match1[ 8] & tlb_v0[ 8])
               | (match1[ 9] & tlb_v0[ 9])
               | (match1[10] & tlb_v0[10])
               | (match1[11] & tlb_v0[11])
               | (match1[12] & tlb_v0[12])
               | (match1[13] & tlb_v0[13])
               | (match1[14] & tlb_v0[14])
               | (match1[15] & tlb_v0[15]);

wire[  19:0] s1_ppn1;
wire[   5:0] s1_ps1 ;
wire[   1:0] s1_plv1;
wire[   1:0] s1_mat1;
wire         s1_d1  ;
wire         s1_v1  ;
assign s1_ppn1 = ({20{match1[ 0]}} & tlb_ppn1[ 0])
               | ({20{match1[ 1]}} & tlb_ppn1[ 1])
               | ({20{match1[ 2]}} & tlb_ppn1[ 2])
               | ({20{match1[ 3]}} & tlb_ppn1[ 3])
               | ({20{match1[ 4]}} & tlb_ppn1[ 4])
               | ({20{match1[ 5]}} & tlb_ppn1[ 5])
               | ({20{match1[ 6]}} & tlb_ppn1[ 6])
               | ({20{match1[ 7]}} & tlb_ppn1[ 7])
               | ({20{match1[ 8]}} & tlb_ppn1[ 8])
               | ({20{match1[ 9]}} & tlb_ppn1[ 9])
               | ({20{match1[10]}} & tlb_ppn1[10])
               | ({20{match1[11]}} & tlb_ppn1[11])
               | ({20{match1[12]}} & tlb_ppn1[12])
               | ({20{match1[13]}} & tlb_ppn1[13])
               | ({20{match1[14]}} & tlb_ppn1[14])
               | ({20{match1[15]}} & tlb_ppn1[15]);

assign s1_plv1 = ({2{match1[ 0]}} & tlb_plv1[ 0])
               | ({2{match1[ 1]}} & tlb_plv1[ 1])
               | ({2{match1[ 2]}} & tlb_plv1[ 2])
               | ({2{match1[ 3]}} & tlb_plv1[ 3])
               | ({2{match1[ 4]}} & tlb_plv1[ 4])
               | ({2{match1[ 5]}} & tlb_plv1[ 5])
               | ({2{match1[ 6]}} & tlb_plv1[ 6])
               | ({2{match1[ 7]}} & tlb_plv1[ 7])
               | ({2{match1[ 8]}} & tlb_plv1[ 8])
               | ({2{match1[ 9]}} & tlb_plv1[ 9])
               | ({2{match1[10]}} & tlb_plv1[10])
               | ({2{match1[11]}} & tlb_plv1[11])
               | ({2{match1[12]}} & tlb_plv1[12])
               | ({2{match1[13]}} & tlb_plv1[13])
               | ({2{match1[14]}} & tlb_plv1[14])
               | ({2{match1[15]}} & tlb_plv1[15]);

assign s1_mat1 = ({2{match1[ 0]}} & tlb_mat1[ 0])
               | ({2{match1[ 1]}} & tlb_mat1[ 1])
               | ({2{match1[ 2]}} & tlb_mat1[ 2])
               | ({2{match1[ 3]}} & tlb_mat1[ 3])
               | ({2{match1[ 4]}} & tlb_mat1[ 4])
               | ({2{match1[ 5]}} & tlb_mat1[ 5])
               | ({2{match1[ 6]}} & tlb_mat1[ 6])
               | ({2{match1[ 7]}} & tlb_mat1[ 7])
               | ({2{match1[ 8]}} & tlb_mat1[ 8])
               | ({2{match1[ 9]}} & tlb_mat1[ 9])
               | ({2{match1[10]}} & tlb_mat1[10])
               | ({2{match1[11]}} & tlb_mat1[11])
               | ({2{match1[12]}} & tlb_mat1[12])
               | ({2{match1[13]}} & tlb_mat1[13])
               | ({2{match1[14]}} & tlb_mat1[14])
               | ({2{match1[15]}} & tlb_mat1[15]);

assign s1_d1   = (match1[ 0] & tlb_d1[ 0])
               | (match1[ 1] & tlb_d1[ 1])
               | (match1[ 2] & tlb_d1[ 2])
               | (match1[ 3] & tlb_d1[ 3])
               | (match1[ 4] & tlb_d1[ 4])
               | (match1[ 5] & tlb_d1[ 5])
               | (match1[ 6] & tlb_d1[ 6])
               | (match1[ 7] & tlb_d1[ 7])
               | (match1[ 8] & tlb_d1[ 8])
               | (match1[ 9] & tlb_d1[ 9])
               | (match1[10] & tlb_d1[10])
               | (match1[11] & tlb_d1[11])
               | (match1[12] & tlb_d1[12])
               | (match1[13] & tlb_d1[13])
               | (match1[14] & tlb_d1[14])
               | (match1[15] & tlb_d1[15]);

assign s1_v1   = (match1[ 0] & tlb_v1[ 0])
               | (match1[ 1] & tlb_v1[ 1])
               | (match1[ 2] & tlb_v1[ 2])
               | (match1[ 3] & tlb_v1[ 3])
               | (match1[ 4] & tlb_v1[ 4])
               | (match1[ 5] & tlb_v1[ 5])
               | (match1[ 6] & tlb_v1[ 6])
               | (match1[ 7] & tlb_v1[ 7])
               | (match1[ 8] & tlb_v1[ 8])
               | (match1[ 9] & tlb_v1[ 9])
               | (match1[10] & tlb_v1[10])
               | (match1[11] & tlb_v1[11])
               | (match1[12] & tlb_v1[12])
               | (match1[13] & tlb_v1[13])
               | (match1[14] & tlb_v1[14])
               | (match1[15] & tlb_v1[15]);

assign s1_ps  =  ({6{match1[ 0]}} & (tlb_ps4MB[ 0] ? 6'h16 : 6'h0c))
               | ({6{match1[ 1]}} & (tlb_ps4MB[ 1] ? 6'h16 : 6'h0c))
               | ({6{match1[ 2]}} & (tlb_ps4MB[ 2] ? 6'h16 : 6'h0c))
               | ({6{match1[ 3]}} & (tlb_ps4MB[ 3] ? 6'h16 : 6'h0c))
               | ({6{match1[ 4]}} & (tlb_ps4MB[ 4] ? 6'h16 : 6'h0c))
               | ({6{match1[ 5]}} & (tlb_ps4MB[ 5] ? 6'h16 : 6'h0c))
               | ({6{match1[ 6]}} & (tlb_ps4MB[ 6] ? 6'h16 : 6'h0c))
               | ({6{match1[ 7]}} & (tlb_ps4MB[ 7] ? 6'h16 : 6'h0c))
               | ({6{match1[ 8]}} & (tlb_ps4MB[ 8] ? 6'h16 : 6'h0c))
               | ({6{match1[ 9]}} & (tlb_ps4MB[ 9] ? 6'h16 : 6'h0c))
               | ({6{match1[10]}} & (tlb_ps4MB[10] ? 6'h16 : 6'h0c))
               | ({6{match1[11]}} & (tlb_ps4MB[11] ? 6'h16 : 6'h0c))
               | ({6{match1[12]}} & (tlb_ps4MB[12] ? 6'h16 : 6'h0c))
               | ({6{match1[13]}} & (tlb_ps4MB[13] ? 6'h16 : 6'h0c))
               | ({6{match1[14]}} & (tlb_ps4MB[14] ? 6'h16 : 6'h0c))
               | ({6{match1[15]}} & (tlb_ps4MB[15] ? 6'h16 : 6'h0c));

assign s1_ppn = s1_va_bit12 ? s1_ppn1 : s1_ppn0;
assign s1_plv = s1_va_bit12 ? s1_plv1 : s1_plv0;
assign s1_mat = s1_va_bit12 ? s1_mat1 : s1_mat0;
assign s1_d   = s1_va_bit12 ? s1_d1   : s1_d0  ;
assign s1_v   = s1_va_bit12 ? s1_v1   : s1_v0  ;
assign s1_index = ({4{match1[ 0]}} & 4'b0000)
                | ({4{match1[ 1]}} & 4'b0001)
                | ({4{match1[ 2]}} & 4'b0010)
                | ({4{match1[ 3]}} & 4'b0011)
                | ({4{match1[ 4]}} & 4'b0100)
                | ({4{match1[ 5]}} & 4'b0101)
                | ({4{match1[ 6]}} & 4'b0110)
                | ({4{match1[ 7]}} & 4'b0111)
                | ({4{match1[ 8]}} & 4'b1000)
                | ({4{match1[ 9]}} & 4'b1001)
                | ({4{match1[10]}} & 4'b1010)
                | ({4{match1[11]}} & 4'b1011)
                | ({4{match1[12]}} & 4'b1100)
                | ({4{match1[13]}} & 4'b1101)
                | ({4{match1[14]}} & 4'b1110)
                | ({4{match1[15]}} & 4'b1111);

//INVTLB
wire [15:0] match_inv;
wire [15:0] inv_cond1;
wire [15:0] inv_cond2;
wire [15:0] inv_cond3;
wire [15:0] inv_cond4;

assign inv_cond1[ 0] = (tlb_g[ 0] == 1'b0);
assign inv_cond1[ 1] = (tlb_g[ 1] == 1'b0);
assign inv_cond1[ 2] = (tlb_g[ 2] == 1'b0);
assign inv_cond1[ 3] = (tlb_g[ 3] == 1'b0);
assign inv_cond1[ 4] = (tlb_g[ 4] == 1'b0);
assign inv_cond1[ 5] = (tlb_g[ 5] == 1'b0);
assign inv_cond1[ 6] = (tlb_g[ 6] == 1'b0);
assign inv_cond1[ 7] = (tlb_g[ 7] == 1'b0);
assign inv_cond1[ 8] = (tlb_g[ 8] == 1'b0);
assign inv_cond1[ 9] = (tlb_g[ 9] == 1'b0);
assign inv_cond1[10] = (tlb_g[10] == 1'b0);
assign inv_cond1[11] = (tlb_g[11] == 1'b0);
assign inv_cond1[12] = (tlb_g[12] == 1'b0);
assign inv_cond1[13] = (tlb_g[13] == 1'b0);
assign inv_cond1[14] = (tlb_g[14] == 1'b0);
assign inv_cond1[15] = (tlb_g[15] == 1'b0);

assign inv_cond2[ 0] = (tlb_g[ 0] == 1'b1);
assign inv_cond2[ 1] = (tlb_g[ 1] == 1'b1);
assign inv_cond2[ 2] = (tlb_g[ 2] == 1'b1);
assign inv_cond2[ 3] = (tlb_g[ 3] == 1'b1);
assign inv_cond2[ 4] = (tlb_g[ 4] == 1'b1);
assign inv_cond2[ 5] = (tlb_g[ 5] == 1'b1);
assign inv_cond2[ 6] = (tlb_g[ 6] == 1'b1);
assign inv_cond2[ 7] = (tlb_g[ 7] == 1'b1);
assign inv_cond2[ 8] = (tlb_g[ 8] == 1'b1);
assign inv_cond2[ 9] = (tlb_g[ 9] == 1'b1);
assign inv_cond2[10] = (tlb_g[10] == 1'b1);
assign inv_cond2[11] = (tlb_g[11] == 1'b1);
assign inv_cond2[12] = (tlb_g[12] == 1'b1);
assign inv_cond2[13] = (tlb_g[13] == 1'b1);
assign inv_cond2[14] = (tlb_g[14] == 1'b1);
assign inv_cond2[15] = (tlb_g[15] == 1'b1);

assign inv_cond3[ 0] = (s1_asid == tlb_asid[ 0]);
assign inv_cond3[ 1] = (s1_asid == tlb_asid[ 1]);
assign inv_cond3[ 2] = (s1_asid == tlb_asid[ 2]);
assign inv_cond3[ 3] = (s1_asid == tlb_asid[ 3]);
assign inv_cond3[ 4] = (s1_asid == tlb_asid[ 4]);
assign inv_cond3[ 5] = (s1_asid == tlb_asid[ 5]);
assign inv_cond3[ 6] = (s1_asid == tlb_asid[ 6]);
assign inv_cond3[ 7] = (s1_asid == tlb_asid[ 7]);
assign inv_cond3[ 8] = (s1_asid == tlb_asid[ 8]);
assign inv_cond3[ 9] = (s1_asid == tlb_asid[ 9]);
assign inv_cond3[10] = (s1_asid == tlb_asid[10]);
assign inv_cond3[11] = (s1_asid == tlb_asid[11]);
assign inv_cond3[12] = (s1_asid == tlb_asid[12]);
assign inv_cond3[13] = (s1_asid == tlb_asid[13]);
assign inv_cond3[14] = (s1_asid == tlb_asid[14]);
assign inv_cond3[15] = (s1_asid == tlb_asid[15]);

assign inv_cond4[ 0] = (s1_vppn[18:10] == tlb_vppn[ 0][18:10])
                    && (tlb_ps4MB[ 0] || s1_vppn[9:0] == tlb_vppn[ 0][9:0]);
assign inv_cond4[ 1] = (s1_vppn[18:10] == tlb_vppn[ 1][18:10])
                    && (tlb_ps4MB[ 1] || s1_vppn[9:0] == tlb_vppn[ 1][9:0]);
assign inv_cond4[ 2] = (s1_vppn[18:10] == tlb_vppn[ 2][18:10])
                    && (tlb_ps4MB[ 2] || s1_vppn[9:0] == tlb_vppn[ 2][9:0]);
assign inv_cond4[ 3] = (s1_vppn[18:10] == tlb_vppn[ 3][18:10])
                    && (tlb_ps4MB[ 3] || s1_vppn[9:0] == tlb_vppn[ 3][9:0]);
assign inv_cond4[ 4] = (s1_vppn[18:10] == tlb_vppn[ 4][18:10])
                    && (tlb_ps4MB[ 4] || s1_vppn[9:0] == tlb_vppn[ 4][9:0]);
assign inv_cond4[ 5] = (s1_vppn[18:10] == tlb_vppn[ 5][18:10])
                    && (tlb_ps4MB[ 5] || s1_vppn[9:0] == tlb_vppn[ 5][9:0]);
assign inv_cond4[ 6] = (s1_vppn[18:10] == tlb_vppn[ 6][18:10])
                    && (tlb_ps4MB[ 6] || s1_vppn[9:0] == tlb_vppn[ 6][9:0]);
assign inv_cond4[ 7] = (s1_vppn[18:10] == tlb_vppn[ 7][18:10])
                    && (tlb_ps4MB[ 7] || s1_vppn[9:0] == tlb_vppn[ 7][9:0]);
assign inv_cond4[ 8] = (s1_vppn[18:10] == tlb_vppn[ 8][18:10])
                    && (tlb_ps4MB[ 8] || s1_vppn[9:0] == tlb_vppn[ 8][9:0]);
assign inv_cond4[ 9] = (s1_vppn[18:10] == tlb_vppn[ 9][18:10])
                    && (tlb_ps4MB[ 9] || s1_vppn[9:0] == tlb_vppn[ 9][9:0]);
assign inv_cond4[10] = (s1_vppn[18:10] == tlb_vppn[10][18:10])
                    && (tlb_ps4MB[10] || s1_vppn[9:0] == tlb_vppn[10][9:0]);
assign inv_cond4[11] = (s1_vppn[18:10] == tlb_vppn[11][18:10])
                    && (tlb_ps4MB[11] || s1_vppn[9:0] == tlb_vppn[11][9:0]);
assign inv_cond4[12] = (s1_vppn[18:10] == tlb_vppn[12][18:10])
                    && (tlb_ps4MB[12] || s1_vppn[9:0] == tlb_vppn[12][9:0]);
assign inv_cond4[13] = (s1_vppn[18:10] == tlb_vppn[13][18:10])
                    && (tlb_ps4MB[13] || s1_vppn[9:0] == tlb_vppn[13][9:0]);
assign inv_cond4[14] = (s1_vppn[18:10] == tlb_vppn[14][18:10])
                    && (tlb_ps4MB[14] || s1_vppn[9:0] == tlb_vppn[14][9:0]);
assign inv_cond4[15] = (s1_vppn[18:10] == tlb_vppn[15][18:10])
                    && (tlb_ps4MB[15] || s1_vppn[9:0] == tlb_vppn[15][9:0]);

assign match_inv[ 0] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 0])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 0])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 0] & inv_cond3[ 0])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 0] & inv_cond3[ 0] && inv_cond4[ 0])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 0] | inv_cond3[ 0] && inv_cond4[ 0]);
assign match_inv[ 1] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 1])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 1])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 1] & inv_cond3[ 1])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 1] & inv_cond3[ 1] && inv_cond4[ 1])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 1] | inv_cond3[ 1] && inv_cond4[ 1]);
assign match_inv[ 2] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 2])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 2])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 2] & inv_cond3[ 2])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 2] & inv_cond3[ 2] && inv_cond4[ 2])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 2] | inv_cond3[ 2] && inv_cond4[ 2]);
assign match_inv[ 3] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 3])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 3])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 3] & inv_cond3[ 3])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 3] & inv_cond3[ 3] && inv_cond4[ 3])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 3] | inv_cond3[ 3] && inv_cond4[ 3]);
assign match_inv[ 4] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 4])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 4])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 4] & inv_cond3[ 4])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 4] & inv_cond3[ 4] && inv_cond4[ 4])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 4] | inv_cond3[ 4] && inv_cond4[ 4]);
assign match_inv[ 5] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 5])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 5])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 5] & inv_cond3[ 5])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 5] & inv_cond3[ 5] && inv_cond4[ 5])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 5] | inv_cond3[ 5] && inv_cond4[ 5]);
assign match_inv[ 6] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 6])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 6])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 6] & inv_cond3[ 6])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 6] & inv_cond3[ 6] && inv_cond4[ 6])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 6] | inv_cond3[ 6] && inv_cond4[ 6]);
assign match_inv[ 7] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 7])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 7])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 7] & inv_cond3[ 7])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 7] & inv_cond3[ 7] && inv_cond4[ 7])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 7] | inv_cond3[ 7] && inv_cond4[ 7]);
assign match_inv[ 8] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 8])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 8])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 8] & inv_cond3[ 8])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 8] & inv_cond3[ 8] && inv_cond4[ 8])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 8] | inv_cond3[ 8] && inv_cond4[ 8]);
assign match_inv[ 9] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[ 9])
                    || ((invtlb_op == 5'h3) && inv_cond1[ 9])
                    || ((invtlb_op == 5'h4) && inv_cond1[ 9] & inv_cond3[ 9])
                    || ((invtlb_op == 5'h5) && inv_cond1[ 9] & inv_cond3[ 9] && inv_cond4[ 9])
                    || ((invtlb_op == 5'h6) && inv_cond2[ 9] | inv_cond3[ 9] && inv_cond4[ 9]);
assign match_inv[10] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[10])
                    || ((invtlb_op == 5'h3) && inv_cond1[10])
                    || ((invtlb_op == 5'h4) && inv_cond1[10] & inv_cond3[10])
                    || ((invtlb_op == 5'h5) && inv_cond1[10] & inv_cond3[10] && inv_cond4[10])
                    || ((invtlb_op == 5'h6) && inv_cond2[10] | inv_cond3[10] && inv_cond4[10]);
assign match_inv[11] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[11])
                    || ((invtlb_op == 5'h3) && inv_cond1[11])
                    || ((invtlb_op == 5'h4) && inv_cond1[11] & inv_cond3[11])
                    || ((invtlb_op == 5'h5) && inv_cond1[11] & inv_cond3[11] && inv_cond4[11])
                    || ((invtlb_op == 5'h6) && inv_cond2[11] | inv_cond3[11] && inv_cond4[11]);
assign match_inv[12] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[12])
                    || ((invtlb_op == 5'h3) && inv_cond1[12])
                    || ((invtlb_op == 5'h4) && inv_cond1[12] & inv_cond3[12])
                    || ((invtlb_op == 5'h5) && inv_cond1[12] & inv_cond3[12] && inv_cond4[12])
                    || ((invtlb_op == 5'h6) && inv_cond2[12] | inv_cond3[12] && inv_cond4[12]);
assign match_inv[13] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[13])
                    || ((invtlb_op == 5'h3) && inv_cond1[13])
                    || ((invtlb_op == 5'h4) && inv_cond1[13] & inv_cond3[13])
                    || ((invtlb_op == 5'h5) && inv_cond1[13] & inv_cond3[13] && inv_cond4[13])
                    || ((invtlb_op == 5'h6) && inv_cond2[13] | inv_cond3[13] && inv_cond4[13]);
assign match_inv[14] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[14])
                    || ((invtlb_op == 5'h3) && inv_cond1[14])
                    || ((invtlb_op == 5'h4) && inv_cond1[14] & inv_cond3[14])
                    || ((invtlb_op == 5'h5) && inv_cond1[14] & inv_cond3[14] && inv_cond4[14])
                    || ((invtlb_op == 5'h6) && inv_cond2[14] | inv_cond3[14] && inv_cond4[14]);
assign match_inv[15] = ((invtlb_op == 5'h0) | (invtlb_op == 5'h1))
                    || ((invtlb_op == 5'h2) && inv_cond2[15])
                    || ((invtlb_op == 5'h3) && inv_cond1[15])
                    || ((invtlb_op == 5'h4) && inv_cond1[15] & inv_cond3[15])
                    || ((invtlb_op == 5'h5) && inv_cond1[15] & inv_cond3[15] && inv_cond4[15])
                    || ((invtlb_op == 5'h6) && inv_cond2[15] | inv_cond3[15] && inv_cond4[15]);

// write / invtlb
always @(posedge clk) begin
    if(we) begin
          tlb_e   [w_index] <= w_e && ~(w_ps == 6'h00);
          tlb_vppn[w_index] <= w_vppn;
          tlb_ps4MB[w_index] <= (w_ps == 6'h16);
          tlb_asid[w_index] <= w_asid;
          tlb_g   [w_index] <= w_g;
          tlb_ppn0[w_index] <= w_ppn0;
          tlb_plv0[w_index] <= w_plv0;
          tlb_mat0[w_index] <= w_mat0;
          tlb_d0  [w_index] <= w_d0;
          tlb_v0  [w_index] <= w_v0;
          tlb_ppn1[w_index] <= w_ppn1;
          tlb_plv1[w_index] <= w_plv1;
          tlb_mat1[w_index] <= w_mat1;
          tlb_d1  [w_index] <= w_d1;
          tlb_v1  [w_index] <= w_v1;
    end
    else if(invtlb_valid) begin
        if(match_inv[ 0]) tlb_e[ 0] <= 1'b0;
        if(match_inv[ 1]) tlb_e[ 1] <= 1'b0;
        if(match_inv[ 2]) tlb_e[ 2] <= 1'b0;
        if(match_inv[ 3]) tlb_e[ 3] <= 1'b0;
        if(match_inv[ 4]) tlb_e[ 4] <= 1'b0;
        if(match_inv[ 5]) tlb_e[ 5] <= 1'b0;
        if(match_inv[ 6]) tlb_e[ 6] <= 1'b0;
        if(match_inv[ 7]) tlb_e[ 7] <= 1'b0;
        if(match_inv[ 8]) tlb_e[ 8] <= 1'b0;
        if(match_inv[ 9]) tlb_e[ 9] <= 1'b0;
        if(match_inv[10]) tlb_e[10] <= 1'b0;
        if(match_inv[11]) tlb_e[11] <= 1'b0;
        if(match_inv[12]) tlb_e[12] <= 1'b0;
        if(match_inv[13]) tlb_e[13] <= 1'b0;
        if(match_inv[14]) tlb_e[14] <= 1'b0;
        if(match_inv[15]) tlb_e[15] <= 1'b0;
    end
end

//read
assign r_e    = (r_index == 4'h0) ? tlb_e[ 0]
              : (r_index == 4'h1) ? tlb_e[ 1]
              : (r_index == 4'h2) ? tlb_e[ 2]
              : (r_index == 4'h3) ? tlb_e[ 3]
              : (r_index == 4'h4) ? tlb_e[ 4]
              : (r_index == 4'h5) ? tlb_e[ 5]
              : (r_index == 4'h6) ? tlb_e[ 6]
              : (r_index == 4'h7) ? tlb_e[ 7]
              : (r_index == 4'h8) ? tlb_e[ 8]
              : (r_index == 4'h9) ? tlb_e[ 9]
              : (r_index == 4'ha) ? tlb_e[10]
              : (r_index == 4'hb) ? tlb_e[11]
              : (r_index == 4'hc) ? tlb_e[12]
              : (r_index == 4'hd) ? tlb_e[13]
              : (r_index == 4'he) ? tlb_e[14]
                                  : tlb_e[15];

assign r_vppn = (r_index == 4'h0) ? tlb_vppn[ 0]
              : (r_index == 4'h1) ? tlb_vppn[ 1]
              : (r_index == 4'h2) ? tlb_vppn[ 2]
              : (r_index == 4'h3) ? tlb_vppn[ 3]
              : (r_index == 4'h4) ? tlb_vppn[ 4]
              : (r_index == 4'h5) ? tlb_vppn[ 5]
              : (r_index == 4'h6) ? tlb_vppn[ 6]
              : (r_index == 4'h7) ? tlb_vppn[ 7]
              : (r_index == 4'h8) ? tlb_vppn[ 8]
              : (r_index == 4'h9) ? tlb_vppn[ 9]
              : (r_index == 4'ha) ? tlb_vppn[10]
              : (r_index == 4'hb) ? tlb_vppn[11]
              : (r_index == 4'hc) ? tlb_vppn[12]
              : (r_index == 4'hd) ? tlb_vppn[13]
              : (r_index == 4'he) ? tlb_vppn[14]
                                  : tlb_vppn[15];

assign r_ps   = (r_index == 4'h0) ? (tlb_ps4MB[ 0] ? 6'h16 : 6'h0c)
              : (r_index == 4'h1) ? (tlb_ps4MB[ 1] ? 6'h16 : 6'h0c)
              : (r_index == 4'h2) ? (tlb_ps4MB[ 2] ? 6'h16 : 6'h0c)
              : (r_index == 4'h3) ? (tlb_ps4MB[ 3] ? 6'h16 : 6'h0c)
              : (r_index == 4'h4) ? (tlb_ps4MB[ 4] ? 6'h16 : 6'h0c)
              : (r_index == 4'h5) ? (tlb_ps4MB[ 5] ? 6'h16 : 6'h0c)
              : (r_index == 4'h6) ? (tlb_ps4MB[ 6] ? 6'h16 : 6'h0c)
              : (r_index == 4'h7) ? (tlb_ps4MB[ 7] ? 6'h16 : 6'h0c)
              : (r_index == 4'h8) ? (tlb_ps4MB[ 8] ? 6'h16 : 6'h0c)
              : (r_index == 4'h9) ? (tlb_ps4MB[ 9] ? 6'h16 : 6'h0c)
              : (r_index == 4'ha) ? (tlb_ps4MB[10] ? 6'h16 : 6'h0c)
              : (r_index == 4'hb) ? (tlb_ps4MB[11] ? 6'h16 : 6'h0c)
              : (r_index == 4'hc) ? (tlb_ps4MB[12] ? 6'h16 : 6'h0c)
              : (r_index == 4'hd) ? (tlb_ps4MB[13] ? 6'h16 : 6'h0c)
              : (r_index == 4'he) ? (tlb_ps4MB[14] ? 6'h16 : 6'h0c)
                                  : (tlb_ps4MB[15] ? 6'h16 : 6'h0c);

assign r_asid = (r_index == 4'h0) ? tlb_asid[ 0]
              : (r_index == 4'h1) ? tlb_asid[ 1]
              : (r_index == 4'h2) ? tlb_asid[ 2]
              : (r_index == 4'h3) ? tlb_asid[ 3]
              : (r_index == 4'h4) ? tlb_asid[ 4]
              : (r_index == 4'h5) ? tlb_asid[ 5]
              : (r_index == 4'h6) ? tlb_asid[ 6]
              : (r_index == 4'h7) ? tlb_asid[ 7]
              : (r_index == 4'h8) ? tlb_asid[ 8]
              : (r_index == 4'h9) ? tlb_asid[ 9]
              : (r_index == 4'ha) ? tlb_asid[10]
              : (r_index == 4'hb) ? tlb_asid[11]
              : (r_index == 4'hc) ? tlb_asid[12]
              : (r_index == 4'hd) ? tlb_asid[13]
              : (r_index == 4'he) ? tlb_asid[14]
                                  : tlb_asid[15];

assign r_g    = (r_index == 4'h0) ? tlb_g[ 0]
              : (r_index == 4'h1) ? tlb_g[ 1]
              : (r_index == 4'h2) ? tlb_g[ 2]
              : (r_index == 4'h3) ? tlb_g[ 3]
              : (r_index == 4'h4) ? tlb_g[ 4]
              : (r_index == 4'h5) ? tlb_g[ 5]
              : (r_index == 4'h6) ? tlb_g[ 6]
              : (r_index == 4'h7) ? tlb_g[ 7]
              : (r_index == 4'h8) ? tlb_g[ 8]
              : (r_index == 4'h9) ? tlb_g[ 9]
              : (r_index == 4'ha) ? tlb_g[10]
              : (r_index == 4'hb) ? tlb_g[11]
              : (r_index == 4'hc) ? tlb_g[12]
              : (r_index == 4'hd) ? tlb_g[13]
              : (r_index == 4'he) ? tlb_g[14]
                                  : tlb_g[15];

assign r_ppn0 = (r_index == 4'h0) ? tlb_ppn0[ 0]
              : (r_index == 4'h1) ? tlb_ppn0[ 1]
              : (r_index == 4'h2) ? tlb_ppn0[ 2]
              : (r_index == 4'h3) ? tlb_ppn0[ 3]
              : (r_index == 4'h4) ? tlb_ppn0[ 4]
              : (r_index == 4'h5) ? tlb_ppn0[ 5]
              : (r_index == 4'h6) ? tlb_ppn0[ 6]
              : (r_index == 4'h7) ? tlb_ppn0[ 7]
              : (r_index == 4'h8) ? tlb_ppn0[ 8]
              : (r_index == 4'h9) ? tlb_ppn0[ 9]
              : (r_index == 4'ha) ? tlb_ppn0[10]
              : (r_index == 4'hb) ? tlb_ppn0[11]
              : (r_index == 4'hc) ? tlb_ppn0[12]
              : (r_index == 4'hd) ? tlb_ppn0[13]
              : (r_index == 4'he) ? tlb_ppn0[14]
                                  : tlb_ppn0[15];

assign r_plv0 = (r_index == 4'h0) ? tlb_plv0[ 0]
              : (r_index == 4'h1) ? tlb_plv0[ 1]
              : (r_index == 4'h2) ? tlb_plv0[ 2]
              : (r_index == 4'h3) ? tlb_plv0[ 3]
              : (r_index == 4'h4) ? tlb_plv0[ 4]
              : (r_index == 4'h5) ? tlb_plv0[ 5]
              : (r_index == 4'h6) ? tlb_plv0[ 6]
              : (r_index == 4'h7) ? tlb_plv0[ 7]
              : (r_index == 4'h8) ? tlb_plv0[ 8]
              : (r_index == 4'h9) ? tlb_plv0[ 9]
              : (r_index == 4'ha) ? tlb_plv0[10]
              : (r_index == 4'hb) ? tlb_plv0[11]
              : (r_index == 4'hc) ? tlb_plv0[12]
              : (r_index == 4'hd) ? tlb_plv0[13]
              : (r_index == 4'he) ? tlb_plv0[14]
                                  : tlb_plv0[15];

assign r_mat0 = (r_index == 4'h0) ? tlb_mat0[ 0]
              : (r_index == 4'h1) ? tlb_mat0[ 1]
              : (r_index == 4'h2) ? tlb_mat0[ 2]
              : (r_index == 4'h3) ? tlb_mat0[ 3]
              : (r_index == 4'h4) ? tlb_mat0[ 4]
              : (r_index == 4'h5) ? tlb_mat0[ 5]
              : (r_index == 4'h6) ? tlb_mat0[ 6]
              : (r_index == 4'h7) ? tlb_mat0[ 7]
              : (r_index == 4'h8) ? tlb_mat0[ 8]
              : (r_index == 4'h9) ? tlb_mat0[ 9]
              : (r_index == 4'ha) ? tlb_mat0[10]
              : (r_index == 4'hb) ? tlb_mat0[11]
              : (r_index == 4'hc) ? tlb_mat0[12]
              : (r_index == 4'hd) ? tlb_mat0[13]
              : (r_index == 4'he) ? tlb_mat0[14]
                                  : tlb_mat0[15];

assign r_d0   = (r_index == 4'h0) ? tlb_d0[ 0]
              : (r_index == 4'h1) ? tlb_d0[ 1]
              : (r_index == 4'h2) ? tlb_d0[ 2]
              : (r_index == 4'h3) ? tlb_d0[ 3]
              : (r_index == 4'h4) ? tlb_d0[ 4]
              : (r_index == 4'h5) ? tlb_d0[ 5]
              : (r_index == 4'h6) ? tlb_d0[ 6]
              : (r_index == 4'h7) ? tlb_d0[ 7]
              : (r_index == 4'h8) ? tlb_d0[ 8]
              : (r_index == 4'h9) ? tlb_d0[ 9]
              : (r_index == 4'ha) ? tlb_d0[10]
              : (r_index == 4'hb) ? tlb_d0[11]
              : (r_index == 4'hc) ? tlb_d0[12]
              : (r_index == 4'hd) ? tlb_d0[13]
              : (r_index == 4'he) ? tlb_d0[14]
                                  : tlb_d0[15];

assign r_v0   = (r_index == 4'h0) ? tlb_v0[ 0]
              : (r_index == 4'h1) ? tlb_v0[ 1]
              : (r_index == 4'h2) ? tlb_v0[ 2]
              : (r_index == 4'h3) ? tlb_v0[ 3]
              : (r_index == 4'h4) ? tlb_v0[ 4]
              : (r_index == 4'h5) ? tlb_v0[ 5]
              : (r_index == 4'h6) ? tlb_v0[ 6]
              : (r_index == 4'h7) ? tlb_v0[ 7]
              : (r_index == 4'h8) ? tlb_v0[ 8]
              : (r_index == 4'h9) ? tlb_v0[ 9]
              : (r_index == 4'ha) ? tlb_v0[10]
              : (r_index == 4'hb) ? tlb_v0[11]
              : (r_index == 4'hc) ? tlb_v0[12]
              : (r_index == 4'hd) ? tlb_v0[13]
              : (r_index == 4'he) ? tlb_v0[14]
                                  : tlb_v0[15];

assign r_ppn1 = (r_index == 4'h0) ? tlb_ppn1[ 0]
              : (r_index == 4'h1) ? tlb_ppn1[ 1]
              : (r_index == 4'h2) ? tlb_ppn1[ 2]
              : (r_index == 4'h3) ? tlb_ppn1[ 3]
              : (r_index == 4'h4) ? tlb_ppn1[ 4]
              : (r_index == 4'h5) ? tlb_ppn1[ 5]
              : (r_index == 4'h6) ? tlb_ppn1[ 6]
              : (r_index == 4'h7) ? tlb_ppn1[ 7]
              : (r_index == 4'h8) ? tlb_ppn1[ 8]
              : (r_index == 4'h9) ? tlb_ppn1[ 9]
              : (r_index == 4'ha) ? tlb_ppn1[10]
              : (r_index == 4'hb) ? tlb_ppn1[11]
              : (r_index == 4'hc) ? tlb_ppn1[12]
              : (r_index == 4'hd) ? tlb_ppn1[13]
              : (r_index == 4'he) ? tlb_ppn1[14]
                                  : tlb_ppn1[15];

assign r_plv1 = (r_index == 4'h0) ? tlb_plv1[ 0]
              : (r_index == 4'h1) ? tlb_plv1[ 1]
              : (r_index == 4'h2) ? tlb_plv1[ 2]
              : (r_index == 4'h3) ? tlb_plv1[ 3]
              : (r_index == 4'h4) ? tlb_plv1[ 4]
              : (r_index == 4'h5) ? tlb_plv1[ 5]
              : (r_index == 4'h6) ? tlb_plv1[ 6]
              : (r_index == 4'h7) ? tlb_plv1[ 7]
              : (r_index == 4'h8) ? tlb_plv1[ 8]
              : (r_index == 4'h9) ? tlb_plv1[ 9]
              : (r_index == 4'ha) ? tlb_plv1[10]
              : (r_index == 4'hb) ? tlb_plv1[11]
              : (r_index == 4'hc) ? tlb_plv1[12]
              : (r_index == 4'hd) ? tlb_plv1[13]
              : (r_index == 4'he) ? tlb_plv1[14]
                                  : tlb_plv1[15];

assign r_mat1 = (r_index == 4'h0) ? tlb_mat1[ 0]
              : (r_index == 4'h1) ? tlb_mat1[ 1]
              : (r_index == 4'h2) ? tlb_mat1[ 2]
              : (r_index == 4'h3) ? tlb_mat1[ 3]
              : (r_index == 4'h4) ? tlb_mat1[ 4]
              : (r_index == 4'h5) ? tlb_mat1[ 5]
              : (r_index == 4'h6) ? tlb_mat1[ 6]
              : (r_index == 4'h7) ? tlb_mat1[ 7]
              : (r_index == 4'h8) ? tlb_mat1[ 8]
              : (r_index == 4'h9) ? tlb_mat1[ 9]
              : (r_index == 4'ha) ? tlb_mat1[10]
              : (r_index == 4'hb) ? tlb_mat1[11]
              : (r_index == 4'hc) ? tlb_mat1[12]
              : (r_index == 4'hd) ? tlb_mat1[13]
              : (r_index == 4'he) ? tlb_mat1[14]
                                  : tlb_mat1[15];

assign r_d1   = (r_index == 4'h0) ? tlb_d1[ 0]
              : (r_index == 4'h1) ? tlb_d1[ 1]
              : (r_index == 4'h2) ? tlb_d1[ 2]
              : (r_index == 4'h3) ? tlb_d1[ 3]
              : (r_index == 4'h4) ? tlb_d1[ 4]
              : (r_index == 4'h5) ? tlb_d1[ 5]
              : (r_index == 4'h6) ? tlb_d1[ 6]
              : (r_index == 4'h7) ? tlb_d1[ 7]
              : (r_index == 4'h8) ? tlb_d1[ 8]
              : (r_index == 4'h9) ? tlb_d1[ 9]
              : (r_index == 4'ha) ? tlb_d1[10]
              : (r_index == 4'hb) ? tlb_d1[11]
              : (r_index == 4'hc) ? tlb_d1[12]
              : (r_index == 4'hd) ? tlb_d1[13]
              : (r_index == 4'he) ? tlb_d1[14]
                                  : tlb_d1[15];

assign r_v1   = (r_index == 4'h0) ? tlb_v1[ 0]
              : (r_index == 4'h1) ? tlb_v1[ 1]
              : (r_index == 4'h2) ? tlb_v1[ 2]
              : (r_index == 4'h3) ? tlb_v1[ 3]
              : (r_index == 4'h4) ? tlb_v1[ 4]
              : (r_index == 4'h5) ? tlb_v1[ 5]
              : (r_index == 4'h6) ? tlb_v1[ 6]
              : (r_index == 4'h7) ? tlb_v1[ 7]
              : (r_index == 4'h8) ? tlb_v1[ 8]
              : (r_index == 4'h9) ? tlb_v1[ 9]
              : (r_index == 4'ha) ? tlb_v1[10]
              : (r_index == 4'hb) ? tlb_v1[11]
              : (r_index == 4'hc) ? tlb_v1[12]
              : (r_index == 4'hd) ? tlb_v1[13]
              : (r_index == 4'he) ? tlb_v1[14]
                                  : tlb_v1[15];

endmodule
