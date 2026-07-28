# M1 乱序外壳验证

## 实现边界

M1 新增独立的 `ooo_window`，包含：

- 16-entry ROB 和 8-bit slot generation；
- 32-entry rename map；
- 8-entry integer issue queue；
- 双分配、最多双发射、双 completion 和严格顺序双提交；
- 分支 rename checkpoint、年轻项清除和全局 flush；
- completion tag/generation 检查；
- memory、store 和 serializing uop 只在 ROB head 发射。

M1 尚未接入默认 `mycpu_core`。因此生产流水线仍为 M0，M1 不声明 cycles、IPC、
频率或资源收益；M2 接入整数/分支路径后才建立 O1 候选。

## 定向测试

命令：

```text
verilator --binary --timing --top-module ooo_window_tb \
  -Wno-fatal -DSIMULATION -Icompat_include \
  ooo_window_tb.sv ooo_window.sv
./obj_dir/Vooo_window_tb
```

结果为 `OOO_WINDOW_TB PASS`。覆盖：

- 双分配、双发射和双顺序提交；
- 年轻指令先完成时不得越过 ROB head；
- 同包 RAW tag 建立和 completion 广播唤醒；
- 分支恢复只保留分支及更老项；
- flush 周期禁止 issue/commit 外部握手；
- global flush 后 stale completion 丢弃；
- memory 在调用方未额外标 serializing 时仍只能在 ROB head 发射；
- 更老生产者提交与分支 checkpoint 同拍时，不恢复已提交映射。

## 默认路径回归

M1 文件未进入生产模块实例，默认生产源相对 M0 无行为变化。复用 M0 同源码
10/10 direct Difftest，并重新运行：

| 测试 | cycles | instructions | IPC | 结果 |
| --- | ---: | ---: | ---: | --- |
| Dhrystone | 16,027,849 | 5,368,996 | 0.334979 | Difftest，syscall 正常结束 |
| CoreMark | 11,696,472 | 5,063,519 | 0.432910 | Difftest，syscall 正常结束 |

Verilator lint/elaboration 无 error，`git diff --check` 通过。M0 已有同一生产路径的
Dhrystone 完整校验和、CoreMark 10 iterations 四项 CRC 证据；M1 不重复声明新的
软件输出身份。
