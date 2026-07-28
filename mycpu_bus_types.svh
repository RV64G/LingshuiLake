`ifndef MYCPU_BUS_TYPES_SVH
`define MYCPU_BUS_TYPES_SVH

`include "mycpu_profile.vh"
`include "mycpu.h"

// IF -> ID流水线总线。
// packed struct的字段顺序就是打包后的高位到低位顺序，保持和旧手写bus一致：
//   {vaddr_ex, ecode, badv, error_faddr, inst, pc}
typedef struct packed {
    reg        vaddr_ex;     // 取指TLB类异常有效
    reg [ 5:0] ecode;        // 取指异常ecode，LoongArch ESTAT.Ecode字段为6位
    reg [31:0] badv;         // 取指异常虚地址
    reg        error_faddr;  // 取指ADEF有效
    reg [31:0] inst;         // 取回的指令
    reg [31:0] pc;           // 指令PC
    reg        br_pred_taken;
    reg [ 7:0] br_gshare_idx;        // metadata-only: 预测时的gshare PHT索引
    reg [ 7:0] br_gshare_old_ghr;    // metadata-only: 预测时的GHR快照，后续切换到gshare时用于恢复
    reg        br_gshare_pred_taken; // metadata-only: gshare方向结果；当前仍不作为最终预测源
    reg        br_gshare_pred_valid; // 预测时BTB命中条件分支，GHR已按该方向做过spec shift
`ifdef MYCPU_ENABLE_PERF_COUNTER
    reg        br_pred_btb_hit;
`endif
    reg [31:0] br_pred_target;
} fs_to_ds_bus_t;

typedef struct packed {
    reg        valid;
    reg        is_branch;
    reg        is_cond;
    reg        is_call;
    reg        is_return;
    reg        is_jirl;
    reg        taken;
    reg [31:0] pc;
    reg [31:0] target;
    reg [ 7:0] gshare_idx;
    reg [ 7:0] gshare_old_ghr;
    reg        gshare_pred_taken;
    reg        gshare_pred_valid;
} bpu_update_t;

// core -> IF前端控制包：core先把异常/ERTN/IDLE/分支等原因仲裁好，IF只看统一动作。
typedef struct packed {
    reg        redirect_req;     // 前端需要改PC：异常/ERTN/refetch/IDLE/EX分支等都先在core里合并
    reg [31:0] redirect_target;  // 改PC目标；redirect_req有效时使用
    reg        cancel_req;       // 当前前端路径作废：IF会冲掉已有指令，并丢弃已发出但未返回的旧取指
    reg        hold_req;         // 暂停发新取指请求；当前主要用于IDLE等待中断
} fetch_front_ctrl_t;

// core -> IF取指地址翻译上下文：来自CSR/DMW的状态。
typedef struct packed {
    reg        crmd_da;    // CRMD.DA：直接地址模式使能，不走TLB
    reg        crmd_pg;    // CRMD.PG：分页模式使能，通常配合TLB/DMW完成虚实地址转换
    reg [ 1:0] crmd_plv;   // 当前特权级PLV，取指ADEF和TLB权限检查会用到
    reg [ 9:0] asid;       // 当前地址空间ID，TLB用它区分不同进程/地址空间
    reg        dmw0_plv0;  // DMW0是否允许PLV0使用
    reg        dmw0_plv3;  // DMW0是否允许PLV3使用
    reg        dmw1_plv0;  // DMW1是否允许PLV0使用
    reg        dmw1_plv3;  // DMW1是否允许PLV3使用
    reg [ 2:0] dmw0_vseg;  // DMW0匹配的虚地址高3位
    reg [ 2:0] dmw0_pseg;  // DMW0映射后的物地址高3位
    reg [ 2:0] dmw1_vseg;  // DMW1匹配的虚地址高3位
    reg [ 2:0] dmw1_pseg;  // DMW1映射后的物地址高3位
} fetch_trans_csr_t;

