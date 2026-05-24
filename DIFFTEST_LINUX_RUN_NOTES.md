# Difftest Linux Run Notes

记录这次在 `/home/wxb/Documents/chiplab` 中按 Chiplab 文档尝试运行 Linux difftest 的操作和观察。

## 目标

- 使用 Chiplab 自带 Verilator/difftest 框架运行 `software/examples/linux`。
- 先不修改 CPU 设计，观察 Linux 启动过程中是否出现参考模型差异。
- 不把普通生成文件当成设计改动记录。

## 已执行操作

1. 配置 Linux 仿真：

   ```sh
   cd /home/wxb/Documents/chiplab/sims/verilator/run_prog
   ./configure.sh --run linux --disable-simu-trace --output-nothing
   ```

   这一步会改写 `sims/verilator/run_prog/config-software.mak`。

   注意：该流程使用的是仓库内置文件：

   ```text
   /home/wxb/Documents/chiplab/software/examples/linux/vmlinux
   ```

   不是板上前面验证过的：

   ```text
   /mnt/share/vmlinux
   ```

   两者不是同一个文件。

2. 按文档运行：

   ```sh
   CHIPLAB_HOME=/home/wxb/Documents/chiplab make
   ```

   在 `/mnt/share/chiplab` 上失败的 `ln -sf` 问题没有在这里复现，说明之前主要是 exfat/只读挂载导致软链接不可用。

3. 处理 Verilator 5 顶层选择问题：

   当前主机使用的是 `Verilator 5.048`。它生成的顶层端口名为：

   - `top->simu_top__02Eaclk`
   - `top->simu_top__02Earesetn`

   而原 testbench 访问的是：

   - `top->aclk`
   - `top->aresetn`

   因此 C++ testbench 编译失败。`__02E` 是 Verilator 对层次名中 `.` 的转义，`simu_top__02Eaclk` 等价于 `simu_top.aclk`。

   临时写法可以参考 `/mnt/share/oldchiplab/sims/verilator/testbench/testbench.cpp`，直接访问：

   ```cpp
   vluint8_t& clock = top->simu_top__02Eaclk;
   vluint8_t& reset = top->simu_top__02Earesetn;
   ```

   但更体面的修法是让 Verilator 明确知道顶层模块，而不是让 testbench 依赖生成器的层次转义名。因此最后采用的补丁是修改 `sims/verilator/run_prog/Makefile` 的 Verilator 命令，加入：

   ```make
   --top-module ${SIMU_TOP_NAME}
   ```

   然后保持 `testbench.cpp` 继续访问 `top->aclk/top->aresetn`。

   这属于仿真框架构建修复，不是 CPU 设计修改。已用下面命令验证编译通过：

   ```sh
   CHIPLAB_HOME=/home/wxb/Documents/chiplab make verilator testbench
   ```

4. 重新运行 `make` 后，仿真成功进入 Linux。

   完整日志暂存于：

   ```text
   /tmp/chiplab_linux_documents_make_after_v5_port_patch.log
   ```

   为避免无限运行占用 CPU，最后手动终止了无 time-limit 的仿真进程。

## 当前观察

Linux 已经运行到较靠后的初始化阶段，关键输出包括：

```text
[    0.000000] Linux version 5.14.0-rc2-00144-g55ee85cf8bdc-dirty ...
[    0.000000] Scan bootparam failed
[    0.000000] Kernel command line: =/init loglevel=8
[    0.548000] 1fe001e0.serial: ttyS0 at MMIO 0x1fe001e0 ...
[    0.564000] ls1a-nand driver initializing
[    0.580000] nand: No NAND device found
[    0.660000] NET: Registered PF_INET6 protocol family
[    1.016000] random: fast init done
```

本轮日志中没有发现：

- `different`
- difftest mismatch
- `Kernel panic`
- `Oops`

## 结论

这次结果只能说明：

- Verilator/difftest 框架已经能在当前目录编译并启动 Linux。
- 当前 CPU 没有在已运行到的 Linux 阶段被 difftest 抓到差异。
- 仿真启动环境仍然没有复刻板上的 PMON 启动环境。

尤其是当前仿真里的命令行为：

```text
Kernel command line: =/init loglevel=8
```

而板上参考核已验证可启动的 PMON 参数是：

```text
console=ttyS0,115200 rdinit=/sbin/init initcall_debug=1 loglevel=20
```

