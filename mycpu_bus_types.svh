`ifndef MYCPU_BUS_TYPES_SVH
`define MYCPU_BUS_TYPES_SVH

// IF -> ID流水线总线。
// packed struct的字段顺序就是打包后的高位到低位顺序，保持和旧手写bus一致：
//   {vaddr_ex, ecode, badv, error_faddr, inst, pc}
typedef struct packed {
    reg        vaddr_ex;     // 取指TLB类异常有效
    reg [ 6:0] ecode;        // 取指异常ecode
    reg [31:0] badv;         // 取指异常虚地址
    reg        error_faddr;  // 取指ADEF有效
    reg [31:0] inst;         // 取回的指令
    reg [31:0] pc;           // 指令PC
} fs_to_ds_bus_t;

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

// ID -> EX流水线总线。字段顺序保持旧{...}打包顺序。
typedef struct packed {
    reg        invtlb;       // INVTLB指令有效：提交时按op/asid/vppn使TLB项失效
    reg [ 4:0] invtlb_op;    // INVTLB失效范围选择，合法op为0..6
    reg [ 9:0] invtlb_asid;  // INVTLB按ASID匹配时使用的地址空间ID，来自rj低10位
    reg [18:0] invtlb_vppn;  // INVTLB按虚页匹配时使用的VPPN，来自rk/rd操作数高位
    reg        idle;         // IDLE指令有效：到WB提交后冲掉年轻指令，并进入idle_lock等待中断
    reg [`TLB_IDX_W-1:0] tlbfill_index;
    reg        is_tlbfill;
    reg        is_csr_rstat;
    reg        is_cnt_inst;
    reg        inst_ibar;
    reg        is_unaligned;
    reg        is_left;
    reg        inst_sc_w;
    reg        inst_ll_w;
    reg        inst_cacop;
    reg [ 4:0] cacop_code;
    reg        mem_type;
    reg        vaddr_ex;
    reg        tlb_miss;
    reg        ex_plv;
    reg        ex_d;
    reg        ex_v;
    reg [31:0] mem_c_addr;
    reg        we_asid;
    reg        tlb_we;
    reg        tlb_e;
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
    reg        we_tlbidx;
    reg        we_tlbehi;
    reg        we_tlbelo0;
    reg        we_tlbelo1;
    reg [31:0] badv;
    reg        error_addr;
    reg [ 8:0] esubcode;
    reg [ 6:0] ecode;
    reg        ex;
    reg        ertn_flush;
    reg        src1_is_andn;
    reg [31:0] csr_value;
    reg        wb_is_src;
    reg [15:0] csr_num;
    reg        csr_we;
    reg        mem_is_b;
    reg        mem_is_h;
    reg        mem_is_u;
    reg [ 6:0] md_alu_op;
    reg [11:0] alu_op;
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
} ds_to_es_bus_t;

// EX -> MEM流水线总线。字段顺序保持旧{...}打包顺序。
typedef struct packed {
    reg        invtlb;       // INVTLB沿流水线后移，直到WB精确提交时才真正改TLB
    reg [ 4:0] invtlb_op;
    reg [ 9:0] invtlb_asid;
    reg [18:0] invtlb_vppn;
    reg [31:0] store_diff_data;
    reg [ 7:0] store_diff_en;
    reg [31:0] st_vaddr;
    reg [31:0] data_addr_pa;
    reg        idle;
    reg        tlb_we;
    reg        we_tlbidx;
    reg        we_tlbehi;
    reg        we_tlbelo0;
    reg        we_tlbelo1;
    reg        we_asid;
    reg        tlb_ne;
    reg [`TLB_IDX_W-1:0] tlb_index;
    reg        tlb_e;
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
    reg        is_csr_rstat;
    reg        is_cnt_inst;
    reg [31:0] csr_wdata;
    reg [15:0] csr_wnum;
    reg        csr_we;
    reg        is_ldl;
    reg        is_ldr;
    reg [31:0] old_rd_value;
    reg        inst_ll_w;
    reg        inst_sc_w;
    reg        cacop_valid;
    reg        vaddr_ex;
    reg        sram_req;
    reg [31:0] badv;
    reg        error_addr;
    reg [ 8:0] esubcode;
    reg [ 6:0] ecode;
    reg        ex;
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
    reg        invtlb;       // INVTLB沿流水线后移，直到WB精确提交时才真正改TLB
    reg [ 4:0] invtlb_op;
    reg [ 9:0] invtlb_asid;
    reg [18:0] invtlb_vppn;
    reg [31:0] st_data;
    reg [ 7:0] inst_st_en;
    reg [31:0] st_vaddr;
    reg [31:0] data_addr_pa;
    reg        res_from_mem;
    reg        idle;
    reg        tlb_we;
    reg        we_tlbidx;
    reg        we_tlbehi;
    reg        we_tlbelo0;
    reg        we_tlbelo1;
    reg        we_asid;
    reg        tlb_ne;
    reg [`TLB_IDX_W-1:0] tlb_index;
    reg        tlb_e;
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
    reg [ 8:0] esubcode;
    reg [ 6:0] ecode;
    reg        ex;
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

`endif
