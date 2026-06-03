# PMON/Linux Bring-up Fix Notes

本文记录的是为了让 `gzrom.bin` 中的 PMON 继续启动、并为后续 Linux 启动作准备而改过的 CPU/总线逻辑。这里不记录 ILA/debug 线清理，只记录会影响功能或时序的修复。

## 1. CACOP 在流水线停住时提前发出

相关文件：

- `exe_stage.v`

现象：

- PMON 停在 `Scanning device for bad blocks` 附近。
- ILA 里可以看到 PC 在少数几条指令附近反复，数据口没有等到对应的 `data_ok`。

原因：

- `CACOP` 是一种 cache 操作指令。它虽然走数据 SRAM/cache 这条通路，但它也必须和普通访存一样遵守流水线握手。
- 旧逻辑只要 EX 阶段看到 CACOP，就可能把 cache 操作发出去。若 MEM 阶段此时不能接收新指令，cache 侧可能已经完成并给出一个很窄的 `data_ok`，但 MEM 阶段还没有真正开始等它，结果这个完成信号被错过。

解决：

- `cacop_valid` 和 `ibar_flush` 都加上 `ms_allowin` 门控。
- 数据请求 `data_sram_req` 也只在 EX 能进入 MEM 时发起。

效果：

- cache 操作的发起时刻与流水线前进绑定，避免“外设/cache 已经做完，但流水线还没开始等”的丢脉冲问题。

## 2. PMON 可能执行本 CPU 不支持的 CACOP 类型

相关文件：

- `core_Cache_wrap.v`
- `id_stage.v`

现象：

- PMON 在 cache 初始化或 NAND 扫描前后卡住。
- ILA 中出现 CACOP code，但 ICache/DCache 都没有真正接手这个操作。

原因：

- LoongArch 的 `CACOP` code 里不仅能表示 L1 I-cache 和 L1 D-cache，也可能表示更高层级 cache。
- 本 CPU 目前只有 L1 I/D cache，没有 L2/L3 cache。
- 如果 PMON 认为机器有 L2/L3，它会发对应 CACOP。旧逻辑既没有实现这些 cache，也没有给 CPU 一个完成响应，于是流水线会一直等。

解决：

- `id_stage.v` 的 `CPUCFG` 返回值改成只声明 L1 I-cache 和 L1 D-cache：
  - `CPUCFG10 = 32'h00000005`
  - `CPUCFG11 = 32'h04080001`
  - `CPUCFG12 = 32'h04080001`
- `core_Cache_wrap.v` 中把 I-cache type 0 路由到 ICache，把 D-cache type 1 路由到 DCache。
- Linux 的 DMA cache 维护可能发到 type/level 2；当前硬件没有独立二级 cache，因此把 type 2 并入 DCache 处理。
- 其它 unsupported CACOP 对当前硬件等价于 no-op：给 CPU `addr_ok/data_ok`，但不操作 cache。

效果：

- PMON 不再被误导去依赖不存在的 cache 层级。
- 即使固件仍发出高层级 CACOP，CPU 也会按“本机无此 cache，操作完成”继续执行。

## 3. 取指 ADEF 与物理地址洞混在一起

相关文件：

- `if_stage.v`

现象：

- 早期调试里，取指异常判断中有类似 `next_paddr[31:8] == 24'h00f000` 的硬编码。
- 这类判断容易把板级地址译码问题和 LoongArch 架构异常混在一起。

原因：

- 架构上的取指 ADEF 应该主要看虚拟 PC，例如是否对齐、用户态是否取内核地址。
- `0x00f000xx` 这种物理地址模式不是 LoongArch 规范里的 ADEF 条件，更像板级地址译码洞保护。

解决：

- 把判断拆成两个信号：
  - `fetch_priv_adef`：架构相关的取指权限错误。
  - `fetch_paddr_hole_adef`：板级物理地址洞保护。
- 保留物理地址洞保护，但在注释中明确它不是 TLB/架构异常规则。

效果：

- 后续如果要完善规范行为，可以单独处理架构 ADEF，不会和板级防护条件纠缠在一起。

## 4. IF 阶段异常信息形成长时序路径

相关文件：

- `if_stage.v`

现象：

- routed timing 里最坏路径约为 `-1ns`。
- 旧的最坏路径集中在：
  - `id_stage/fs_to_ds_bus_r[62]`
  - 经过分支判断、IF `nextpc`、TLB/异常判断
  - 回到 IF/ID 的 `fs_to_ds_bus_r[65..104]`

原因：

- ID 阶段刚解码出分支，IF 阶段马上用分支目标计算 `nextpc`。
- 同一个周期里 IF 又用 `nextpc` 做 TLB 查询、ADEF 判断、BADV/ECODE 生成，并把这些异常字段塞进 IF/ID bus。
- 这相当于把“分支解码 -> 取指地址 -> TLB -> 异常字段 -> 流水寄存器”串成了一条长组合路径。

