// 访存级：等待存储响应并完成Load数据对齐与扩展。

`include "mycpu_profile.vh"
`include "mycpu_bus_types.svh"
// MEM级：等待load/cache返回，完成load数据扩展，并把CSR/TLB副作用载荷继续送到WB精确提交。
// TLB字段只在本级透传和冒险标记中使用，集中放在“TLB管理字段裁剪边界”附近，方便后续宏裁剪。

module mem_stage(                                                                                   // 定义 mem_stage 模块。
    input  wire                        clk           ,                                              // 声明模块端口 clk。
    input  wire                        reset         ,                                              // 声明模块端口 reset。
    //allowin
    input  wire                        ws_allowin    ,                                              // 声明模块端口 ws_allowin。
    output wire                        ms_allowin    ,                                              // 声明模块端口 ms_allowin。
    //from es
    input  wire                        es_to_ms_valid,                                              // 声明模块端口 es_to_ms_valid。
    input  wire es_to_ms_bus_t         es_to_ms_bus  ,                                              // 声明模块端口 es_to_ms_bus_t、es_to_ms_bus。
    //to ws
    output wire                        ms_to_ws_valid,                                              // 声明模块端口 ms_to_ws_valid。
    output wire ms_to_ws_bus_t         ms_to_ws_bus  ,                                              // 声明模块端口 ms_to_ws_bus_t、ms_to_ws_bus。
    //from data-sram
    input  wire[31                 :0] data_sram_rdata,                                             // 声明模块端口 data_sram_rdata。
    input  wire                        data_sram_data_ok,                                           // 声明模块端口 data_sram_data_ok。
    //to ds(stall)
    output wire[4                  :0] ms_to_ds_dest  ,                                             // 声明模块端口 ms_to_ds_dest。
    output wire[31                 :0] ms_to_ds_value ,                                             // 声明模块端口 ms_to_ds_value。
    output wire                        ms_slot1_rf_we   ,                                           // 声明模块端口 ms_slot1_rf_we。
    output wire[4                  :0] ms_slot1_rf_waddr,                                           // 声明模块端口 ms_slot1_rf_waddr。
    output wire[31                 :0] ms_slot1_rf_wdata,                                           // 声明模块端口 ms_slot1_rf_wdata。
    output wire                        ms_ld_valid    ,                                             // 声明模块端口 ms_ld_valid。
    //ex
    input  wire                        wb_redirect_req          ,                                   // 声明模块端口 wb_redirect_req。
    input  wire                        ws_idle_op     ,                                             // 声明模块端口 ws_idle_op。
    output wire                        ms_is_ex       ,                                             // 声明模块端口 ms_is_ex。
    // 透传CSR写信息给ID做冒险判断
    output wire                        ms_csr_we      ,                                             // 声明模块端口 ms_csr_we。
    output wire[15:0]                  ms_csr_wnum    ,                                             // 声明模块端口 ms_csr_wnum。
    // TLB operation flag for stall detection at ID stage
    output wire                        ms_has_tlb_op                                                // 声明模块端口 ms_has_tlb_op。
`ifdef SIMULATION
    ,
    output wire                        verify_slot1_kill_valid,                                     // 声明模块端口 verify_slot1_kill_valid。
    output wire [31:0]                 verify_slot1_kill_id,                                        // 声明模块端口 verify_slot1_kill_id。
    output wire [15:0]                 verify_slot1_kill_generation                                 // 声明模块端口 verify_slot1_kill_generation。
`endif
);

reg         ms_valid;                                                                               // 声明内部信号 ms_valid。
wire        ms_ready_go;                                                                            // 声明内部信号 ms_ready_go。

es_to_ms_bus_t es_to_ms_bus_r;                                                                      // 声明内部信号 es_to_ms_bus_t、es_to_ms_bus_r。
wire [31:0] ms_data_addr_pa = es_to_ms_bus_r.data_addr_pa;                                          // 声明内部信号 ms_data_addr_pa、es_to_ms_bus_r、data_addr_pa。
wire        ms_res_from_mem = es_to_ms_bus_r.res_from_mem;                                          // 声明内部信号 ms_res_from_mem、es_to_ms_bus_r、res_from_mem。
wire        ms_gr_we = es_to_ms_bus_r.gr_we;                                                        // 声明内部信号 ms_gr_we、es_to_ms_bus_r、gr_we。
wire [ 4:0] ms_dest = es_to_ms_bus_r.dest;                                                          // 声明内部信号 ms_dest、es_to_ms_bus_r、dest。
wire [31:0] ms_alu_result = es_to_ms_bus_r.result;                                                  // 声明内部信号 ms_alu_result、es_to_ms_bus_r、result。
wire [31:0] ms_pc = es_to_ms_bus_r.pc;                                                              // 声明内部信号 ms_pc、es_to_ms_bus_r、pc。

