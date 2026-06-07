`include "mycpu.h"
`include "mycpu_bus_types.svh"
// ============================================================================
// mem_stage.sv — Modified from exp23-old for the following fixes:
//
// A. CSR pass-through for hazard detection
//    ms_csr_we, ms_csr_wnum outputs to ID stage for multi-stage CSR stall.
//
// B. TLB operation flag
//    ms_has_tlb_op output: ms_valid & (any pending TLB write) — used by
//    ID stage to stall when current instruction is TLB-related.
//
// C. IDLE support
//    ws_idle_op, idle_lock inputs gate ms_to_ws_valid handshake.
//
// D. Deferred TLB write data
//    Full TLB write fields pass through ES→MS→WB bus for precise commit
//    at WB stage (no speculative TLB writes).
//
// E. New instruction types
//    ms_inst_ll_w, ms_inst_sc_w, ms_is_ldl/ldr (sub-word load),
//    ms_is_tlbfill, ms_is_cnt_inst, ms_is_csr_rstat.
//
// F. Difftest: physical address pass-through
//    ms_data_addr_pa for load/store event logging.
// ============================================================================

module mem_stage(
    input  wire                        clk           ,
    input  wire                        reset         ,
    //allowin
    input  wire                        ws_allowin    ,
    output wire                        ms_allowin    ,
    //from es
    input  wire                        es_to_ms_valid,
    input  wire es_to_ms_bus_t         es_to_ms_bus  ,
    //to ws
    output wire                        ms_to_ws_valid,
    output wire ms_to_ws_bus_t         ms_to_ws_bus  ,
    //from data-sram
    input  wire[31                 :0] data_sram_rdata,
    input  wire                        data_sram_data_ok,
    //to ds(stall)
    output wire[4                  :0] ms_to_ds_dest  ,
    output wire[31                 :0] ms_to_ds_value ,
    output wire                        ms_ld_valid    ,
    //ex
    input  wire                        wb_redirect_req          ,
    input  wire                        ws_idle_op     ,
    input  wire                        idle_lock      ,
    output wire                        ms_is_ex       ,
    //csr write pass-through for stall detection
    output wire                        ms_csr_we      ,
    output wire[15:0]                  ms_csr_wnum    ,
    // TLB operation flag for stall detection at ID stage
    output wire                        ms_has_tlb_op
);

reg         ms_valid;
wire        ms_ready_go;

es_to_ms_bus_t es_to_ms_bus_r;
wire [31:0] ms_data_addr_pa;
wire        ms_res_from_mem;
wire        ms_gr_we;
wire [ 4:0] ms_dest;
wire [31:0] ms_alu_result;
wire [31:0] ms_pc;

wire [1:0] ms_byte_addr;
wire       ms_load_is_b;
wire       ms_load_is_h;
wire       ms_load_is_u;

wire        ms_ertn_flush;
wire        ms_ex;
wire        ms_ertn_flush_t;
wire        ms_ex_t;
wire [6:0]  ms_ecode;
wire [8:0]  ms_esubcode;
wire [31:0] ms_badv;
wire        error_addr;
wire        vaddr_ex;

wire        ms_is_cnt_inst;
wire        ms_is_csr_rstat;

// ��SRAM�ô��ݴ�
wire        ms_sram_req;
ms_to_ws_bus_t ms_to_ws_bus_r;
reg[                31:0] ms_to_ds_value_r;
reg                       ms_bus_reg_valid;

wire cacop_valid;

wire ms_inst_ll_w;
wire ms_inst_sc_w;
wire ms_is_ldl;
wire ms_is_ldr;
wire [31:0] ms_old_rd_value;