所以后续如果要让仿真验证“板上同一个 Linux 启动场景”，下一步应该先定位并修正 Verilator Linux bootparam/启动参数注入方式，而不是继续怀疑 `/mnt/share/vmlinux` 本身。

## Bootparam 线索

`software/examples/linux/start.S` 在跳入 kernel 前设置：

```asm
li.w      $r4 , 0x00000002
li.w      $r5 , 0xa5f00000
li.w      $r6 , 0xa5f00080
jirl      $r0, $r12, 0
```

`software/examples/linux/convert.c` 会把 `init_5f.txt` 放到物理 `0x05f00000`，也就是虚拟 `0xa5f00000`。当前 `init_5f.txt` 内容开头是一个 argv 指针表，后面接命令行：

```text
g\0rd_start=0x8308c000 rd_size=15483392 console=ttyS0,115200 rdinit=/init loglevel=8
```

但 kernel 实际打印：

```text
Scan bootparam failed
Kernel command line: =/init loglevel=8
```

这说明 example 的 bootparam 注入方式和当前 vmlinux 期待的 PMON/bootparam 格式至少没有完全对齐。

## 下一步建议

1. 保留当前 Verilator 5 `--top-module ${SIMU_TOP_NAME}` 构建补丁。
2. 给 Linux 仿真加有限 `TIME_LIMIT` 或断点保存，避免无限运行。
3. 定位 `software/examples/linux/start.S` 和相关 bootparam 构造逻辑，让仿真传入与 PMON 一致的参数。
4. 在 bootparam 对齐后，再跑一次 difftest，看是否能复现板上 panic 或出现更早的参考模型差异。

## 2026-05-20 更新：initrd 与 checkpoint restore

这次继续按教程的 `software/examples/linux` 跑，不再使用 `/mnt/share/vmlinux`。发现两个框架层问题，会影响 Linux difftest 的可信度：

1. 原 Linux example 没有把 initrd 内容真正放入 `rom.vlog`，kernel 会打印：

   ```text
   Initrd not found or empty - disabling initrd
   ```

   已修改：

   - `software/examples/linux/script.sh`
   - `software/examples/linux/convert.c`

   现在可通过环境变量指定 initrd：

   ```sh
   INITRD=/mnt/share/oldchiplab/linux_boot_probe/initrd_d_embed_initramfs.cpio.gz make soft_compile
   ```

   生成后的仿真日志确认 kernel 能看到 initrd：

   ```text
   Initial ramdisk at: 0xa308c000 (2310452 bytes)
   ```

2. 原文件 checkpoint 只恢复 Verilated top 和 `CpuRam`，没有恢复 NEMU 参考核状态。直接 `RESTORE_BP_TIME=...` 会让 DUT 从 Linux 中途继续，而 NEMU 从复位 PC 继续，产生假的 `Both Error(Code:0x700)`。

   已修改：

   - `sims/verilator/testbench/include/difftest.h`
   - `sims/verilator/testbench/difftest.cpp`
   - `sims/verilator/testbench/include/diff_manage.h`
   - `sims/verilator/testbench/diff_manage.cpp`
   - `sims/verilator/testbench/include/ram.h`
   - `sims/verilator/testbench/ram.cpp`
   - `sims/verilator/testbench/include/nemuproxy.h`
   - `sims/verilator/testbench/nemuproxy.cpp`
   - `sims/verilator/testbench/testbench.cpp`

   恢复时现在会：

   - 将 `CpuRam` 中已分配页面同步到 NEMU；
   - 在恢复后的第一批有效提交处，把 DUT 的 GPR/CSR 同步到 NEMU；
   - 通过 NEMU 动态库导出的 `cpu` 符号设置内部执行 PC；
   - 跳过当前已体现在 DUT 状态中的提交批次，从下一批提交继续比较。

   注意：设置 NEMU `cpu.pc` 依赖当前 `la32r-nemu-interpreter-so` 的导出符号和布局，属于仿真框架适配，不是 CPU 设计修复，也不会进入上板 Vivado 工程。

验证命令：

