`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"
// MEM级：等待load/cache返回，完成load数据扩展，并把CSR/TLB副作用载荷继续送到WB精确提交。
// TLB字段只在本级透传和冒险标记中使用，集中放在“TLB管理字段裁剪边界”附近，方便后续宏裁剪。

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
    output wire                        ms_slot1_rf_we   ,
    output wire[4                  :0] ms_slot1_rf_waddr,
    output wire[31                 :0] ms_slot1_rf_wdata,
    output wire                        ms_ld_valid    ,
    //ex
    input  wire                        wb_redirect_req          ,
    input  wire                        ws_idle_op     ,
    output wire                        ms_is_ex       ,
    // 透传CSR写信息给ID做冒险判断
    output wire                        ms_csr_we      ,
    output wire[15:0]                  ms_csr_wnum    ,
    // TLB operation flag for stall detection at ID stage
    output wire                        ms_has_tlb_op
`ifdef SIMULATION
    ,
    output wire                        verify_slot1_kill_valid,
    output wire [31:0]                 verify_slot1_kill_id,
    output wire [15:0]                 verify_slot1_kill_generation
`endif
`ifdef MYCPU_ENABLE_PERF_COUNTER
    ,
    // 性能计数事件：只提供组合脉冲，真正计数器集中在core里。
    output wire                        perf_mem_wait_data_ok,
    output wire                        perf_data_req_wait_data_ok,
    output wire                        perf_load_wait_data_ok,
    output wire                        perf_store_wait_data_ok,
    output wire                        perf_uncached_wait_data_ok,
    output wire                        perf_store_wait_total,
    output wire                        perf_mem_complete_backpressure,
    output wire                        perf_ms_load_cached,
    output wire                        perf_ms_load_uncached,
    output wire                        perf_io_confreg_wait,
    output wire                        perf_io_timer_wait,
    output wire                        perf_io_uart_wait,
    output wire                        perf_io_other_wait