解决：

- IF 发起取指请求时，把本次取指对应的异常元数据寄存下来：
  - `fs_vaddr_ex`
  - `fs_ecode`
  - `fs_error_faddr`
  - `fs_badv`
- `fs_to_ds_bus` 使用这些寄存后的元数据，而不是每周期实时用当前 `nextpc` 组合生成。
- `fs_badv` 无条件保存 `nextpc`。它是否有效由 `fs_error_faddr/fs_vaddr_ex` 决定。这样可以避免综合器把 `exception ? nextpc : 0` 映射到寄存器 reset 脚，形成新的长路径。

效果：

- 异常元数据与实际发出的取指请求绑定，语义更清楚。
- 切断 ID 分支解码到 IF 异常字段的长组合反馈。

## 5. SPI 状态轮询卡住的待验证疑点

相关文件：

- `core_Cache_wrap.v`
- `sram_axi_bridge_2x1.v`
- 板级 SPI 控制器在 `../SPI/godson_sbridge_spi.v`，属于框架文件，当前不改

现象：

- 扫坏块能打印出坏块信息和 NANDFlash info 后，又卡在后续轮询。
- 新 ILA 中反复看到：
  - PC 小圈：`07074dc8/07074dcc/07074dd0/07074dd4`
  - AXI read 地址：`1fe80001`
  - 上一次保留的 AXI write 地址：`1fe80002`

已确认事实：

- `1fe8xxxx` 在当前 SoC 地址译码中走 SPI 控制器，不是 APB/NAND 控制器。
- SPI 控制器的寄存器窗口本身是 byte-addressed：
  - `1fe80001` 对应 SPI status。
  - `1fe80002` 对应 SPI FIFO/data。
- 因此 CPU 发精确 byte 地址是合理行为，不能简单把它改成 word-aligned。
- 新 ILA 里 AXI 读通道有返回，流水线不是卡在等待 `rvalid`。

疑点：

- SPI status byte 返回值可能一直不满足 PMON 的退出条件。
- 也可能是 CPU 返回数据链路中的 byte lane 处理不符合 SPI 控制器返回格式。
- 只看 `AR=1fe80001` 不够，必须同时看：
  - AXI 原始 `rdata`
  - bridge 返回给 cache wrap 的 `cache_data_ret_data`
  - wrap 对齐后送进 CPU 的 `cpu_data_rdata`
  - MEM 阶段 `ms_final_result`

当前决定：

- 不修改框架文件，包括 SPI、APB、NAND、AMBA。
- 不做功能改动，只在 `myCPU/core_top.v` 的现有 ILA debug bus 空位中补返回数据观察点。
- 等下一轮数据确认是“SPI 真的一直忙/空”，还是“CPU 对 byte lane 的抽取错了”。

判断边界：

- 不能因为卡在外设轮询，就直接认定外设/框架错。
- 这次地址已经确认是 SPI，而不是 NAND/APB，所以之前“NAND byte-lane 兼容”的判断撤回。
- 如果要做功能修复，优先只在 `myCPU` 内处理 CPU 自己的数据返回/抽取问题。

## 6. 下一步验证建议

时序：

- 当前已经看到最坏路径从旧的 IF/ID bus feedback 换到了 `fs_badv_reg[*]/R` 一类路径。
- 上面第 4 点已经继续把 `fs_badv` 的条件清零去掉；下一轮重点看最坏路径是否还在 `if_stage/fs_badv_reg[*]/R`。
- 现在不能武断说“卡死一定是时序违例导致”。时序违例会让上板行为不可信，但这次卡点的 PC 和 `AR=1fe80001` 更像是 SPI 状态轮询读值不符合软件预期。
- 2026-05-15 的 routed setup 报告显示共有 33 个 failing endpoints，全部是 ID 分支反馈到 IF fetch 异常寄存器这一族；详见第 7 点。
- 如果下一轮仍有 WNS/TNS，可以在 Vivado Tcl Console 里导出所有 failing setup path，再按 Source/Destination 归类：
  - `report_timing -setup -slack_lesser_than 0 -max_paths 200 -sort_by group -file timing_setup_fail_all.rpt`
  - `report_timing_summary -setup -max_paths 200 -file timing_summary_setup_200.rpt`

## 7. 实现后时序：ID 到 IF 的分支反馈路径

相关文件：

- `id_stage.v`
- `exe_stage.v`
- `mycpu_core_sram.v`

现象：

- routed setup 报告里共有 33 条 failing endpoints，hold 没有违例。
- failing setup 全部来自同一个路径族：
  - Source: `id_stage/fs_to_ds_bus_r_reg[59]`
  - Destination: `if_stage/fs_vaddr_ex_reg`、`if_stage/fs_badv_reg[*]`、`if_stage/error_faddr_r_reg`
