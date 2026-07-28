`ifndef MYCPU_OOO_BACKEND_TYPES_SVH
`define MYCPU_OOO_BACKEND_TYPES_SVH

`include "mycpu_bus_types.svh"

localparam OOO_ROB_ENTRIES = 16;
localparam OOO_ROB_IDX_W   = 4;
localparam OOO_ROB_GEN_W   = 8;
localparam OOO_IQ_ENTRIES  = 8;
localparam OOO_IQ_IDX_W    = 3;

// ROB tag同时带槽号和复用代数。被冲刷请求的迟到响应只有两者都匹配时才能完成。
typedef struct packed {
    reg [OOO_ROB_GEN_W-1:0] generation;
    reg [OOO_ROB_IDX_W-1:0] index;
} ooo_rob_tag_t;

// Decode送往rename/dispatch的单条指令。pipe保留现有LoongArch执行语义，
// 额外字段只描述乱序调度所需的寄存器依赖和串行属性。
typedef struct packed {
    reg             valid;
    ds_to_es_bus_t  pipe;
    reg             src1_uses_reg;
    reg [4:0]       src1_arch;
    reg [31:0]      src1_arch_value;
    reg             src2_uses_reg;
    reg [4:0]       src2_arch;
    reg [31:0]      src2_arch_value;
    reg             simple_alu;
    reg             memory;
    reg             store;
    reg             branch;
    reg             serializing;
} ooo_dispatch_uop_t;

// IQ发出的指令已经完成操作数捕获，现有EX级可以继续使用pipe中的两个源值。
typedef struct packed {
    reg             valid;
    ooo_rob_tag_t   tag;
    ds_to_es_bus_t  pipe;
} ooo_issue_uop_t;

// MEM完成包尚未产生架构副作用；只有ROB顺序提交后才能送到原WB级。
typedef struct packed {
    reg             valid;
    ooo_rob_tag_t   tag;
    ms_to_ws_bus_t  pipe;
} ooo_completion_t;

typedef struct packed {
    reg             valid;
    ooo_rob_tag_t   tag;
    ms_to_ws_bus_t  pipe;
} ooo_commit_t;

`endif