wire [1:0] ms_byte_addr = es_to_ms_bus_r.byte_addr;                                                 // 声明内部信号 ms_byte_addr、es_to_ms_bus_r、byte_addr。
wire       ms_load_is_b = es_to_ms_bus_r.mem_is_b;                                                  // 声明内部信号 ms_load_is_b、es_to_ms_bus_r、mem_is_b。
wire       ms_load_is_h = es_to_ms_bus_r.mem_is_h;                                                  // 声明内部信号 ms_load_is_h、es_to_ms_bus_r、mem_is_h。
wire       ms_load_is_u = es_to_ms_bus_r.mem_is_u;                                                  // 声明内部信号 ms_load_is_u、es_to_ms_bus_r、mem_is_u。

wire        ms_ertn_flush;                                                                          // 声明内部信号 ms_ertn_flush。
wire        ms_ex;                                                                                  // 声明内部信号 ms_ex。
wire        ms_ertn_flush_t = es_to_ms_bus_r.ertn_flush;                                            // 声明内部信号 ms_ertn_flush_t、es_to_ms_bus_r、ertn_flush。
wire        ms_ex_t = es_to_ms_bus_r.ex;                                                            // 声明内部信号 ms_ex_t、es_to_ms_bus_r、ex。
wire [5:0]  ms_ecode = es_to_ms_bus_r.ecode;                                                        // 声明内部信号 ms_ecode、es_to_ms_bus_r、ecode。
wire [8:0]  ms_esubcode = es_to_ms_bus_r.esubcode;                                                  // 声明内部信号 ms_esubcode、es_to_ms_bus_r、esubcode。
wire [31:0] ms_badv = es_to_ms_bus_r.badv;                                                          // 声明内部信号 ms_badv、es_to_ms_bus_r、badv。
wire        error_addr = es_to_ms_bus_r.error_addr;                                                 // 声明内部信号 error_addr、es_to_ms_bus_r、error_addr。
wire        vaddr_ex = es_to_ms_bus_r.vaddr_ex;                                                     // 声明内部信号 vaddr_ex、es_to_ms_bus_r、vaddr_ex。

wire        ms_is_cnt_inst = es_to_ms_bus_r.is_cnt_inst;                                            // 声明内部信号 ms_is_cnt_inst、es_to_ms_bus_r、is_cnt_inst。
wire        ms_is_csr_rstat = es_to_ms_bus_r.is_csr_rstat;                                          // 声明内部信号 ms_is_csr_rstat、es_to_ms_bus_r、is_csr_rstat。

// MEM级在等待data_ok且WB暂时不接收时，用这个寄存器暂存将要送往WB的总线。
wire        ms_sram_req = es_to_ms_bus_r.sram_req;                                                  // 声明内部信号 ms_sram_req、es_to_ms_bus_r、sram_req。
wire        ms_data_mem_type = es_to_ms_bus_r.data_mem_type;                                        // 声明内部信号 ms_data_mem_type、es_to_ms_bus_r、data_mem_type。
ms_to_ws_bus_t ms_to_ws_bus_r;                                                                      // 声明内部信号 ms_to_ws_bus_t、ms_to_ws_bus_r。
ms_to_ws_bus_t ms_to_ws_bus_pack;                                                                   // 声明内部信号 ms_to_ws_bus_t、ms_to_ws_bus_pack。
reg[                31:0] ms_to_ds_value_r;                                                         // 声明内部信号 ms_to_ds_value_r。
reg                       ms_bus_reg_valid;                                                         // 声明内部信号 ms_bus_reg_valid。

wire cacop_valid = es_to_ms_bus_r.cacop_valid;                                                      // 声明内部信号 cacop_valid、es_to_ms_bus_r、cacop_valid。

wire ms_inst_ll_w = es_to_ms_bus_r.inst_ll_w;                                                       // 声明内部信号 ms_inst_ll_w、es_to_ms_bus_r、inst_ll_w。
wire ms_inst_sc_w = es_to_ms_bus_r.inst_sc_w;                                                       // 声明内部信号 ms_inst_sc_w、es_to_ms_bus_r、inst_sc_w。