- 这说明问题不是随机布线，而是 ID 阶段分支解码/比较直接组合回 IF，IF 又立刻用 `nextpc` 做 TLB/异常判断。

原因：

- 原设计为了少一拍分支 penalty，在 ID 阶段组合产生 `br_bus`。
- `br_bus` 进入 IF 后会参与 `nextpc`，再进入 `vaddr_trans/TLB`，最后生成 fetch 异常信息。
- 这条路径跨了 ID、IF、TLB，逻辑级数和布线都偏重，实现后 WNS 约 -1ns。

解决：

- 改成所有分支都在 EX 阶段解析。
- ID 不再直接驱动 IF 跳转，`br_taken/br_target` 固定为 0。
- ID 只把分支类型和 offset 送给 EX：
  - `ds_es_br_op[7:0] = {b/bl, beq, bne, blt, bge, bltu, bgeu, jirl}`
  - `ds_es_br_offs = jirl ? jirl_offs : br_offs`
- EX 根据已经进入流水线的操作数判断是否跳转，并用已有的 `es_br_flush/es_br_target` 冲刷 IF/ID。

效果：

- 直接切断 `ID decode/compare -> IF nextpc -> IF TLB/exception` 反馈路径。
- 代价是所有 taken branch 多一拍 redirect penalty。
- 这是架构级时序优化，不涉及外部 AXI/APB 框架。

功能：

- `AR=1fe80001` 在这里是 SPI 状态寄存器 byte read，本身不是错误。
- 如果仍卡在同一个 PC 小圈，需要用新增 ILA 数据确认返回值链路。
- 只有看到返回值，才能判断是 SPI 状态位真的没变，还是 CPU byte lane/符号扩展/软件判断出了问题。

## 8. SPI FIFO 写被错误标成 word 写

相关文件：

- `sram_axi_bridge_2x1.v`
- `sram_axi_bridge_blocking.v`

现象：

- ILA 中 CPU 反复读 `1fe80001`，返回链路确认最终读到的 SPI status 是 `0x05`。
- 在 `godson_sbridge_spi.v` 中，`0x05` 表示：
  - bit2 `wfempty = 1`，TX FIFO empty。
  - bit0 `rfempty = 1`，RX FIFO empty。
- 同时 ILA 里上一次写地址是 `AWADDR=1fe80002`，`WSTRB=4'b0100`，但 `AWSIZE=3'b010`。

原因：

- `1fe80002` 是 SPI FIFO/data 寄存器的 byte 地址。
- SPI 控制器只把以下访问当成寄存器写：
  - byte 写，`buf_size == 3'b000`
  - 或地址 `+2` 的 halfword 写，`buf_size == 3'b001 && buf_addr[2:0] == 3'b010`
- 旧的 `myCPU` 写桥把所有写请求的 `AWSIZE` 都发成 word，即使 `WSTRB` 已经说明这是 byte 写。
- 结果 SPI 控制器看到的是“word-size 写到 `+2`”，不满足 `write_valid` 条件，写 FIFO 被忽略，status 就一直是 `0x05`。

解决：

- 不修改 SPI/APB/NAND/AMBA 框架文件。
- 在 `myCPU` 的 SRAM-to-AXI 写桥里，根据 data 单拍写的 `WSTRB` 生成 `AWSIZE`：
  - one-hot `WSTRB` -> byte，`AWSIZE=3'b000`
  - `0011/1100` -> halfword，`AWSIZE=3'b001`
  - 其他情况，包括 cache line/burst 写 -> word，`AWSIZE=3'b010`
- 延迟写缓冲也一起保存推导出的 `wr_buf_size`，避免 deferred AW 又退回 word size。

效果：

- `1fe80002` + `WSTRB=4'b0100` 会作为 byte 写发给 SPI 控制器。
- SPI FIFO 写能真正生效，后续状态轮询才有机会退出。

## 9. Linux NAND 扫描的新卡点：NAND DMA 请求未被清掉

相关文件：

- `core_top.v`，仅用于 ILA 观测
- `sram_axi_bridge_2x1.v`，CPU 主 AXI 口
- 框架侧 DMA/NAND 文件目前只读不改

现象：

- PMON 的 `Scanning device for bad blocks` 已经能通过。
- Linux 启动到 `ls1a-nand driver initializing` 后，再次打印 `Scanning device for bad blocks` 并卡住。
- ILA 中 PC 固定在 `a05cd394/a05cd398/a05cd39c/a05cd3a0` 这一小圈。
- CPU 反复读 `1fe78000`，读回值稳定为 `0x87e12203`。

判断：

- `1fe78000` 属于 APB/NAND 控制器窗口。
- NAND 命令寄存器高 16 位格式为：
  - bit31：`NAND_DMA_REQ`
  - bits28:24：`NAND_STATE`
  - bits23:20：`NAND_CE_o`
  - bits19:16：`NAND_IORDY_i`