// TLBFILL pass-through
wire        ms_invtlb;
wire [ 4:0] ms_invtlb_op;
wire [ 9:0] ms_invtlb_asid;
wire [18:0] ms_invtlb_vppn;
wire        ms_is_tlbfill;
wire [`TLB_IDX_W -1:0] ms_tlbfill_index;
wire        ms_idle;

// Deferred TLB write data pass-through
wire        ms_tlb_we;
wire        ms_we_tlbidx;
wire        ms_we_tlbehi;
wire        ms_we_tlbelo0;
wire        ms_we_tlbelo1;
wire        ms_we_asid_f;
wire        ms_tlb_ne;
wire [`TLB_IDX_W -1:0] ms_tlb_index;
wire        ms_tlb_e;
wire [18:0] ms_tlb_vppn;
wire [ 5:0] ms_tlb_ps;
wire [ 9:0] ms_tlb_asid;
wire        ms_tlb_g;
wire [19:0] ms_tlb_ppn0;
wire [ 1:0] ms_tlb_plv0;
wire [ 1:0] ms_tlb_mat0;
wire        ms_tlb_d0;
wire        ms_tlb_v0;
wire [19:0] ms_tlb_ppn1;
wire [ 1:0] ms_tlb_plv1;
wire [ 1:0] ms_tlb_mat1;
wire        ms_tlb_d1;
wire        ms_tlb_v1;

assign ms_has_tlb_op = ms_valid & (ms_tlb_we | ms_invtlb | ms_we_tlbidx | ms_we_tlbehi | ms_we_tlbelo0 | ms_we_tlbelo1 | ms_we_asid_f);

// CSR write pass-through
wire        ms_csr_we_r;
wire [15:0] ms_csr_wnum_r;
wire [31:0] ms_csr_wdata;
wire [31:0] ms_st_data;
wire [ 7:0] ms_inst_st_en;
wire [31:0] ms_st_vaddr;

always @(posedge clk)begin
    if(reset) begin
        ms_to_ws_bus_r   <= '{default: '0};
        ms_to_ds_value_r <= 32'b0;
        ms_bus_reg_valid <= 1'b0;
    end
    else if((ms_sram_req | cacop_valid) && ms_ready_go & ~ws_allowin) begin
        ms_to_ws_bus_r   <= ms_to_ws_bus;
        ms_to_ds_value_r <= ms_to_ds_value;
        ms_bus_reg_valid <= 1'b1;
    end
    else if((ms_sram_req | cacop_valid) && ws_allowin) begin
        ms_bus_reg_valid <= 1'b0;
    end
end

assign ms_is_ex    = ms_ex | ms_ertn_flush && ms_valid;
assign ms_csr_we  = ms_csr_we_r & ms_valid;
assign ms_csr_wnum = ms_csr_wnum_r;

assign {ms_invtlb      ,
	        ms_invtlb_op   ,
	        ms_invtlb_asid ,
	        ms_invtlb_vppn ,
	        ms_st_data      ,  //426:395
	        ms_inst_st_en   ,  //394:387
	        ms_st_vaddr     ,  //386:355
	        ms_data_addr_pa,  //354:323
        ms_idle         ,  //322
        // Deferred TLB write data (100 bits) [321:222]
        ms_tlb_we      ,  //321
        ms_we_tlbidx   ,  //320
        ms_we_tlbehi   ,  //319
        ms_we_tlbelo0  ,  //318
        ms_we_tlbelo1  ,  //317
        ms_we_asid_f   ,  //316
        ms_tlb_ne      ,  //315
        ms_tlb_index   ,  //314:311
        ms_tlb_e       ,  //310
        ms_tlb_vppn    ,  //309:291
        ms_tlb_ps      ,  //290:285
        ms_tlb_asid    ,  //284:275
        ms_tlb_g       ,  //274
        ms_tlb_ppn0    ,  //273:254
        ms_tlb_plv0    ,  //253:252
        ms_tlb_mat0    ,  //251:250
        ms_tlb_d0      ,  //249
        ms_tlb_v0      ,  //248
        ms_tlb_ppn1    ,  //247:228
        ms_tlb_plv1    ,  //227:226
        ms_tlb_mat1    ,  //225:224
        ms_tlb_d1      ,  //223
        ms_tlb_v1      ,  //222
        // Existing fields [221:0]
        ms_tlbfill_index,//221:218
        ms_is_tlbfill  ,  //217:217
        ms_is_csr_rstat,  //216:216
        ms_is_cnt_inst ,  //215:215
        ms_csr_wdata   ,  //214:183
        ms_csr_wnum_r  ,  //182:167
        ms_csr_we_r    ,  //166:166
        ms_is_ldl      ,  //165:165
        ms_is_ldr      ,  //164:164
        ms_old_rd_value,  //163:132
        ms_inst_ll_w   ,  //131:131
        ms_inst_sc_w   ,  //130:130
        cacop_valid    ,  //129:129
        vaddr_ex       ,  //128:128
        ms_sram_req    ,  //127:127
        ms_badv        ,  //126:95
        error_addr     ,  //94:94
        ms_esubcode    ,  //93:85
        ms_ecode       ,  //84:78
        ms_ex_t        ,  //77:77
        ms_ertn_flush_t,  //76:76
        ms_byte_addr   ,  //75:74
        ms_load_is_b   ,  //73:73
        ms_load_is_h   ,  //72:72
        ms_load_is_u   ,  //71:71
        ms_res_from_mem,  //70:70
        ms_gr_we       ,  //69:69
        ms_dest        ,  //68:64
        ms_alu_result  ,  //63:32
        ms_pc             //31:0
       } = es_to_ms_bus_r;