wire        ms_idle = es_to_ms_bus_r.idle;                                                          // 声明内部信号 ms_idle、es_to_ms_bus_r、idle。

// CSR写信息透传给ID做RAW冒险判断；真正写CSR仍在WB提交。
wire        ms_csr_we_r = es_to_ms_bus_r.csr_we;                                                    // 声明内部信号 ms_csr_we_r、es_to_ms_bus_r、csr_we。
wire [15:0] ms_csr_wnum_r = es_to_ms_bus_r.csr_wnum;                                                // 声明内部信号 ms_csr_wnum_r、es_to_ms_bus_r、csr_wnum。
wire [31:0] ms_csr_wdata = es_to_ms_bus_r.csr_wdata;                                                // 声明内部信号 ms_csr_wdata、es_to_ms_bus_r、csr_wdata。
wire [31:0] ms_st_data = es_to_ms_bus_r.store_diff_data;                                            // 声明内部信号 ms_st_data、es_to_ms_bus_r、store_diff_data。
wire [ 7:0] ms_inst_st_en = es_to_ms_bus_r.store_diff_en;                                           // 声明内部信号 ms_inst_st_en、es_to_ms_bus_r、store_diff_en。
wire [31:0] ms_st_vaddr = es_to_ms_bus_r.st_vaddr;                                                  // 声明内部信号 ms_st_vaddr、es_to_ms_bus_r、st_vaddr。

always @(posedge clk)begin                                                                          // 在时钟沿更新本段流水状态。
    if(reset) begin                                                                                 // 条件成立时执行该分支。
        ms_to_ws_bus_r   <= '{default: '0};                                                         // 时钟沿更新 ms_to_ws_bus_r。
        ms_to_ds_value_r <= 32'b0;                                                                  // 时钟沿更新 ms_to_ds_value_r。
        ms_bus_reg_valid <= 1'b0;                                                                   // 时钟沿更新 ms_bus_reg_valid。
    end
    else if((ms_sram_req | cacop_valid) && ms_ready_go & ~ws_allowin) begin//只有sram和cacop的结果值得存
        ms_to_ws_bus_r   <= ms_to_ws_bus;                                                           // 时钟沿更新 ms_to_ws_bus_r。
        ms_to_ds_value_r <= ms_to_ds_value;                                                         // 时钟沿更新 ms_to_ds_value_r。
        ms_bus_reg_valid <= 1'b1;                                                                   // 时钟沿更新 ms_bus_reg_valid。
    end
    else if((ms_sram_req | cacop_valid) && ws_allowin) begin                                        // 条件成立时执行该分支。
        ms_bus_reg_valid <= 1'b0;                                                                   // 时钟沿更新 ms_bus_reg_valid。
    end
end

// MEM级存在会冲刷更年轻指令的事件：异常或ERTN。必须用ms_valid门控，
// 否则MEM被冲空后，旧流水线bus里残留的ex位可能继续影响ID/EX副作用判断。
assign ms_is_ex    = ms_valid && (ms_ex | ms_ertn_flush);                                           // 组合生成 ms_is_ex。
assign ms_csr_we  = ms_csr_we_r & ms_valid;                                                         // 组合生成 ms_csr_we。
assign ms_csr_wnum = ms_csr_wnum_r;                                                                 // 组合生成 ms_csr_wnum。

// 如果MEM级是load，需要等data_ok后结果才可前递；非load结果已经在EX算好。
assign ms_ld_valid = ~(ms_res_from_mem) | data_sram_data_ok;//本意是数据是否可以前递

// 更老的异常/IDLE提交会冲掉当前MEM级异常载荷，避免重复向WB提交。
assign ms_ex         = ~(wb_redirect_req | ws_idle_op) & ms_ex_t;                                   // 组合生成 ms_ex。
assign ms_ertn_flush = ~(wb_redirect_req | ws_idle_op) & ms_ertn_flush_t;//指的是ertn指令

assign ms_to_ds_dest = ms_valid ? ms_dest : 5'b0;                                                   // 组合生成 ms_to_ds_dest。

wire [31:0] mem_result;                                                                             // 声明内部信号 mem_result。
wire [31:0] ms_final_result;                                                                        // 声明内部信号 ms_final_result。

assign ms_to_ws_bus = ms_bus_reg_valid ? ms_to_ws_bus_r                                             // 组合生成 ms_to_ws_bus。
                                        : ms_to_ws_bus_pack;