// IF -> TLB查询key。当前用于TLB search port 0。
typedef struct packed {
    reg [18:0] vppn;      // 虚页号高位，TLB按它查找映射项
    reg        va_bit12;  // 虚地址bit12，用于4KB页选择奇偶页；大页时由TLB逻辑忽略/处理
    reg [ 9:0] asid;      // 查询使用的地址空间ID
} tlb_search_req_t;

// TLB -> IF查询结果。取指不用D位，但保留在响应包中，方便和通用TLB端口语义一致。
typedef struct packed {
    reg        found;  // TLB是否命中
    reg [19:0] ppn;    // 命中项物页号
    reg [ 5:0] ps;     // 命中项页大小
    reg [ 1:0] plv;    // 命中项允许访问的特权级
    reg [ 1:0] mat;    // 命中项访存属性
    reg        d;      // 脏位；取指不检查D位，但端口统一保留
    reg        v;      // 有效位；无效会形成PIF取指页无效异常
} tlb_search_resp_t;

// 译码出的指令字段：只是从inst切出来，供ID后续冒险、寄存器堆、立即数生成使用。
typedef struct packed {
    reg [ 4:0] rd;
    reg [ 4:0] rj;
    reg [ 4:0] rk;
    reg [11:0] i12;
    reg [19:0] i20;
    reg [15:0] i16;
    reg [25:0] i26;
    reg [15:0] csr_num;
    reg [ 4:0] cacop_code;
    reg [ 4:0] invtlb_op;
} decode_fields_t;

// 单条指令one-hot译码结果。它仍然是很多线，但被约束在“当前指令是哪一种”这个语义包里。
typedef struct packed {
    reg add_w;
    reg sub_w;
    reg slt;
    reg sltu;
    reg slti;
    reg sltui;
    reg nor_op;
    reg and_op;
    reg andi;
    reg or_op;
    reg ori;
    reg xor_op;
    reg xori;
    reg sll_w;
    reg slli_w;
    reg srl_w;
    reg srli_w;
    reg sra_w;
    reg srai_w;
    reg addi_w;
    reg lu12i_w;
    reg pcaddu12i;
    reg mul_w;
    reg mulh_w;
    reg mulh_wu;
    reg div_w;
    reg mod_w;
    reg div_wu;
    reg mod_wu;
    reg jirl;
    reg b;
    reg bl;
    reg beq;
    reg bne;
    reg blt;
    reg bge;
    reg bltu;
    reg bgeu;
    reg ld_w;
    reg st_w;
    reg ld_b;
    reg ld_h;
    reg ld_bu;
    reg ld_hu;
    reg st_b;
    reg st_h;
    reg csrrd;
    reg csrwr;
    reg csrxchg;
    reg ertn;
    reg syscall;
    reg break_op;
    reg tlbsrch;
    reg tlbrd;
    reg tlbwr;
    reg tlbfill;
    reg invtlb;
    reg rdcntvl_w;
    reg rdcntvh_w;
    reg rdcntid;
    reg ll_w;
    reg sc_w;
    reg dbar;
    reg ibar;
    reg idle;
    reg preld;
    reg cpucfg;
    reg cacop;
} decode_inst_t;

// 普通整数ALU one-hot控制。字段名替代旧alu_op[bit]，避免靠位号记操作含义。
// 注意：packed struct自身仍会综合成12根线；接旧Verilog ALU时在EX级显式打包成[11:0]。
typedef struct packed {
    reg add;
    reg sub;
    reg slt;
    reg sltu;
    reg and_op;
    reg nor_op;
    reg or_op;
    reg xor_op;
    reg sll;
    reg srl;
    reg sra;
    reg lui;
} alu_op_t;

// EX级分支one-hot控制。字段名替代旧br_op[bit]，避免靠位序记分支类型。
typedef struct packed {
    reg uncond_pc; // b/bl：无条件PC相对跳转，目标=pc+offs
    reg beq;
    reg bne;
    reg blt;
    reg bge;
    reg bltu;
    reg bgeu;
    reg jirl;      // jirl：无条件寄存器基址跳转，目标=rj+offs
} branch_op_t;