//����ð��ʱ��ms����������mem����Ҫdata_ok�źŷ�����
assign ms_ld_valid = ~(ms_res_from_mem) | data_sram_data_ok;

//��ǰ�쳣�Ѿ�����������£��Ⱥ��Ե�ǰ��?
assign ms_ex         = ~(wb_redirect_req | ws_idle_op | idle_lock) & ms_ex_t;
assign ms_ertn_flush = ~(wb_redirect_req | ws_idle_op | idle_lock) & ms_ertn_flush_t;

assign ms_to_ds_dest = ms_valid ? ms_dest : 5'b0;

wire [31:0] mem_result;
wire [31:0] ms_final_result;

assign ms_to_ws_bus = ms_bus_reg_valid ? ms_to_ws_bus_r
	                    : {ms_invtlb      ,
	                       ms_invtlb_op   ,
	                       ms_invtlb_asid ,
	                       ms_invtlb_vppn ,
	                       ms_st_data      ,  //385:354
	                       ms_inst_st_en   ,  //353:346
	                       ms_st_vaddr     ,  //345:314
	                       ms_data_addr_pa ,  //313:282
                       ms_res_from_mem ,  //281
                       ms_idle         ,  //280
                       // Deferred TLB write data (100 bits) [279:180]
                       ms_tlb_we      ,  //279
                       ms_we_tlbidx   ,  //278
                       ms_we_tlbehi   ,  //277
                       ms_we_tlbelo0  ,  //276
                       ms_we_tlbelo1  ,  //275
                       ms_we_asid_f   ,  //274
                       ms_tlb_ne      ,  //273
                       ms_tlb_index   ,  //272:269
                       ms_tlb_e       ,  //268
                       ms_tlb_vppn    ,  //267:249
                       ms_tlb_ps      ,  //248:243
                       ms_tlb_asid    ,  //242:233
                       ms_tlb_g       ,  //232
                       ms_tlb_ppn0    ,  //231:212
                       ms_tlb_plv0    ,  //211:210
                       ms_tlb_mat0    ,  //209:208
                       ms_tlb_d0      ,  //207
                       ms_tlb_v0      ,  //206
                       ms_tlb_ppn1    ,  //205:186
                       ms_tlb_plv1    ,  //185:184
                       ms_tlb_mat1    ,  //183:182
                       ms_tlb_d1      ,  //181
                       ms_tlb_v1      ,  //180
                       // Existing fields [179:0]
                       ms_tlbfill_index,//179:176
                       ms_is_tlbfill   ,  //175:175
                       ms_is_csr_rstat ,  //174:174
                       ms_is_cnt_inst  ,  //173:173
                       ms_csr_wdata    ,  //172:141
                       ms_csr_wnum_r   ,  //140:125
                       ms_csr_we_r     ,  //124:124
                       ms_inst_ll_w    ,  //123:123
                       ms_inst_sc_w    ,  //122:122
                       vaddr_ex       ,  //121:121
                       ms_badv        ,  //120:89
                       error_addr     ,  //88:88
                       ms_esubcode    ,  //87:79
                       ms_ecode       ,  //78:72
                       ms_ex          ,  //71:71
                       ms_ertn_flush  ,  //70:70
                       ms_gr_we       ,  //69:69
                       ms_dest        ,  //68:64
                       ms_final_result,  //63:32
                       ms_pc             //31:0
                      };