`endif
);

reg         ms_valid;
wire        ms_ready_go;

es_to_ms_bus_t es_to_ms_bus_r;
wire [31:0] ms_data_addr_pa = es_to_ms_bus_r.data_addr_pa;
wire        ms_res_from_mem = es_to_ms_bus_r.res_from_mem;
wire        ms_gr_we = es_to_ms_bus_r.gr_we;
wire [ 4:0] ms_dest = es_to_ms_bus_r.dest;
wire [31:0] ms_alu_result = es_to_ms_bus_r.result;
wire [31:0] ms_pc = es_to_ms_bus_r.pc;

wire [1:0] ms_byte_addr = es_to_ms_bus_r.byte_addr;
wire       ms_load_is_b = es_to_ms_bus_r.mem_is_b;
wire       ms_load_is_h = es_to_ms_bus_r.mem_is_h;
wire       ms_load_is_u = es_to_ms_bus_r.mem_is_u;

wire        ms_ertn_flush;
wire        ms_ex;
wire        ms_ertn_flush_t = es_to_ms_bus_r.ertn_flush;
wire        ms_ex_t = es_to_ms_bus_r.ex;
wire [5:0]  ms_ecode = es_to_ms_bus_r.ecode;
wire [8:0]  ms_esubcode = es_to_ms_bus_r.esubcode;
wire [31:0] ms_badv = es_to_ms_bus_r.badv;
wire        error_addr = es_to_ms_bus_r.error_addr;
wire        vaddr_ex = es_to_ms_bus_r.vaddr_ex;

wire        ms_is_cnt_inst = es_to_ms_bus_r.is_cnt_inst;
wire        ms_is_csr_rstat = es_to_ms_bus_r.is_csr_rstat;

// MEM级在等待data_ok且WB暂时不接收时，用这个寄存器暂存将要送往WB的总线。
wire        ms_sram_req = es_to_ms_bus_r.sram_req;
wire        ms_data_mem_type = es_to_ms_bus_r.data_mem_type;
ms_to_ws_bus_t ms_to_ws_bus_r;
ms_to_ws_bus_t ms_to_ws_bus_pack;
reg[                31:0] ms_to_ds_value_r;
reg                       ms_bus_reg_valid;

wire cacop_valid = es_to_ms_bus_r.cacop_valid;

wire ms_inst_ll_w = es_to_ms_bus_r.inst_ll_w;
wire ms_inst_sc_w = es_to_ms_bus_r.inst_sc_w;

wire        ms_idle = es_to_ms_bus_r.idle;

// CSR写信息透传给ID做RAW冒险判断；真正写CSR仍在WB提交。
wire        ms_csr_we_r = es_to_ms_bus_r.csr_we;
wire [15:0] ms_csr_wnum_r = es_to_ms_bus_r.csr_wnum;
wire [31:0] ms_csr_wdata = es_to_ms_bus_r.csr_wdata;
wire [31:0] ms_st_data = es_to_ms_bus_r.store_diff_data;
wire [ 7:0] ms_inst_st_en = es_to_ms_bus_r.store_diff_en;
wire [31:0] ms_st_vaddr = es_to_ms_bus_r.st_vaddr;

always @(posedge clk)begin
    if(reset) begin
        ms_to_ws_bus_r   <= '{default: '0};
        ms_to_ds_value_r <= 32'b0;
        ms_bus_reg_valid <= 1'b0;
    end
    else if((ms_sram_req | cacop_valid) && ms_ready_go & ~ws_allowin) begin//只有sram和cacop的结果值得存
        ms_to_ws_bus_r   <= ms_to_ws_bus;
        ms_to_ds_value_r <= ms_to_ds_value;
        ms_bus_reg_valid <= 1'b1;
    end
    else if((ms_sram_req | cacop_valid) && ws_allowin) begin
        ms_bus_reg_valid <= 1'b0;
    end
end

// MEM级存在会冲刷更年轻指令的事件：异常或ERTN。必须用ms_valid门控，
// 否则MEM被冲空后，旧流水线bus里残留的ex位可能继续影响ID/EX副作用判断。
assign ms_is_ex    = ms_valid && (ms_ex | ms_ertn_flush);
assign ms_csr_we  = ms_csr_we_r & ms_valid;
assign ms_csr_wnum = ms_csr_wnum_r;

// 如果MEM级是load，需要等data_ok后结果才可前递；非load结果已经在EX算好。
assign ms_ld_valid = ~(ms_res_from_mem) | data_sram_data_ok;//本意是数据是否可以前递

// 更老的异常/IDLE提交会冲掉当前MEM级异常载荷，避免重复向WB提交。
assign ms_ex         = ~(wb_redirect_req | ws_idle_op) & ms_ex_t;
assign ms_ertn_flush = ~(wb_redirect_req | ws_idle_op) & ms_ertn_flush_t;//指的是ertn指令

assign ms_to_ds_dest = ms_valid ? ms_dest : 5'b0;

wire [31:0] mem_result;
wire [31:0] ms_final_result;

assign ms_to_ws_bus = ms_bus_reg_valid ? ms_to_ws_bus_r
                                        : ms_to_ws_bus_pack;

// MEM -> WB流水线总线。逐字段赋值后，新增/裁剪字段时不再需要人工维护位宽注释。
assign ms_to_ws_bus_pack.st_data       = ms_st_data;
assign ms_to_ws_bus_pack.inst_st_en    = ms_inst_st_en;
assign ms_to_ws_bus_pack.st_vaddr      = ms_st_vaddr;
assign ms_to_ws_bus_pack.data_addr_pa  = ms_data_addr_pa;
assign ms_to_ws_bus_pack.data_request_generation = es_to_ms_bus_r.data_request_generation;
assign ms_to_ws_bus_pack.data_request_valid      = es_to_ms_bus_r.data_request_valid;
assign ms_to_ws_bus_pack.data_mem_type = ms_data_mem_type;
assign ms_to_ws_bus_pack.res_from_mem  = ms_res_from_mem;
assign ms_to_ws_bus_pack.idle          = ms_idle;
assign ms_to_ws_bus_pack.is_csr_rstat  = ms_is_csr_rstat;
assign ms_to_ws_bus_pack.is_cnt_inst   = ms_is_cnt_inst;
assign ms_to_ws_bus_pack.csr_wdata     = ms_csr_wdata;
assign ms_to_ws_bus_pack.csr_wnum      = ms_csr_wnum_r;
assign ms_to_ws_bus_pack.csr_we        = ms_csr_we_r;
assign ms_to_ws_bus_pack.inst_ll_w     = ms_inst_ll_w;
assign ms_to_ws_bus_pack.inst_sc_w     = ms_inst_sc_w;
assign ms_to_ws_bus_pack.vaddr_ex      = vaddr_ex;
assign ms_to_ws_bus_pack.badv          = ms_badv;
assign ms_to_ws_bus_pack.error_addr    = error_addr;
assign ms_to_ws_bus_pack.esubcode      = ms_esubcode;
assign ms_to_ws_bus_pack.ecode         = ms_ecode;
assign ms_to_ws_bus_pack.ex            = ms_ex;
assign ms_to_ws_bus_pack.ertn_flush    = ms_ertn_flush;
assign ms_to_ws_bus_pack.gr_we         = ms_gr_we;
assign ms_to_ws_bus_pack.dest          = ms_dest;
assign ms_to_ws_bus_pack.final_result  = ms_final_result;
assign ms_to_ws_bus_pack.pc            = ms_pc;
assign ms_to_ws_bus_pack.slot1_valid    = es_to_ms_bus_r.slot1_valid && !ms_ex;
assign ms_to_ws_bus_pack.ooo_tag        = es_to_ms_bus_r.ooo_tag;
assign ms_to_ws_bus_pack.slot1_ooo_tag  = es_to_ms_bus_r.slot1_ooo_tag;
`ifdef SIMULATION
assign ms_to_ws_bus_pack.slot1_verify_id         = es_to_ms_bus_r.slot1_verify_id;
assign ms_to_ws_bus_pack.slot1_verify_generation = es_to_ms_bus_r.slot1_verify_generation;
assign ms_to_ws_bus_pack.inst                    = es_to_ms_bus_r.inst;
`endif
assign ms_to_ws_bus_pack.slot1_pc       = es_to_ms_bus_r.slot1_pc;
assign ms_to_ws_bus_pack.slot1_inst     = es_to_ms_bus_r.slot1_inst;
assign ms_to_ws_bus_pack.slot1_rf_we    = es_to_ms_bus_r.slot1_rf_we;
assign ms_to_ws_bus_pack.slot1_rf_waddr = es_to_ms_bus_r.slot1_rf_waddr;
assign ms_to_ws_bus_pack.slot1_rf_wdata = es_to_ms_bus_r.slot1_rf_wdata;

assign ms_to_ds_value = ms_bus_reg_valid ? ms_to_ds_value_r
                                         : ms_final_result;
assign ms_slot1_rf_we = ms_valid && es_to_ms_bus_r.slot1_valid
                      && es_to_ms_bus_r.slot1_rf_we && !ms_ex;
assign ms_slot1_rf_waddr = es_to_ms_bus_r.slot1_rf_waddr;
assign ms_slot1_rf_wdata = es_to_ms_bus_r.slot1_rf_wdata;
`ifdef SIMULATION
assign verify_slot1_kill_valid = ms_to_ws_valid && ws_allowin
                               && es_to_ms_bus_r.slot1_valid && ms_ex;
