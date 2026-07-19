# DCache hit-under-one-miss

## 实现范围

默认开启的第一版 hit-under-miss 依赖 M3 early restart。原 load 已响应后，在 one-MSHR refill tail 中允许探测 different-set 普通 cached load；只有 tag/data RAM 已确定命中时才给 CPU `addr_ok`，命中 word 再锁存一拍返回。探测到 miss 不接受请求，原请求保持到 MSHR 完成后走普通路径。

以下请求仍阻塞：

- same-set 和 same-line；
- 新 miss；
- store；
- uncached/MMIO；
- LL/SC；
- CACOP 和 barrier；
- MSHR install 拍。

定义 `MYCPU_DISABLE_DCACHE_HIT_UNDER_MISS` 可恢复 M3 行为。关闭时 DCache 保留原逐 beat data-bank 写节拍；开启时 refill beat 只进入 MSHR data/mask，最终 install 拍优先于 CPU probe，一次写入 victim way 的四个 bank 和 metadata。ICache 不使用该安装方式。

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

direct 集没有观测到性能提升，也没有回退。该版本按路线保留并继续迭代；正式 nscscc_perf 20/20、板级 A/B、timing/resource 和 Linux 仍需在最终门禁完成，不能用定向或 direct 结果替代。
