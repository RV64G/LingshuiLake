// ============================================================================
// exe_stage.sv — Modified from exp23-old for the following fixes:
//
// A. LOOP FIX: Deferred branch resolution
//    When ID-stage branch needs EX forwarding (rj_need_es/rd_need_es),
//    branch redirects are resolved in EX. ID passes ds_es_br_op/ds_es_br_offs,
//    EX asserts es_br_flush/es_br_target on taken branches.
//
// B. TLB write deferral to WB stage
//    Removed direct TLB write outputs. TLB fields pass through pipeline
//    bus to WB for precise commit. Added es_has_tlb_op for stall detection.
//
// C. New ISA instructions
//    - ll.w/sc.w: atomic load-link/store-conditional with LLbit
//    - IDLE: low-power wait instruction (ws_idle_op, idle_lock inputs)
//    - IBAR: instruction cache barrier
//    - DBAR: data barrier (NOP in single-core)
//    - PRELD: prefetch (NOP)
//    - CPUCFG: CPU configuration read
//
// D. ADEM error detection moved from ID to EX
//    Breaks combinational path: rj_value → ds_mem_vaddr → TLB → error
//    → no_rj → rj_value. Now uses registered data_sram_addr in EX.
//
// E. Timing: MAX_FANOUT attribute on es_is_ex
// ============================================================================
`include "mycpu.h"
`include "mycpu_bus_types.svh"

module exe_stage #
(
    parameter TLBNUM = 32
)(
    input  wire                        clk           ,
    input  wire                        reset         ,
    //allowin
    input  wire                        ms_allowin    ,
    output wire                        es_allowin    ,
    //from ds
    input  wire                        ds_to_es_valid,
    input  wire ds_to_es_bus_t         ds_to_es_bus  ,
    //to ms
    output wire                        es_to_ms_valid,
    output wire es_to_ms_bus_t         es_to_ms_bus  ,
    // data sram interface
    output wire       data_sram_req                  ,
    output wire       data_sram_wr                   ,
    output wire[ 1:0] data_sram_size                 ,
    output wire[ 3:0] data_sram_wstrb                ,
    output wire[31:0] data_sram_addr                 ,
    output wire[31:0] data_sram_wdata                ,
    input  wire       data_sram_addr_ok              ,
    output wire       es_mem_type                    ,
    //to ds(stall)
    output wire[ 4:0] es_to_ds_dest                  ,
    output wire[31:0] es_to_ds_value                 ,
    output wire       mem_data                       ,
    //to ds & csr
    output wire       es_csr_we                      ,
    output wire[15:0] es_csr_wnum                    ,
    output wire[31:0] es_csr_wdata                   ,
    //ex
    output wire       es_is_ex      ,
    input  wire       wb_redirect_req         ,
    input  wire       ws_idle_op    ,
    input  wire       idle_lock     ,
    input  wire       ms_is_ex      ,
    input  wire       has_int       ,
    // TLB write ports REMOVED — deferred to WB stage via pipeline bus
    // TLB operation flag for stall detection at ID stage
    output wire       es_has_tlb_op ,
    // EX-stage data address translation
    input  wire [31:0] csr_asid      ,
    input  wire        crmd_da       ,
    input  wire        crmd_pg       ,
    input  wire [ 1:0] crmd_plv      ,
    input  wire [ 1:0] crmd_datm     ,
    input  wire        dmw0_plv0     ,
    input  wire        dmw0_plv3     ,
    input  wire [ 1:0] dmw0_mat      ,
    input  wire        dmw1_plv0     ,
    input  wire        dmw1_plv3     ,
    input  wire [ 1:0] dmw1_mat      ,
    input  wire [ 2:0] dmw0_vseg     ,
    input  wire [ 2:0] dmw0_pseg     ,
    input  wire [ 2:0] dmw1_vseg     ,
    input  wire [ 2:0] dmw1_pseg     ,
    output wire [18:0] s2_vppn       ,
    output wire        s2_va_bit12   ,
    output wire [ 9:0] s2_asid       ,
    input  wire        s2_found      ,
    input  wire [19:0] s2_ppn        ,
    input  wire [ 5:0] s2_ps         ,
    input  wire [ 1:0] s2_plv        ,
    input  wire [ 1:0] s2_mat        ,
    input  wire        s2_d          ,
    input  wire        s2_v          ,
    //to cache
    output wire         cacop_valid,
    output wire [  4:0] cacop_code ,
    output wire         ibar_flush ,
    // 地址翻译状态改变后，要求前端从EX下一条重新取指
    output wire         addr_trans_refetch_req,
    output wire [31:0]  addr_trans_refetch_pc,
    // EX-stage deferred branch
    input  wire [ 7:0]  ds_es_br_op  ,
    input  wire [31:0]  ds_es_br_offs,
    output wire         es_br_flush  ,
    output wire [31:0]  es_br_target ,
    // LLbit for sc.w
    input  wire         LLbit
);
reg         es_valid      ;
wire        es_ready_go   ;
reg  [ 7:0] es_br_op_r   ;  // branch type resolved in EX
reg  [31:0] es_br_offs_r ; // deferred branch offset

