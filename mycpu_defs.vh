// CPU公共常量：TLB宽度、Difftest总线宽度和CSR地址。

// Common Verilog definitions for myCPU.
`ifndef MYCPU_DEFS_VH
`define MYCPU_DEFS_VH

`define TLB_IDX_W       5

// Difftest 仿真接口总线宽度
// commit: valid/ex/ertn/ecode/pc/rf_we/rf_wnum/rf_wdata/cnt/csr_rstat/tlbfill/tlbfill_idx/load/store/timer
`define DIFFTEST_COMMIT_BUS_WD (1 + 1 + 1 + 6 + 32 + 32 + 4 + 5 + 32 + 1 + 1 + 1 + 5 + 1 + 32 + 8 + 32 + 32 + 64)
`define DIFFTEST_CSR_BUS_WD    (25 * 32)
`define DIFFTEST_GPR_BUS_WD    (32 * 32)

// CSR addresses
`define CSR_CRMD_ADDR   5'h01
`define CSR_PRMD_ADDR   5'h02
`define CSR_ECFG_ADDR   5'h03
`define CSR_ESTATE_ADDR 5'h04
`define CSR_ERA_ADDR    5'h05
`define CSR_BADV_ADDR   5'h06
`define CSR_EENTRY_ADDR 5'h07
`define CSR_SAVE_0_ADDR 5'h08
`define CSR_SAVE_1_ADDR 5'h09
`define CSR_SAVE_2_ADDR 5'h0a
`define CSR_SAVE_3_ADDR 5'h0b
`define CSR_TID_ADDR    5'h0c
`define CSR_TCFG_ADDR   5'h0d
`define CSR_TVAL_ADDR   5'h0e
`define CSR_TICLR_ADDR  5'h00 // R0 reads as zero

`define CSR_TLBIDX_ADDR     5'h0f
`define CSR_TLBEHI_ADDR     5'h10
`define CSR_TLBELO0_ADDR    5'h11
`define CSR_TLBELO1_ADDR    5'h12
`define CSR_ASID_ADDR       5'h13
`define CSR_TLBRENTRY_ADDR  5'h14
`define CSR_DMW0_ADDR       5'h15
`define CSR_DMW1_ADDR       5'h16
`define CSR_PGDL_ADDR       5'h17
`define CSR_PGDH_ADDR       5'h18
`define CSR_PGD_ADDR        5'h19
`define CSR_LLBCTL_ADDR     5'h1a

`endif