// MEM -> WB流水线总线。逐字段赋值后，新增/裁剪字段时不再需要人工维护位宽注释。
assign ms_to_ws_bus_pack.st_data       = ms_st_data;                                                // 组合生成 ms_to_ws_bus_pack.st_data。
assign ms_to_ws_bus_pack.inst_st_en    = ms_inst_st_en;                                             // 组合生成 ms_to_ws_bus_pack.inst_st_en。
assign ms_to_ws_bus_pack.st_vaddr      = ms_st_vaddr;                                               // 组合生成 ms_to_ws_bus_pack.st_vaddr。
assign ms_to_ws_bus_pack.data_addr_pa  = ms_data_addr_pa;                                           // 组合生成 ms_to_ws_bus_pack.data_addr_pa。
assign ms_to_ws_bus_pack.data_request_generation = es_to_ms_bus_r.data_request_generation;          // 组合生成 ms_to_ws_bus_pack.data_request_generation。
assign ms_to_ws_bus_pack.data_request_valid      = es_to_ms_bus_r.data_request_valid;               // 组合生成 ms_to_ws_bus_pack.data_request_valid。
assign ms_to_ws_bus_pack.data_mem_type = ms_data_mem_type;                                          // 组合生成 ms_to_ws_bus_pack.data_mem_type。
assign ms_to_ws_bus_pack.res_from_mem  = ms_res_from_mem;                                           // 组合生成 ms_to_ws_bus_pack.res_from_mem。
assign ms_to_ws_bus_pack.idle          = ms_idle;                                                   // 组合生成 ms_to_ws_bus_pack.idle。
assign ms_to_ws_bus_pack.is_csr_rstat  = ms_is_csr_rstat;                                           // 组合生成 ms_to_ws_bus_pack.is_csr_rstat。
assign ms_to_ws_bus_pack.is_cnt_inst   = ms_is_cnt_inst;                                            // 组合生成 ms_to_ws_bus_pack.is_cnt_inst。
assign ms_to_ws_bus_pack.csr_wdata     = ms_csr_wdata;                                              // 组合生成 ms_to_ws_bus_pack.csr_wdata。
assign ms_to_ws_bus_pack.csr_wnum      = ms_csr_wnum_r;                                             // 组合生成 ms_to_ws_bus_pack.csr_wnum。
assign ms_to_ws_bus_pack.csr_we        = ms_csr_we_r;                                               // 组合生成 ms_to_ws_bus_pack.csr_we。
assign ms_to_ws_bus_pack.inst_ll_w     = ms_inst_ll_w;                                              // 组合生成 ms_to_ws_bus_pack.inst_ll_w。
assign ms_to_ws_bus_pack.inst_sc_w     = ms_inst_sc_w;                                              // 组合生成 ms_to_ws_bus_pack.inst_sc_w。
assign ms_to_ws_bus_pack.vaddr_ex      = vaddr_ex;                                                  // 组合生成 ms_to_ws_bus_pack.vaddr_ex。
assign ms_to_ws_bus_pack.badv          = ms_badv;                                                   // 组合生成 ms_to_ws_bus_pack.badv。
assign ms_to_ws_bus_pack.error_addr    = error_addr;                                                // 组合生成 ms_to_ws_bus_pack.error_addr。
assign ms_to_ws_bus_pack.esubcode      = ms_esubcode;                                               // 组合生成 ms_to_ws_bus_pack.esubcode。
assign ms_to_ws_bus_pack.ecode         = ms_ecode;                                                  // 组合生成 ms_to_ws_bus_pack.ecode。
assign ms_to_ws_bus_pack.ex            = ms_ex;                                                     // 组合生成 ms_to_ws_bus_pack.ex。
assign ms_to_ws_bus_pack.ertn_flush    = ms_ertn_flush;                                             // 组合生成 ms_to_ws_bus_pack.ertn_flush。
assign ms_to_ws_bus_pack.gr_we         = ms_gr_we;                                                  // 组合生成 ms_to_ws_bus_pack.gr_we。
assign ms_to_ws_bus_pack.dest          = ms_dest;                                                   // 组合生成 ms_to_ws_bus_pack.dest。
assign ms_to_ws_bus_pack.final_result  = ms_final_result;                                           // 组合生成 ms_to_ws_bus_pack.final_result。
assign ms_to_ws_bus_pack.pc            = ms_pc;                                                     // 组合生成 ms_to_ws_bus_pack.pc。
assign ms_to_ws_bus_pack.slot1_valid    = es_to_ms_bus_r.slot1_valid && !ms_ex;                     // 组合生成 ms_to_ws_bus_pack.slot1_valid。
`ifdef SIMULATION
assign ms_to_ws_bus_pack.slot1_verify_id         = es_to_ms_bus_r.slot1_verify_id;                  // 组合生成 ms_to_ws_bus_pack.slot1_verify_id。
assign ms_to_ws_bus_pack.slot1_verify_generation = es_to_ms_bus_r.slot1_verify_generation;          // 组合生成 ms_to_ws_bus_pack.slot1_verify_generation。
assign ms_to_ws_bus_pack.inst                    = es_to_ms_bus_r.inst;                             // 组合生成 ms_to_ws_bus_pack.inst。
`endif
assign ms_to_ws_bus_pack.slot1_pc       = es_to_ms_bus_r.slot1_pc;                                  // 组合生成 ms_to_ws_bus_pack.slot1_pc。
assign ms_to_ws_bus_pack.slot1_inst     = es_to_ms_bus_r.slot1_inst;                                // 组合生成 ms_to_ws_bus_pack.slot1_inst。
assign ms_to_ws_bus_pack.slot1_rf_we    = es_to_ms_bus_r.slot1_rf_we;                               // 组合生成 ms_to_ws_bus_pack.slot1_rf_we。
assign ms_to_ws_bus_pack.slot1_rf_waddr = es_to_ms_bus_r.slot1_rf_waddr;                            // 组合生成 ms_to_ws_bus_pack.slot1_rf_waddr。
assign ms_to_ws_bus_pack.slot1_rf_wdata = es_to_ms_bus_r.slot1_rf_wdata;                            // 组合生成 ms_to_ws_bus_pack.slot1_rf_wdata。

