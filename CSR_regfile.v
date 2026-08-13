// CSR文件：保存特权状态、异常入口、中断、定时器和地址翻译配置。

`include "mycpu.h"
`timescale 1ns / 1ps
/**********************************
CSR�ṹ��
��              5'h00
CSR_CRMD_ADDR   5'h01
CSR_PRMD_ADDR   5'h02
CSR_ECFG_ADDR   5'h03
CSR_ESTATE_ADDR 5'h04
CSR_ERA_ADDR    5'h05
CSR_BADV_ADDR   5'h06
CSR_EENTRY_ADDR 5'h07
CSR_SAVE_0_ADDR 5'h08
CSR_SAVE_1_ADDR 5'h09
CSR_SAVE_2_ADDR 5'h0a
CSR_SAVE_3_ADDR 5'h0b
CSR_TID_ADDR    5'h0c
CSR_TCFG_ADDR   5'h0d
CSR_TVAL_ADDR   5'h0e
CSR_TICLR_ADDR  5'h00  R0��������Զ��0

CSR_TLBIDX_ADDR     5'h0f
CSR_TLBEHI_ADDR     5'h10
CSR_TLBELO0_ADDR    5'h11
CSR_TLBELO1_ADDR    5'h12
CSR_ASID_ADDR       5'h13
CSR_TLBRENTRY_ADDR  5'h14
CSR_DMW0_ADDR       5'h15
CSR_DMW1_ADDR       5'h16
CSR_PGDL_ADDR       5'h17
CSR_PGDH_ADDR       5'h18
CSR_PGD_ADDR        5'h19  (read-only: returns PGDL or PGDH based on BADV[31])
***********************************/