// 由译码直接产生的控制信息：这些仍只依赖inst，不依赖流水线状态。
typedef struct packed {
    reg        is_cnt_inst;
    reg        is_csr_rstat;
    reg [ 6:0] md_alu_op;
    alu_op_t   alu_op;
    reg        need_ui5;
    reg        need_si12;
    reg        need_si14;
    reg        need_ui12;
    reg        need_si16;
    reg        need_si20;
    reg        need_si26;
    reg        src2_is_4;
    reg        src1_is_0;
    reg        src2_is_0;
    reg        csr_xchg;
    reg        src1_is_pc;
    reg        src2_is_imm;
} decode_ctrl_t;

// ID纯译码分类结果：只依赖指令位，不依赖流水线valid、前递、CSR/TLB当前状态。
// decode_unit负责生成它，ID只在此基础上叠加冒险、异常和流水线控制。
typedef struct packed {
    reg alu_reg;          // rj/rk寄存器型整数/乘除指令
    reg alu_imm_rj;       // rj + 立即数/特殊读结果类ALU指令
    reg alu_no_rj;        // 不读rj的ALU类指令，如lu12i.w/pcaddu12i
    reg alu;              // 所有ALU/乘除类
    reg branch_cmp;       // 需要比较源寄存器的条件分支
    reg branch;           // 所有分支/跳转
    reg load;             // load类，包含ll.w
    reg store_no_result;  // 不写GPR的store类，不包含sc.w
    reg store;            // store类，包含sc.w
    reg mem;              // 所有数据访存类
    reg csr;              // CSRRD/CSRWR/CSRXCHG
    reg csr_write;        // CSRWR/CSRXCHG
    reg counter;          // RDCNT*
    reg tlb;              // TLB管理指令
    reg exception;        // ERTN/SYSCALL/BREAK
    reg cache;            // CACOP
    reg barrier;          // DBAR/IBAR
    reg misc;             // barrier/IDLE/PRELD
    reg privileged;       // 只能在PLV0执行的指令集合
    reg rd_source;        // rd字段作为源操作数使用
    reg valid_inst;       // 当前编码属于已实现合法指令集合
} decode_info_t;

