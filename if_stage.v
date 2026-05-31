`include "mycpu.h"

module if_stage(
    input  wire                        clk            ,
    input  wire                        reset          ,
    //allwoin
    input  wire                        ds_allowin     ,
    //brbus
    input  wire[`BR_BUS_WD       -1:0] br_bus         ,
    //to ds
    output wire                        fs_to_ds_valid ,
    output wire[`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus   ,
    //inst sram interface
    output wire       inst_sram_req  ,
    output wire       inst_sram_wr   ,
    output wire[ 3:0] inst_sram_wstrb,
    output wire[ 1:0] inst_sram_size ,
    output wire[31:0] inst_sram_addr ,
    output wire[31:0] inst_sram_wdata,
    input  wire[31:0] inst_sram_rdata,
    input  wire       inst_sram_addr_ok,
    input  wire       inst_sram_data_ok,
    input  wire       axi_bridge_busy  ,
    //exceptions
    input  wire       is_ex          ,
    input  wire[31:0] ex_entry       ,
    // IDLE support: hold pipeline during low-power wait
    input  wire       has_int        ,
    input  wire       ws_idle_op     ,
    input  wire[31:0] idle_entry     ,
    input  wire       idle_lock      ,
    //Vaddr
    input  wire         crmd_da ,
    input  wire         crmd_pg ,
    input  wire [ 1:0]  crmd_plv,
    input  wire [ 9:0]  asid    ,
    // dmw
    input  wire         dmw0_plv0,
    input  wire         dmw0_plv3,
    input  wire         dmw1_plv0,
    input  wire         dmw1_plv3,
    input  wire [ 2:0]  dmw0_vseg,
    input  wire [ 2:0]  dmw0_pseg,
    input  wire [ 2:0]  dmw1_vseg,
    input  wire [ 2:0]  dmw1_pseg,
    // tlb
    output wire [18:0]  s0_vppn    ,
    output wire         s0_va_bit12,
    output wire [ 9:0]  s0_asid    ,
    input  wire         s0_found   ,
    input  wire [19:0]  s0_ppn     ,
    input  wire [ 5:0]  s0_ps      ,
    input  wire [ 1:0]  s0_plv     ,
    input  wire [ 1:0]  s0_mat     ,
    input  wire         s0_d       ,
    input  wire         s0_v       ,
    // vaddr cancel
    input  wire         va_cancel  ,
    input  wire [31:0]  va_cancel_entry,
    // EX-stage deferred branch: when branch needs EX forwarding,
    // decision is delayed one cycle; redirect arrives here.
    input  wire         es_br_flush    ,
    input  wire [31:0]  es_br_target_in
);

wire        to_fs_valid;
wire        pre_ready_go;
reg         fs_valid;
wire        fs_ready_go;
wire        fs_allowin;

wire        ex_plv;
//wire        ex_d; // if_stage no st, so no ex_d
wire        ex_v;
wire        tlb_miss;
wire        fetch_vaddr_ex;
wire [ 6:0] fetch_ecode;

wire [31:0] seq_pc;
wire [31:0] nextpc;
wire [31:0] next_paddr;

wire        br_taken;
wire [31:0] br_target;

wire [31:0] fs_inst;
reg  [31:0] fs_pc;

wire        fetch_error_faddr;
wire        fetch_priv_adef;
// wire        fetch_paddr_hole_adef;
reg         fs_vaddr_ex;
reg  [ 6:0] fs_ecode;
reg         fs_error_faddr;
reg  [31:0] fs_badv;

//�쳣����ݴ�?
wire       fs_ex;
wire[31:0] fs_ex_entry;
reg        fs_ex_valid;
reg [31:0] fs_ex_entry_r;
reg  ex_throw;
reg  fs_ready_go_r;
wire redirect_flush;
wire inst_req_fire;
reg  inst_req_pending;
wire inst_req_unreturned;
wire inst_data_ok_clean;

assign redirect_flush = is_ex | ws_idle_op | va_cancel | es_br_flush;
assign inst_req_fire  = inst_sram_req && inst_sram_addr_ok;

always @(posedge clk) begin
    if(reset) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_sram_data_ok) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_req_fire) begin
        inst_req_pending <= 1'b1;
    end
end

assign inst_req_unreturned = inst_req_pending;
assign inst_data_ok_clean  = inst_sram_data_ok && !ex_throw
                           && !(redirect_flush && inst_req_unreturned);

always @(posedge clk) begin
    if(reset) begin
        fs_ex_valid <= 1'b0;
        fs_ex_entry_r <= 32'b0;
    end
    else if(is_ex && ~pre_ready_go) begin
        // Exceptions/ERTN/refetch redirects must override any older deferred redirect.
        fs_ex_valid <= 1'b1;
        fs_ex_entry_r <= ex_entry;
    end
    else if(~fs_ex_valid && idle_lock) begin
        // IDLE lock: save idle_entry so pipeline resumes from correct PC
        // after interrupt wakes CPU from idle.
        fs_ex_valid <= 1'b1;
        fs_ex_entry_r <= idle_entry;
    end
    else if(~fs_ex_valid && ws_idle_op && ~pre_ready_go) begin
        fs_ex_valid <= 1'b1;
        fs_ex_entry_r <= idle_entry;
    end
    else if(~fs_ex_valid && va_cancel && ~pre_ready_go) begin
        fs_ex_valid <= 1'b1;
        fs_ex_entry_r <= va_cancel_entry;
    end
    else if(~fs_ex_valid && es_br_flush && ~pre_ready_go) begin
        // EX-stage deferred branch: save target for redirect
        fs_ex_valid <= 1'b1;
        fs_ex_entry_r <= es_br_target_in;
    end
    else if(fs_ex_valid && pre_ready_go) begin
        fs_ex_valid <= 1'b0;
    end
end

assign fs_ex       = fs_ex_valid | is_ex | ws_idle_op | va_cancel | es_br_flush;
assign fs_ex_entry = is_ex       ? ex_entry
                   : fs_ex_valid ? fs_ex_entry_r
                   : ws_idle_op  ? idle_entry
                   : es_br_flush ? es_br_target_in
                                 : va_cancel_entry;

wire ext_case1;
wire ext_case2;
assign ext_case1 = redirect_flush && inst_req_unreturned;
assign ext_case2 = redirect_flush && fs_valid && ~fs_ready_go;

always @(posedge clk) begin
    if(reset) begin
        ex_throw <= 1'b0;
    end
    else if(ext_case2 | ext_case1) begin
        // If data_ok arrives the same cycle as exception, don't set ex_throw
        ex_throw <= ~inst_sram_data_ok;
    end
    else if(ex_throw & inst_sram_data_ok) begin
        ex_throw <= 1'b0;
    end
end

always @(posedge clk) begin
    if(reset) begin
        fs_ready_go_r <= 1'b0;
    end
    else if(fs_ex) begin
        fs_ready_go_r <= 1'b0;
    end
    else if(ex_throw) begin
        fs_ready_go_r <= fs_ready_go;
    end
    else if(fs_ready_go_r) begin
        fs_ready_go_r <= 1'b0;
    end
end

//to_ds bus�ݴ�
reg  [`FS_TO_DS_BUS_WD-1:0] fs_to_ds_bus_r;
reg                       fs_to_ds_bus_r_valid;

