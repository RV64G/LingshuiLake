# 访存属性诊断

## 范围

本轮只诊断 Dhrystone/CoreMark 中 `data_mem_type` 的 cached/uncached 判定来源，不修改软件、不改 SoC 接口、不改 DCache 功能路径。新增统计全部受 `MYCPU_ENABLE_PERF_COUNTER` 和 `MYCPU_DUMP_PERF` 约束；默认不打开宏时，功能和时序路径不变。

基线提交：

```text
2e01eb8 新增访存性能计数器
```

当前分支：

```text
perf/fetchq-after-bpu-v1
```

## data_mem_type 来源链

数据访存属性来自 EX 阶段的数据地址翻译实例：

```text
exe_stage.data_vaddr_ex -> data_mem_type -> es_mem_type -> core_Cache_wrap.data_mem_type_f
```

`vaddr_trans` 的属性选择顺序是：

```text
直接地址模式: crmd_datm[0]
DMW0:         dmw0_mat[0]
DMW1:         dmw1_mat[0]
TLB:          s_mat[0]
未命中:       0
```

`core_Cache_wrap` 按 `data_mem_type_f` 分流：

```text
1: cached 请求进入 DCache
0: uncached 请求绕过 DCache 走 AXI 单拍访问
```

取指侧 `inst_vaddr` 当前没有使用 `mem_type` 分流；普通取指仍走 ICache 路径。因此 ICache miss 低不能证明数据侧也 cached。

## 软件地址属性

性能测试启动代码的 DMW 配置顺序：

```text
DMW0 = 0x00000009  # 0x0.../0x1... 窗口，MAT=0，启动搬运数据时 uncached
DMW1 = 0xa0000009  # 0xa.../0xb... 窗口，MAT=0，设备窗口 uncached
DMW0 = 0x00000019  # 进入 run_test 前，0x0.../0x1... 窗口改为 MAT[0]=1
```

链接脚本把性能程序放在：

```text
isram: 0x1c000000
dsram: 0x1c080000
stack: 0x1c100000 附近
```

因此 Dhrystone/CoreMark 的普通代码、数据和栈访问应落在 `0x1...` 桶，通过 DMW0 cached。`0xbf...` 的 confreg/UART/timer 属于 `0xb...` 桶，通过 DMW1 uncached。

## 运行数据

命令：

```text
cd sims/verilator/run_prog
./configure.sh --run dhrystone,coremark --disable-simu-trace
make -B testbench VFLAGS='--top-module simu_top -DDIFFTEST_EN -DMYCPU_ENABLE_PERF_COUNTER -I/home/raychane/Desktop/chiplab/IP/myCPU/compat_include'
make soft run TIME_LIMIT=200000000 RUN_FLAG='+MYCPU_DUMP_PERF'
```

Dhrystone：

```text
cycle=16016741
commit=6019786
IPC=0.375843
load_cached_count=21863
load_uncached_count=1965070
store_cached_count=14943
store_uncached_count=1856
load_uncached_dmw_count=1965070
load_uncached_tlb_count=0
load_uncached_other_count=0
load_cached_dmw_count=21863
load_cached_bucket_1=21863
load_uncached_bucket_11=1965070
store_cached_bucket_1=14943
store_uncached_bucket_11=1856
Dhrystones per Second=53591
```

CoreMark：

```text
cycle=10148031
commit=3891560
IPC=0.383479
load_cached_count=80155
load_uncached_count=1173348
store_cached_count=30964
store_uncached_count=1113
load_uncached_dmw_count=1173348
load_uncached_tlb_count=0
load_uncached_other_count=0
load_cached_dmw_count=80155
load_cached_bucket_1=80155
load_uncached_bucket_11=1173348
store_cached_bucket_1=30964
store_uncached_bucket_11=1113
CoreMark/MHz=1.915896
```

## 结论

`data_mem_type` 的 RTL 判定没有发现错误。普通 `0x1c...` 数据区被统计为 cached DMW 访问；绝大多数 uncached load 全部来自 `0xb...` 桶并且全部由 DMW 命中，符合 `0xbf...` confreg/UART/timer 设备窗口 uncached 的配置。

这说明之前“Dhrystone/CoreMark 数据访问大多 uncached”的说法是全程序统计口径导致的误判。当前单次 Dhrystone/CoreMark 会打印大量结果，UART/confreg 访问落在 `0xbf...`，并且设备窗口必须 uncached；这些 I/O 访问会压过很小的真实 benchmark 热点循环访问量。

后续如果要继续优化，应优先区分计时窗口内的 benchmark 访问和窗口外的打印/I/O 访问，或单独优化 uncached 设备访问延迟；不应把 `0xbf...` 设备窗口改成 cached。
