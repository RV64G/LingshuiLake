`include "mycpu.h"
`include "mycpu_bus_types.svh"

module if_stage(
    input  wire                        clk            ,
    input  wire                        reset          ,
    // 与ID级的流水线握手：ID能接收新指令时拉高
    input  wire                        ds_allowin     ,
    // IF -> ID流水线寄存总线：包含取回指令、PC和取指异常信息
    output wire                        fs_to_ds_valid ,
    output wire[`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus   ,
    // 只读取指口：req/addr发请求，addr_ok表示请求被接收，data_ok表示rdata有效
    output wire       inst_sram_req  ,
    output wire[31:0] inst_sram_addr ,
    input  wire[31:0] inst_sram_rdata,
    input  wire       inst_sram_addr_ok,
    input  wire       inst_sram_data_ok,
    // 前端统一重定向：异常/ERTN/refetch/IDLE/EX分支等原因已在core内仲裁好
    input  wire       fetch_redirect_req   ,
    input  wire[31:0] fetch_redirect_target,
    // 前端取消/暂停：cancel丢弃旧取指，hold暂停发新请求
    input  wire       fetch_cancel_req     ,
    input  wire       fetch_hold_req       ,
    // 取指地址翻译使用的CSR状态
    input  wire         crmd_da , // 直接地址模式使能
    input  wire         crmd_pg , // 分页/TLB模式使能
    input  wire [ 1:0]  crmd_plv, //当前特权级，取指时用来判断是否允许访问某些地址。
    input  wire [ 9:0]  asid    , //地址空间 ID，TLB 查询时用来区分不同进程/地址空间。
    // 直接映射窗口配置，供取指虚拟地址翻译使用
    input  wire         dmw0_plv0, // DMW0是否允许PLV0使用
    input  wire         dmw0_plv3, // DMW0是否允许PLV3使用
    input  wire         dmw1_plv0, // DMW1是否允许PLV0使用
    input  wire         dmw1_plv3, // DMW1是否允许PLV3使用
    input  wire [ 2:0]  dmw0_vseg, // DMW0匹配的虚地址高3位
    input  wire [ 2:0]  dmw0_pseg, // DMW0映射后的物地址高3位
    input  wire [ 2:0]  dmw1_vseg, // DMW1匹配的虚地址高3位
    input  wire [ 2:0]  dmw1_pseg, // DMW1映射后的物地址高3位
    // TLB查询端口0：IF给出查询key，TLB返回命中项属性
    output wire [18:0]  s0_vppn    , // 查询用虚页号
    output wire         s0_va_bit12, // 4KB页选择奇偶页；大页时配合VPPN选择页内半区
    output wire [ 9:0]  s0_asid    , // 查询用地址空间ID
    input  wire         s0_found   , // TLB是否命中
    input  wire [19:0]  s0_ppn     , // 命中项给出的物页号
    input  wire [ 5:0]  s0_ps      , // 命中项页大小
    input  wire [ 1:0]  s0_plv     , // 命中项允许访问的特权级
    input  wire [ 1:0]  s0_mat     , // 命中项访存属性
    input  wire         s0_d       , // 命中项脏位，取指不用但接口统一保留
    input  wire         s0_v         // 命中项有效位
    // 其他冲刷/重定向原因不要直接接进IF；请先在core内合成上面的前端控制信号
);

// ============================================================================
// 1. IF流水线握手和PC状态
// ============================================================================
wire        to_fs_valid;
wire        pre_ready_go;
reg         fs_valid;
wire        fs_ready_go;
wire        fs_allowin;

wire [31:0] nextpc;
wire [31:0] next_paddr;

wire [31:0] fs_inst;
reg  [31:0] fs_pc;

// ============================================================================
// 2. 取指地址翻译和取指异常
// ============================================================================
wire        trans_priv_fault;    // 取指地址翻译：TLB命中但PLV权限不允许
//wire        trans_dirty_fault;  // IF不写内存，不需要TLB D位异常
wire        trans_page_invalid;  // 取指地址翻译：TLB命中但V位无效
wire        trans_tlb_miss;      // 取指地址翻译：TLB未命中
wire        fetch_trans_ex;     // 当前nextpc组合算出的取指地址翻译异常
wire [ 6:0] fetch_trans_ecode;  // 当前nextpc组合算出的取指异常ecode，稍后锁进fs_ecode

wire        fetch_addr_adef;     // 取指地址错误ADEF：非对齐或用户态访问高地址
wire        fetch_priv_adef;     // ADEF子原因：PLV非0时取高地址
// wire        fetch_paddr_hole_adef;
reg         fs_vaddr_ex;
reg  [ 6:0] fs_ecode;
reg         fs_error_faddr;
reg  [31:0] fs_badv;

// 上一拍发现取指地址异常时，下一拍用这个PC重新进入IF流水级并携带异常信息。
// pending已经说明这是状态寄存器；PC值本身保留_r后缀，强调它保存了上一拍的nextpc。
reg         fetch_fault_pending;
reg  [31:0] fetch_fault_pc_r;

// ============================================================================
// 3. 前端redirect和取指请求返回状态
// ============================================================================
// redirect_pending：已经收到前端重定向，但pre-IF当前发不出新请求时，暂存目标PC。
// inst_req_pending：已经向指令SRAM发出请求，但对应data_ok还没回来。
reg        redirect_pending;
reg [31:0] redirect_target_r;
reg  inst_req_pending;
reg  stale_fetch_pending;       // 已取消旧取指，但旧data_ok还没回来；回来后只丢弃不用

// 指令取指口是“地址握手”和“数据返回”分离的类SRAM协议：
//   inst_fetch_accept ：本拍req被addr_ok接收，之后需要等data_ok。
//   inst_req_pending  ：已经有一个地址请求被接收，但对应data_ok还没回来。
//   inst_data_ok_valid：本拍data_ok属于仍然有效的取指，可以交给IF流水级。
// 当前IF只支持单个未返回取指请求；若以后允许多个未返回请求，需要把这些1-bit状态扩展成请求队列。
// fetch_cancel_req不是某个单一动作，而是“当前前端路径作废”的事件：
//   1. 对已经在IF级的指令：清fs_valid，冲掉它。
//   2. 对已经发出但还没返回的取指：置stale_fetch_pending，等data_ok回来后丢弃。
//   3. 对尚未发出的新请求：本拍挡住inst_sram_req，避免继续按旧PC取指。
wire       inst_fetch_accept   = inst_sram_req && inst_sram_addr_ok;
wire       inst_req_unreturned = inst_req_pending; // 已发出取指请求，但data_ok还没回来
wire       cancel_wait_data    = fetch_cancel_req && inst_req_unreturned; // 旧请求已发出，接口无cancel，只能等返回后丢
wire       inst_data_ok_valid  = inst_sram_data_ok && !stale_fetch_pending //数据有效当且仅当数据返回且没有被声明过期（stale）
                               && !cancel_wait_data;//且没有正好在返回的时候被取消（因为此时stale状态还未被更新）
wire       fetch_redirect_active = redirect_pending | fetch_redirect_req;//有待执行的重定向：本拍新请求，或过去锁存的pending
wire[31:0] fetch_redirect_pc   = fetch_redirect_req ? fetch_redirect_target//新重定向请求优先
                                                    : redirect_target_r;

// ============================================================================
// 3.1 取指未返回状态跟踪
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_sram_data_ok) begin
        inst_req_pending <= 1'b0;
    end
    else if(inst_fetch_accept) begin
        inst_req_pending <= 1'b1;
    end
end

// ============================================================================
// 3.2 redirect目标暂存
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        redirect_pending <= 1'b0;
        redirect_target_r <= 32'b0;
    end
    else if(fetch_redirect_req && ~pre_ready_go) begin
        // 前端暂时发不出去时，锁存core已经仲裁好的重定向目标PC。
        redirect_pending <= 1'b1;
        redirect_target_r <= fetch_redirect_target;
    end
    else if(redirect_pending && pre_ready_go) begin
        redirect_pending <= 1'b0;
    end
end

// ============================================================================
// 3.3 取消旧取指后的返回丢弃
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        stale_fetch_pending <= 1'b0;
    end
    else if(cancel_wait_data) begin
        // 取消旧取指后，如果旧data_ok还没回来，就保持等待并在回来时丢弃。
        stale_fetch_pending <= ~inst_sram_data_ok;
    end
    else if(inst_sram_data_ok) begin
        stale_fetch_pending <= 1'b0;
    end
end

// ============================================================================
// 4. IF->ID暂存
// ============================================================================
// IF->ID总线暂存：IF取到指令但ID暂时不能接收时使用
fs_to_ds_bus_t fs_to_ds_bus_pack;
fs_to_ds_bus_t fs_to_ds_bus_r;
reg            fs_to_ds_bus_r_valid;//记录bus里是否有未被取走的数据，应该和bus_r同生共死

always @(posedge clk) begin
    if(reset | fetch_redirect_active | stale_fetch_pending) begin
        fs_to_ds_bus_r <= {`FS_TO_DS_BUS_WD{1'b0}};
        fs_to_ds_bus_r_valid <= 1'b0;
    end
    else if(fs_ready_go && ~ds_allowin) begin//只存有用的数据
        fs_to_ds_bus_r <= fs_to_ds_bus;
        fs_to_ds_bus_r_valid <= 1'b1;
    end
    else if(ds_allowin) begin
        fs_to_ds_bus_r_valid <= 1'b0;
    end
end

assign fs_to_ds_bus_pack.vaddr_ex    = fs_vaddr_ex;
assign fs_to_ds_bus_pack.ecode       = fs_ecode;
assign fs_to_ds_bus_pack.badv        = fs_badv;
assign fs_to_ds_bus_pack.error_faddr = fs_error_faddr;
assign fs_to_ds_bus_pack.inst        = fs_inst;
assign fs_to_ds_bus_pack.pc          = fs_pc;

assign fs_to_ds_bus = fs_to_ds_bus_r_valid ? fs_to_ds_bus_r
                                            : fs_to_ds_bus_pack;

// IF流水线握手输出。放在IF->ID暂存之后，因为fs_ready_go依赖fs_to_ds_bus_r_valid。
assign fs_ready_go    = inst_data_ok_valid | fs_to_ds_bus_r_valid;
assign fs_allowin     = (!fs_valid || fs_ready_go & ds_allowin) && ~stale_fetch_pending;//等待陈旧指令返回以后丢掉
assign fs_to_ds_valid =  fs_valid & fs_ready_go;

// ============================================================================
// 5. pre-IF：nextpc选择和取指地址异常预判
// ============================================================================
always @(posedge clk) begin
    if(reset) begin
        fetch_fault_pending <=  1'b0;
        fetch_fault_pc_r <= 32'b0;
    end
    else begin
        fetch_fault_pending <= fetch_addr_adef | fetch_trans_ex;//adef:addr error on fetch
        fetch_fault_pc_r <= nextpc;
    end
end

assign to_fs_valid  = ~reset & pre_ready_go;
assign pre_ready_go = ~cancel_wait_data && inst_fetch_accept;//

// nextpc优先级：
//   1. fetch_redirect_active：异常/ERTN/IDLE/EX分支修正等会取消旧取指的强制重定向。
//   2. fetch_fault_pending：上一拍算出的取指地址异常，需要重试并把异常信息锁进IF。
//   3. fs_pc + 4：普通顺序取指。
assign nextpc = fetch_redirect_active ? fetch_redirect_pc
              : fetch_fault_pending ? fetch_fault_pc_r
                              : fs_pc + 32'h4;
// 取指ADEF是架构层面的虚地址异常，只应由虚PC本身决定。
// 不要把板级物理地址空洞混进这里：NEMU/difftest不会把板级地址空洞建模成CPU取指异常，
// 而且过早报ADEF可能会盖住真正应该上报的TLBR/PIF/PPI。
// 下面旧检查先留作提醒；如果以后要防物理地址空洞，应在地址翻译之后拦截SRAM请求，
// 不应把它或进fetch_addr_adef。
// assign fetch_paddr_hole_adef = ~fetch_redirect_active && (next_paddr[31:8] == 24'h00f000);
// ADEF处理“虚PC本身不合法”，优先于TLB类异常：
//   1. nextpc[1:0] != 0：取指PC非4字节对齐。
//   2. fetch_priv_adef：当前不是PLV0，却尝试从高半虚地址取指。
//      这用于保护内核/高地址空间，用户态代码不能直接跳进高半地址执行。
// fetch_redirect_active期间不报fetch_priv_adef，避免重定向切PC时用中间态误报异常。
assign fetch_priv_adef = ~fetch_redirect_active && (crmd_plv != 2'b00) && nextpc[31];
assign fetch_addr_adef = ~(nextpc[1:0] == 2'b00) | fetch_priv_adef;

// TLB类取指异常只在没有ADEF时才上报，保证异常优先级为：
//   ADEF > TLBR/PIF/PPI。
// 这些ecode来自LoongArch架构异常编码，不是本项目自定义值：
//   TLBR=0x3f，PIF=0x03，PPI=0x07。
// ADEF本身不在这里编码；IF把fetch_addr_adef单独送到ID，ID再选择ADEF ecode=0x08。
// TODO: 迁移到SystemVerilog struct时，把fetch_addr_adef/fetch_trans_ex/fetch_trans_ecode
//       合成统一的取指异常包，例如{valid, ecode, badv}，减少IF->ID手写bus字段。
assign fetch_trans_ex = (trans_tlb_miss | trans_page_invalid | trans_priv_fault) && ~fetch_addr_adef;
assign fetch_trans_ecode = trans_tlb_miss     ? 7'h3f
                         : trans_page_invalid ? 7'h03
                         : trans_priv_fault   ? 7'h07
                                              : 7'h00;

// ============================================================================
// 6. 虚实地址翻译
// ============================================================================
vaddr_trans inst_vaddr(
    .crmd_da      (crmd_da   ),
    .crmd_pg      (crmd_pg   ),
    .crmd_plv     (crmd_plv  ),
    .crmd_datm    (2'b0      ),
    .asid         (asid      ),
    // 直接映射窗口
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
    // TLB查询key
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
    // 翻译结果
    .vaddr        (nextpc    ),
    .paddr        (next_paddr),
    .mem_type     (          ),
    .ex_plv       (trans_priv_fault   ),
    .ex_v         (trans_page_invalid ),
    .ex_d         (          ),
    .miss         (trans_tlb_miss  )
);

// ============================================================================
// 7. IF流水寄存器
// ============================================================================
always @(posedge clk) begin
    if (reset) begin
        fs_vaddr_ex     <= 1'b0;
        fs_ecode        <= 7'b0;
        fs_error_faddr  <= 1'b0;
        fs_badv         <= 32'b0;
    end
    else if (to_fs_valid & fs_allowin) begin
        fs_vaddr_ex     <= fetch_trans_ex;
        fs_ecode        <= fetch_trans_ecode;
        fs_error_faddr  <= fetch_addr_adef;
        // BADV只在fs_error_faddr/fs_vaddr_ex置位时才有意义。
        // 这里无条件保存nextpc，可以避免“异常 ? nextpc : 0”的长组合逻辑被映射到该寄存器复位端。
        fs_badv         <= nextpc;
    end
end

always @(posedge clk) begin
    if (reset) begin
        fs_valid <= 1'b0;
    end
    else if(fetch_cancel_req) begin
        // 前端路径被redirect/cancel判定作废，IF级已经持有的指令不能再流向ID。
        fs_valid <= 1'b0;
    end
    else if (fs_allowin) begin
        fs_valid <= to_fs_valid;
    end

    if (reset) begin
        fs_pc <= 32'h1bfffffc;  // 复位后顺序+4得到启动PC 0x1c000000
    end
    else if (to_fs_valid & fs_allowin) begin
        fs_pc <= nextpc;
    end
end

// ============================================================================
// 8. 指令SRAM/cache请求输出
// ============================================================================
// fetch_cancel_req本拍挡住新请求，避免刚收到redirect时还按旧nextpc发出取指。
// fetch_hold_req用于IDLE等主动暂停；异常/IDLE期间还要避免CSR CRMD等状态未更新时误用旧翻译模式。
assign inst_sram_req   = fs_allowin && ~fetch_cancel_req && ~fetch_hold_req
                       && ~inst_req_pending;
assign inst_sram_addr  = next_paddr;

assign fs_inst         = inst_sram_rdata;

endmodule