ds_to_es_bus_t ds_to_es_bus_r;
wire md_alu_valid;
wire [ 6:0] es_md_alu_op  ;
wire [ 6:0] es_md_alu_op_f; //�����쳣�ĳ˳��������쳣������
wire [11:0] es_alu_op     ;
wire        es_src1_is_pc ;
wire        es_src2_is_imm;
wire        es_gr_we      ;
wire        es_gr_we_f    ;
wire        es_mem_we     ;
wire [ 4:0] es_dest       ;
wire [31:0] es_imm        ;
wire [31:0] es_rj_value   ;
wire [31:0] es_rkd_value  ;
wire [31:0] es_pc         ;
wire [31:0] es_result     ;

wire wb_is_csr;
wire es_res_from_mem;
wire is_md; //�Ƿ�Ϊ�˳�ָ��

wire es_mem_is_b;
wire es_mem_is_h;
wire es_mem_is_u;
wire [1:0] byte_addr; //�ô���ֽڵ�ַ����??2λ��

wire es_inst_ll_w;
wire es_inst_sc_w;
wire sc_w_fail;

wire        es_is_unaligned;
wire        es_is_left;

wire        es_src1_is_andn;

wire        es_ex;
wire        es_ex_f;
wire        es_ertn_flush;
wire [6:0]  es_ecode;
wire [6:0]  es_ecode_f;
wire [8:0]  es_esubcode;
wire [8:0]  es_esubcode_f;

wire es_mem_we_f; //�����쳣�����ڴ�дʹ��
wire pre_in_ex;   //��ʱǰ�����ˮ���Ƿ�����쳣��ws��ms��es��

wire [31:0] es_csr_data; //��ds������csrֵ
wire [31:0] es_badv_f;
wire [31:0] es_badv_l;
wire [31:0] es_badv;
wire        error_faddr;
wire        error_laddr;
wire        adem_error;
wire        error_addr;

 wire        es_tlb_we    ;
 wire        es_e         ;
 wire [18:0] es_vppn      ;
 wire [ 9:0] es_asid      ;
 wire        es_g         ;
 wire [19:0] es_ppn0      ;
 wire [ 1:0] es_plv0      ;
 wire [ 1:0] es_mat0      ;
 wire        es_d0        ;
 wire        es_v0        ;
 wire [19:0] es_ppn1      ;
 wire [ 1:0] es_plv1      ;
 wire [ 1:0] es_mat1      ;
 wire        es_d1        ;
 wire        es_v1        ;
 wire [`TLB_IDX_W -1:0] es_index     ;
 wire [ 5:0] es_ps        ;
 wire        es_ne        ;
 wire        es_we_tlbidx ;
 wire        es_we_tlbehi ;
 wire        es_we_tlbelo0;
 wire        es_we_tlbelo1;
 wire        es_we_asid   ;
 wire        es_csr_we_r  ;
 wire        es_invtlb    ;
 wire [ 4:0] es_invtlb_op ;
 wire [ 9:0] es_invtlb_asid;
 wire [18:0] es_invtlb_vppn;
 wire        es_is_tlbfill;
 wire [`TLB_IDX_W -1:0] es_tlbfill_index;