assign verify_slot1_kill_id = es_to_ms_bus_r.slot1_verify_id;
assign verify_slot1_kill_generation = es_to_ms_bus_r.slot1_verify_generation;
`endif

// MEM级握手：load/CACOP等待data_ok；普通ALU/CSR类一拍可走。
assign ms_ready_go    = (ms_sram_req | cacop_valid) ? (data_sram_data_ok | ms_bus_reg_valid)
                                    : 1'b1;
assign ms_allowin     = !ms_valid || ms_ready_go && ws_allowin;
assign ms_to_ws_valid = ms_valid && ms_ready_go && !ws_idle_op;
`ifdef MYCPU_ENABLE_PERF_COUNTER
assign perf_mem_wait_data_ok = ms_valid && (ms_sram_req | cacop_valid)
                             && !data_sram_data_ok && !ms_bus_reg_valid;
wire perf_mem_data_wait = perf_mem_wait_data_ok;
wire perf_mem_load_wait = perf_mem_data_wait && ms_sram_req && ms_res_from_mem;
wire perf_mem_store_wait = perf_mem_data_wait && ms_sram_req && !ms_res_from_mem;
wire perf_ms_addr_timer = ms_st_vaddr[31:12] == 20'hbfafe;
wire perf_ms_addr_uart = (ms_st_vaddr[31:4] == 28'hbfe001e)
                      || (ms_st_vaddr[31:4] == 28'hbfafff1);
wire perf_ms_addr_confreg = (ms_st_vaddr[31:16] == 16'hbfaf)
                         && !perf_ms_addr_timer && !perf_ms_addr_uart;
wire perf_ms_addr_io = ms_st_vaddr[31:24] == 8'hbf;
wire perf_ms_addr_io_other = perf_ms_addr_io
                          && !perf_ms_addr_confreg && !perf_ms_addr_timer && !perf_ms_addr_uart;
assign perf_data_req_wait_data_ok = perf_mem_data_wait && ms_sram_req;
assign perf_load_wait_data_ok     = perf_mem_load_wait;
assign perf_store_wait_data_ok    = perf_mem_store_wait;
assign perf_uncached_wait_data_ok = perf_mem_data_wait && ms_sram_req && !ms_data_mem_type;
assign perf_store_wait_total      = perf_mem_store_wait;
assign perf_mem_complete_backpressure = ms_valid && (ms_sram_req | cacop_valid)
                                      && (data_sram_data_ok | ms_bus_reg_valid)
                                      && !ws_allowin;
assign perf_ms_load_cached        = ms_valid && ms_sram_req && ms_res_from_mem && ms_data_mem_type;
assign perf_ms_load_uncached      = ms_valid && ms_sram_req && ms_res_from_mem && !ms_data_mem_type;
assign perf_io_confreg_wait       = perf_mem_data_wait && ms_sram_req && perf_ms_addr_confreg;
assign perf_io_timer_wait         = perf_mem_data_wait && ms_sram_req && perf_ms_addr_timer;
assign perf_io_uart_wait          = perf_mem_data_wait && ms_sram_req && perf_ms_addr_uart;
assign perf_io_other_wait         = perf_mem_data_wait && ms_sram_req && perf_ms_addr_io_other;
`endif

always @(posedge clk) begin
    if (reset) begin
        ms_valid <= 1'b0;
        es_to_ms_bus_r <= '{default: '0};
    end
    else if (wb_redirect_req | ws_idle_op) begin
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
always @(posedge clk) begin
    if (!reset && ms_valid && es_to_ms_bus_r.slot1_valid
        && ms_ex && ms_to_ws_bus_pack.slot1_valid)
        $fatal(1, "slot0 MEM exception did not invalidate attached slot1");
end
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

assign mem_result = ms_load_is_h  ? data_h
                  : ms_load_is_b  ? data_b
                  : data_sram_rdata;

assign ms_final_result = ms_res_from_mem ? mem_result
                                         : ms_alu_result;

// ============================================================================
// MEM级TLB管理字段集中裁剪边界
// ============================================================================
// MEM本身不修改TLB，只把EX传来的TLB管理载荷继续送到WB精确提交点。
// no-TLB构建时，结构体字段本身被预处理裁掉，本段只保留has_tlb_op=0。
`ifdef MYCPU_DISABLE_TLB_MMU
assign ms_has_tlb_op = 1'b0;
`else
wire        ms_invtlb         = es_to_ms_bus_r.invtlb;
wire [ 4:0] ms_invtlb_op      = es_to_ms_bus_r.invtlb_op;
wire [ 9:0] ms_invtlb_asid    = es_to_ms_bus_r.invtlb_asid;
wire [18:0] ms_invtlb_vppn    = es_to_ms_bus_r.invtlb_vppn;
wire        ms_is_tlbwr       = es_to_ms_bus_r.is_tlbwr;
wire        ms_is_tlbfill     = es_to_ms_bus_r.is_tlbfill;
wire [`TLB_IDX_W -1:0] ms_tlbfill_index = es_to_ms_bus_r.tlbfill_index;
wire        ms_we_tlbidx      = es_to_ms_bus_r.we_tlbidx;
wire        ms_we_tlbehi      = es_to_ms_bus_r.we_tlbehi;
wire        ms_we_tlbelo0     = es_to_ms_bus_r.we_tlbelo0;
wire        ms_we_tlbelo1     = es_to_ms_bus_r.we_tlbelo1;
wire        ms_we_asid_f      = es_to_ms_bus_r.we_asid;
wire        ms_tlb_ne         = es_to_ms_bus_r.tlb_ne;
wire [`TLB_IDX_W -1:0] ms_tlb_index = es_to_ms_bus_r.tlb_index;
wire [18:0] ms_tlb_vppn       = es_to_ms_bus_r.tlb_vppn;
wire [ 5:0] ms_tlb_ps         = es_to_ms_bus_r.tlb_ps;
wire [ 9:0] ms_tlb_asid       = es_to_ms_bus_r.tlb_asid;
wire        ms_tlb_g          = es_to_ms_bus_r.tlb_g;
wire [19:0] ms_tlb_ppn0       = es_to_ms_bus_r.tlb_ppn0;
wire [ 1:0] ms_tlb_plv0       = es_to_ms_bus_r.tlb_plv0;
wire [ 1:0] ms_tlb_mat0       = es_to_ms_bus_r.tlb_mat0;
wire        ms_tlb_d0         = es_to_ms_bus_r.tlb_d0;
wire        ms_tlb_v0         = es_to_ms_bus_r.tlb_v0;
wire [19:0] ms_tlb_ppn1       = es_to_ms_bus_r.tlb_ppn1;
wire [ 1:0] ms_tlb_plv1       = es_to_ms_bus_r.tlb_plv1;
wire [ 1:0] ms_tlb_mat1       = es_to_ms_bus_r.tlb_mat1;
wire        ms_tlb_d1         = es_to_ms_bus_r.tlb_d1;
wire        ms_tlb_v1         = es_to_ms_bus_r.tlb_v1;

assign ms_has_tlb_op = ms_valid & (ms_is_tlbwr | ms_is_tlbfill | ms_invtlb
                                | ms_we_tlbidx | ms_we_tlbehi | ms_we_tlbelo0
                                | ms_we_tlbelo1 | ms_we_asid_f);

assign ms_to_ws_bus_pack.invtlb        = ms_invtlb;
assign ms_to_ws_bus_pack.invtlb_op     = ms_invtlb_op;
assign ms_to_ws_bus_pack.invtlb_asid   = ms_invtlb_asid;
assign ms_to_ws_bus_pack.invtlb_vppn   = ms_invtlb_vppn;
assign ms_to_ws_bus_pack.is_tlbwr      = ms_is_tlbwr;
assign ms_to_ws_bus_pack.we_tlbidx     = ms_we_tlbidx;
assign ms_to_ws_bus_pack.we_tlbehi     = ms_we_tlbehi;
assign ms_to_ws_bus_pack.we_tlbelo0    = ms_we_tlbelo0;
assign ms_to_ws_bus_pack.we_tlbelo1    = ms_we_tlbelo1;
assign ms_to_ws_bus_pack.we_asid       = ms_we_asid_f;
assign ms_to_ws_bus_pack.tlb_ne        = ms_tlb_ne;
assign ms_to_ws_bus_pack.tlb_index     = ms_tlb_index;
assign ms_to_ws_bus_pack.tlb_vppn      = ms_tlb_vppn;
assign ms_to_ws_bus_pack.tlb_ps        = ms_tlb_ps;
assign ms_to_ws_bus_pack.tlb_asid      = ms_tlb_asid;
assign ms_to_ws_bus_pack.tlb_g         = ms_tlb_g;
assign ms_to_ws_bus_pack.tlb_ppn0      = ms_tlb_ppn0;
assign ms_to_ws_bus_pack.tlb_plv0      = ms_tlb_plv0;
assign ms_to_ws_bus_pack.tlb_mat0      = ms_tlb_mat0;
assign ms_to_ws_bus_pack.tlb_d0        = ms_tlb_d0;
assign ms_to_ws_bus_pack.tlb_v0        = ms_tlb_v0;
assign ms_to_ws_bus_pack.tlb_ppn1      = ms_tlb_ppn1;
assign ms_to_ws_bus_pack.tlb_plv1      = ms_tlb_plv1;
assign ms_to_ws_bus_pack.tlb_mat1      = ms_tlb_mat1;
assign ms_to_ws_bus_pack.tlb_d1        = ms_tlb_d1;
assign ms_to_ws_bus_pack.tlb_v1        = ms_tlb_v1;
assign ms_to_ws_bus_pack.tlbfill_index = ms_tlbfill_index;
assign ms_to_ws_bus_pack.is_tlbfill    = ms_is_tlbfill;
`endif

endmodule