- `0x87e12203` 表示：
  - `NAND_DMA_REQ = 1`
  - `NAND_STATE = READ_TRANSFER`
  - NAND 控制器已经进入需要 DMA 搬运数据的阶段。

当前结论：

- 这一次和之前 PMON 的 SPI byte 写问题不是同一个问题。
- CPU 读 NAND 状态寄存器的 AXI/APB 返回链路看起来是通的：窗口内反复有 `ARVALID/RVALID`，返回值也稳定。
- 新一版带同步触发的 ILA 已经抓到 Linux 写 `1fd0_1160` 的完整 AW/W/B：
  - CPU 在 Linux `st.w` 处确实写到了 DMA order register。
  - 但实际 AXI `WDATA` 是 `0x00000000`。
  - 随后 `order_addr_in` 从上一笔有效地址变成了 `0x00000000`。
  - NAND 再拉起 `dma_req` 时，DMA 没有有效 start/order，所以不会访问 NAND APB 数据窗口，Linux 一直轮询 `1fe7_8000` bit10。
- 因此当前优先怀疑点不再是 NAND/DMA 框架，而是 CPU 内部 `ld.w -> ori -> st.w` 这段的 store-data 前递或流水暂停。框架侧暂不做功能修改。
- 2026-06-02 新抓数确认 CPU order 写已经正确出现：
  - CPU 对 `1fd0_1160` 的 AW/W/B 都完成。
  - 实际写入 order 数据为 `0x0115b008`。DMA 代码中 `order_addr_in[3]` 是 start，`ask_addr={order_addr_in[31:5],5'h0}`，所以 DMA 会读 `0x0115b000`，这个 order 值本身合理。
  - order 写之后，CPU status 从 `0x00f10440` 变为 `0x87e12203`，即 `bit31=1`、`bit10=0`，随后进入连续 busy 轮询。
- 新抓数还显示 order 前尝试过的内部 DCache index writeback/invalidate 没有产生 descriptor 页写回。因此 CPU order 路径已经不像主因，主因仍更像 descriptor 数据没有正确落到 DMA 可见的 DDR 中。
- 曾尝试在写 order 前做两条 16B cache line、两路 index writeback/invalidate，但后续数据证明它会碰到同 index 的其它脏行，且没有解决 descriptor 可见性问题；这段实验逻辑已经从数据路径中移除。
- 2026-06-02 后续 DMA ILA 用当前 256-bit bus 的 `[195]` 抓到 DMA start：
  - `order_addr_in` 从旧值变为 `0x0115b008`，随后被 `finish_read_order` 清成 `0x0115b000`。
  - DMA 发出 `ARVALID`，`ARADDR=0x0115b000`。
  - 随后 4 拍 `RVALID` 返回，`dma0_rdata` 全部为 `0`。
  - DMA 因此把 `dma_dev_addr/dma_mem_addr/count_length` 解码成 0，随后对 APB 地址 0 做无效 ack，最后再次进入 `dma_req` 无 ack。
- 2026-06-02 16:02 的 CPU ILA 用旧 `[349]` 抓到第一批 descriptor 页原始 store：
  - 触发点为 `0x0115b000`，随后连续写到 `0x0115b189`。
  - 所有写数据都是 `0`，`wstrb` 按 byte lane 轮转。
  - 这更像 descriptor/buffer 清零阶段，不是最终填 descriptor 字段。因此旧 `[349]` 会过早触发，不能继续靠加深窗口硬等。
- 因此当前最直接的下一步不是继续抓 DMA，而是抓 CPU core 发出的 descriptor 页非零原始 store。新 ILA 映射已改成：
  - `[349]`：CPU descriptor 页非零 store 已被接受，推荐触发。
  - `[348]`：CPU descriptor 页任意 store 已被接受。
  - `[347]`：CPU descriptor 页 store 请求。
  - `[223:192]`：触发时的 CPU store 地址。
  - `[127:96]`：触发时/最近一次 CPU descriptor store 地址。
  - `[95:64]`：触发时/最近一次 CPU descriptor store 写数据。
  - `[63:32]`：低 4 位是 `wstrb`。
  - `[31:0]`：抓到该 store 附近的 PC 参考值。
- 2026-06-02 16:26 的 CPU ILA 用新 `[349]` 抓到 descriptor 非零原始 store：
  - `0x0115b000 = 0x00000000`
  - `0x0115b004 = 0x0115d000`
  - `0x0115b008 = 0x1fe78040`
  - `0x0115b00c = 0x00000010`
  - `0x0115b010 = 0x00000000`
  - `0x0115b014 = 0x00000001`
  - `0x0115b018 = 0x00000001`
  - 随后 CPU 写 `1fd0_1160 = 0x0115b008`，order 本身仍正确。
