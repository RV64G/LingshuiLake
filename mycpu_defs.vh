// Common Verilog definitions for myCPU.
`ifndef MYCPU_DEFS_VH
`define MYCPU_DEFS_VH

`define BR_BUS_WD       33
// IF->ID bus宽度由SystemVerilog packed struct自动计算，类型见mycpu_bus_types.svh。
`define FS_TO_DS_BUS_WD ($bits(fs_to_ds_bus_t))
`define TLB_IDX_W       5
`define DS_TO_ES_BUS_WD 456 // 32-entry TLB plus deferred INVTLB commit fields
                           //   + 2 (is_cnt_inst, is_csr_rstat)
                           //   + 16csr_num + 1wb_is_csr + 32csr_value + 1src_is_andn
                           //   + 2ex + 7ecode + 9esubcode + 33ADEF
                           //   + 4csr_tlb_we + 5ds_index + 6ds_ps + 1ds_ne
                           //   + 1ds_e + 19ds_vppn + 10ds_asid + 1ds_g
                           //   + 20ds_ppn0 + 2ds_plv0 + 2ds_mat0 + 1ds_d0 + 1ds_v0
                           //   + 20ds_ppn1 + 2ds_plv1 + 2ds_mat1 + 1ds_d1 + 1ds_v1
                           //   + 1ds_tlb_we + 1we_asid + 32mem_paddr + 5vaddr_ex + 1mem_type
                           //   + 6CACOP
`define ES_TO_MS_BUS_WD 464 // 32-entry TLB plus store-difftest and deferred INVTLB commit fields
`define MS_TO_WS_BUS_WD 423 // 32-entry TLB plus store-difftest and deferred INVTLB commit fields
`define WS_TO_RF_BUS_WD 38

// Difftest 仿真接口总线宽度
// commit: valid/ex/ertn/ecode/pc/rf_we/rf_wnum/rf_wdata/cnt/csr_rstat/tlbfill/tlbfill_idx/load/store/timer
`define DIFFTEST_COMMIT_BUS_WD (1 + 1 + 1 + 7 + 32 + 4 + 5 + 32 + 1 + 1 + 1 + 5 + 1 + 32 + 8 + 32 + 32 + 64)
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
