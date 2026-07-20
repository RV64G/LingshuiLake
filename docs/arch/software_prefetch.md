# PRELD 软件预取语义与进入条件

## 当前实现

当前 CPU 识别 LoongArch PRELD 编码：`op[31:26]=0x0a`、`op[25:22]=0x0b`，字段为 hint=`inst[4:0]`、rj=`inst[9:5]`、si12=`inst[21:10]`。所有 5-bit hint 都作为合法指令接受。

PRELD 当前是明确的合法 no-op：

- `decode_unit.sv` 将它归为 `misc` 和 `valid_inst`；
- `id_stage.sv` 显式禁止 GPR 写回，并禁止进入 slot1 simple-ALU 配对；
- 不归类为 load/store、CACOP、barrier、TLB、CSR、异常或特权指令；
- 不生成 `rj + SignExtend(si12)`，不访问数据 TLB、L1D、L2 或 AXI；
- 不产生地址、TLB、权限或总线异常；
- 不等待 `addr_ok/data_ok`，按普通无副作用指令顺序提交。

PRELD 是性能提示，忽略提示不能改变架构结果。当前 no-op 因而比把 PRELD 伪装成普通 load 更安全：不存在错误 MMIO 访问、异常、GPR 写回、LLbit 变化或 killed response。

## 项目使用情况

正式 `software/examples/nscscc_perf` 20 项源码没有 PRELD 或 `__builtin_prefetch`，对 21 个已生成 ELF（含 allbench）反汇编也得到 `total_preld=0`。当前编译器不会自动为比赛程序插入 PRELD，因此实现真实软件预取不会直接改善现有正式分数。

`func_advance/inst/n1_preld_test.S` 含一条 hint 0 PRELD。它先把目标设为 cached、执行 DCache CACOP，再比较一次后续 load 与四次 uncached load 的平均延迟。当前 no-op 已通过该测试和 Difftest；但 cached miss 本身也可能比 uncached 平均值快，所以该用例证明编码合法且不异常，不足以证明预取请求或 fill 实际发生。

本地参考 CPU 只尝试 hint 0/8，并明确注释 PRELD 不应产生 TLB 异常；它同时标注现有实现“must have bug”，且请求会占用 blocking DCache。该实现不作为可复制的正确性依据。

## 为什么不接入 Cache

真实 PRELD 必须在指令无需等待的同时，把一个低优先级请求可靠交给 Cache。当前结构不具备这个组合：

- M12 L2 默认关闭，开启时仍是 blocking、单 memory port；
- 没有独立 prefetch queue/MSHR 和 request identity；
- 已发送 prefetch 不能被新 demand 抢占，资源满时也没有静默 drop 接口；
- DCache 普通请求要求 EX 等待 `addr_ok`、MEM 等待 `data_ok`，直接复用会阻塞 PRELD 提交；
- 把请求发出后让流水线直接提交，会失去异常抑制、flush、翻译结果和响应归属；
- uncached/MMIO、TLB miss、权限失败和未知 hint 都缺少独立的 silent-drop 路径。

因此 M16 不增加 Cache 请求和 `MYCPU_ENABLE_SOFTWARE_PREFETCH` 宏。保留 ISA no-op 比接入 blocking DCache 的半完成版本更符合精确异常与 demand priority 规则，也不会改变默认 cycles、timing 或资源。

## 未来接口

只有 M14/M15 所需的 non-blocking L2 prefetch 基础存在后，才增加默认关闭的 B 类实现：

```text
preld_offer:
  valid, hint, vaddr, pc, generation
preld_accept:
  accepted | silent_drop
translated_prefetch:
  paddr, cacheable, translation_valid, speculative
```

规则如下：

- ID/EX 计算 `rj + SignExtend(si12)`，但不设置 GPR writeback；
- 仅支持经 ISA 确认的 hint，未知 hint 静默忽略；
- uncached/MMIO、翻译失败、权限失败和队列满均静默丢弃，不发架构异常；
- PRELD 不等待 fill，不产生 architectural response；
- 未发送请求可在 demand 到来时取消，已发送请求必须有独立 identity；
- demand 可越过、命中或合并 outstanding prefetch；
- fill 只进入 L2，使用 distant insertion，不直接污染 L1D；
- barrier/CACOP/reset 必须定义 drain、cancel 或排序行为；
- 统计 issued/useful/late/useless/redundant/dropped/demand-blocked/bandwidth。

## 验证门禁

当前 `preld_decode_tb.sv` 覆盖 hint 0/8/31、字段、合法指令分类和 no-op 控制；`func_advance` 覆盖系统级合法执行。定向测试命令为：

```bash
verilator --binary --timing -Wno-fatal -I. -Icompat_include \
  --Mdir /tmp/mycpu_preld_tb_obj --top-module preld_decode_tb \
  preld_decode_tb.sv decode_unit.sv tools.v
/tmp/mycpu_preld_tb_obj/Vpreld_decode_tb
```

未来真实实现还必须增加：

- cached hit、miss 和同 line demand merge；
- uncached/MMIO、TLB miss、invalid、privilege 和跨页；
- queue full、AXI backpressure、flush、exception、CACOP 和 barrier；
- PRELD 当拍提交且后续 demand 不被 prefetch 阻塞；
- fill 无 GPR/CSR/LLbit/异常副作用；
- 58/58、正式 20/20、Linux、timing/resource 和板上重复运行。

只有编译器或比赛源码实际产生 PRELD，且正式 20 项收益超过波动后，才考虑默认启用。