```sh
cd /home/wxb/Documents/chiplab/sims/verilator/run_prog
make testbench
make run TIME_LIMIT=50000020 SAVE_BP_TIME=50000000 \
  RAM_SAVE_BP_FILE=/tmp/chiplab_initrd_bp50.ram \
  TOP_SAVE_BP_FILE=/tmp/chiplab_initrd_bp50.top
make run TIME_LIMIT=80000000 RESTORE_BP_TIME=49999999 \
  RAM_RESTORE_BP_FILE=/tmp/chiplab_initrd_bp50.ram \
  TOP_RESTORE_BP_FILE=/tmp/chiplab_initrd_bp50.top
```

结果：恢复段从 `50000003ns` 继续到 `80000003ns`，终止原因是 time limit，没有运行中 difftest mismatch。日志中关键行：

```text
Restore difftest ref memory sync: 20 pages, 1024 KB/page
Restore difftest ref sync at 50000003ns, pc = 0xa07a9bc8
Terminated at 80000003 ns.
Test exit.
Time limit exceeded.
```

`[NEMU] [WARNING] difftest store queue overflow, difftest store commit disabled` 仍然存在。这个 warning 来自 NEMU 动态库内部，不是 DUT mismatch；它表示 store-commit 检查被 NEMU 关闭，但 GPR/CSR/PC difftest 仍在跑。若要根治，需要改或重编 NEMU，而不是只改 Chiplab C++ testbench。

## 2026-05-20 更新：文件 checkpoint 的 dirty D-cache 限制

继续尝试用文件 checkpoint 加速长 Linux 仿真时，出现过两个看似真实的 mismatch：

```text
pc = 0xa04359d8, __free_pages_ok, ld.w $r9,$r2,16
right = 0x00000001, wrong = 0x00000002

pc = 0xa0435d24, __free_pages_ok, ld.w $r9,$r24,24
right = 0x00000000, wrong = 0xffffffff
```

这两个 mismatch 后来判定为 checkpoint restore 伪差异，不能作为 CPU RTL bug 使用。原因是：

- Verilated top restore 会恢复 DUT 内部 cache 状态；
- `CpuRam` restore 只恢复外部 RAM backing store；
- 当前补丁把 `CpuRam` 同步给 NEMU，但没有把 DUT D-cache 里的 dirty line 同步给 NEMU；
- 因此恢复点之后，DUT 可能从 dirty D-cache 读到新值，NEMU 从 backing RAM 读到旧值。

短窗口例子里，`pc=0xa04359d8` 读取的是 `tp+0x10` 一类 per-cpu 内存，DUT/REF 差 `1`，非常符合 dirty cache line 没同步的现象。

为确认这不是 CPU 真差异，重新从复位开始、不使用 checkpoint restore 跑到 500M：

```sh
cd /home/wxb/Documents/chiplab/sims/verilator/run_prog
make run TIME_LIMIT=500000000 > /tmp/chiplab_initrd_from_reset_500m.log 2>&1
```

结果：无 `Both Error`，无 kernel panic，结束原因是 time limit。

```text
Terminated at 500000004 ns.
Test exit.
Time limit exceeded.
total instruction is 71113881
instruction per cycle is 0.284456
```

结论：当前文件 checkpoint restore 只能用于粗略调试，不适合直接作为 difftest 正确性依据。若后续要安全使用 restore 加速 Linux，需要额外实现以下二选一：

- 在保存点导出/同步 DUT D-cache dirty line 到 NEMU；
- 或在保存点前让 DUT 完成 cache writeback/invalidate，再保存外部 RAM 和 top。

在实现这件事之前，可靠结论优先来自“从复位开始、无 restore”的 difftest。

## 2026-05-20 更新：fork/LightSSS 方案边界

测试过 `FORK_CHILD=1`：LightSSS/fork 在当前环境能启动、能清理，进程级快照理论上不会丢 DUT D-cache/NEMU/CpuRam 状态，因此比文件 checkpoint 可靠。

但全 Linux 无 time-limit 长跑不适合作为主定位手段：

- 运行约 20 分钟，主仿真进程持续约 97% CPU、约 4GB RSS；
- 日志推进到 `random: fast init done` 后长时间无新输出；
- 没有 difftest mismatch，没有 kernel panic，也没有波形文件落盘；
- 按仿真速度估计，等待 Linux 跑到板上 100s 级别时间戳不现实。

因此后续策略改为：

- 不再用全 Linux 长跑等事件；
- fork 只用于短 directed test 或已知触发窗口；
- 主线转向静态审查和短测试，重点看 Linux 敏感机制：TLB/CSR、LL/SC、CACOP/cache op、uncached/DMA 一致性、异常返回和中断。