// ID -> EX流水线总线。字段顺序保持旧{...}打包顺序。
typedef struct packed {
    reg        slot1_valid;
    reg [11:0] slot1_ooo_tag;
    reg        slot1_src1_uses_reg;
    reg [ 4:0] slot1_src1_arch;
    reg        slot1_src2_uses_reg;
    reg [ 4:0] slot1_src2_arch;
`ifdef SIMULATION
    reg [31:0] slot1_verify_id;
    reg [15:0] slot1_verify_generation;
    reg [31:0] inst;
`endif
    reg [31:0] slot1_pc;
    reg [31:0] slot1_inst;
    reg        slot1_rf_we;
    reg [ 4:0] slot1_rf_waddr;
    reg [31:0] slot1_rf_wdata;
    alu_op_t   slot1_alu_op;
    reg [31:0] slot1_alu_src1;
    reg [31:0] slot1_alu_src2;
    reg        slot1_src1_from_slot0;
    reg        slot1_src2_from_slot0;
    reg [11:0] ooo_tag;
    reg        src1_uses_reg;
    reg [ 4:0] src1_arch;
    reg        src2_uses_reg;
    reg [ 4:0] src2_arch;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        invtlb;       // INVTLB指令有效：提交时按op/asid/vppn使TLB项失效
    reg [ 4:0] invtlb_op;    // INVTLB失效范围选择，合法op为0..6
    reg [ 9:0] invtlb_asid;  // INVTLB按ASID匹配时使用的地址空间ID，来自rj低10位
    reg [18:0] invtlb_vppn;  // INVTLB按虚页匹配时使用的VPPN，来自rk/rd操作数高位
    reg [`TLB_IDX_W-1:0] tlbfill_index;
    reg        is_tlbfill;
`endif
    reg        idle;         // IDLE指令有效：到WB提交后冲掉年轻指令，并进入idle_lock等待中断
    reg        is_csr_rstat;
    reg        is_cnt_inst;
    reg        inst_ibar;
    reg        inst_sc_w;
    reg        inst_ll_w;
    reg        inst_cacop;
    reg [ 4:0] cacop_code;
    reg        vaddr_ex;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        we_asid;   // TLB相关CSR.ASID写使能
    reg        is_tlbwr;  // TLBWR指令标记；TLBFILL已有单独is_tlbfill字段，真正写TLB在WB提交
    reg [18:0] tlb_vppn;
    reg [ 9:0] tlb_asid;
    reg        tlb_g;
    reg [19:0] tlb_ppn0;
    reg [ 1:0] tlb_plv0;
    reg [ 1:0] tlb_mat0;
    reg        tlb_d0;
    reg        tlb_v0;
    reg [19:0] tlb_ppn1;
    reg [ 1:0] tlb_plv1;
    reg [ 1:0] tlb_mat1;
    reg        tlb_d1;
    reg        tlb_v1;
    reg [`TLB_IDX_W-1:0] tlb_index;
    reg [ 5:0] tlb_ps;
    reg        tlb_ne;
    reg        we_tlbidx;  // TLB相关CSR.TLBIDX写使能
    reg        we_tlbehi;  // TLB相关CSR.TLBEHI写使能
    reg        we_tlbelo0; // TLB相关CSR.TLBELO0写使能
    reg        we_tlbelo1; // TLB相关CSR.TLBELO1写使能
`endif
    reg [31:0] badv;
    reg        error_addr;
    reg [ 8:0] esubcode;  // 异常子编号载荷；只有ex随有效指令提交时才有意义
    reg [ 5:0] ecode;     // 异常编号载荷；正常指令也会携带默认值，不代表一定异常
    reg        ex;        // 本条有效指令是否触发异常；和流水级valid一起作为异常valid
    reg        ertn_flush;
    reg        csr_xchg;
    reg [31:0] csr_value;
    reg        result_from_csr;
    reg [15:0] csr_num;
    reg        csr_we;
    reg        mem_is_b;
    reg        mem_is_h;
    reg        mem_is_u;
    reg [ 6:0] md_alu_op;
    alu_op_t   alu_op;
    reg        res_from_mem;
    reg        src1_is_pc;
    reg        src2_is_imm;
    reg        gr_we;
    reg        mem_we;
    reg [ 4:0] dest;
    reg [31:0] imm;
    reg [31:0] src1_value;
    reg [31:0] src2_value;
    reg [31:0] pc;
    branch_op_t br_op;   // EX级分支判断使用的分支类型
    reg [31:0] br_offs;  // EX级计算分支目标使用的偏移；jirl为i16左移2，其余分支按自身格式生成
    reg        br_is_cond;
    reg        br_is_call;
    reg        br_is_return;
    reg        br_pred_taken;   // 前端BPU给出的预测方向
    reg [ 7:0] br_gshare_idx;        // metadata-only: 前端gshare PHT索引
    reg [ 7:0] br_gshare_old_ghr;    // metadata-only: 前端预测时GHR
    reg        br_gshare_pred_taken; // metadata-only: gshare方向结果，当前不参与redirect判定
    reg        br_gshare_pred_valid; // 前端是否对该条件分支做过speculative GHR shift
`ifdef MYCPU_ENABLE_PERF_COUNTER
    reg        br_pred_btb_hit; // 前端BTB是否命中；仅性能计数拆分使用
`endif
    reg [31:0] br_pred_target;  // 预测目标；EX用它判断是否需要修正前端
	} ds_to_es_bus_t;

// EX -> MEM流水线总线。字段顺序保持旧{...}打包顺序。
typedef struct packed {
    reg        slot1_valid;
    reg [11:0] slot1_ooo_tag;
    reg [11:0] ooo_tag;
`ifdef SIMULATION
    reg [31:0] slot1_verify_id;
    reg [15:0] slot1_verify_generation;
    reg [31:0] inst;
`endif
    reg [31:0] slot1_pc;
    reg [31:0] slot1_inst;
    reg        slot1_rf_we;
    reg [ 4:0] slot1_rf_waddr;
    reg [31:0] slot1_rf_wdata;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        invtlb;       // INVTLB沿流水线后移，直到WB精确提交时才真正改TLB
    reg [ 4:0] invtlb_op;
    reg [ 9:0] invtlb_asid;
    reg [18:0] invtlb_vppn;
`endif
    reg [31:0] store_diff_data;
    reg [ 7:0] store_diff_en;
    reg [31:0] st_vaddr;
    reg [31:0] data_addr_pa;
    reg [15:0] data_request_generation;
    reg        data_request_valid;
    reg        idle;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        is_tlbwr;
    reg        we_tlbidx;
    reg        we_tlbehi;
    reg        we_tlbelo0;
    reg        we_tlbelo1;
    reg        we_asid;
    reg        tlb_ne;
    reg [`TLB_IDX_W-1:0] tlb_index;
    reg [18:0] tlb_vppn;
    reg [ 5:0] tlb_ps;
    reg [ 9:0] tlb_asid;
    reg        tlb_g;
    reg [19:0] tlb_ppn0;
    reg [ 1:0] tlb_plv0;
    reg [ 1:0] tlb_mat0;
    reg        tlb_d0;
    reg        tlb_v0;
    reg [19:0] tlb_ppn1;
    reg [ 1:0] tlb_plv1;
    reg [ 1:0] tlb_mat1;
    reg        tlb_d1;
    reg        tlb_v1;
    reg [`TLB_IDX_W-1:0] tlbfill_index;
    reg        is_tlbfill;
`endif
    reg        is_csr_rstat;
    reg        is_cnt_inst;
    reg [31:0] csr_wdata;
    reg [15:0] csr_wnum;
    reg        csr_we;
    reg        inst_ll_w;
    reg        inst_sc_w;
    reg        cacop_valid;
    reg        vaddr_ex;
    reg        sram_req;
    reg        data_mem_type; // 1=cached, 0=uncached; valid for normal data-side requests
    reg [31:0] badv;
    reg        error_addr;
    reg [ 8:0] esubcode;  // 异常子编号载荷；只有ex随有效指令提交时才有意义
    reg [ 5:0] ecode;     // 异常编号载荷；EX可覆盖ID带来的ecode
    reg        ex;        // 本条有效指令是否触发异常；和流水级valid一起作为异常valid
    reg        ertn_flush;
    reg [ 1:0] byte_addr;
    reg        mem_is_b;
    reg        mem_is_h;
    reg        mem_is_u;
    reg        res_from_mem;
    reg        gr_we;
    reg [ 4:0] dest;
    reg [31:0] result;
    reg [31:0] pc;
} es_to_ms_bus_t;

// MEM -> WB流水线总线。字段顺序保持旧{...}打包顺序。
typedef struct packed {
    reg        slot1_valid;
    reg [11:0] slot1_ooo_tag;
    reg [11:0] ooo_tag;
`ifdef SIMULATION
    reg [31:0] slot1_verify_id;
    reg [15:0] slot1_verify_generation;
    reg [31:0] inst;
`endif
    reg [31:0] slot1_pc;
    reg [31:0] slot1_inst;
    reg        slot1_rf_we;
    reg [ 4:0] slot1_rf_waddr;
    reg [31:0] slot1_rf_wdata;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        invtlb;       // INVTLB沿流水线后移，直到WB精确提交时才真正改TLB
    reg [ 4:0] invtlb_op;
    reg [ 9:0] invtlb_asid;
    reg [18:0] invtlb_vppn;
`endif
    reg [31:0] st_data;
    reg [ 7:0] inst_st_en;
    reg [31:0] st_vaddr;
    reg [31:0] data_addr_pa;
    reg [15:0] data_request_generation;
    reg        data_request_valid;
    reg        data_mem_type; // 1=cached, 0=uncached; valid for normal data-side requests
    reg        res_from_mem;
    reg        idle;
`ifndef MYCPU_DISABLE_TLB_MMU
    reg        is_tlbwr;
    reg        we_tlbidx;
    reg        we_tlbehi;
    reg        we_tlbelo0;
    reg        we_tlbelo1;
    reg        we_asid;
    reg        tlb_ne;
    reg [`TLB_IDX_W-1:0] tlb_index;
    reg [18:0] tlb_vppn;
    reg [ 5:0] tlb_ps;
    reg [ 9:0] tlb_asid;
    reg        tlb_g;
    reg [19:0] tlb_ppn0;
    reg [ 1:0] tlb_plv0;
    reg [ 1:0] tlb_mat0;
    reg        tlb_d0;
    reg        tlb_v0;
    reg [19:0] tlb_ppn1;
    reg [ 1:0] tlb_plv1;
    reg [ 1:0] tlb_mat1;
    reg        tlb_d1;
    reg        tlb_v1;
    reg [`TLB_IDX_W-1:0] tlbfill_index;
    reg        is_tlbfill;
`endif
    reg        is_csr_rstat;
    reg        is_cnt_inst;
    reg [31:0] csr_wdata;
    reg [15:0] csr_wnum;
    reg        csr_we;
    reg        inst_ll_w;
    reg        inst_sc_w;
    reg        vaddr_ex;
    reg [31:0] badv;
    reg        error_addr;
    reg [ 8:0] esubcode;  // 异常子编号载荷；只有ex随有效指令提交时才有意义
    reg [ 5:0] ecode;     // 异常编号载荷
    reg        ex;        // 本条有效指令是否触发异常；WB用ws_valid && ex提交异常
    reg        ertn_flush;
    reg        gr_we;
    reg [ 4:0] dest;
    reg [31:0] final_result;
    reg [31:0] pc;
} ms_to_ws_bus_t;

// WB -> ID/RF写回旁路总线。
typedef struct packed {
    reg        rf_we;
    reg [ 4:0] rf_waddr;
    reg [31:0] rf_wdata;
} ws_to_rf_bus_t;

// Slot1 serialized commit entry.  The wait_pc field is the older slot0 PC that
// must retire before this side-effect-free slot1 result may be exposed.
typedef struct packed {
    reg        valid;
`ifdef SIMULATION
    reg [31:0] verify_id;
    reg [15:0] verify_generation;
`endif
    reg [31:0] wait_pc;
    reg [31:0] pc;
    reg [31:0] inst;
    reg        rf_we;
    reg [ 4:0] rf_waddr;
    reg [31:0] rf_wdata;
    alu_op_t   alu_op;
    reg [31:0] alu_src1;
    reg [31:0] alu_src2;
    reg        src1_uses_reg;
    reg        src2_uses_reg;
    reg [ 4:0] src1_raddr;
    reg [ 4:0] src2_raddr;
    reg        src1_from_slot0;
    reg        src2_from_slot0;
} slot1_commit_entry_t;

// Slot1 commit queue status exposed to ID.  Today ID still treats any pending
// entry as a global stall; the richer status is the boundary for later
// age-aware RAW/commit control without reaching into the queue internals.
typedef struct packed {
    reg        valid;
    reg        slot0_issued;
    reg        older_seen;
    reg [31:0] wait_pc;
    reg [31:0] pc;
    reg        rf_we;
    reg [ 4:0] rf_waddr;
    reg [31:0] rf_wdata;
} slot1_commit_status_t;

`endif