- 同一窗口显示 order 前软件 CACOP 和实验性硬件 index writeback/invalidate 都没有产生 `0x0115bxxx` descriptor 页写回；硬件实验逻辑期间反而出现同 index 的其它脏行写回，如 `0x010dc010`。因此当前问题已经不是 CPU descriptor 内容，而是 descriptor 内容没有稳定写到 DMA 可见的 DDR。
- 当前修复转为参考 `theirCPU` 的通用路径：CPU 不在 DMA order 写入处做功能特判，依赖 Linux/PMON 发出的 CACOP 和内存属性保证 descriptor 对 DMA 可见。`cache.v` 已按参考核思路补上 CACOP 与写命中 buffer 的互锁，避免紧跟 store 的 hit writeback/invalidate 把旧 cache line 写回 DDR；`core_Cache_wrap.v` 仍把 Linux 可能发出的 type/level 2 CACOP 并入 DCache 处理。
- DMA order 前硬件清理宏已经删除；当前代码里没有 descriptor 页特判、没有固定 `0x0115bxxx` 页特判，也没有全 DCache 扫描。
- 功能路径里已经去掉固定 `0x0115bxxx` 页 uncached 回退，避免把当前 Linux 分配到的偶然物理页写进硬件行为。
- 2026-06-02 新 ILA `iladata1..4` 确认：CPU 在 order 前对 `0x0115b000/0x0115b010` 发出 DCache CACOP，DCache 内部进入 `INV/WBWAIT`，但 `core_Cache_wrap.v` 原来只在 `data_mem_type` 为 cached 时才把 `cache_data_wr_req` 转给 AXI bridge；因此 CACOP dirty writeback 被 wrapper 屏蔽，DMA 读 `0x0115b000` 仍返回全 0。当前已把 `dcache_cacop` 新发/锁存期间并入 `dcache_bus_active`。
- 2026-06-02 后续 `iladata1/2` 仍显示同一现场：descriptor 写入后，CACOP lookup 命中并返回 `data_ok`，但 `INV` 期间没有 raw/writeback 请求，DMA 仍从 `0x0115b000` 读到四拍全 0。对照 `theirCPU` 后，`cache.v` 的 dirty 判定也把 pending hit-write buffer 并入；同时把 DCache `read_out/cache_hit/way*_dirty/inv_needs_wr/raw_wr_req` 放入 CPU ILA 高位 `[341:320]`，用于区分 dirty 判定失败还是总线请求被挡。
- 2026-06-02 新 ILA 高位确认：DCache 在 `0x0115b000/0x0115b010` 的 CACOP 中 `cache_hit=1`、dirty=1、`inv_needs_wr=1`、raw `wr_req=1`，但 wrapper 外侧 `[367]` 仍为 0。原因是 CACOP 在 LOOKUP 命中时误给了 `data_ok`，导致 wrapper 的 `dcache_cacop_r` 提前清零；随后 DCache 内部到 `INV` 才抬 raw `wr_req` 时，`data_mem_type` 已经回到 0，写回又被 bus selector 挡住。当前修复：CACOP LOOKUP 不再早给普通读 hit 的 `data_ok`；`dcache_bus_active` 也额外并入 raw `cache_data_rd_req/cache_data_wr_req`。

下一步 ILA 建议：

- `core_top.sv` 里的 ILA 打包逻辑已经直接常开，不再需要 Vivado Verilog define 里额外打开调试宏。
- 为了减少 ILA 的 BRAM 占用，现在只把两个收窄后的 packed bus 标成 `MARK_DEBUG`：
  - `dbg_cpu_nand_bus[383:0]`
  - `dbg_soc_nand_dma_bus[255:0]`
- 旧的 `dbg_ila_*`、`dbg_dma_*` 宽 bus 只作为内部拼接来源保留，不再建议放进 ILA。
- 推荐触发位：
  - 最高位自检触发：CPU ILA 用 `dbg_cpu_nand_bus[383] == 1`，DMA ILA 用 `dbg_soc_nand_dma_bus[255] == 1`。CPU 位常 1，DMA 位是 `aclk` 下的计数翻转位，用于确认 bitstream/LTX/probe/clock 链路。
  - CPU ILA：`dbg_cpu_nand_bus[373] == 1` 抓 CPU 写 `1fd0_1160` 的 W 握手；`[374]` 是对应 B 握手，`[372]` 是 AW 握手。
  - CPU ILA：抓 `dbg_cpu_nand_bus[361] == 1` 看 DCache CACOP 输入，抓 `[371]` 看 CPU 侧 CACOP 事件。
  - 如果要直接抓连续 busy 卡死现场，CPU ILA 用 `dbg_cpu_nand_bus[381] == 1`。
  - 如果只想抓任意一次 busy status 返回，CPU ILA 用 `dbg_cpu_nand_bus[382] == 1`。
  - 如果怀疑 DMA 收到 NAND 请求但不响应，DMA ILA 用 `dbg_soc_nand_dma_bus[254] == 1`。

