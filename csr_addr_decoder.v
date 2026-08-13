// CSR地址译码：把架构CSR编号转换为内部索引。

`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/12/26 11:03:41
// Design Name: 
// Module Name: csr_addr_decoder
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////
`include "mycpu.h"

module csr_addr_decoder(                                                                            // 定义 csr_addr_decoder 模块。
    input  wire [15:0] csr_num,                                                                     // 声明模块端口 csr_num。
    output wire [ 4:0] csr_addr                                                                     // 声明模块端口 csr_addr。
    );

// Bug17 fix: Revert Bug11 regression — restore correct standard CSR numbering
// 0x03=MISC(unimpl), 0x04=ECFG, 0x05=ESTAT, 0x06=ERA, 0x07=BADV
assign csr_addr = (csr_num == 16'h00) ? `CSR_CRMD_ADDR                                              // 组合生成 csr_addr。
                : (csr_num == 16'h01) ? `CSR_PRMD_ADDR
                : (csr_num == 16'h04) ? `CSR_ECFG_ADDR
                : (csr_num == 16'h05) ? `CSR_ESTATE_ADDR
                : (csr_num == 16'h06) ? `CSR_ERA_ADDR
                : (csr_num == 16'h07) ? `CSR_BADV_ADDR
                : (csr_num == 16'h0c) ? `CSR_EENTRY_ADDR 
                : (csr_num == 16'h30) ? `CSR_SAVE_0_ADDR 
                : (csr_num == 16'h31) ? `CSR_SAVE_1_ADDR
                : (csr_num == 16'h32) ? `CSR_SAVE_2_ADDR 
                : (csr_num == 16'h33) ? `CSR_SAVE_3_ADDR 
                : (csr_num == 16'h40) ? `CSR_TID_ADDR 
                : (csr_num == 16'h41) ? `CSR_TCFG_ADDR 
                : (csr_num == 16'h42) ? `CSR_TVAL_ADDR 
                : (csr_num == 16'h44) ? `CSR_TICLR_ADDR
                
                : (csr_num == 16'h10)  ? `CSR_TLBIDX_ADDR
                : (csr_num == 16'h11)  ? `CSR_TLBEHI_ADDR
                : (csr_num == 16'h12)  ? `CSR_TLBELO0_ADDR
                : (csr_num == 16'h13)  ? `CSR_TLBELO1_ADDR
                : (csr_num == 16'h18)  ? `CSR_ASID_ADDR
                : (csr_num == 16'h19)  ? `CSR_PGDL_ADDR
                : (csr_num == 16'h1a)  ? `CSR_PGDH_ADDR
                : (csr_num == 16'h1b)  ? `CSR_PGD_ADDR
                : (csr_num == 16'h88)  ? `CSR_TLBRENTRY_ADDR
                : (csr_num == 16'h60)  ? `CSR_LLBCTL_ADDR
                : (csr_num == 16'h180) ? `CSR_DMW0_ADDR
                : (csr_num == 16'h181) ? `CSR_DMW1_ADDR
                                      : 5'h00;

endmodule
