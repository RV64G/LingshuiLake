// L1数据Bank同步存储阵列。

// Simulation model for Xilinx Block RAM (DATA_BANK_RAM)
// 256 x 32-bit, single-port, byte-write, WRITE_FIRST, 1-cycle read latency
module DATA_BANK_RAM(                                                                               // 定义 DATA_BANK_RAM 模块。
    input         clka,                                                                             // 声明模块端口 clka。
    input  [ 3:0] wea,                                                                              // 声明模块端口 wea。
    input  [ 7:0] addra,                                                                            // 声明模块端口 addra。
    input  [31:0] dina,                                                                             // 声明模块端口 dina。
    output [31:0] douta                                                                             // 声明模块端口 douta。
);

`ifdef SYNTHESIS
// Vivado cannot infer a block RAM from the behavioral partial-byte
// WRITE_FIRST mux below.  XPM expresses the same 256x32, byte-write,
// one-cycle-read contract explicitly and maps each bank to one RAMB18E1.
wire unused_sbiterra;                                                                               // 声明内部信号 unused_sbiterra。
wire unused_dbiterra;                                                                               // 声明内部信号 unused_dbiterra。

xpm_memory_spram #(
    .ADDR_WIDTH_A(8),
    .AUTO_SLEEP_TIME(0),
    .BYTE_WRITE_WIDTH_A(8),
    .CASCADE_HEIGHT(0),
    .ECC_MODE("no_ecc"),
    .IGNORE_INIT_SYNTH(1),
    .MEMORY_INIT_FILE("none"),
    .MEMORY_INIT_PARAM("0"),
    .MEMORY_OPTIMIZATION("true"),
    .MEMORY_PRIMITIVE("block"),
    .MEMORY_SIZE(8192),
    .MESSAGE_CONTROL(0),
    .READ_DATA_WIDTH_A(32),
    .READ_LATENCY_A(1),
    .READ_RESET_VALUE_A("0"),
    .RST_MODE_A("SYNC"),
    .SIM_ASSERT_CHK(0),
    .USE_MEM_INIT(0),
    .WAKEUP_TIME("disable_sleep"),
    .WRITE_DATA_WIDTH_A(32),
    .WRITE_MODE_A("write_first"),
    .WRITE_PROTECT(1)
) data_bank_xpm (
    .dbiterra(unused_dbiterra),
    .douta(douta),
    .sbiterra(unused_sbiterra),
    .addra(addra),
    .clka(clka),
    .dina(dina),
    .ena(1'b1),
    .injectdbiterra(1'b0),
    .injectsbiterra(1'b0),
    .regcea(1'b1),
    .rsta(1'b0),
    .sleep(1'b0),
    .wea(wea)
);
`else
// Portable simulation model with the same partial-byte WRITE_FIRST behavior.
reg [31:0] mem [0:255];                                                                             // 声明内部信号 mem。
reg [31:0] douta_r;                                                                                 // 声明内部信号 douta_r。

always @(posedge clka) begin                                                                        // 在时钟沿更新本段流水状态。
    if (|wea) begin                                                                                 // 条件成立时执行该分支。
        if (wea[0]) mem[addra][ 7: 0] <= dina[ 7: 0];                                               // 条件成立时执行该分支。
        if (wea[1]) mem[addra][15: 8] <= dina[15: 8];                                               // 条件成立时执行该分支。
        if (wea[2]) mem[addra][23:16] <= dina[23:16];                                               // 条件成立时执行该分支。
        if (wea[3]) mem[addra][31:24] <= dina[31:24];                                               // 条件成立时执行该分支。
        douta_r <= {wea[3] ? dina[31:24] : mem[addra][31:24],                                       // 时钟沿更新 douta_r。
                    wea[2] ? dina[23:16] : mem[addra][23:16],
                    wea[1] ? dina[15: 8] : mem[addra][15: 8],
                    wea[0] ? dina[ 7: 0] : mem[addra][ 7: 0]};
    end else begin
        douta_r <= mem[addra];                                                                      // 时钟沿更新 douta_r。
    end
end

assign douta = douta_r;                                                                             // 组合生成 douta。
`endif

endmodule
