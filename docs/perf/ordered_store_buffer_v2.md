# 有序 store buffer v2 复评

## 结论

M9 不恢复此前已回退的一项 store buffer，也不在当前顺序核上新增 2～4 项 RTL。`MYCPU_ENABLE_ORDERED_STORE_BUFFER` 保持未定义，M8 默认行为不变。本阶段属于 B 类结构复评：保留完整设计约束和重入条件，不把旧实验包装成新实现。

## 已有证据

此前一项严格有序 store buffer 只吸收已完成 TLB、MAT、权限和对齐检查的普通 cached store，年轻 load/store/CACOP/barrier 全部等待 buffer drain。该版本已经完成：

- 10 项 direct Difftest、Dhrystone 和 CoreMark CRC；
- 功能测试 58/58；
- 开关版各两遍正式 nscscc_perf 20/20；
- routed timing/resource；
- Linux 启动到 `/ #`。

定点仿真六项几何平均改善 0.9701%，但正式 20 项上板 CPU/SoC count 几何平均仅改善 0.0091%，低于同版本两遍自身波动；最大改善为 fireye_D1 0.5118%，最大回退为 fireye_A0 0.5970%。因此该结构已按原规则回退，详见 `strict_ordered_store_buffer_v1.md`。

当前 M8 direct 基线为 6,090,561 cycles。M9 没有 RTL 行为变化，周期保持 6,090,561；没有新增性能提升，也没有回退。

## v2 正确性门槛

若重新实现 `MYCPU_ENABLE_ORDERED_STORE_BUFFER`，不能只把旧单项寄存器扩成数组。至少需要：

- 2～4 entries，保存 paddr、line/byte offset、data、byte mask、generation 和 committed；
- 只接受普通 cached store，MMIO/uncached、LL/SC、CACOP 和 barrier 不入队；
- 按程序顺序 drain，exception/flush 只能取消尚未 committed 的 entry；
- same-address/same-line store 从老到新合并，byte mask 后写覆盖前写；
- load 查询所有更老 entry，按字节选择最新生产者；
- full-word forwarding 直接返回，partial overlap 必须合并 cache data 或保守阻塞；
- store miss、别名不确定、buffer full 和维护操作保守 backpressure；
- forwarded load 保留自己的 generation/kill/response-once 身份；
- 与 M8 eviction buffer 分离：前者保存架构 store，后者保存被替换的 dirty line。

当前 `core_Cache_wrap` 接口提供 request generation/kill，但没有独立的“store 已架构提交”握手。把 `addr_ok` 当 committed 会让精确异常边界依赖流水线隐含时序；在加入多项 merge/forwarding 前，应先显式导出 commit/retire identity，或把结构放入未来 LSU/LSQ 内部。

## 与未来 LSQ 的关系

未来乱序核需要 store queue/LSQ 统一承担地址排序、提交状态、load forwarding、memory violation 和 exception recovery。独立 v2 store buffer 若只为当前顺序核实现，随后大概率被 LSQ 替换；可复用的部分仅是 byte-mask merge、forwarding 选择器和定向测试思想。

重新进入该方向必须同时满足：

1. 有明确 committed store 接口；
2. trace 显示 M8 之后 store wait 仍是正式 20 项主要瓶颈；
3. 先完成 2-entry forwarding/partial-overlap 定向验证；
4. 官方 20 项多遍收益显著超过板级波动和 timing/resource 成本。

在这些条件满足前，继续增加队列深度只会扩大精确异常和别名验证面，没有证据支持作为当前默认优化。
