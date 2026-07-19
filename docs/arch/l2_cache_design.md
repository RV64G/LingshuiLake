# 统一 L2 Cache 设计

## 定位与开关

M12 增加单核统一 L2 原型，位于分离式 L1 ICache/DCache 与原 SRAM-AXI bridge 之间。该特性归为 B 类，通过 `MYCPU_ENABLE_L2_CACHE` 显式开启；默认不定义宏时，L1 仍直接连接原 bridge，L2 实例和状态应被综合裁剪。

目标配置为 64 KiB、4-way、16 B line、Tree-PLRU。第一版采用 write-back、write-allocate、non-inclusive/non-exclusive、blocking、单 memory port，不实现 L3、多核一致性或 snoop。

## 上游接口与仲裁

L2 接收三类 cached 请求：

- L1I 四拍 line read；
- L1D 四拍 line read；
- L1D 四拍 dirty writeback。

空闲时优先级为 CACOP、L1D writeback、L1D read、L1I read。同一时刻只接受一个请求；请求地址、来源、类型和写回数据在接受时锁存，后续响应不依赖变化中的上游信号。

L1D writeback 命中时覆盖整行并置 dirty；缺失时按 write-allocate 安装。普通 I/D read 命中返回四拍，缺失时必要情况下先写回 dirty victim，再从 memory refill，整行安装后返回。

## 存储与替换

- 1,024 sets，4 ways，每行 128 bit；
- tag、valid、dirty 与 data 分 way 保存；
- 每 set 3-bit Tree-PLRU；
- invalid way 优先，否则按 Tree-PLRU 选择 victim；
- demand fill 与 L1 dirty writeback 都更新替换状态。

当前数组使用行为级 reg array，后续进入 FPGA 正式实现前必须结合综合结果确认 BRAM 推断、端口形式和 reset 扫描成本。

## 维护与非缓存访问

显式 L2 CACOP 使用编码低三位 `010`，支持 index invalidate、index writeback/invalidate 和 hit writeback/invalidate。L1 I/D CACOP 维持原层级语义，不并行复制到 L2，避免 L1 两路 index-way 编码错误映射到 L2 四路结构。

uncached/MMIO 继续经同一 memory port 串行旁路。为保证单核别名可见性：

- uncached write 先查 L2；clean alias 失效，dirty alias 先整行写回并失效，再发送原写请求；
- uncached read 命中 dirty alias 时先整行写回并失效，再读取 memory；
- L2 只把属于当前 uncached 请求的 bridge `addr_ok/data_ok` 返回给 CPU，不能把内部 refill/writeback 的完成脉冲误认成 CPU 请求完成。

这不是多核硬件一致性，只是维持现有 CACOP、uncached 映射和自修改代码的单核可见性。

## Backpressure 与复位

下游 read/write ready 可任意回压。L2 在请求被 ready 接受后等待完整返回或写通道重新空闲，不重复发送请求。reset 后逐 set 清 valid、dirty 和 PLRU，扫描结束前不接受上游访问。

## 后续演进边界

M12 只建立正确的 blocking L2 边界。one-MSHR、hit-under-miss、2-4 MSHR、secondary merge、独立 writeback buffer 和 read priority 分阶段实现，不能在缺少 request identity、AXI ID 或精确 kill 语义时一次性改成 non-blocking。