`dbg_cpu_nand_bus` 位定义（早期 NAND FSM 直连版，当前以后一段 `core_top.sv` 单顶层映射为准）：

- `[383]`：CPU ILA 自检触发，常 1。
- `[382]`：CPU 读 NAND status 返回，但 `RDATA[10] == 0`。
- `[381]`：CPU 连续读到 busy status。
- `[380]`：CPU NAND status 读 R 握手。
- `[379]`：CPU NAND status 读 AR 握手。
- `[378]`：`RDATA[10]`，Linux 正在等的 done bit。
- `[377]`：`RDATA[31]`，NAND DMA/busy request bit。
- `[376]`：DMA req-stuck 同步到 CPU。
- `[375]`：DMA B 响应同步到 CPU。
- `[374:372]`：CPU DMA order B/W/AW 事件。
- `[371:350]`：低位核心状态。
- `[319:288]`：CPU status `RDATA`。
- `[287:256]`：CPU `ARADDR`。
- `[255:224]`：DS PC。
- `[223:192]`：ES PC。
- `[191:160]`：MS PC。
- `[159:128]`：WB PC。
- `[127:96]`：NAND `nand_command`。
- `[95:64]`：NAND FSM 状态打包：`NAND_STATE/NAND_DONE/NAND_DMA_REQ/DMA_OP_DONE/NAND_GO/NAND_CE_/NAND_IORDY/NAND_HIT/ADDR_pointer/WAIT_NUM/HOLD_NUM`。
- `[63:32]`：`data_count / READ_MAX_COUNT`。
- `[31:0]`：`NAND_OP_NUM`。

当前 `core_top.sv` 单顶层里的兼容实现：

- 仍然通过 chiplab 原来的 `dbg_ila_store_bus[383:0]` 输出，不额外改框架端口。
- `dbg_ila_store_bus` 已经在 `aclk` 下打一拍，ILA 看到的事件整体晚 1 拍，用来隔离 ILA 对 CPU 主路径的负载。
- `soc_top.v` 里只把 `dbg_cpu_nand_bus[383:0]` 标成 CPU ILA probe；旧的 PC/addr/core/wrap/cache/axi 宽 probe 已经空接，给 ILA 深度让路。
- 只接了 CPU/AXI 侧能直接拿到的通用信号，还没有接 NAND 内部 FSM；DMA 侧仍然用独立的 `dbg_soc_nand_dma_bus[255:0]`。代码中已经去掉固定 descriptor 页探针，`0x0115bxxx` 只保留在历史抓波记录里。
- `[383]`：CPU ILA 自检触发，常 1。如果这位无法触发，先查 bitstream/LTX/probe 是否对应。
- `[382]`：CPU 读 `1fe7_8000` 返回且 bit10 为 0。
- `[381]`：连续 16 次以上读到 busy status。
- `[380]`：CPU 读 `1fe7_8000` 的 R 握手。
- `[379]`：CPU 读 `1fe7_8000` 的 AR 握手。
- `[378]`：最近一次 status bit10。
- `[377]`：最近一次 status bit31。
- `[376]`：CPU 写 `1fd0_1160` 时 WDATA 为 0。
- `[375]`：CPU 侧宽事件，包含 NAND/status/order 访问、CACOP 事件、descriptor cache 写回事件。
- `[374:372]`：CPU DMA order B/W/AW 事件。
- `[371]`：CPU 侧 CACOP 事件。
- `[370]`：当前/锁存 CACOP type/level 2。
- `[369]`：当前 CACOP 走 DCache。
- `[368]`：当前 CACOP 被当作 unsupported/no-op。
- `[367]`：DCache/数据口正在向 bridge 发写请求：`cache_data_req & cache_data_wr`。
- `[366]`：bridge 当前可接受 DCache 写请求：`cache_data_wr_rdy`。
- `[365]`：bridge 内部写请求已采样/启动：`debug_wr_req`。
- `[364]`：bridge `AWVALID` 寄存态。
- `[363]`：bridge 写事务未完成：`debug_wr_valid`。
- `[362]`：bridge 写 buffer 有效：`debug_wr_buf_valid`。
- `[361]`：DCache CACOP 输入有效。
- `[360]`：DCache CACOP mode 已锁存。
- `[359]`：DCache `data_ok`。
- `[358]`：DCache `addr_ok`。
- `[357:356]`：DCache 返回 `ret_valid/ret_last`。
- `[355:350]`：CPU 数据 AXI `AW/W/B/AR/R` 握手和 `WLAST`。
- `[349:347]`：保留，当前为 0。
- `[346:343]`：DCache `main_state[3:0]`。
- `[342]`：DCache `write_state`。
- `[341]`：DCache `read_out`，LOOKUP 已读出 tag/data/dirty。
- `[340]`：DCache `cache_hit`。
- `[339:338]`：DCache `way0_hit/way1_hit`。
- `[337:336]`：DCache `way0_dirty/way1_dirty`，已经并入 pending hit-write buffer。
- `[335]`：DCache CACOP `INV` 期间认为需要写回：`inv_needs_wr`。
- `[334]`：DCache 原始 `wr_req`，在 wrapper 总线选择前观察。
- `[333:332]`：CACOP hit/index invalidation dirty 判断：`cacop_tlb_inv_dirty/cacop_dir_inv_dirty`。
- `[331:330]`：pending hit-write buffer 对 dirty 的贡献：`pending_way0_dirty/pending_way1_dirty`。
- `[329]`：CPU 数据口 `addr_ok`。
- `[328]`：数据口当前 `mem_type`。
- `[327:320]`：DCache 原始写回地址 index：`wr_addr[11:4]`。
- `[319:288]`：最近一次 `1fe7_8000` status 返回数据。
- `[287:256]`：最近一次数据 AXI `ARADDR`。
- `[255:224]`：最近一次 CPU 写 `1fd0_1160` 的 order 指针。
- `[223:192]`：CPU 数据口当前地址。
- `[191:160]`：当前/最近 active AXI `AWADDR`。
- `[159:128]`：WB PC。
- `[127:0]`：`{dbg_cpu_data_addr, last_dma_order_wdata, last_cacop_bus, 18'b0, WB_PC}`。

