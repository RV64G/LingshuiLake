module vaddr_trans(
    //state
    input  wire         crmd_da   ,
    input  wire         crmd_pg   ,
    input  wire [ 1:0]  crmd_plv  ,
    input  wire [ 1:0]  crmd_datm ,
    input  wire [ 9:0]  asid      ,
    //dmw
    input  wire         dmw0_plv0 ,
    input  wire         dmw0_plv3 ,
    input  wire [ 1:0]  dmw0_mat  ,
    input  wire         dmw1_plv0 ,
    input  wire         dmw1_plv3 ,
    input  wire [ 1:0]  dmw1_mat  ,
    input  wire [ 2:0]  dmw0_vseg ,
    input  wire [ 2:0]  dmw0_pseg ,
    input  wire [ 2:0]  dmw1_vseg ,
    input  wire [ 2:0]  dmw1_pseg ,
    //tlb
    output wire [18:0]  s_vppn    ,
    output wire         s_va_bit12,
    output wire [ 9:0]  s_asid    ,
    input  wire         s_found   ,
    input  wire [19:0]  s_ppn     ,
    input  wire [ 5:0]  s_ps      ,
    input  wire [ 1:0]  s_plv     ,
    input  wire [ 1:0]  s_mat     ,
    input  wire         s_d       ,
    input  wire         s_v       ,
    //addr
    input  wire [31:0]  vaddr     ,
    output wire [31:0]  paddr     ,
    output wire         mem_type  ,
    output wire         trans_direct,
    output wire         trans_dmw0 ,
    output wire         trans_dmw1 ,
    output wire         trans_tlb  ,
    output wire         ex_plv    ,//wrong plv
    output wire         ex_d      ,//dirty
    output wire         ex_v      ,//invalid
    output wire         miss       //TLB miss
);

wire        is_drct; // 1: direct 0: dmw/tlb

wire        is_dmw0;
wire        is_dmw1;
wire [31:0] dmw_paddr0;
wire [31:0] dmw_paddr1;

wire        is_tlb;
wire [31:0] tlb_paddr;

assign is_drct = crmd_da & ~crmd_pg;

assign is_dmw0 = (vaddr[31:29] == dmw0_vseg)
               & ((dmw0_plv0 & (crmd_plv == 2'b00)) | (dmw0_plv3 & (crmd_plv == 2'b11)))
              && ~is_drct;
assign is_dmw1 = (vaddr[31:29] == dmw1_vseg)
               & ((dmw1_plv0 & (crmd_plv == 2'b00)) | (dmw1_plv3 & (crmd_plv == 2'b11)))
              && ~is_drct;
assign dmw_paddr0 = {dmw0_pseg, vaddr[28:0]};
assign dmw_paddr1 = {dmw1_pseg, vaddr[28:0]};

// ex priority: miss > v > plv > d
assign miss   = ~is_drct && ~(is_dmw0 | is_dmw1)
             && ~(s_found);
assign ex_v   = ~is_drct && ~(is_dmw0 | is_dmw1)
             && ~miss
             && ~s_v;
assign ex_plv = ~is_drct && ~(is_dmw0 | is_dmw1)
             && ~miss && ~ex_v
             && ((s_plv == 2'b00) & (crmd_plv == 2'b11));
assign ex_d   = ~is_drct && ~(is_dmw0 | is_dmw1)
             && ~miss && ~ex_v && ~ex_plv
             && ~s_d;

assign is_tlb     = ~(is_dmw0 | is_dmw1) && ~is_drct && ~miss && ~ex_plv && ~ex_v;
assign s_vppn     = vaddr[31:13];
assign s_va_bit12 = vaddr[12];
assign s_asid     = asid;
assign tlb_paddr   = (s_ps == 6'd12) ? {s_ppn, vaddr[11:0]}
                                     : {s_ppn[19:10], vaddr[21:0]};

assign paddr = is_drct ? vaddr
             : is_dmw0 ? dmw_paddr0
             : is_dmw1 ? dmw_paddr1
             : is_tlb  ? tlb_paddr
                       : 32'b0;

assign mem_type = is_drct ? crmd_datm[0]
                : is_dmw0 ? dmw0_mat[0]
                : is_dmw1 ? dmw1_mat[0]
                : is_tlb  ? s_mat[0]
                          : 1'b0;

assign trans_direct = is_drct;
assign trans_dmw0   = is_dmw0;
assign trans_dmw1   = is_dmw1;
assign trans_tlb    = is_tlb;

endmodule
