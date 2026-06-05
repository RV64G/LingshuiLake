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

`endif
