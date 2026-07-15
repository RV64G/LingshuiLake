# 双提交参考实现记录

日期：2026-07-15

## 参考范围

本次只参考正式实现中的“有序双提交、双写口、双 trace index 和提交不变量”。
LoongArch 的 CSR/TLB/CACOP/ERTN/异常语义继续以本项目和 openLA500 为准，不能
从 RISC-V 或乱序核直接照搬。

## OpenXiangShan

官方仓库：<https://github.com/OpenXiangShan/XiangShan/tree/kunminghu-v3>

实际阅读路径：

- `src/main/scala/xiangshan/backend/rob/Rob.scala`
  - 以 `CommitWidth` 生成有序 `deqPtrVec`；
  - commit valid/info 都是按槽位排列的 Vec；
  - trace 端口宽度与提交宽度一致。
- `src/main/scala/xiangshan/backend/rob/RobBundles.scala`
  - 每个提交 entry 独立保存 valid、写回和 debug/trace 字段。
- `src/main/scala/xiangshan/backend/regfile/Regfile.scala`
  - 写口数参数化；
  - 对所有写口统一更新；
  - 断言不同写口不能同写一个架构寄存器。

适用于 myCPU 的部分：commit 槽位必须保持程序顺序；每槽有独立 metadata；写口
与 trace 一一对应；同址双写必须被发射规则和断言禁止。

不适用部分：香山是 RISC-V 乱序核，ROB、rename、物理寄存器、异常恢复和提交
带宽控制不能移植到本顺序 LoongArch 五级流水线。myCPU 的 slot1 仍物理附着于
older slot0，不引入 ROB 或 rename。

## Difftest

官方仓库：<https://github.com/OpenXiangShan/difftest>

实际阅读路径：

- `src/main/scala/Difftest.scala`
  - `DifftestWithIndex` 和 `DiffInstrCommit` 明确支持按 index 的多提交；
  - 生成侧使用 `CONFIG_DIFF_COMMIT_WIDTH` 表达提交宽度。
- `src/test/csrc/difftest/difftest.cpp`
  - 为每个 commit index 建立检查对象；
  - 同一周期按 index 递增顺序检查提交。

适用于 myCPU 的部分：index=0 必须是 older slot0，index=1 必须是 younger slot1，
两路都要提供真实 PC、写使能、目的寄存器和数据；新接入的 index=1 还必须提供
真实指令字，不能沿用本地 index=0 历史上的 `instr=0` 占位约定。

不适用部分：上游 Difftest 的构建生成方式不能替代 chiplab 本地 wrapper。最终
接线仍以本地 `core_top.sv`、`CPU_2CMT` 和 testbench 的实际循环为准。

## 本地语义参考

- openLA500：继续参考精确异常、CSR、TLB、ERTN、CACOP 和 barrier 的提交边界。
- NutShell：继续参考 valid-ready、metadata 传递和队列边界。

openLA500 是单发，不能证明双提交接口正确；NutShell 是 RISC-V，也不能定义
LoongArch 特权语义。二者只补充本地结构审计，不替代 58/58、20/20、Linux 和
时序验证。

## 落地规则

1. commit0/commit1 同拍时严格 older/younger。
2. 两路写口、debug 和 Difftest 字段逐项一致。
3. slot0 exception/redirect 杀死附着 slot1。
4. slot1 不产生 GPR 写回之外的副作用。
5. serializing slot0 暂不携带 slot1。
6. attached replay 默认关闭，避免同一 slot1 重复提交。