assign ms_to_ds_value = ms_bus_reg_valid ? ms_to_ds_value_r                                         // 组合生成 ms_to_ds_value。
                                         : ms_final_result;
assign ms_slot1_rf_we = ms_valid && es_to_ms_bus_r.slot1_valid                                      // 组合生成 ms_slot1_rf_we。
                      && es_to_ms_bus_r.slot1_rf_we && !ms_ex;
assign ms_slot1_rf_waddr = es_to_ms_bus_r.slot1_rf_waddr;                                           // 组合生成 ms_slot1_rf_waddr。
assign ms_slot1_rf_wdata = es_to_ms_bus_r.slot1_rf_wdata;                                           // 组合生成 ms_slot1_rf_wdata。
`ifdef SIMULATION
assign verify_slot1_kill_valid = ms_to_ws_valid && ws_allowin                                       // 组合生成 verify_slot1_kill_valid。
                               && es_to_ms_bus_r.slot1_valid && ms_ex;
assign verify_slot1_kill_id = es_to_ms_bus_r.slot1_verify_id;                                       // 组合生成 verify_slot1_kill_id。
assign verify_slot1_kill_generation = es_to_ms_bus_r.slot1_verify_generation;                       // 组合生成 verify_slot1_kill_generation。
`endif

// MEM级握手：load/CACOP等待data_ok；普通ALU/CSR类一拍可走。
assign ms_ready_go    = (ms_sram_req | cacop_valid) ? (data_sram_data_ok | ms_bus_reg_valid)        // 组合生成 ms_ready_go。
                                    : 1'b1;
assign ms_allowin     = !ms_valid || ms_ready_go && ws_allowin;                                     // 组合生成 ms_allowin。
assign ms_to_ws_valid = ms_valid && ms_ready_go && !ws_idle_op;                                     // 组合生成 ms_to_ws_valid。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        ms_valid <= 1'b0;                                                                           // 时钟沿更新 ms_valid。
        es_to_ms_bus_r <= '{default: '0};                                                           // 时钟沿更新 es_to_ms_bus_r。
    end
    else if (wb_redirect_req | ws_idle_op) begin                                                    // 条件成立时执行该分支。
        ms_valid <= 1'b0;                                                                           // 时钟沿更新 ms_valid。
    end
    else if (ms_allowin) begin                                                                      // 条件成立时执行该分支。
        ms_valid <= es_to_ms_valid;                                                                 // 时钟沿更新 ms_valid。
    end

    if (es_to_ms_valid && ms_allowin) begin                                                         // 条件成立时执行该分支。
        es_to_ms_bus_r  <= es_to_ms_bus;                                                            // 时钟沿更新 es_to_ms_bus_r。
    end