reg [`BR_BUS_WD -1:0] br_bus_r;
reg                   br_bus_r_valid;

assign {br_taken,br_target} = br_bus_r_valid ? br_bus_r : br_bus;

always @(posedge clk) begin
    if(reset | fs_ex | ex_throw) begin
        fs_to_ds_bus_r <= 32'b0;
        fs_to_ds_bus_r_valid <= 1'b0;
    end
    else if(fs_ready_go && ~ds_allowin) begin
        fs_to_ds_bus_r <= fs_to_ds_bus;
        fs_to_ds_bus_r_valid <= 1'b1;
    end
    else if(ds_allowin) begin
        fs_to_ds_bus_r_valid <= 1'b0;
    end
end

// br_bus �ݴ�
reg  bd_done; //br_delay �ӳٲ�
wire bd_case1; // ָ����Ч����������
wire bd_case2; // ָ����Ч����������
assign bd_case1 = ~fs_valid && (pre_ready_go & fs_allowin);
assign bd_case2 = fs_valid && ~(pre_ready_go & fs_allowin);
always @(posedge clk) begin
    if(reset | fs_ex) begin
        bd_done <= 1'b0;
    end
    else if(br_taken && ~bd_done &&(bd_case1 | bd_case2)) begin
        bd_done <= 1'b1;
    end
    else if(bd_done && (pre_ready_go & fs_allowin))begin
        bd_done <= 1'b0;
    end
end

always @(posedge clk) begin
    if(reset | fs_ex) begin
        br_bus_r_valid<=1'b0;
    end
    else if(br_bus[32] && ds_allowin && ~(fs_valid & pre_ready_go & fs_allowin))begin
        br_bus_r<=br_bus;
        br_bus_r_valid<=1'b1;
    end
    else if(bd_done && pre_ready_go && fs_allowin) begin
        br_bus_r_valid<=1'b0;
    end
end

assign fs_to_ds_bus = fs_to_ds_bus_r_valid ? fs_to_ds_bus_r
                    : {fs_vaddr_ex  ,//104:104
                       fs_ecode     ,//103:97
                       fs_badv      ,//96:65
                       fs_error_faddr,//64:64
                       fs_inst      ,//63:32
                       fs_pc         //31:0
                       };

// pre-IF stage
reg         error_faddr_r;
reg  [31:0] fetch_fault_pc_r;
always @(posedge clk) begin
    if(reset) begin
        error_faddr_r <=  1'b0;
        fetch_fault_pc_r <= 32'b0;
    end
    else begin
        error_faddr_r <= fetch_error_faddr | fetch_vaddr_ex;
        fetch_fault_pc_r <= nextpc;
    end
end

assign to_fs_valid  = ~reset & pre_ready_go;
assign pre_ready_go = ~ext_case1 && (inst_sram_req & inst_sram_addr_ok);//ext_case1ʱ����ready_go

assign seq_pc = fs_pc + 3'h4;
assign nextpc = fs_ex       ? fs_ex_entry
              : br_taken && (fs_valid | bd_done) ? br_target
              : error_faddr_r ? fetch_fault_pc_r
                              : seq_pc;
// Architectural fetch ADEF is based on the virtual PC.  Do not turn physical
// decode holes into CPU ADEF here: NEMU/difftest does not model board-specific
// address holes as architectural IF exceptions, and doing so can mask TLBR/PIF/PPI.
// Keep the old board-hole check visible for future work.  If we need this
// protection later, it should guard/handle the SRAM request after translation,
// not be ORed into fetch_error_faddr as an architectural ADEF source.
// assign fetch_paddr_hole_adef = ~fs_ex && (next_paddr[31:8] == 24'h00f000);
assign fetch_priv_adef      = ~fs_ex && (crmd_plv != 2'b00) && nextpc[31];
assign fetch_error_faddr = ~(nextpc[1:0] == 2'b00) | fetch_priv_adef;
assign fetch_vaddr_ex = (tlb_miss | ex_v | ex_plv) && ~fetch_error_faddr;
assign fetch_ecode = tlb_miss ? 7'h3f
                   : ex_v     ? 7'h03
                   : ex_plv   ? 7'h07
                              : 7'h00;

// vaddr trans
vaddr_trans inst_vaddr(
    .crmd_da      (crmd_da   ),
    .crmd_pg      (crmd_pg   ),
    .crmd_plv     (crmd_plv  ),
    .crmd_datm    (2'b0      ),
    .asid         (asid      ),
    //dmw
    .dmw0_plv0    (dmw0_plv0 ),
    .dmw0_plv3    (dmw0_plv3 ),
    .dmw0_mat     (2'b0      ),
    .dmw1_plv0    (dmw1_plv0 ),
    .dmw1_plv3    (dmw1_plv3 ),
    .dmw1_mat     (2'b0      ),
    .dmw0_vseg    (dmw0_vseg ),
    .dmw0_pseg    (dmw0_pseg ),
    .dmw1_vseg    (dmw1_vseg ),
    .dmw1_pseg    (dmw1_pseg ),
    //tlb
    .s_vppn       (s0_vppn    ),
    .s_va_bit12   (s0_va_bit12),
    .s_asid       (s0_asid    ),
    .s_found      (s0_found   ),
    .s_ppn        (s0_ppn     ),
    .s_ps         (s0_ps      ),
    .s_plv        (s0_plv     ),
    .s_mat        (s0_mat     ),
    .s_d          (s0_d       ),
    .s_v          (s0_v       ),
    //addr
    .vaddr        (nextpc    ),
    .paddr        (next_paddr),
    .mem_type     (          ),
    .ex_plv       (ex_plv    ),
    .ex_v         (ex_v      ),
    .ex_d         (          ),
    .miss         (tlb_miss  )
);

always @(posedge clk) begin
    if (reset) begin
        fs_vaddr_ex     <= 1'b0;
        fs_ecode        <= 7'b0;
        fs_error_faddr  <= 1'b0;
        fs_badv         <= 32'b0;
    end
    else if (to_fs_valid & fs_allowin) begin
        fs_vaddr_ex     <= fetch_vaddr_ex;
        fs_ecode        <= fetch_ecode;
        fs_error_faddr  <= fetch_error_faddr;
        // BADV is only meaningful when fs_error_faddr/fs_vaddr_ex is set.
        // Storing nextpc unconditionally avoids a long "exception ? nextpc : 0"
        // cone being mapped onto this register's synchronous reset pin.
        fs_badv         <= nextpc;
    end
end
// IF stage
//���������źţ�
assign fs_ready_go    = fs_ready_go_r || (inst_data_ok_clean | fs_to_ds_bus_r_valid);
assign fs_allowin     = (!fs_valid || fs_ready_go & ds_allowin) && ~ex_throw;
assign fs_to_ds_valid =  fs_valid & fs_ready_go;
always @(posedge clk) begin
    if (reset) begin
        fs_valid <= 1'b0;
    end
    else if(redirect_flush) begin
        fs_valid <= 1'b0;
    end
    else if (fs_allowin) begin
        fs_valid <= to_fs_valid;
    end

    if (reset) begin
        fs_pc <= 32'h1bfffffc;  //trick: to make nextpc be 0x1c000000 during reset
    end
    else if (to_fs_valid & fs_allowin) begin
        fs_pc <= nextpc;
    end
end

// Block fetch during exception/IDLE: CSR CRMD update is non-blocking,
// so vaddr_trans would use stale PG/DA mode for the exception entry.
assign inst_sram_req   = fs_allowin && ~redirect_flush && ~idle_lock
                       && ~inst_req_pending;
assign inst_sram_wr    = 1'b0;
assign inst_sram_wstrb = 4'h0;
assign inst_sram_size  = 2'h2;
assign inst_sram_addr  = next_paddr;
assign inst_sram_wdata = 32'b0;

assign fs_inst         = inst_sram_rdata;

endmodule