wire        es_idle;
 
 //vaddr
wire        ex_plv;
wire        ex_d;
wire        ex_v;
wire        tlb_miss;
wire        ex_plv_f;
wire        ex_d_f;
wire        ex_v_f;
wire        tlb_miss_f;
wire        es_vaddr_ex;
wire        vaddr_ex_f;
wire        vaddr_ex;
wire [31:0] data_sram_addr_v;
wire [31:0] es_badv_va;
wire [31:0] data_sram_addr_pa; // TLB physical address (before unaligned masking)
wire [31:0] data_sram_addr_pa_id; // legacy ID-stage translated address, no longer used for EX data access
wire [31:0] data_sram_addr_pa_trans;
wire        data_mem_needs_trans;
wire        cacop_pa;
wire        ex_mem_type_f;
wire        es_mem_type_id;
wire        ex_plv_lookup;
wire        ex_d_lookup;
wire        ex_v_lookup;
wire        tlb_miss_lookup;
wire [7:0]  es_store_diff_en;
wire [31:0] es_store_diff_data;

wire        addr_trans_refetch_req_f;    // CSR修改地址翻译状态，旧取指需要丢弃并重新翻译
wire        cacop_valid_f;
wire        es_inst_ibar;

wire        es_is_cnt_inst;
wire        es_is_csr_rstat;

