# DCache hit-under-one-miss

## 实现范围

启用后的第一版 hit-under-miss 依赖 M3 early restart。原 load 已响应后，在 one-MSHR refill tail 中允许探测 different-set 普通 cached load；只有 tag/data RAM 已确定命中时才给 CPU `addr_ok`，命中 word 再锁存一拍返回。探测到 miss 不接受请求，原请求保持到 MSHR 完成后走普通路径。

以下请求仍阻塞：

- same-set 和 same-line；
- 新 miss；
- store；
- uncached/MMIO；
- LL/SC；
- CACOP 和 barrier；
- MSHR install 拍。

该结构归为 B 类，默认关闭；定义 `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS` 后启用。关闭时 DCache 保留原逐 beat data-bank 写节拍，并由综合裁剪 probe/response 控制路径；开启时 refill beat 只进入 MSHR data/mask，最终 install 拍优先于 CPU probe，一次写入 victim way 的四个 bank 和 metadata。ICache 不使用该安装方式。

## 仲裁与身份

CPU 在 `addr_ok` 前必须保持请求稳定。Cache 先用输入 index 发起同步 RAM probe，保存 tag/index/offset/size/sign/generation；下一周期只在输入仍与 probe identity 一致、set 与 MSHR 不同且任一路命中时接受。hit response 使用独立 pending/data/generation/alive/sent，不能覆盖原 MSHR 的 fill identity。

refill/install 优先级高于 probe；install 拍强制选择 MSHR set，清除未命中的 probe。新 miss、same-set 或 LL/SC 不会获得 `addr_ok`。仿真断言检查原 miss 已响应、MSHR 仍 valid、非 install 拍及 different-set 条件，并检查 hit response 至多一次。

仿真归因增加：

- `hum_probe`；
- `hum_hit_accept`；
- `hum_response`；
- `hum_miss_blocked`。

## 验证与性能

定向测试先安装 set1 line，再启动 set0 miss；critical beat 返回原 load 后暂停剩余 refill，确认 same-set 请求持续阻塞，并确认 set1 hit 在 `received_mask=0001` 时完成。随后剩余 beat 继续、line 正常安装且没有重复 response。另一个 LL load miss 明确验证 critical beat 不提前响应、整行完成后才返回。开启和关闭定向配置均通过。

最终开关版各自强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出，且周期逐项相同：

| 测试 | M3/关闭 | M5/开启 |
| --- | ---: | ---: |
| func_lab3 | 1,113,486 | 1,113,486 |
| func_lab4 | 328,794 | 328,794 |
| func_lab6 | 478,443 | 478,443 |
| func_lab7 | 631,808 | 631,808 |
| func_lab8 | 633,420 | 633,420 |
| func_lab9 | 705,765 | 705,765 |
| func_lab14 | 722,342 | 722,342 |
| func_lab15 | 735,460 | 735,460 |
| func_lab19 | 735,382 | 735,382 |
| func_advance | 6,774 | 6,774 |

direct 集没有观测到性能提升，也没有回退。独立板级 A/B 的两遍均值显示，开启
hit-under-miss 的 20 项几何收益为 `-0.032736%`，最差单项 fireye_D1 回退
`-0.507431%`，未超过重复运行波动，因此归为 B 类并默认关闭。

## 默认关闭落地门禁

将开关改为默认关闭的 `MYCPU_ENABLE_DCACHE_HIT_UNDER_MISS` 后，当前默认配置和显式
启用配置的全设计 Verilator lint 均为 0 error；request identity 与 bank mapping 两项
定向测试在两种配置下均通过。默认配置的 10 项 direct Difftest 全部由 syscall 正常
结束，无 mismatch、Cache 断言或错误退出，周期依次为：

```text
1113486 328794 478396 631808 633315 705051 721004 732173 735512 6774
```

Dhrystone 正确完成，`47,939 runs/s`、`16,026,929 clocks`、`5,368,682 instructions`、
IPC `0.334979`；CoreMark CRC 为 `e714/1fd7/8e3a/fcaf` 且 validated，
`11,677,010 clocks`、`5,063,846 instructions`、IPC `0.433659`。额外仿真的
stream_copy、inner_product、lookup_table、fireye_D1 均通过。

板上功能测试返回 `3a00003a`，即 58/58。正式性能测试 20/20 的 `correct_flag` 均为
1，CPU count 均非零，总和 `998,996,118`，原始数据见
`evidence/cache_ab/hit_under_miss_default_off_run1.csv`。相对上一提交快 `0.031710%`，
相对旧 hit-under-miss 关闭双样本均值快 `0.046383%`；两者均小于旧关闭配置两次
运行间 `0.106165%` 的几何波动，故只判定性能等价，不宣称提升。

性能/功能镜像实现结果均为 WNS/WHS `+0.245/+0.051 ns`，资源为 31,871 LUT、
27,809 FF、4.5 BRAM、8 DSP。性能 bitstream SHA-256 为
`5bc9040182b352e6fc9465c18c265e11a5b5c2b938b547f4e1d04e32d12a8cc9`，功能
bitstream SHA-256 为
`b6ab6b68875b574dc0e56a661d34743748cd33cd683aaf3a61b1922d286069dd`。

Linux bitstream 实现 WNS/WHS 为 `+0.813/+0.052 ns`，SHA-256 为
`c68ce3de444f78d1bc92828c054917aa06f9bd05ade00dbc25a74df117aae6ce`。板上从 NAND
启动 Linux 5.14，完成设备和文件系统初始化并进入 `/ #`，无 panic。
