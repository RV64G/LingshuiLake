# NutShell 参考笔记

## 范围

本地未找到 NutShell 副本；本轮使用官方仓库和官方文档：

```text
https://github.com/OSCPU/NutShell
https://oscpu.github.io/NutShell-doc/
```

NutShell 是 RISC-V SoC。这里只参考前端解耦、valid-ready、instruction buffer、BPU metadata 和流水模块边界；不参考 ISA 语义。

## 参考点

| 参考文件/页面 | 参考点 | 对应当前模块 | 可借鉴边界 | 不能直接借鉴 |
| --- | --- | --- | --- | --- |
| `src/main/scala/nutcore/frontend/IFU.scala` | IFU 保存 PC、预测 next PC、请求 ICache，并把 PC/pnpc/brIdx/instValid 作为 user metadata 随 ICache 响应返回。 | `if_stage.sv` | gshare 需要把 index、old GHR、预测方向等 metadata 随 FQ entry 传递。 | RISC-V RVC 压缩指令和 64-bit line 对齐逻辑不能照搬。 |
| `src/main/scala/nutcore/frontend/IBF.scala` | Instruction Buffer 是 ring buffer，有 head/tail/valid 元数据，两路 `out` 可 dequeue；flush 时清空 valid。 | `if_stage.sv` Fetch Queue | FQ two-peek/pop2 可以借鉴“两个 dequeue socket + dequeueSize”的思路。 | 当前指令固定 32-bit，不需要 RVC 拼接和 16-bit 粒度。 |
| NutShell 文档“取指级” | 每拍取一个 64-bit cache line，结果压入 IBF，IBF 再交给 IDU。 | `if_stage.sv`、未来 ID0 | 前端和译码之间用队列解耦是正确方向，双发 v1 应先扩展 FQ/ID 边界。 | 当前 myCPU 已有 BPU 后 FQ，不能把 IFU/IBF 结构整体替换。 |
| NutShell 文档“分支预测单元” | Next-Line Predictor 综合 BTB/PHT/RAS；PHT 2-bit counter；后端写回时更新 predictor。 | `if_stage.sv` BPU v1、未来 gshare | gshare 第一版应只增强条件分支方向，BTB 管 target，RAS 管 return。 | RISC-V call/ret 类型和 LoongArch `bl/jirl` 类型不同。 |
| NutShell 文档“写回级” | redirect 在写回级统一发给前端；异常、fence 类重定向都会冲刷写回级之前流水。 | `wb_stage.sv`、`mycpu_core_sram.sv` redirect arbiter | 精确 redirect 统一仲裁要保留，双发 slot1 必须服从 slot0/older redirect。 | NutShell CSR/异常是 RISC-V，不可用于 LoongArch CSR 语义。 |
| `src/main/scala/nutcore/frontend/IDU.scala`、`backend/seq/ISU.scala` | IDU/ISU 分离，issue 负责结构冲突和发射选择。 | 当前 `id_stage.sv` | 双发 v1 可以在 ID 内部先形成 ID0/ID1 逻辑边界：two-decode、pair legality、hazard、issue decision。 | 当前 myCPU 没有独立 ISU 模块，第一版不做大拆分。 |

## 对当前 CPU 的转化

1. FQ 先支持 two-peek/pop1-or-pop2，不改变 fetch push 规则。
2. ID 增加双译码候选，但只在 pair legal 时发出 slot1 simple ALU。
3. gshare metadata 设计要从一开始放进 `fs_to_ds_bus_t` 或旁路结构，避免后续 wrong-path rollback 失控。
4. redirect/flush 继续在 `mycpu_core_sram.sv` 统一仲裁，IF 只消费 `fetch_ctrl`。
5. 不把 NutShell 的 RVC、RISC-V CSR、OOO/Argo 结构搬进当前 LoongArch CPU。

## 待后续确认

官方仓库当前 master 的部分 raw 源码通过网页抓取不稳定。本轮文档只采用已确认可访问的目录结构、`IBF.scala`/`IFU.scala` 行为、官方 IFU/BPU/WBU 文档。若后续要更细读 issue/backend，需要拉取或镜像 NutShell 源码到本地后再做逐文件审计。