module CSR_regfile(                                                                                 // 定义 CSR_regfile 模块。
    input  wire        clk,                                                                         // 声明模块端口 clk。
    input  wire        reset,                                                                       // 声明模块端口 reset。
    //----inst access----
    // READ PORT
    input  wire [15:0] rnum  ,                                                                      // 声明模块端口 rnum。
    output wire [31:0] rdata ,                                                                      // 声明模块端口 rdata。
    // WRITE PORT
    input  wire        we,       //write enable, HIGH valid
    input  wire [15:0] wnum ,                                                                       // 声明模块端口 wnum。
    input  wire [31:0] wdata,                                                                       // 声明模块端口 wdata。
    //----ex access----
    input  wire        ertn_flush , // from ws inst_ertn
    input  wire        wb_ex      , // from ws
    input  wire [31:0] wb_pc      , // ���������ָ��pc������era
    input  wire [ 5:0] wb_ecode   , // from ws
    input  wire [ 8:0] wb_esubcode, // from ws
    input  wire [31:0] wb_badv    ,                                                                 // 声明模块端口 wb_badv。
    input  wire        vaddr_ex   ,                                                                 // 声明模块端口 vaddr_ex。
    input  wire        error_addr ,                                                                 // 声明模块端口 error_addr。
    output wire [31:0] ex_entry   , // to pre_if
    output wire        has_int    , // to ds ����Ӳ����Ӧ�ж�
    output wire [31:0] cntid      ,                                                                 // 声明模块端口 cntid。
    // TLB_inst Out Port
    output wire [31:0] csr_asid   ,                                                                 // 声明模块端口 csr_asid。
    output wire [31:0] csr_tlbehi ,                                                                 // 声明模块端口 csr_tlbehi。
    output wire [31:0] csr_tlbelo0,                                                                 // 声明模块端口 csr_tlbelo0。
    output wire [31:0] csr_tlbelo1,                                                                 // 声明模块端口 csr_tlbelo1。
    output wire [31:0] csr_tlbidx ,                                                                 // 声明模块端口 csr_tlbidx。
    output wire [31:0] csr_estate ,                                                                 // 声明模块端口 csr_estate。
    // TLB_inst In Port
    input  wire        we_tlbidx  ,                                                                 // 声明模块端口 we_tlbidx。
    input  wire        we_tlbehi  ,                                                                 // 声明模块端口 we_tlbehi。
    input  wire        we_tlbelo0 ,                                                                 // 声明模块端口 we_tlbelo0。
    input  wire        we_tlbelo1 ,                                                                 // 声明模块端口 we_tlbelo1。
    input  wire        we_asid    ,                                                                 // 声明模块端口 we_asid。
    input  wire [31:0] wd_tlbidx  ,                                                                 // 声明模块端口 wd_tlbidx。
    input  wire [31:0] wd_tlbehi  ,                                                                 // 声明模块端口 wd_tlbehi。
    input  wire [31:0] wd_tlbelo0 ,                                                                 // 声明模块端口 wd_tlbelo0。
    input  wire [31:0] wd_tlbelo1 ,                                                                 // 声明模块端口 wd_tlbelo1。
    input  wire [31:0] wd_asid    ,                                                                 // 声明模块端口 wd_asid。
    // Vaddr out signal&data
    output wire        crmd_da    ,                                                                 // 声明模块端口 crmd_da。
    output wire        crmd_pg    ,                                                                 // 声明模块端口 crmd_pg。
    output wire [ 1:0] crmd_plv   ,                                                                 // 声明模块端口 crmd_plv。
    output wire [ 1:0] crmd_datm  ,                                                                 // 声明模块端口 crmd_datm。
    output wire        dmw0_plv0  ,                                                                 // 声明模块端口 dmw0_plv0。
    output wire        dmw0_plv3  ,                                                                 // 声明模块端口 dmw0_plv3。
    output wire [ 1:0] dmw0_mat   ,                                                                 // 声明模块端口 dmw0_mat。
    output wire        dmw1_plv0  ,                                                                 // 声明模块端口 dmw1_plv0。
    output wire        dmw1_plv3  ,                                                                 // 声明模块端口 dmw1_plv3。
    output wire [ 1:0] dmw1_mat   ,                                                                 // 声明模块端口 dmw1_mat。
    output wire [ 2:0] dmw0_vseg  ,                                                                 // 声明模块端口 dmw0_vseg。
    output wire [ 2:0] dmw0_pseg  ,                                                                 // 声明模块端口 dmw0_pseg。
    output wire [ 2:0] dmw1_vseg  ,                                                                 // 声明模块端口 dmw1_vseg。
    output wire [ 2:0] dmw1_pseg  ,                                                                 // 声明模块端口 dmw1_pseg。
    // Hardware interrupt inputs (directly sampled into ESTAT.IS[9:2])
    input  wire [ 7:0] hw_int     ,                                                                 // 声明模块端口 hw_int。
    // LLBCTL: atomic ll.w/sc.w support
    input  wire        LLbit      ,                                                                 // 声明模块端口 LLbit。
    output wire        llbctl_wcllb,                                                                // 声明模块端口 llbctl_wcllb。
    output wire        llbctl_klo,                                                                  // 声明模块端口 llbctl_klo。
    output wire [`DIFFTEST_CSR_BUS_WD -1:0] difftest_csr_bus                                        // 声明模块端口 difftest_csr_bus。
    );

reg  [31:0] rf [26:0];                                                                              // 声明内部信号 rf。

wire [4:0] csr_raddr;                                                                               // 声明内部信号 csr_raddr。
wire [4:0] csr_waddr;                                                                               // 声明内部信号 csr_waddr。

//��ʱ�����?
reg  [31:0] time_cnt;                                                                               // 声明内部信号 time_cnt。
wire [31:0] tcfg_nextval;                                                                           // 声明内部信号 tcfg_nextval。
wire [31:0] t_initVal;                                                                              // 声明内部信号 t_initVal。
wire [31:0] t_now_val;                                                                              // 声明内部信号 t_now_val。
wire t_en;                                                                                          // 声明内部信号 t_en。
wire t_periodic;                                                                                    // 声明内部信号 t_periodic。

assign crmd_da  = rf[5'h01][  3];                                                                   // 组合生成 crmd_da。
assign crmd_pg  = rf[5'h01][  4];                                                                   // 组合生成 crmd_pg。
assign crmd_plv = rf[5'h01][1:0];                                                                   // 组合生成 crmd_plv。
assign crmd_datm= rf[5'h01][8:7];                                                                   // 组合生成 crmd_datm。

wire [31:0] difftest_llbctl = {29'd0, rf[5'h1a][2], 1'b0, LLbit};                                   // 声明内部信号 rf、b0、LLbit。
assign difftest_csr_bus = {                                                                         // 组合生成 difftest_csr_bus。
    rf[5'h16],       // DMW1
    rf[5'h15],       // DMW0
    rf[5'h14],       // TLBRENTRY
    difftest_llbctl, // LLBCTL
    time_cnt,        // TVAL
    rf[5'h0d],       // TCFG
    rf[5'h0c],       // TID
    rf[5'h0b],       // SAVE3
    rf[5'h0a],       // SAVE2
    rf[5'h09],       // SAVE1
    rf[5'h08],       // SAVE0
    rf[5'h18],       // PGDH
    rf[5'h17],       // PGDL
    rf[5'h13],       // ASID
    rf[5'h12],       // TLBELO1
    rf[5'h11],       // TLBELO0
    rf[5'h10],       // TLBEHI
    rf[5'h0f],       // TLBIDX
    rf[5'h07],       // EENTRY
    rf[5'h06],       // BADV
    rf[5'h05],       // ERA
    rf[5'h04],       // ESTAT
    rf[5'h03],       // ECFG
    rf[5'h02],       // PRMD
    rf[5'h01]        // CRMD
};

assign dmw0_plv0 = rf[5'h15][0];                                                                    // 组合生成 dmw0_plv0。
assign dmw0_plv3 = rf[5'h15][3];                                                                    // 组合生成 dmw0_plv3。
assign dmw1_plv0 = rf[5'h16][0];                                                                    // 组合生成 dmw1_plv0。
assign dmw1_plv3 = rf[5'h16][3];                                                                    // 组合生成 dmw1_plv3。
assign dmw0_vseg = rf[5'h15][31:29];                                                                // 组合生成 dmw0_vseg。
assign dmw0_pseg = rf[5'h15][27:25];                                                                // 组合生成 dmw0_pseg。
assign dmw1_vseg = rf[5'h16][31:29];                                                                // 组合生成 dmw1_vseg。
assign dmw1_pseg = rf[5'h16][27:25];                                                                // 组合生成 dmw1_pseg。
assign dmw0_mat  = rf[5'h15][ 5: 4];                                                                // 组合生成 dmw0_mat。
assign dmw1_mat  = rf[5'h16][ 5: 4];                                                                // 组合生成 dmw1_mat。


assign t_en         = rf[13][0];                                                                    // 组合生成 t_en。
assign t_periodic   = rf[13][1];                                                                    // 组合生成 t_periodic。
assign t_initVal    = {rf[13][31:2], 2'b00};                                                        // 组合生成 t_initVal。
assign tcfg_nextval = wdata; //���µĵ�ǰtcfgֵ��ʵ��tcfg�Ĵ������ʱ��ͬ������?
assign t_now_val = time_cnt;                                                                        // 组合生成 t_now_val。

//��ʱ����ʵ��
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        time_cnt <= 32'hffff_ffff;                                                                  // 时钟沿更新 time_cnt。
    end
    //tcfg�м�ʱ��ʹ�ܱ��?1
    else if (we && (wnum == 16'h41) && (tcfg_nextval[0] == 1'b1)) begin                             // 条件成立时执行该分支。
        time_cnt <= {tcfg_nextval[31:2], 2'b0};                                                     // 时钟沿更新 time_cnt。
    end
    // FIX: TCFG written with EN=0 must reset timer to disabled state.
    // Previously timer would hold its last count value indefinitely.
    else if (we && (wnum == 16'h41) && (tcfg_nextval[0] == 1'b0)) begin                             // 条件成立时执行该分支。
        time_cnt <= 32'hffff_ffff;                                                                  // 时钟沿更新 time_cnt。
    end
    //��ʱ����������ʱ����ʱ��ʹ�� �� ��ʱδ������
    else if (t_en && (time_cnt != 32'hffff_ffff)) begin                                             // 条件成立时执行该分支。
        // periodic ����ģʽ
        if (time_cnt == 32'b0 && t_periodic) begin                                                  // 条件成立时执行该分支。
            time_cnt <= t_initVal;                                                                  // 时钟沿更新 time_cnt。
        end
        else begin
            time_cnt <= time_cnt - 1'b1; //countdown
        end
    end
end

//���?-�Ĵ�����������
csr_addr_decoder csr_trans_r(                                                                       // 实例化 csr_addr_decoder 子模块。
    .csr_num (rnum      ),
    .csr_addr(csr_raddr )
    );
csr_addr_decoder csr_trans_w(                                                                       // 实例化 csr_addr_decoder 子模块。
    .csr_num (wnum      ),
    .csr_addr(csr_waddr )
    );

/**********************
��ʼ����
   *CSR.CRMD �� PLV=0��IE=0��DA=1��PG=0��DATF=0��DATM=0��
        5'h01 [8:0] = 9'b00 00 0 1 0 00 
    CSR.PUCTL �� FPUen Ϊ 0��
        δʵ��
   *CSR.ECFG �е� LIE Ϊ 0��
        5'h03 [12:0] = 13'b0
    CSR.ESTA �� IS[1:0]��Ϊ 0��
        δʵ��
   *CSR.TCFG �� En=0��
        5'h0d [0] = 1'b0
    CSR.LLBCTL �� KLO=0��
        δʵ��
    CSR.ASID �� ASIDBITS = 8'h0a tlb_indexλ��Ϊ10
        5'h13 [23:16] = 8'h0a
    ����ʵ�ֵ� CSR.DMW �е� PLV0��PLV3 ��Ϊ 0��
        5'h15 [0] [3] <= 1'b0
        5'h16 [0] [3] <= 1'b0
***********************/
//��ʼ����WRITE
integer i;                                                                                          // 声明内部信号 integer、i。
always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    //0. reset ��ʼ��
    if(reset)begin                                                                                  // 条件成立时执行该分支。
        for (i = 2; i < 19/*REG_COUNT*/; i = i + 1) begin
            rf[i] <= 32'h00;  // ʹ��Ԥ��ֵ
        end
        for (i = 20; i < 27/*REG_COUNT*/; i = i + 1) begin
            rf[i] <= 32'h00;  // ʹ��Ԥ��ֵ
        end
        rf[5'h01][31:0] <= 32'h08;   //[01][ 8:0]  9'b00_00_0_1_0_00;
        rf[5'h13][31:0] <= 32'h000a0000; // ASIDBITS = 10
    end
    // 1.1 TLB miss ex
    else if(wb_ex && (wb_ecode == 6'h3f)) begin                                                     // 条件成立时执行该分支。
        rf[5'h01][1:0] <= 2'b00;         //CRMD.PLV=0
        rf[5'h01][2]   <= 1'b0;          //CRMD.IE=0
        rf[5'h01][3]   <= 1'b1;          //CRMD.DA = 1
        rf[5'h01][4]   <= 1'b0;          //CRMD.PG = 0
        rf[5'h02][1:0] <= rf[5'h01][1:0];//PRMD.PPLV=CRMD.PLV_temp
        rf[5'h02][2]   <= rf[5'h01][2];  //PRMD.PIE=CRMD.IE_temp
        rf[5'h04][21:16] <= wb_ecode;      // EState.Ecode是6位
        rf[5'h04][30:22] <= wb_esubcode; //EState.Esubcode=wb_esubcode
        rf[5'h05][31: 0] <= wb_pc;       //ERA=wb_pc (TLB refill never SYS/BRK)
        if (error_addr) begin                                                                       // 条件成立时执行该分支。
            rf[5'h06] <= wb_badv;
        end
        if (vaddr_ex) begin                                                                         // 条件成立时执行该分支。
            rf[5'h10][31:13] <= wb_badv[31:13];
        end
    end
    // 1.2wb_ex
    else if(wb_ex && (wb_ecode != 6'h3f)) begin                                                     // 条件成立时执行该分支。
        rf[5'h01][1:0] <= 2'b00;         //CRMD.PLV=0
        rf[5'h01][2]   <= 1'b0;          //CRMD.IE=0
        rf[5'h02][1:0] <= rf[5'h01][1:0];//PRMD.PPLV=CRMD.PLV_temp
        rf[5'h02][2]   <= rf[5'h01][2];  //PRMD.PIE=CRMD.IE_temp
        rf[5'h04][21:16] <= wb_ecode;      // EState.Ecode是6位
        rf[5'h04][30:22] <= wb_esubcode; //EState.Esubcode=wb_esubcode
        // ERA = PC for all exceptions (handler adjusts for SYS/BRK if needed)
        rf[5'h05][31: 0] <= wb_pc;
        if (error_addr) begin                                                                       // 条件成立时执行该分支。
            rf[5'h06] <= wb_badv;
        end
        if (vaddr_ex) begin                                                                         // 条件成立时执行该分支。
            rf[5'h10][31:13] <= wb_badv[31:13];
        end
    end
    // 2.ertn_flush ���� 
    if(ertn_flush) begin                                                                            // 条件成立时执行该分支。
        rf[5'h01][1:0] <= rf[5'h02][1:0];//CRMD.PLV=PRMD.PPLV
        rf[5'h01][  2] <= rf[5'h02][  2];//CRMD.IE=PRMD.PIE
        if(rf[5'h04][21:16] == 6'h3f) begin //ESTATE.Ecode==0x3f
            rf[5'h01][3]   <= 1'b0; //CRMD.DA = 0
            rf[5'h01][4]   <= 1'b1; //CRMD.PG = 1
        end
        rf[5'h1a][2] <= 1'b0; // Clear KLO on ERTN
    end
    // 3. CSR write (timer IS[11] handled separately below)
    else if (we /* && ~(wnum == 16'h06)*/) begin //ERA����д
        if(wnum == 16'h00) begin//CRMD ��[8:0]��д
            rf[csr_waddr][ 8: 0] <= wdata[ 8: 0];
        end
        else if(wnum == 16'h01) begin//CRMD ��[8:0]��д
            rf[csr_waddr][ 2: 0] <= wdata[ 2: 0];
        end
        else if(wnum == 16'h04) begin //ECFG[10] [31:13]永远为0不允许修改
            rf[csr_waddr][ 9: 0] <= wdata[ 9: 0];
            rf[csr_waddr][12:11] <= wdata[12:11];                                                   // 时钟沿更新 rf[csr_waddr][12:11]。
        end
        else if(wnum == 16'h05) begin//ESTAT [1:0]可写
            rf[csr_waddr][ 1: 0] <= wdata[ 1: 0];
        end
        else if(wnum == 16'h0c) begin//EENTRA [5:0]����д
            rf[csr_waddr][31: 6] <= wdata[31: 6];
        end
        else if(wnum == 16'h10) begin//TLBIDX ��[4:0] [29:24] [31]��д
            rf[csr_waddr][ 4: 0] <= wdata[ 4: 0];
            rf[csr_waddr][29:24] <= wdata[29:24];                                                   // 时钟沿更新 rf[csr_waddr][29:24]。
            rf[csr_waddr][   31] <= wdata[   31];
        end
        else if(wnum == 16'h11) begin//TLBEHI ��[31:13]��д
            rf[csr_waddr][31:13] <= wdata[31:13];                                                   // 时钟沿更新 rf[csr_waddr][31:13]。
        end
        else if(wnum == 16'h12) begin//TLBELO0 ��[ 6: 0] [27: 8]��д
            rf[csr_waddr][ 6: 0] <= wdata[ 6: 0];
            rf[csr_waddr][27: 8] <= wdata[27: 8];
        end
        else if(wnum == 16'h13) begin//TLBELO1 ��[ 6: 0] [27: 8]��д
            rf[csr_waddr][ 6: 0] <= wdata[ 6: 0];
            rf[csr_waddr][27: 8] <= wdata[27: 8];
        end
        else if(wnum == 16'h18) begin//ASID ��[9:0]��д
            rf[csr_waddr][ 9: 0] <= wdata[ 9: 0];
        end
        else if(wnum == 16'h88) begin//TLBRENTRY ��[31: 6]��д
            rf[csr_waddr][31: 6] <= wdata[31: 6];
        end
        else if(wnum == 16'h180) begin//DMW0 ��[0] [5:3] [27:25] [31:29]��д
            rf[csr_waddr][    0] <= wdata[    0];
            rf[csr_waddr][ 5: 3] <= wdata[ 5: 3];
            rf[csr_waddr][27:25] <= wdata[27:25];                                                   // 时钟沿更新 rf[csr_waddr][27:25]。
            rf[csr_waddr][31:29] <= wdata[31:29];                                                   // 时钟沿更新 rf[csr_waddr][31:29]。
        end
        else if(wnum == 16'h181) begin//DMW1 ��[0] [5:3] [27:25] [31:29]��д
            rf[csr_waddr][    0] <= wdata[    0];
            rf[csr_waddr][ 5: 3] <= wdata[ 5: 3];
            rf[csr_waddr][27:25] <= wdata[27:25];                                                   // 时钟沿更新 rf[csr_waddr][27:25]。
            rf[csr_waddr][31:29] <= wdata[31:29];                                                   // 时钟沿更新 rf[csr_waddr][31:29]。
        end
        else if(wnum == 16'h60) begin//LLBCTL: KLO[2] writable, WCLLB[1] write-1-clear, ROLLB[0] read-only
            rf[csr_waddr][2] <= wdata[2]; // KLO
        end
        else if(wnum == 16'h06) begin // ERA: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h41) begin // TCFG: fully writable (EN, Periodic, InitVal)
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h07) begin // BADV: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h30) begin // SAVE0: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h31) begin // SAVE1: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h32) begin // SAVE2: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h33) begin // SAVE3: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h40) begin // TID: fully writable
            rf[csr_waddr][31:0] <= wdata[31:0];                                                     // 时钟沿更新 rf[csr_waddr][31:0]。
        end
        else if(wnum == 16'h19) begin // PGDL: [31:12] writable
            rf[csr_waddr][31:12] <= wdata[31:12];                                                   // 时钟沿更新 rf[csr_waddr][31:12]。
        end
        else if(wnum == 16'h1a) begin // PGDH: [31:12] writable
            rf[csr_waddr][31:12] <= wdata[31:12];                                                   // 时钟沿更新 rf[csr_waddr][31:12]。
        end
        else begin
        end
    end
    // 5. TLBָ��д��
    else begin
        if(we_tlbidx) begin                                                                         // 条件成立时执行该分支。
            // TLBSRCH hit writes Index + NE. On a miss, keep the old Index and
            // only set NE; Linux/NEMU depend on this architected behavior.
            // TLBRD writes PS + NE only and preserves Index.
            // Distinguish by we_tlbehi: TLBRD asserts both we_tlbidx and we_tlbehi.
            if(!we_tlbehi && !wd_tlbidx[31]) rf[5'h0f][ 4: 0] <= wd_tlbidx[ 4: 0]; // Index for TLBSRCH hit only
            if( we_tlbehi) rf[5'h0f][29:24] <= wd_tlbidx[29:24]; // PS for TLBRD only
            rf[5'h0f][   31] <= wd_tlbidx[   31];
        end
        if(we_tlbehi) begin                                                                         // 条件成立时执行该分支。
            rf[5'h10][31:13] <= wd_tlbehi[31:13];
        end
        if(we_tlbelo0) begin                                                                        // 条件成立时执行该分支。
            rf[5'h11][ 6: 0] <= wd_tlbelo0[ 6: 0];
            rf[5'h11][27: 8] <= wd_tlbelo0[27: 8];
        end
        if(we_tlbelo1) begin                                                                        // 条件成立时执行该分支。
            rf[5'h12][ 6: 0] <= wd_tlbelo1[ 6: 0];
            rf[5'h12][27: 8] <= wd_tlbelo1[27: 8];
        end
        if(we_asid) begin                                                                           // 条件成立时执行该分支。
            rf[5'h13][ 9: 0] <= wd_asid[ 9: 0];
        end
    end

    // Timer interrupt flag (ESTAT.IS[11]) management
    // Separated from main CSR write chain so TICLR clear always has
    // priority over timer re-fire (fixes livelock when InitVal is small).
    // Uses "last non-blocking assignment wins" rule in Verilog.
    if (!reset) begin                                                                               // 条件成立时执行该分支。
        if (we && (wnum == 16'h44) && (wdata[0] == 1)) begin                                        // 条件成立时执行该分支。
            rf[5'h04][11] <= 1'b0;
        end
        else if (!ertn_flush && t_en && (t_now_val == 32'h00)) begin                                // 条件成立时执行该分支。
            rf[5'h04][11] <= 1'b1;
        end
    end

    // NOTE: hw_int is NOT written into rf[5'h04] to avoid synthesis conflicts
    // with exception/timer handlers that also write different bits of rf[5'h04].
    // Instead, hw_int is merged combinationally in has_int and ESTAT read path.
end

//�쳣���������?
//vectored exception entry
wire [2:0]  ecfg_vs = rf[5'h03][18:16]; // ECFG.VS
wire [3:0]  vs_shift = {1'b0, ecfg_vs} + 4'd2; // shift = VS + 2
wire [31:0] eentry_vec_offset = (ecfg_vs != 3'b0) ? ({26'b0, wb_ecode} << vs_shift) : 32'b0;        // 声明内部信号 wb_ecode、vs_shift、b0。
assign ex_entry = wb_ex      ? ((wb_ecode == 6'h3f) ? rf[5'h14]  //TLBRENTRY
                                                    : rf[5'h07] + eentry_vec_offset) //EENTRY+vec
                : ertn_flush ? rf[5'h05]//current ERA
                             : 32'b0;   //default 0

// Combine ESTAT.IS with hw_int pins (combinational, not registered)
// Bits [1:0]=SWI (from register), [9:2]=hw_int pins, [10]=0, [11]=timer (register), [12]=IPI
// Accept all wired SoC interrupt inputs [4:0] instead of hard-wiring only bit0.
// This avoids dropping UART interrupts when SoC wiring variant places UART on
// a different hardware interrupt bit.
wire [7:0] hw_int_masked = hw_int & 8'h1F;                                                          // 声明内部信号 hw_int_masked、hw_int、h1F。
wire [12:0] estat_is_combined = {rf[5'h4][12], rf[5'h4][11], rf[5'h4][10], hw_int_masked, rf[5'h4][1:0]}; // 声明内部信号 rf、hw_int_masked、rf。
wire [12:0] ecfg_lie_for_int = (we && (wnum == 16'h04)) ? {wdata[12:11], 1'b0, wdata[9:0]}          // 声明内部信号 wdata、b0、wdata。
                                                        : rf[5'h3][12:0];
wire [ 1:0] estat_sw_for_int = (we && (wnum == 16'h05)) ? wdata[1:0]                                // 声明内部信号 wnum、h05、wdata。
                                                        : rf[5'h4][1:0];
wire [12:0] estat_is_for_int = {rf[5'h4][12], rf[5'h4][11], rf[5'h4][10], hw_int_masked, estat_sw_for_int}; // 声明内部信号 rf、hw_int_masked、estat_sw_for_int。
wire        crmd_ie_for_int  = wb_ex ? 1'b0                                                         // 声明内部信号 crmd_ie_for_int、wb_ex、b0。
                              : ertn_flush ? rf[5'h2][2]
                              : (we && (wnum == 16'h00)) ? wdata[2]
                                                         : rf[5'h1][2];
assign has_int  = crmd_ie_for_int && |(ecfg_lie_for_int & estat_is_for_int);                        // 组合生成 has_int。

//READ OUT — ESTAT read merges hw_int into IS[9:2] combinationally
wire [31:0] estat_read = {rf[`CSR_ESTATE_ADDR][31:10], hw_int_masked, rf[`CSR_ESTATE_ADDR][1:0]};   // 声明内部信号 rf、hw_int_masked、rf。
assign rdata = (csr_raddr==5'b0) ? 32'b0                                                            // 组合生成 rdata。
             : (csr_raddr==`CSR_PGD_ADDR) ? (rf[`CSR_BADV_ADDR][31] ? rf[`CSR_PGDH_ADDR] : rf[`CSR_PGDL_ADDR])
             : (csr_raddr==`CSR_TVAL_ADDR) ? time_cnt
             : (csr_raddr==`CSR_LLBCTL_ADDR) ? {29'b0, rf[`CSR_LLBCTL_ADDR][2], 1'b0, LLbit}
             : (csr_raddr==`CSR_ESTATE_ADDR) ? estat_read
             : rf[csr_raddr];
assign cntid = rf[5'h0c];                                                                           // 组合生成 cntid。
// WCLLB: writing 1 to LLBCTL[1] clears LLBit
assign llbctl_wcllb = we && (wnum == 16'h60) && wdata[1];                                           // 组合生成 llbctl_wcllb。
assign llbctl_klo = rf[`CSR_LLBCTL_ADDR][2];                                                        // 组合生成 llbctl_klo。

//TLB OUT
assign csr_asid    = rf[5'h13];                                                                     // 组合生成 csr_asid。
assign csr_tlbehi  = rf[5'h10];                                                                     // 组合生成 csr_tlbehi。
assign csr_tlbelo0 = rf[5'h11];                                                                     // 组合生成 csr_tlbelo0。
assign csr_tlbelo1 = rf[5'h12];                                                                     // 组合生成 csr_tlbelo1。
assign csr_tlbidx  = rf[5'h0f];                                                                     // 组合生成 csr_tlbidx。
assign csr_estate  = rf[5'h04];                                                                     // 组合生成 csr_estate。

endmodule

module timer(                                                                                       // 定义 timer 模块。
    input  wire          reset,                                                                     // 声明模块端口 reset。
    input  wire          clk,                                                                       // 声明模块端口 clk。
    output wire [31:0]   cntvh,                                                                     // 声明模块端口 cntvh。
    output wire [31:0]   cntvl                                                                      // 声明模块端口 cntvl。
);

reg [63:0] cnt_value;                                                                               // 声明内部信号 cnt_value。

always @(posedge clk) begin                                                                         // 在时钟沿更新本段流水状态。
    if (reset) begin                                                                                // 条件成立时执行该分支。
        cnt_value <= 64'b0;                                                                         // 时钟沿更新 cnt_value。
    end else begin
        cnt_value <= cnt_value + 64'b1;                                                             // 时钟沿更新 cnt_value。
    end
end

assign cntvl = cnt_value[31: 0];                                                                    // 组合生成 cntvl。
assign cntvh = cnt_value[63:32];                                                                    // 组合生成 cntvh。

endmodule