end

// synthesis translate_off
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (!reset && ms_valid && es_to_ms_bus_r.slot1_valid                                            // 条件成立时执行该分支。
        && ms_ex && ms_to_ws_bus_pack.slot1_valid)
        $fatal(1, "slot0 MEM exception did not invalidate attached slot1");
end
// synthesis translate_on

wire [31:0] data_h;                                                                                 // 声明内部信号 data_h。
wire [31:0] data_b;                                                                                 // 声明内部信号 data_b。

assign data_h = ms_byte_addr[1] ? (ms_load_is_u ? {16'b0, data_sram_rdata[31:16]}                   // 组合生成 data_h。
                                                : {{16{data_sram_rdata[31]}}, data_sram_rdata[31:16]})
                                : (ms_load_is_u ? {16'b0, data_sram_rdata[15: 0]}
                                                : {{16{data_sram_rdata[15]}}, data_sram_rdata[15: 0]});
assign data_b = (ms_byte_addr == 2'b00) ? (ms_load_is_u ? {24'b0, data_sram_rdata[7: 0]}            // 组合生成 data_b。
                                        : {{24{data_sram_rdata[ 7]}}, data_sram_rdata[7: 0]})
             :  (ms_byte_addr == 2'b01) ? (ms_load_is_u ? {24'b0, data_sram_rdata[15:8]}
                                        : {{24{data_sram_rdata[15]}}, data_sram_rdata[15:8]})
             :  (ms_byte_addr == 2'b10) ? (ms_load_is_u ? {24'b0, data_sram_rdata[23:16]}
                                        : {{24{data_sram_rdata[23]}}, data_sram_rdata[23:16]})
             :/*(ms_byte_addr == 2'b11)*/ (ms_load_is_u ? {24'b0, data_sram_rdata[31:24]}
                                        : {{24{data_sram_rdata[31]}}, data_sram_rdata[31:24]});

assign mem_result = ms_load_is_h  ? data_h                                                          // 组合生成 mem_result。
                  : ms_load_is_b  ? data_b
                  : data_sram_rdata;

assign ms_final_result = ms_res_from_mem ? mem_result                                               // 组合生成 ms_final_result。
                                         : ms_alu_result;

// ============================================================================
// MEM级TLB管理字段集中裁剪边界
// ============================================================================
// MEM本身不修改TLB，只把EX传来的TLB管理载荷继续送到WB精确提交点。
// no-TLB构建时，结构体字段本身被预处理裁掉，本段只保留has_tlb_op=0。
`ifdef MYCPU_DISABLE_TLB_MMU
assign ms_has_tlb_op = 1'b0;                                                                        // 组合生成 ms_has_tlb_op。
`else
wire        ms_invtlb         = es_to_ms_bus_r.invtlb;                                              // 声明内部信号 ms_invtlb、es_to_ms_bus_r、invtlb。
wire [ 4:0] ms_invtlb_op      = es_to_ms_bus_r.invtlb_op;                                           // 声明内部信号 ms_invtlb_op、es_to_ms_bus_r、invtlb_op。
wire [ 9:0] ms_invtlb_asid    = es_to_ms_bus_r.invtlb_asid;                                         // 声明内部信号 ms_invtlb_asid、es_to_ms_bus_r、invtlb_asid。
wire [18:0] ms_invtlb_vppn    = es_to_ms_bus_r.invtlb_vppn;                                         // 声明内部信号 ms_invtlb_vppn、es_to_ms_bus_r、invtlb_vppn。
wire        ms_is_tlbwr       = es_to_ms_bus_r.is_tlbwr;                                            // 声明内部信号 ms_is_tlbwr、es_to_ms_bus_r、is_tlbwr。
wire        ms_is_tlbfill     = es_to_ms_bus_r.is_tlbfill;                                          // 声明内部信号 ms_is_tlbfill、es_to_ms_bus_r、is_tlbfill。
wire [`TLB_IDX_W -1:0] ms_tlbfill_index = es_to_ms_bus_r.tlbfill_index;                             // 声明内部信号 ms_tlbfill_index、es_to_ms_bus_r、tlbfill_index。
wire        ms_we_tlbidx      = es_to_ms_bus_r.we_tlbidx;                                           // 声明内部信号 ms_we_tlbidx、es_to_ms_bus_r、we_tlbidx。
wire        ms_we_tlbehi      = es_to_ms_bus_r.we_tlbehi;                                           // 声明内部信号 ms_we_tlbehi、es_to_ms_bus_r、we_tlbehi。
wire        ms_we_tlbelo0     = es_to_ms_bus_r.we_tlbelo0;                                          // 声明内部信号 ms_we_tlbelo0、es_to_ms_bus_r、we_tlbelo0。
wire        ms_we_tlbelo1     = es_to_ms_bus_r.we_tlbelo1;                                          // 声明内部信号 ms_we_tlbelo1、es_to_ms_bus_r、we_tlbelo1。
wire        ms_we_asid_f      = es_to_ms_bus_r.we_asid;                                             // 声明内部信号 ms_we_asid_f、es_to_ms_bus_r、we_asid。
wire        ms_tlb_ne         = es_to_ms_bus_r.tlb_ne;                                              // 声明内部信号 ms_tlb_ne、es_to_ms_bus_r、tlb_ne。
wire [`TLB_IDX_W -1:0] ms_tlb_index = es_to_ms_bus_r.tlb_index;                                     // 声明内部信号 ms_tlb_index、es_to_ms_bus_r、tlb_index。
wire [18:0] ms_tlb_vppn       = es_to_ms_bus_r.tlb_vppn;                                            // 声明内部信号 ms_tlb_vppn、es_to_ms_bus_r、tlb_vppn。
wire [ 5:0] ms_tlb_ps         = es_to_ms_bus_r.tlb_ps;                                              // 声明内部信号 ms_tlb_ps、es_to_ms_bus_r、tlb_ps。
wire [ 9:0] ms_tlb_asid       = es_to_ms_bus_r.tlb_asid;                                            // 声明内部信号 ms_tlb_asid、es_to_ms_bus_r、tlb_asid。
wire        ms_tlb_g          = es_to_ms_bus_r.tlb_g;                                               // 声明内部信号 ms_tlb_g、es_to_ms_bus_r、tlb_g。
wire [19:0] ms_tlb_ppn0       = es_to_ms_bus_r.tlb_ppn0;                                            // 声明内部信号 ms_tlb_ppn0、es_to_ms_bus_r、tlb_ppn0。
wire [ 1:0] ms_tlb_plv0       = es_to_ms_bus_r.tlb_plv0;                                            // 声明内部信号 ms_tlb_plv0、es_to_ms_bus_r、tlb_plv0。
wire [ 1:0] ms_tlb_mat0       = es_to_ms_bus_r.tlb_mat0;                                            // 声明内部信号 ms_tlb_mat0、es_to_ms_bus_r、tlb_mat0。
wire        ms_tlb_d0         = es_to_ms_bus_r.tlb_d0;                                              // 声明内部信号 ms_tlb_d0、es_to_ms_bus_r、tlb_d0。
wire        ms_tlb_v0         = es_to_ms_bus_r.tlb_v0;                                              // 声明内部信号 ms_tlb_v0、es_to_ms_bus_r、tlb_v0。
wire [19:0] ms_tlb_ppn1       = es_to_ms_bus_r.tlb_ppn1;                                            // 声明内部信号 ms_tlb_ppn1、es_to_ms_bus_r、tlb_ppn1。
wire [ 1:0] ms_tlb_plv1       = es_to_ms_bus_r.tlb_plv1;                                            // 声明内部信号 ms_tlb_plv1、es_to_ms_bus_r、tlb_plv1。
wire [ 1:0] ms_tlb_mat1       = es_to_ms_bus_r.tlb_mat1;                                            // 声明内部信号 ms_tlb_mat1、es_to_ms_bus_r、tlb_mat1。
wire        ms_tlb_d1         = es_to_ms_bus_r.tlb_d1;                                              // 声明内部信号 ms_tlb_d1、es_to_ms_bus_r、tlb_d1。
wire        ms_tlb_v1         = es_to_ms_bus_r.tlb_v1;                                              // 声明内部信号 ms_tlb_v1、es_to_ms_bus_r、tlb_v1。

assign ms_has_tlb_op = ms_valid & (ms_is_tlbwr | ms_is_tlbfill | ms_invtlb                          // 组合生成 ms_has_tlb_op。
                                | ms_we_tlbidx | ms_we_tlbehi | ms_we_tlbelo0
                                | ms_we_tlbelo1 | ms_we_asid_f);

assign ms_to_ws_bus_pack.invtlb        = ms_invtlb;                                                 // 组合生成 ms_to_ws_bus_pack.invtlb。
assign ms_to_ws_bus_pack.invtlb_op     = ms_invtlb_op;                                              // 组合生成 ms_to_ws_bus_pack.invtlb_op。
assign ms_to_ws_bus_pack.invtlb_asid   = ms_invtlb_asid;                                            // 组合生成 ms_to_ws_bus_pack.invtlb_asid。
assign ms_to_ws_bus_pack.invtlb_vppn   = ms_invtlb_vppn;                                            // 组合生成 ms_to_ws_bus_pack.invtlb_vppn。
assign ms_to_ws_bus_pack.is_tlbwr      = ms_is_tlbwr;                                               // 组合生成 ms_to_ws_bus_pack.is_tlbwr。
assign ms_to_ws_bus_pack.we_tlbidx     = ms_we_tlbidx;                                              // 组合生成 ms_to_ws_bus_pack.we_tlbidx。
assign ms_to_ws_bus_pack.we_tlbehi     = ms_we_tlbehi;                                              // 组合生成 ms_to_ws_bus_pack.we_tlbehi。
assign ms_to_ws_bus_pack.we_tlbelo0    = ms_we_tlbelo0;                                             // 组合生成 ms_to_ws_bus_pack.we_tlbelo0。
assign ms_to_ws_bus_pack.we_tlbelo1    = ms_we_tlbelo1;                                             // 组合生成 ms_to_ws_bus_pack.we_tlbelo1。
assign ms_to_ws_bus_pack.we_asid       = ms_we_asid_f;                                              // 组合生成 ms_to_ws_bus_pack.we_asid。
assign ms_to_ws_bus_pack.tlb_ne        = ms_tlb_ne;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_ne。
assign ms_to_ws_bus_pack.tlb_index     = ms_tlb_index;                                              // 组合生成 ms_to_ws_bus_pack.tlb_index。
assign ms_to_ws_bus_pack.tlb_vppn      = ms_tlb_vppn;                                               // 组合生成 ms_to_ws_bus_pack.tlb_vppn。
assign ms_to_ws_bus_pack.tlb_ps        = ms_tlb_ps;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_ps。
assign ms_to_ws_bus_pack.tlb_asid      = ms_tlb_asid;                                               // 组合生成 ms_to_ws_bus_pack.tlb_asid。
assign ms_to_ws_bus_pack.tlb_g         = ms_tlb_g;                                                  // 组合生成 ms_to_ws_bus_pack.tlb_g。
assign ms_to_ws_bus_pack.tlb_ppn0      = ms_tlb_ppn0;                                               // 组合生成 ms_to_ws_bus_pack.tlb_ppn0。
assign ms_to_ws_bus_pack.tlb_plv0      = ms_tlb_plv0;                                               // 组合生成 ms_to_ws_bus_pack.tlb_plv0。
assign ms_to_ws_bus_pack.tlb_mat0      = ms_tlb_mat0;                                               // 组合生成 ms_to_ws_bus_pack.tlb_mat0。
assign ms_to_ws_bus_pack.tlb_d0        = ms_tlb_d0;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_d0。
assign ms_to_ws_bus_pack.tlb_v0        = ms_tlb_v0;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_v0。
assign ms_to_ws_bus_pack.tlb_ppn1      = ms_tlb_ppn1;                                               // 组合生成 ms_to_ws_bus_pack.tlb_ppn1。
assign ms_to_ws_bus_pack.tlb_plv1      = ms_tlb_plv1;                                               // 组合生成 ms_to_ws_bus_pack.tlb_plv1。
assign ms_to_ws_bus_pack.tlb_mat1      = ms_tlb_mat1;                                               // 组合生成 ms_to_ws_bus_pack.tlb_mat1。
assign ms_to_ws_bus_pack.tlb_d1        = ms_tlb_d1;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_d1。
assign ms_to_ws_bus_pack.tlb_v1        = ms_tlb_v1;                                                 // 组合生成 ms_to_ws_bus_pack.tlb_v1。
assign ms_to_ws_bus_pack.tlbfill_index = ms_tlbfill_index;                                          // 组合生成 ms_to_ws_bus_pack.tlbfill_index。
assign ms_to_ws_bus_pack.is_tlbfill    = ms_is_tlbfill;                                             // 组合生成 ms_to_ws_bus_pack.is_tlbfill。
`endif

endmodule