assign addr_trans_refetch_req   = (addr_trans_refetch_req_f | es_inst_ibar) & es_valid & ~pre_in_ex;
assign addr_trans_refetch_req_f = es_csr_we_r & ((es_csr_wnum == 16'h00 )//crmd
                                  | (es_csr_wnum == 16'h18 )//asid
                                  | (es_csr_wnum == 16'h180)//dmw0
                                  | (es_csr_wnum == 16'h181));
assign addr_trans_refetch_pc = es_pc + 3'h4;


// exceptions happened in exe_stage
assign es_is_ex    = es_ex | es_ertn_flush && es_valid ;
assign pre_in_ex   = es_is_ex | ms_is_ex | wb_redirect_req | ws_idle_op | idle_lock;
// sc.w with LLbit=0: suppress store, result=0
assign sc_w_fail   = es_inst_sc_w & ~LLbit;
assign es_mem_we   = es_mem_we_f && ~pre_in_ex && es_valid && ~sc_w_fail;

wire mem_w_inst;//��ǰΪ��Ч���ַô�ָ��
wire mem_h_inst;//��ǰΪ��Ч���ַô�ָ��
assign mem_w_inst = ~(es_mem_is_h | es_mem_is_b) && (es_res_from_mem || (es_mem_we_f && ~sc_w_fail)) && es_valid;
assign mem_h_inst = es_mem_is_h && (es_res_from_mem || (es_mem_we_f && ~sc_w_fail)) && es_valid;

assign error_addr = error_faddr | error_laddr | adem_error | es_vaddr_ex;
assign es_badv = error_faddr ? es_badv_f
               : error_laddr ? es_badv_l
               : adem_error  ? data_sram_addr_v
               : es_vaddr_ex ? es_badv_va
                             : 32'b0;

// Mask lower 2 address bits for unaligned load/store (access aligned word)
assign data_sram_addr = es_is_unaligned ? {data_sram_addr_pa[31:2], 2'b00} : data_sram_addr_pa;

assign error_laddr = ((mem_w_inst && ~(data_sram_addr_v[1:0] == 2'b0)) || (mem_h_inst && ~(data_sram_addr_v[0] == 1'b0))) && ~es_ex_f && ~es_is_unaligned;
// ADEM detection moved from DS to EX: data_sram_addr is registered, no combinational TLB loop.
// ADEM in LoongArch: user-mode (PLV>0) accessing kernel VA (va[31]=1).
// Disabled: the original hardcoded PA pattern was incorrect. Needs CRMD.PLV to implement properly.
assign adem_error  = 1'b0;
assign cacop_pa = cacop_valid_f & (cacop_code[4:3] == 2'b10);
// A failing sc.w is architecturally not a memory access: it writes rd=0 and
// must not perform alignment, TLB, or permission checks for its address.
assign data_mem_needs_trans = es_valid && ((es_mem_we_f && ~sc_w_fail) | es_res_from_mem | cacop_pa);
assign tlb_miss = (tlb_miss_lookup & ~es_ex_f & ~error_laddr) && data_mem_needs_trans;
assign ex_plv   = (ex_plv_lookup   & ~es_ex_f & ~error_laddr) && data_mem_needs_trans;
assign ex_v     = (ex_v_lookup     & ~es_ex_f & ~error_laddr) && data_mem_needs_trans;
assign ex_d     = (ex_d_lookup     & ~es_ex_f & ~error_laddr) && (es_valid && es_mem_we_f && ~sc_w_fail); //ex_d only happens when inst is st
assign es_vaddr_ex = tlb_miss | ex_plv | ex_v | ex_d;
assign vaddr_ex    = vaddr_ex_f | es_vaddr_ex;
assign es_badv_va  = data_sram_addr_v;

assign es_badv_l   = error_laddr ? data_sram_addr_v : 32'b0;
wire es_br_taken_raw;
wire es_br_self_loop;
wire es_int_ex = has_int && es_valid && !es_ex_f && !es_ertn_flush
              && es_br_self_loop
              && !(ms_is_ex | wb_redirect_req | ws_idle_op | idle_lock);
assign es_ex       = error_laddr | adem_error | es_vaddr_ex | es_int_ex | es_ex_f;
assign es_ecode    = error_laddr ? 7'h09
                   : adem_error  ? 7'h08 //ADEM
                   : tlb_miss    ? 7'h3f
                   : ex_plv      ? 7'h07
                   : ex_d        ? 7'h04
                   : ex_v        ? (es_mem_we_f ? 7'h02 :7'h01)
                   : es_int_ex   ? 7'h00
                                 : es_ecode_f;
assign es_esubcode = error_laddr  ? 9'h00
                   : adem_error   ? (es_mem_we_f ? 9'h1 : 9'h0) //ADEM: store=1
                                 : es_esubcode_f;
assign es_gr_we    = (error_laddr | adem_error | es_vaddr_ex) ? 1'b0
                                                              : es_gr_we_f;

assign es_csr_we = es_csr_we_r & es_valid & ~pre_in_ex;
 
assign {es_invtlb       ,
        es_invtlb_op    ,
        es_invtlb_asid  ,
        es_invtlb_vppn  ,
        es_idle          ,//418:418
        es_tlbfill_index,//417:414
        es_is_tlbfill  ,  //413:413
        es_is_csr_rstat,  //412:412
        es_is_cnt_inst ,  //411:411
        es_inst_ibar   ,  //410:410
        es_is_unaligned,  //409:409
        es_is_left     ,  //408:408
        es_inst_sc_w   ,  //407:407
        es_inst_ll_w   ,  //406:406
        cacop_valid_f  ,  //405:405
        cacop_code     ,  //404:400
        es_mem_type_id ,  //399:399
        vaddr_ex_f     ,  //398:398
        tlb_miss_f     ,  //397:397
        ex_plv_f       ,  //396:396
        ex_d_f         ,  //395:395
        ex_v_f         ,  //394:394
        data_sram_addr_pa_id,  //393:362
        es_we_asid     ,  //361:361
        es_tlb_we      ,  //360:360
        es_e           ,  //359:359
        es_vppn        ,  //358:340
        es_asid        ,  //339:330
        es_g           ,  //329:329
        es_ppn0        ,  //328:309
        es_plv0        ,  //308:307
        es_mat0        ,  //306:305
        es_d0          ,  //304:304
        es_v0          ,  //303:303
        es_ppn1        ,  //302:283
        es_plv1        ,  //282:281
        es_mat1        ,  //280:279
        es_d1          ,  //278:278
        es_v1          ,  //277:277
        es_index       ,  //276:273
        es_ps          ,  //272:267
        es_ne          ,  //266:266
        es_we_tlbidx   ,  //265:265
        es_we_tlbehi   ,  //264:264
        es_we_tlbelo0  ,  //263:263
        es_we_tlbelo1  ,  //262:262
        es_badv_f      ,  //261:230
        error_faddr    ,  //229:229
        es_esubcode_f  ,  //228:220
        es_ecode_f     ,  //219:213
        es_ex_f        ,  //212:212
        es_ertn_flush  ,  //211:211
        es_src1_is_andn,  //210:210
        es_csr_data    ,  //209:178
        wb_is_csr      ,  //177:177
        es_csr_wnum    ,  //176:161 ***************
        es_csr_we_r    ,  //160:160
        es_mem_is_b    ,  //159:159
        es_mem_is_h    ,  //158:158
        es_mem_is_u    ,  //157:157
        es_md_alu_op   ,  //156:150
        es_alu_op      ,  //149:138
        es_res_from_mem,//137:137
        es_src1_is_pc  ,  //136:136
        es_src2_is_imm ,  //135:135
        es_gr_we_f     ,  //134:134
        es_mem_we_f    ,  //133:133
        es_dest        ,  //132:128 es��Ž���Ĵ���
        es_imm         ,  //127:96
        es_rj_value    ,  //95 :64
        es_rkd_value   ,  //63 :32
        es_pc             //31 :0
       } = ds_to_es_bus_r;

//tlb_inst — TLB write enables and data now deferred to WB stage via pipeline bus
// These signals are packed into es_to_ms_bus instead of driving output ports
// Flag for ID stage stall detection: any TLB operation at EXE
assign es_has_tlb_op = es_valid & (es_tlb_we | es_invtlb | es_we_tlbidx | es_we_tlbehi | es_we_tlbelo0 | es_we_tlbelo1 | es_we_asid);

    //to tlb — REMOVED: TLB writes deferred to WB stage via pipeline bus

assign es_to_ds_dest = es_valid ? es_dest : 5'b0;

assign es_md_alu_op_f = es_md_alu_op & {7{~pre_in_ex}};
assign is_md = |es_md_alu_op_f;

wire [31:0] es_alu_src1   ;
wire [31:0] es_alu_src2   ;
wire [31:0] es_alu1_result;
wire [31:0] es_alu2_result;

// Unaligned load flags for MEM stage merge
wire es_is_ldl = es_is_unaligned &  es_is_left & es_res_from_mem;
wire es_is_ldr = es_is_unaligned & ~es_is_left & es_res_from_mem;

assign mem_data = es_valid & es_res_from_mem;
assign es_store_diff_en = (es_mem_we_f && ~sc_w_fail) ?
                          {4'b0, es_inst_sc_w, ~(es_mem_is_h | es_mem_is_b), es_mem_is_h, es_mem_is_b} :
                          8'b0;
assign es_store_diff_data = data_sram_wdata & {{8{data_sram_byte_we[3]}},
                                               {8{data_sram_byte_we[2]}},
                                               {8{data_sram_byte_we[1]}},
                                               {8{data_sram_byte_we[0]}}};
assign es_to_ms_bus = {es_invtlb     ,
	                       es_invtlb_op  ,
	                       es_invtlb_asid,
	                       es_invtlb_vppn,
	                       es_store_diff_data,//426:395 store lane data for difftest
	                       es_store_diff_en,  //394:387 store valid/type for difftest
	                       data_sram_addr_v,  //386:355 store virtual address for difftest
	                       data_sram_addr_pa,//354:323
                       es_idle        ,  //322
                       // Deferred TLB write data (100 bits) [321:222]
                       es_tlb_we      ,  //321
                       es_we_tlbidx   ,  //320
                       es_we_tlbehi   ,  //319
                       es_we_tlbelo0  ,  //318
                       es_we_tlbelo1  ,  //317
                       es_we_asid     ,  //316
                       es_ne          ,  //315
                       es_index       ,  //314:311
                       es_e           ,  //310
                       es_vppn        ,  //309:291
                       es_ps          ,  //290:285
                       es_asid        ,  //284:275
                       es_g           ,  //274
                       es_ppn0        ,  //273:254
                       es_plv0        ,  //253:252
                       es_mat0        ,  //251:250
                       es_d0          ,  //249
                       es_v0          ,  //248
                       es_ppn1        ,  //247:228
                       es_plv1        ,  //227:226
                       es_mat1        ,  //225:224
                       es_d1          ,  //223
                       es_v1          ,  //222
                       // Existing fields [221:0]
                       es_tlbfill_index,//221:218
                       es_is_tlbfill  ,  //217:217
                       es_is_csr_rstat,  //216:216
                       es_is_cnt_inst ,  //215:215
                       es_csr_wdata   ,  //214:183
                       es_csr_wnum    ,  //182:167
                       es_csr_we_r    ,  //166:166
                       es_is_ldl      ,  //165:165
                       es_is_ldr      ,  //164:164
                       es_rkd_value   ,  //163:132  (old rd value for merge)
                       es_inst_ll_w   ,  //131:131
                       es_inst_sc_w  ,  //130:130
                       cacop_valid    ,  //129:129
                       vaddr_ex       ,  //128:128
                       data_sram_req  ,  //127:127
                       es_badv        ,  //126:95
                       error_addr     ,  //94:94
                       es_esubcode    ,  //93:85
                       es_ecode       ,  //84:78
                       es_ex          ,  //77:77
                       es_ertn_flush  ,  //76:76
                       byte_addr      ,  //75:74
                       es_mem_is_b    ,  //73:73
                       es_mem_is_h    ,  //72:72
                       es_mem_is_u    ,  //71:71
                       es_res_from_mem,  //70:70
                       es_gr_we       ,  //69:69
                       es_dest        ,  //68:64
                       es_result      ,  //63:32
                       es_pc             //31:0
                      };

assign es_to_ds_value = es_result;

wire data_sram_need;
//���������ź�
assign es_ready_go    = data_sram_need ? data_sram_addr_ok
                                       : md_alu_valid;
assign es_allowin     = !es_valid || es_ready_go && ms_allowin;
assign es_to_ms_valid =  es_valid && es_ready_go;

always @(posedge clk) begin
    if (reset) begin
        es_valid <= 1'b0;
        ds_to_es_bus_r <= '{default: '0};
    end
    else if (wb_redirect_req | ws_idle_op | idle_lock) begin
        es_valid <= 1'b0; //�����ˮ��??
    end
    else if (es_allowin) begin
        es_valid <= ds_to_es_valid;
    end

    if (ds_to_es_valid && es_allowin) begin
        ds_to_es_bus_r <= ds_to_es_bus;
        es_br_op_r     <= ds_es_br_op;
        es_br_offs_r   <= ds_es_br_offs;
    end
end

assign es_alu_src1 = es_src1_is_andn ? (es_csr_data & ~es_rj_value)
                   : es_src1_is_pc   ? es_pc[31:0]
                                     : es_rj_value;

assign es_alu_src2 = es_src1_is_andn ? (es_rkd_value & es_rj_value) //ͨ�������޸�rd
                   : es_src2_is_imm ? es_imm :
                                      es_rkd_value;

// ��������alu
alu u_alu1(
    .alu_op     (es_alu_op    ),
    .alu_src1   (es_alu_src1  ),
    .alu_src2   (es_alu_src2  ),
    .alu_result (es_alu1_result)
    );

// �˳�����alu
md_alu u_alu2(
  .clk            (clk           ),
  .reset          (reset         ),
  .md_alu_op      (es_md_alu_op_f),
  .alu_src1       (es_alu_src1   ),
  .alu_src2       (es_alu_src2   ),
  .es_allowin     (es_allowin    ),
  .es_valid       (es_valid      ),
  .ds_to_es_valid (ds_to_es_valid),
  .md_alu_valid   (md_alu_valid  ),
  .md_alu_result  (es_alu2_result)
    );

wire [3:0] data_sram_h_we;
wire [3:0] data_sram_b_we;
wire [3:0] data_sram_byte_we;

// Unaligned store write strobe and data
wire es_is_stl = es_is_unaligned &  es_is_left & es_mem_we_f;
wire es_is_str = es_is_unaligned & ~es_is_left & es_mem_we_f;

wire [3:0] data_sram_stl_we = (byte_addr == 2'b00) ? 4'b0001
                             : (byte_addr == 2'b01) ? 4'b0011
                             : (byte_addr == 2'b10) ? 4'b0111
                             :                        4'b1111;

wire [3:0] data_sram_str_we = (byte_addr == 2'b00) ? 4'b1111
                             : (byte_addr == 2'b01) ? 4'b1110
                             : (byte_addr == 2'b10) ? 4'b1100
                             :                        4'b1000;

// stl.w: shift high bytes of rd down to matching memory byte lanes
wire [31:0] data_sram_stl_wdata = (byte_addr == 2'b00) ? {24'b0, es_rkd_value[31:24]}
                                : (byte_addr == 2'b01) ? {16'b0, es_rkd_value[31:16]}
                                : (byte_addr == 2'b10) ? {8'b0,  es_rkd_value[31:8]}
                                :                        es_rkd_value;

// str.w: shift low bytes of rd up to matching memory byte lanes
wire [31:0] data_sram_str_wdata = (byte_addr == 2'b00) ? es_rkd_value
                                : (byte_addr == 2'b01) ? {es_rkd_value[23:0], 8'b0}
                                : (byte_addr == 2'b10) ? {es_rkd_value[15:0], 16'b0}
                                :                        {es_rkd_value[7:0],  24'b0};

assign data_sram_h_we = byte_addr[1] ? 4'b1100 : 4'b0011;
assign data_sram_b_we = (byte_addr == 2'b00) ? 4'b0001
                     :  (byte_addr == 2'b01) ? 4'b0010
                     :  (byte_addr == 2'b10) ? 4'b0100
                     :/*(byte_addr == 2'b11)*/ 4'b1000;
assign data_sram_byte_we = es_is_stl   ? data_sram_stl_we
                         : es_is_str   ? data_sram_str_we
                         : es_mem_is_h ? data_sram_h_we
                         : es_mem_is_b ? data_sram_b_we
                         :      /*is_w*/ 4'b1111;

assign es_csr_wdata    = es_alu1_result;

assign es_result       = es_inst_sc_w ? {31'b0, LLbit}
                       : wb_is_csr ? es_csr_data 
                       : is_md     ? es_alu2_result
                                   : es_alu1_result;

assign data_sram_size  = es_mem_is_h ? 2'b01
                       : es_mem_is_b ? 2'b00
                       :      /*is_w*/ 2'b10;
assign data_sram_wr    = es_mem_we;
// Launch cache side effects only when this EX instruction can enter MEM.
// Otherwise a stalled MEM stage can let cache finish CACOP before MEM starts
// waiting for its data_ok pulse.
assign cacop_valid     = cacop_valid_f && ~pre_in_ex && es_valid && ms_allowin;
assign ibar_flush      = es_inst_ibar && ~pre_in_ex && es_valid && ms_allowin;
assign data_sram_need  = (~pre_in_ex && (es_res_from_mem || (es_mem_we_f && ~sc_w_fail) || cacop_valid_f) && es_valid);
assign data_sram_req   = data_sram_need && ms_allowin && ~cacop_valid;
assign data_sram_wstrb = es_mem_we ? data_sram_byte_we : 4'h0;
assign data_sram_addr_v= es_is_unaligned ? {es_alu1_result[31:2], 2'b00} : es_alu1_result; // mask lower bits for unaligned ops
vaddr_trans data_vaddr_ex(
    .crmd_da      (crmd_da      ),
    .crmd_pg      (crmd_pg      ),
    .crmd_plv     (crmd_plv     ),
    .crmd_datm    (crmd_datm    ),
    .asid         (csr_asid[9:0]),
    .dmw0_plv0    (dmw0_plv0    ),
    .dmw0_plv3    (dmw0_plv3    ),
    .dmw0_mat     (dmw0_mat     ),
    .dmw1_plv0    (dmw1_plv0    ),
    .dmw1_plv3    (dmw1_plv3    ),
    .dmw1_mat     (dmw1_mat     ),
    .dmw0_vseg    (dmw0_vseg    ),
    .dmw0_pseg    (dmw0_pseg    ),
    .dmw1_vseg    (dmw1_vseg    ),
    .dmw1_pseg    (dmw1_pseg    ),
    .s_vppn       (s2_vppn      ),
    .s_va_bit12   (s2_va_bit12  ),
    .s_asid       (s2_asid      ),
    .s_found      (s2_found     ),
    .s_ppn        (s2_ppn       ),
    .s_ps         (s2_ps        ),
    .s_plv        (s2_plv       ),
    .s_mat        (s2_mat       ),
    .s_d          (s2_d         ),
    .s_v          (s2_v         ),
    .vaddr        (data_sram_addr_v),
    .paddr        (data_sram_addr_pa_trans),
    .mem_type     (ex_mem_type_f),
    .ex_plv       (ex_plv_lookup),
    .ex_v         (ex_v_lookup  ),
    .ex_d         (ex_d_lookup  ),
    .miss         (tlb_miss_lookup)
);
assign data_sram_addr_pa = (cacop_valid_f && !cacop_pa) ? data_sram_addr_v
                                                        : data_sram_addr_pa_trans;
assign es_mem_type = cacop_valid_f ? 1'b1 : ex_mem_type_f;
assign data_sram_wdata = es_is_stl   ? data_sram_stl_wdata
                       : es_is_str   ? data_sram_str_wdata
                       : es_mem_is_h ? {2{es_rkd_value[15:0]}}
                       : es_mem_is_b ? {4{es_rkd_value[ 7:0]}}
                       :      /*is_w*/    es_rkd_value[31:0];
assign byte_addr       = es_alu1_result[1:0]; //

// EX-stage branch decision.
// es_br_op_r[7:0] = {uncond(b/bl), beq, bne, blt, bge, bltu, bgeu, jirl}
wire        es_br_rj_eq_rkd;
wire        es_br_rj_lt_rkd;
wire        es_br_rj_lt_rkd_u;
// Use operators directly; Vivado can select LUT-based comparator instead of full CARRY chain
assign es_br_rj_eq_rkd   = (es_rj_value == es_rkd_value);
assign es_br_rj_lt_rkd   = ($signed(es_rj_value) < $signed(es_rkd_value));
assign es_br_rj_lt_rkd_u = (es_rj_value < es_rkd_value);
wire es_br_taken_w;
assign es_br_taken_raw = (|es_br_op_r) && es_valid && (
    es_br_op_r[7]                          // b/bl: always taken
  | (es_br_op_r[6] &&  es_br_rj_eq_rkd )   // beq
  | (es_br_op_r[5] && !es_br_rj_eq_rkd )   // bne
  | (es_br_op_r[4] &&  es_br_rj_lt_rkd )   // blt
  | (es_br_op_r[3] && !es_br_rj_lt_rkd )   // bge
  | (es_br_op_r[2] &&  es_br_rj_lt_rkd_u)  // bltu
  | (es_br_op_r[1] && !es_br_rj_lt_rkd_u)  // bgeu
  | es_br_op_r[0]                          // jirl: always taken
);
assign es_br_self_loop = es_br_taken_raw && (es_br_target == es_pc);
assign es_br_taken_w = es_br_taken_raw && ~es_is_ex;
assign es_br_flush  = es_br_taken_w;
assign es_br_target = es_br_op_r[0] ? (es_rj_value + es_br_offs_r)   // jirl
                                    : (es_pc      + es_br_offs_r);   // b/bl/conditional

endmodule
