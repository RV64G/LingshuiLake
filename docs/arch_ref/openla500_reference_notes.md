# openLA500 参考笔记

## 范围

本地参考代码路径：

```text
/home/raychane/Desktop/chiplab/IP/theirCPU
```

openLA500 是 LoongArch32R 单发五级流水。这里用于核对 LoongArch 语义、异常/flush 边界、TLB/DMW/MAT、CACOP/IBAR/DBAR、debug/commit 表达方式；不用于照抄结构。

## 参考点

| 文件 | 参考点 | 对当前 CPU 的启发 | 是否需要修改当前设计 |
| --- | --- | --- | --- |
| `IP/theirCPU/wb_stage.v` | WB 统一产生 `excp_flush`、`ertn_flush`、`refetch_flush`、`icacop_flush`、`idle_flush`。CSR 写、TLB 副作用、LLbit、debug 都以 WB 有效提交为边界。 | 双发后仍要保留一个清晰的精确提交点。slot1 v1 不能包含 CSR/TLB/CACOP/IBAR/DBAR/ERTN/IDLE/syscall/break 等副作用。 | v1 不改语义，只在双发计划中要求 slot1 side-effect-free。 |
| `IP/theirCPU/wb_stage.v` | 异常优先级在 WB 根据 `ws_excp_num` 编码，取指和访存 TLB 异常分别带 PC 或 badv。 | 双发时如果 slot0 异常，slot1 必须被抑制；如果未来允许 slot1 异常，必须保证低 PC 优先和精确异常。 | v1 禁止 slot1 异常类指令，避免双异常优先级。 |
| `IP/theirCPU/exe_stage.v` | EX 产生 ALE、CACOP、PRELD、TLBSRCH stall、ICACOP stall；访存请求由异常/flush/MS allowin 门控。 | slot1 v1 不允许 load/store/CACOP/TLB，可以先不复制 LSU/DCache/TLB 搜索端口。 | v1 不开放 slot1 访存和 cache/TLB 指令。 |
| `IP/theirCPU/if_stage.v` | 前端把异常/ERTN/refetch/icacop/idle 合成 flush，并在取指请求不能立即发出时缓存 redirect 目标。 | 当前 `if_stage.sv` 已有 `redirect_pending`、`cancel_wait_data`、stale response drop；双发 FQ two-peek 不能破坏这些旧路径清空规则。 | FQ pop 2 时必须沿用 `fetch_ctrl.cancel_req` 全清。 |
| `IP/theirCPU/if_stage.v` | BTB 返回结果只有一拍，PFS 阻塞时用 lock buffer 暂存预测结果。 | 当前 BPU v1 的 metadata 已写入 FQ entry；未来 gshare 也要把 index/old GHR 等 metadata 随 entry 传递或锁存。 | gshare 前需要定义 metadata 字段。 |
| `IP/theirCPU/btb.v` | BTB 记录 PC、target、2-bit counter、valid；RAS 单独维护 call/return。 | 当前路线可先保持 BTB+RAS，gshare 只替换/增强条件分支方向。 | 后续 gshare 不改变 target/RAS 责任划分。 |
| `IP/theirCPU/addr_trans.v` | DMW 与 TLB/MAT 分离；DMW 命中时拼接 PSEG，TLB 命中时用 PPN/MAT/PLV。 | 不应为了性能改 DMW/TLB MAT 或把设备窗口改 cached。双发不碰地址翻译语义。 | 无 RTL 修改。 |
| `IP/theirCPU/id_stage.v` | ID 译码同时处理 branch 修正、CSR/TLB/特权/异常分类，并因依赖或 TLB/CSR side effect 阻塞。 | 当前 myCPU 已有结构化 `decode_unit`，双发 ID1 应复用它做两路预译码和 pair legality，而不是再写散乱 one-hot。 | 后续实现 two-decode 时复用 `decode_unit`。 |
| `IP/theirCPU/mycpu_top.v` | 顶层 trace/debug 是单提交接口。 | 当前 myCPU 也只有 debug0 实接、debug1 置零。双发 v1 必须先做 commit/debug 方案，不能让 architectural state 每拍提交两条而 Difftest 只看到一条。 | 需要新增 `dual_issue_commit_debug_plan.md`。 |

## 对当前双发 v1 的硬约束

1. slot0 保持完整单发能力。
2. slot1 v1 只允许普通 simple ALU。
3. slot1 不允许任何可能产生异常、CSR/TLB/cache/barrier/LLSC/IDLE/ERTN/branch/muldiv/load/store 副作用的指令。
4. 若 slot0 异常、ERTN、redirect、refetch 或 branch flush，slot1 必须被冲掉。
5. 提交/debug 方案没定之前，不做真正每拍两条外部提交。

## 不能照抄的原因

openLA500 仍是单发五级流水，前端没有当前 myCPU 的 Fetch Queue after BPU 结构，也没有当前 Difftest 延迟采样和 Chiplab trace 包装方式。它适合校验 LoongArch side effect 和精确异常边界，不适合直接搬模块。
