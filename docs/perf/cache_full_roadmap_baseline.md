# Cache 完整路线基线

## 当前硬件

- L1I 和 L1D 均为 8 KiB、2-way、256 set、16 B line、4 个 32-bit bank。
- 替换为伪随机二选一。L1D 为 write-back、write-allocate，store miss 会整行回填后合并写数据。
- ICache 和 DCache 各自只有一个隐式 miss token，miss 期间阻塞后续请求；4-beat refill 完整结束后才响应 CPU。
- refill 和 writeback 均为 4 beat、每 beat 32 bit 的 AXI INCR burst，`ARLEN/AWLEN=3`。
- uncached/MMIO 绕过 DCache，通过 wrapper 与 DCache refill/writeback 共用 data AXI 通道；同一时刻只保留一个 data 请求类型。
- CACOP 在 EX 发起、MEM 等待维护完成；IBAR 会遍历 256 个 ICache set 清 valid。
- LL/SC 由流水线 LLbit 决定 SC 是否真正发 store。地址翻译先在 EX 完成，Cache 接收物理地址。

## 已冻结实测基线

- 功能：direct Difftest 10/10、功能测试 58/58、性能测试 20/20、Linux 启动均已通过。
- 时序资源：full/CPU WNS 均为 `+0.134 ns`，WHS 为 `+0.050/+0.064 ns`；17,976 LUT、12,650 FF、4 BRAM18、8 DSP。
- 后续 A/B 使用固定 60 MHz CPU/SoC count；cycle 只比较同频配置，若未来改频率则同时报告 `cycle/frequency`。

以上基线对应本路线开始前的实际工作区行为。trace 和离线模型只用于筛选，不直接证明 RTL 候选有效。