完整接入 NAND FSM 版本的判读方法：

- 如果 `[319:288]` 的 bit10 为 0，同时 `[95:64]` 里 `NAND_DONE=0`，说明 NAND FSM 没走完。
- 如果 `NAND_DONE=1` 但 `[319:288]` bit10 仍为 0，说明 NAND command/status 寄存器更新或 CPU 读回链路有问题。
- 如果 `data_count` 已到 `READ_MAX_COUNT`、`NAND_OP_NUM=0` 但 `NAND_DONE=0`，继续看 `NAND_STATE/WAIT_NUM/DMA_OP_DONE/NAND_IORDY` 卡在哪个条件。

当前单顶层版本的优先判读方法：

- 如果 CPU ILA 最高位能抓到、DMA ILA 最高位抓不到，优先查 `soc_up.xdc` 里的 `u_ila_1` 时钟/probe 连接和 `.ltx` 是否匹配；当前 DMA 最高位是 `aclk` 计数翻转位，不依赖 NAND/DMA 事件。
- 如果 `[376]` 拉高，说明 CPU 写 `1fd0_1160` 的 AXI WDATA 为 0，继续回头看 store-data 前递/暂停和该 bitstream 是否包含 `mem_es_dep_stall`。
- `[367:362]` 可用来看 CACOP dirty writeback 有没有持续等到 bridge 接收；正常应先见 `[367]` 请求，等 `[366]` 为 1 时 `[365]` 拉起，随后看 `[355]`/`[353]` 的 AXI AW/B。
- 如果 `[370]` 拉高但 `[369]` 不拉高或 `[368]` 拉高，说明 type 2 CACOP 没有正确走 DCache。
- 如果 `[374:372]` 有完整 AW/W/B，且 `[255:224]` 是非 0 order 地址，但 DMA ILA 仍然没有读 order，再看框架 DMA 仲裁/请求侧。
- 如果 `[382]` 或 `[381]` 拉高，且 `[319:288]` 长期保持 bit31=1、bit10=0，说明 Linux 仍在等 NAND DMA 请求完成。

当前 `soc_top.v` 里 `dbg_soc_nand_dma_bus[255:0]` 的收窄映射：

- `[255]`：DMA ILA 自检触发，来自 `aclk` 域计数器 `dbg_dma_alive_cnt[7]`。如果这位无法触发，先查 bitstream/LTX/probe/clock 是否对应。
- `[254]`：`dma_req` 连续保持且没有 `dma_ack`。
- `[253:248]`：`dma_req/dma_ack/dma0_gnt/dma_int/write_dma_end/nand_int`。
- `[247:243]`：DMA AXI `AR/R` 控制。
- `[242:236]`：DMA AXI `AW/W/B` 控制。
- `[235:232]`：DMA APB `start/rw/psel/penable`。
- `[231:224]`：`dma_req` 无 ack 计数。
- `[223:192]`：`order_addr_in`。
  - `[195]` 对应 `order_addr_in[3]`，也就是 DMA start 位；当前推荐用它抓 DMA 刚收到 order 的窗口。
- `[191:160]`：DMA `ARADDR`。
- `[159:96]`：DMA 读 descriptor 的返回数据 `dma0_rdata`。
- `[95:64]`：DMA 解码出的设备地址 `dma_dev_addr`。
- `[63:32]`：DMA 解码出的内存地址 `dma_mem_addr`。
- `[31:0]`：DMA 剩余长度 `count_length`。

当前 `iladata2.csv` 的关键判读：

