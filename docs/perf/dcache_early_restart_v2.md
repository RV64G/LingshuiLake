# DCache early restart v2

## 行为边界

默认开启的 DCache early restart 只作用于普通 cached load miss。MSHR 收到请求 word 对应的 critical beat 后，先将 32-bit 原始 word 锁存到寄存器，下一周期才产生 CPU data_ok；AXI ret_data 不组合穿透到寄存器堆。byte/half/word 选择和 signed/unsigned 扩展仍由 MEM 级使用原 load 元数据完成。

store miss、ICache、uncached/MMIO、CACOP 和既有 LL/SC 路径不使用 early restart。原 load 被 generation kill 后不响应，但无副作用 fill 继续；tag/valid/dirty 仍只在四个 beat 和 RLAST 完整后一次性安装。

定义 `MYCPU_DISABLE_DCACHE_EARLY_RESTART` 可恢复 M2 的整行完成后响应行为。开启和关闭不改变 refill 地址、beat 顺序、替换 way、writeback 或 metadata 安装时机。

## 身份与协议

- MSHR 保存 critical offset、load size/sign、原 byte offset、generation、alive 和 response_sent。
- critical word 只捕获一次，response 必须依赖已锁存的 critical_data_valid。
- response_sent 屏蔽 fill complete 的第二次响应；store miss 仍在 fill complete 响应。
- killed request 不产生 CPU data_ok，fill 可继续安装。
- 仿真统计增加 critical_to_response_sum，并保留 accept_to_critical、accept_to_response、critical_to_complete、memory wait 和 load-use wait 归因。

## 验证与性能

定向测试在开启版验证：critical offset 0 的 way1 refill 在首 beat 锁存后响应，后续三个 beat 继续，fill complete 不重复响应；killed fill 不响应但安装后可命中。关闭版验证同一请求直到整行完成才响应。两种配置均通过。

最终开启版和关闭版各自强制重编译后，10 项 direct Difftest 均无 mismatch、Cache 断言或错误退出。两版周期逐项相同：

| 测试 | M2/关闭 | M3/开启 |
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

现有 standalone Dhrystone、CoreMark、inner_product 和 lookup_table 运行在开关两版也得到相同周期，但该入口不是正式团体赛 20 项，不能用于宣称正式收益。当前结论是功能成立且 direct 无回退；正式 nscscc_perf 20/20、上板 A/B、timing/resource 和 Linux 仍属于行为版本的最终门禁，不能由本轮仿真替代。