assign ms_to_ds_value = ms_bus_reg_valid ? ms_to_ds_value_r
                                         : ms_final_result;

//���������ź�
assign ms_ready_go    = (ms_sram_req | cacop_valid) ? (data_sram_data_ok | ms_bus_reg_valid)
                                    : 1'b1;
assign ms_allowin     = !ms_valid || ms_ready_go && ws_allowin;
assign ms_to_ws_valid = ms_valid && ms_ready_go && !ws_idle_op;

//wire   ms_is_ex_0; //es_is_ex��λ�ź�
//assign ms_is_ex_0 = ms_is_ex && ms_allowin;

always @(posedge clk) begin
    if (reset) begin
        ms_valid <= 1'b0;
        es_to_ms_bus_r <= '{default: '0};
    end
    else if (wb_redirect_req | ws_idle_op | idle_lock) begin
        ms_valid <= 1'b0;
    end
    else if (ms_allowin) begin
        ms_valid <= es_to_ms_valid;
    end

    if (es_to_ms_valid && ms_allowin) begin
        es_to_ms_bus_r  <= es_to_ms_bus;
    end
end

// synthesis translate_off
// synthesis translate_on

wire [31:0] data_h;
wire [31:0] data_b;

assign data_h = ms_byte_addr[1] ? (ms_load_is_u ? {16'b0, data_sram_rdata[31:16]}
                                                : {{16{data_sram_rdata[31]}}, data_sram_rdata[31:16]})
                                : (ms_load_is_u ? {16'b0, data_sram_rdata[15: 0]}
                                                : {{16{data_sram_rdata[15]}}, data_sram_rdata[15: 0]});
assign data_b = (ms_byte_addr == 2'b00) ? (ms_load_is_u ? {24'b0, data_sram_rdata[7: 0]}
                                        : {{24{data_sram_rdata[ 7]}}, data_sram_rdata[7: 0]})
             :  (ms_byte_addr == 2'b01) ? (ms_load_is_u ? {24'b0, data_sram_rdata[15:8]}
                                        : {{24{data_sram_rdata[15]}}, data_sram_rdata[15:8]})
             :  (ms_byte_addr == 2'b10) ? (ms_load_is_u ? {24'b0, data_sram_rdata[23:16]}
                                        : {{24{data_sram_rdata[23]}}, data_sram_rdata[23:16]})
             :/*(ms_byte_addr == 2'b11)*/ (ms_load_is_u ? {24'b0, data_sram_rdata[31:24]}
                                        : {{24{data_sram_rdata[31]}}, data_sram_rdata[31:24]});

// ldl.w merge: load aligned word, merge into HIGH bits of rd based on byte offset
wire [31:0] data_ldl = (ms_byte_addr == 2'b00) ? {data_sram_rdata[7:0],   ms_old_rd_value[23:0]}
                     : (ms_byte_addr == 2'b01) ? {data_sram_rdata[15:0],  ms_old_rd_value[15:0]}
                     : (ms_byte_addr == 2'b10) ? {data_sram_rdata[23:0],  ms_old_rd_value[7:0]}
                     :                           data_sram_rdata;

// ldr.w merge: load aligned word, merge into LOW bits of rd based on byte offset
wire [31:0] data_ldr = (ms_byte_addr == 2'b00) ? data_sram_rdata
                     : (ms_byte_addr == 2'b01) ? {ms_old_rd_value[31:24], data_sram_rdata[31:8]}
                     : (ms_byte_addr == 2'b10) ? {ms_old_rd_value[31:16], data_sram_rdata[31:16]}
                     :                           {ms_old_rd_value[31:8],  data_sram_rdata[31:24]};

assign mem_result = ms_is_ldl     ? data_ldl
                  : ms_is_ldr     ? data_ldr
                  : ms_load_is_h  ? data_h
                  : ms_load_is_b  ? data_b
                  : data_sram_rdata;

assign ms_final_result = ms_res_from_mem ? mem_result
                                         : ms_alu_result;

endmodule