- 触发点附近 DMA 读取 `ARADDR=0x0115b000`，随后 4 拍 `RVALID` 到来。
- 这 4 拍 `dma0_rdata` 全为 0，因此 DMA 解码出的 `dma_dev_addr/dma_mem_addr/count_length` 也变成 0。
- 后续 DMA 对 APB 地址 0 做了一次无效访问并 ack，然后外部 NAND `dma_req` 继续保持，最终表现为 `dma_req` 长时间无 ack。
- 所以当前主因不是 DMA 没读 descriptor，而是 CPU/cache 没把 descriptor 的有效内容写回 DDR。

早期 `dbg_dma_nand_bus[287:0]` 位定义（已废弃，当前不要按这个触发）：

- `[287]`：一次性总触发，包含 DMA req-stuck、CPU busy-stuck、post-DMA idle
- `[286]`：`dma_req` 长时间保持但没有 `dma_ack`
- `[285]`：CPU busy-stuck 事件同步到 DMA 时钟域
- `[284]`：CPU post-DMA idle 事件同步到 DMA 时钟域
- `[283:276]`：DMA req-stuck 计数
- `[275:268]`：DMA APB 读高 8 位计数
- `[255:224]`：DMA AXI `RDATA` 低 32 位，用来看 order descriptor 读回内容
- `[223:192]`：完整 `order_addr_in`
- `[191:160]`：DMA `ARADDR`
- `[159:128]`：DMA `AWADDR`
- `[127:96]`：DMA 侧 APB 地址
- `[95:64]`：DMA 侧 APB 读数据
- `[63:56]`：DMA B 响应低 8 位计数
- `[55:48]`：`write_dma_end` 低 8 位计数
- `[47:40]`：`finish_read_order` 低 8 位计数
- `[39:32]`：DMA APB 读低 8 位计数
- `[31:28]`：DMA `AWLEN`
- `[27:24]`：DMA `ARLEN`
- `[23]`：`nand_int`
- `[22]`：`dma_int`
- `[21]`：CPU 连续 busy status 触发同步到 DMA 时钟域，推荐用于抓卡死现场
- `[20]`：CPU DMA order 写事件同步到 DMA 时钟域，推荐 DMA ILA 触发。注意：这是早期 288-bit bus 的定义；当前 256-bit `dbg_soc_nand_dma_bus` 里 `[20]` 是 `count_length[20]`，不是 order 事件。
- `[19]`：DMA B 响应
- `[18]`：`write_dma_end`
- `[17]`：`finish_read_order`
- `[16]`：DMA `BREADY`
- `[15]`：DMA `BVALID`
- `[14]`：DMA `WREADY`
- `[13]`：DMA `WVALID`
- `[12]`：DMA `AWREADY`
- `[11]`：DMA `AWVALID`
- `[10]`：DMA `RREADY`
- `[9]`：DMA `RVALID`
- `[8]`：DMA `ARREADY`
- `[7]`：DMA `ARVALID`
- `[6]`：DMA APB `RW`
- `[5]`：DMA APB `PENABLE`
- `[4]`：DMA APB `PSEL`
- `[3]`：DMA APB `START`
- `[2]`：DMA grant
- `[1]`：DMA ack
- `[0]`：NAND DMA request

下面这些旧 bus 只作源码参考，不建议再加到 ILA：

`dbg_dma_ctrl_bus` 位定义：

- `[0] dma_req`
- `[1] dma_ack`
- `[2] dma0_gnt`
- `[3] apb_start_dma0`
- `[4] apb_psel_dma0`
- `[5] apb_penable_dma0`
- `[6] apb_rw_dma0`
- `[7] dma0_arvalid`
- `[8] dma0_arready`
- `[9] dma0_rlast`
- `[10] dma0_rvalid`
- `[11] dma0_rready`
- `[12] dma0_awvalid`
- `[13] dma0_awready`
- `[14] dma0_wlast`
- `[15] dma0_wvalid`
- `[16] dma0_wready`
- `[17] dma0_bvalid`
- `[18] dma0_bready`
- `[22:19] dma0_arlen`
- `[26:23] dma0_awlen`
- `[34:27] dma0_wstrb`
- `[37:35] dma0_arsize`
- `[40:38] dma0_awsize`

对入门同学的解释：

- NAND 控制器不会自己把整页数据搬进内存，它会先把 `NAND_DMA_REQ` 拉高，表示“我这里有数据要搬”。
- Linux 驱动会写 `1fd01160` 这个 order 寄存器，让 DMA 去读一段 order 描述符，再由 DMA 访问 NAND 的数据窗口。
- 如果 DMA 没启动、order 写错、或者 DMA 没访问 NAND 数据窗口，`NAND_DMA_REQ` 就会一直是 1，Linux 的扫描循环就一直等。
- 目前证据只说明“卡在 DMA 请求未完成”，还不能说一定是 `myCPU` 功能 bug，也不能贸然改 DMA/NAND 框架。
