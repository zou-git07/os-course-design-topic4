# 操作系统课程设计报告（草稿）

**课题名称**：课题四 —— 工业设备预测性维护边缘节点  
**技术平台**：BearPi-Pico H3863（RISC-V 240 MHz / 606 KB SRAM）+ OpenHarmony LiteOS v208.5.0 + 华为云 IoTDA + 移动端/Web HTTP 查询端  
**代码仓库**：`https://github.com/zou-git07/os-course-design-topic4`

---

## 一、项目定位与系统整体架构

### 1.1 应用场景与边缘计算定位
本课题面向工业旋转机械（如电机、泵组、风机轴承）的振动监测与预测性维护场景。工业设备高速运转时振动信号频率高（≥ 1 kHz），若将所有原始采样点直接上传云端，会导致网络带宽和终端内存资源严重过载；因此在设备端采用**边缘计算架构**：节点高频采集振动波形，在本地完成去均值、有效值（RMS）、峰峰值以及 256 点快速傅里叶变换（FFT）频谱特征提取，将高信息密度的特征值与故障预警状态周期性上报云端，同时按需将原始波形分片回传用于运维深度诊断。

### 1.2 端—云—端三段真实通信链路
系统严格跑通真实端云通信链路，不做任何通信层 Mock：
1. **设备端（BearPi-Pico H3863）**：运行 OpenHarmony 轻量系统（Huawei LiteOS v208.5.0），通过 2.4 GHz Wi-Fi 接入互联网，基于 mbedTLS（TLS 1.2，`ECDHE-RSA-AES128-GCM-SHA256`）与 Paho MQTT 客户端经 8883 端口真实连接华为云 IoTDA（实例 `e3a04f52-e01e-42e2-b2bf-5691246ed9bc`，域名 `0f7b790e68.st1.iotda-device.cn-north-4.myhuaweicloud.com`），向 `$oc/devices/{device_id}/sys/properties/report` 主题上报 `VibrationMonitor` 服务属性。
2. **云端（华为云 IoTDA）**：在产品 `SmartHome`（Product ID: `6af680797f2e6c302fad01ef`）下保留原有 `HomeControl` 服务，新增 `VibrationMonitor` 服务（含 `mean`、`rms`、`peak_to_peak`、`dom_freq`、`dom_amp`、`hf_energy`、`alarm`、`sample_rate`、`wave_frame_id`、`wave_chunk_idx`、`wave_chunk_total`、`wave_chunk_data` 共 12 个属性），通过设备影子保存最新状态并对外提供 REST API。
3. **查询端（移动端/Web HTTP 客户端）**：因本组未持有《移动开发技术》原生 App 工程（已在报告中明确说明并按任务书第 3 页规范报备），采用纯 Python HTTP 后端 + 手机自适应 HTML5 前端（`mobile_web/`），通过华为云 **AK/SK 派生签名（V11-HMAC-SHA256 / HKDF-SHA256）** 鉴权真实调用 IoTDA 应用侧接口 `GET /v5/iot/{project_id}/devices/{device_id}/shadow`（保留 IAM Token 方式作为备用），实时绘制 RMS/高频能量趋势曲线并完成 8 片原始波形分片重组与时域波形渲染。

---

## 二、外设替代方案（简化版）与实验边界说明

### 2.1 板载资源模拟设计
依据任务书第三章（二）“外设替代与模拟规则”，本课题采用**简化版方案**，仅使用 H3863 板载资源完成全部任务，且保留全部 5 个强制故障、4 项优化任务与验收指标：
- **1 kHz 周期采样源**：使用芯片硬件定时器 `TIMER_1`（`uapi_timer_start`）以 1000 μs 周期（支持通过 `AT+T4R500`/`AT+T4R1000`/`AT+T4R2000` 动态调节至 500 Hz / 1 kHz / 2 kHz，用于测试不同负载下的调度表现）触发真实硬件定时中断。
- **真实特征波形模型（满足正常波动、趋势变化、触发事件三类逻辑）**：
  - 直流偏置 `500.0`（模拟加速度传感器 ADC 静态零偏，同时确保均值落在 IoTDA `0~65535` 范围内）；
  - 正常波动：50 Hz 旋转基频（对应 3000 RPM）+ 100 Hz 二次谐波 + 线性同余伪随机白噪声（±3.5）；
  - 缓慢趋势变化：基频幅值按低频正弦包络在 `34 ~ 46` 之间平滑漂移，模拟温升与负载缓变；
  - 触发事件：由板载 **GPIO0 下降沿硬件中断**（内部上拉，200 ms 消抖，同时支持 `AT+T4FAULT` 切换）注入轴承高频故障冲击（250 Hz 幅值 95 + 312 Hz 幅值 55），本地判定 `hf_energy >= 350` 或 `rms >= 55` 后点亮 **GPIO2 蓝色 LED** 预警并上报 `alarm = 1`。

### 2.2 模拟替代方案对实验结论的局限性说明
1. 软件定时生成样本不经过真实 SPI/I2C 总线控制器与 DMA 传输，因此无法验证真实 MEMS 传感器的总线时序抖动、SPI 时钟竞争及物理电磁干扰；
2. 硬件定时中断、LiteOS 任务调度、堆内存分配/碎片、乒乓双缓冲同步、任务栈高水位检测以及 mbedTLS + MQTT 端云通信链路均为**真机原生运行**，操作系统层面的全部稳定性与性能结论在真机上严格成立。

---

## 三、系统原生工程问题与强制故障复现（先复现，后优化）

本节在 H3863 实机上依次主动构造并稳定复现了任务书规定的全部 5 个强制故障场景（详见 [fault_reproduction_log.md](fault_reproduction_log.md) 与 `logs/01_fault1_isr_fft.log` ~ `logs/05_fault5_stack_overflow.log`）：

1. **故障 1（计算挤占采样中断与 CPU）**：在 1 kHz 采样中断中直接执行 $O(N^2)$ 朴素 DFT 频谱计算并持续抢占 CPU。实测 ISR 最长执行时间从 `45 μs` 暴增至 **`8,073 μs`**（超采样周期 8 倍），15.3 s 内丢失 **`8,292` 个采样点**；`t4_mqtt` 通信与心跳线程连续 15.8 s 零调度，第 15.78 s 触发硬件看门狗 NMI 复位（`exception:8000000c / Oops:NMI`），导致 **MQTT 强制断连（`disc=1`）** 并整机重启。
2. **故障 2（动态申请大缓冲且未判空）**：每帧调用 `LOS_MemAlloc(m_aucSysMem0, 8192U)` 申请 8 KB 帧缓冲不释放且不检查返回值。实测从启动到堆耗尽仅耗时 **`5,147 ms`**（第 19 次申请后剩余 `4,828 B`，最大连续空闲块 `3,624 B < 8,192 B`），第 20 次返回 `NULL`，未判空写入直接触发 RISC-V 硬件异常与内核崩溃栈转储重启。
3. **故障 3（单缓冲无同步竞争）**：采样中断与计算任务共用同一块 256 点缓冲区且无同步保护。实测计算期间每帧被中断覆写 **`120 ~ 128 / 256` 点**；原本正常的 50.78 Hz 波形（`rms=32.85, hf=0.67`）因半帧撕裂高频能量虚假暴涨至 **`3375.44`**（5038 倍失真，直接误报轴承故障）；故障 250 Hz 波形主频被误判为 **`50.78 Hz`**。
4. **故障 4（原始波形整包一次性动态上报）**：每次上报动态申请 16 KB 波形副本 + 32 KB JSON 缓冲 + 32 KB 发送拷贝，组装 12,432 B 单包发送。3 轮实测单次堆占用均从 `181,076 B` 骤增至 **`263,044 B`（`+81,968 B`，增幅 `+45.26%`）**，堆空闲碎片块 `free_blks` 由 `9` 增至 `15`。
5. **故障 5（任务栈过小导致栈溢出）**：以 `1,536 B (0x600)` 栈创建计算任务 `t4_f5_small`。通过 `LOS_TaskInfoGet()` 观测到 `depth=1` 峰值 `1,080 B (70.3%)`、`depth=2` 峰值 `1,344 B (87.5%)`，进入 `depth=3` 越过栈底哨兵瞬间触发 LiteOS 内核检测输出 **`CURRENT task ID: t4_f5_small:0 stack overflow!`** 并整机重启。

---

## 四、操作系统原理对应与四项优化实现

### 4.1 工程问题与操作系统理论映射
| 工程问题 | 对应 OS 核心理论 | 对应教材章节 | 本课题落实机制 |
| :--- | :--- | :--- | :--- |
| 频谱计算挤占采样与通信 | 中断上下半部、计算密集型与 I/O 密集型任务调度 | 处理机调度、设备管理 | 轻量化 ISR（仅搬运 + 信号量）+ 查表 Radix-2 FFT 计算任务（`prio=15`）与通信任务（`prio=14`）解耦 |
| 动态申请失败与堆碎片 | 动态分区分配、外部碎片、固定分区静态内存池 | 内存管理 | 静态预分配双缓冲 + 静态特征对象池，运行期 `dyn_alloc = 0` |
| 单缓冲读/写覆盖失真 | 临界资源、生产者-消费者模型、双缓冲与信号量 | 进程同步 | 乒乓双缓冲 `g_pingpong_buf[2][256]` + `osSemaphoreRelease/Acquire` 原子切换 |
| 任务栈盲配与溢出重启 | 线程栈空间分配、栈高水位检测、栈哨兵保护 | 内存管理 | `LOS_TaskInfoGet()` 实测高水位并按峰值 ≤70% 核算 |
| 大包上报内存尖峰 | 缓冲区复用、流式分片传输与校验 | 内存管理、文件与 I/O | 8×32 固定分片 + 复用唯一 384 B 静态发送缓冲 `g_shared_tx_buf` + `:XOR2` 校验 |

### 4.2 四项优化关键代码改造说明
1. **优化 1（Commit `6a5d6b8`）**：`sample_timer_isr()` 中仅完成样本生成与数组写入，满 256 点时调用 `osSemaphoreRelease(g_frame_ready_sem)` 唤醒 `t4_ctrl`；`topic4_vibration.c` 中采用 256 点预计算正弦查表 + 原地 Radix-2 DIT FFT（零 `libm` 依赖），将单帧计算从 ~4040 μs 降至 **388.6 μs**（< 1000 μs 采样周期），同时在 2000 Hz 高负载下仍保持 `416 μs < 500 μs`、`dropped = 0`。
2. **优化 2（Commit `442c876`）**：定义静态双缓冲 `static int16_t g_pingpong_buf[2][256]` 与 4 槽静态特征池 `g_feat_pool[4]`。中断写入 `g_isr_buf_idx`，满帧后 `g_ready_buf_idx = wr_slot; g_isr_buf_idx = wr_slot ^ 1U;`，与计算读槽完全物理隔离，全程无任何 `malloc/LOS_MemAlloc` 调用。
3. **优化 3（Commit `f902ae5`）**：基于 LiteOS `LOS_TaskInfoGet()` 实测高水位（`t4_ctrl` 峰值 `2212 B`，`t4_mqtt` 峰值 `3328 B`），将两任务栈由基线 `8192 B + 12288 B = 20480 B` 核算优化为 **`4096 B (0x1000)` + `6656 B (0x1A00)` = `10752 B`**，节省 **9,728 B（47.5%）SRAM**。优化阶段短测中两任务峰值占比曾测得 **54.0%** 和 **50.0%**；但 72 h 长稳复测中 `t4_mqtt` 峰值达到 5812/6656 B（87.3%），**未保持 ≤70%**，详见 7.3。
4. **优化 4（Commit `b57156e`）**：原始波形按 32 点/片拆分为 8 片（定长 HEX + `:XOR2` 校验尾），所有特征值与分片 JSON 统一复用唯一静态发送缓冲 `static char g_shared_tx_buf[384]`（实测固定地址 `0xa2b444`），每片载荷仅 `275 B`，间隔 350 ms 流式上报华为云 IoTDA，彻底消除 +81 KB 堆尖峰。

---

## 五、优化前后定量对比与验收结论

完整对比数据见 [optimization_comparison.md](optimization_comparison.md)。优化阶段的 5 项指标实测与验收情况如下（长稳复测暴露的新增偏差见第七章）：
- **单帧特征计算时间 ≤ 采样周期**：实测平均 **`388.6 μs`**（最大 `731 μs`）< `1000 μs`（1 kHz），甚至在 2 kHz（`500 μs`）下亦保持 `416 μs` 达标。
- **内存峰值波动 ≤ ±5%**：实测堆使用范围 `181,076 ~ 186,664 B`，全周期波动 **`1.05% ~ 3.08%`**，动态申请 `0` 次，远优于 ±5% 指标。
- **分片上传重组（优化阶段验证）**：连续 7 帧 × 8 片 = **`56 / 56` 片全部 `PUBLISH rc: 0`** 且附 `:XOR2` 校验，重组率 **100%**；后续长稳期间另出现 5 次 `CHUNK total_fail` 增量告警（合计 +17 片），详见 7.3。
- **任务栈实测峰值（优化阶段短测）**：`t4_ctrl` = **`54.0%`**（`2212/4096 B`），`t4_mqtt` = **`50.0%`**（`3328/6656 B`），`ovf = 0`；72 h 长稳复测中 `t4_mqtt` 峰值达 87.3%，**未持续满足该指标**，详见 7.3。
- **长稳运行 72 h**：按任务书第七章（一）第 6 条，以设备端串口日志时间戳与华为云 IoTDA 历史记录为证据、允许分段累计。实际结果见第七章；本次为分段累计达成，并非连续 72 h 无中断，并包含一条已披露的云端补记。

---

## 六、Git 分步提交追溯表（与工程改造一一对应）

| 阶段 | Git Commit 摘要 | 对应改动与产出 |
| :--- | :--- | :--- |
| 1. 基线 | `feat(baseline): build topic4 vibration edge node baseline...` | 1 kHz 硬件定时中断、模拟波形、FFT 与华为云 IoTDA MQTTS 链路 |
| 2. 故障 1 | `test(fault-1): reproduce heavy DFT spectrum computation inside 1kHz sampling ISR` | 构造中断内重度 DFT 丢点与 CPU 饥饿 |
| 3. 故障 2 | `test(fault-2): reproduce per-frame dynamic malloc exhaustion without NULL check` | 构造每帧 8 KB 泄漏直至 5147 ms 返回 NULL 崩溃 |
| 4. 故障 3 | `test(fault-3): reproduce single-buffer read/write race causing spectrum distortion` | 构造无同步单缓冲覆写导致频谱严重失真 |
| 5. 故障 4 | `test(fault-4): reproduce whole-frame dynamic upload causing memory peak spike` | 构造 80 KB 整包动态分配内存尖峰 |
| 6. 故障 5 | `test(fault-5): reproduce task stack overflow with undersized 768B compute stack` | 构造低栈计算任务触发栈溢出 |
| 7. 实测校准 | `fix(fault-suite): use IoTDA keepalive=30s and tune F1/F3/F5 triggers...` | 根据真机实测修正 IoTDA 30s Keepalive 规范及 F1/F3/F5 触发边界 |
| 8. 优化 1 | `perf(opt-1): offload spectrum compute from ISR, decouple task priorities...` | 中断轻量化、查表 FFT 下沉、优先级解耦与可调采样率 |
| 9. 优化 2 | `perf(opt-2): implement ping-pong double buffering and static feature pool...` | 乒乓双缓冲 + 静态特征对象池，零动态内存申请 |
| 10. 优化 3 | `perf(opt-3): size task stacks via LiteOS high-water mark (<=70%)...` | 基于 `LOS_TaskInfoGet()` 核算栈大小，节省 47.5% RAM |
| 11. 优化 4 | `perf(opt-4): implement fixed 8x32 chunked waveform upload with reusable static TX buffer` | 8×32 固定分片 + 384 B 静态发送缓冲复用 + `:XOR2` 校验 |
| 12. 查询端 | `feat(mobile-web): add responsive Huawei Cloud IoTDA REST API viewer...` | 真实华为云 IoTDA Shadow HTTP 客户端与分片波形重组可视化 |
| 13. 证据与文档 | `docs: add hardware test logs, fault table, comparison table and report draft` | 汇总全部 6 份真机实测原始日志与课程设计文档 |

---

## 七、长稳测试（72 小时累计有效）

### 7.1 目标、有效口径与证据链

按任务书第七章（一）第 6 条，本课题以累计有效时长达到 **72:00:00（259200 s）** 为长稳目标，允许在课外或实验室持续通电（或分段累计总时长 ≥ 72 h），并以设备端串口日志时间戳与华为云 IoTDA 历史记录为证据。

长稳监测器定义的“有效”须同时满足：采集器存活并读取 COM5；最近 15 秒内出现 `[T4][MQTT] pub_feat ok`；最近 5 秒内出现 `[T4][ISR] ... mqtt_phase=3`；测试处于 `running` 且非完成状态。串口断流、`mqtt_phase` 非 3、`pub_feat ok` 过期或用户暂停时，`effective_seconds` 冻结，恢复后另开有效段。`logs/longrun/state.json` 是累计时长的权威记录；每 10 秒采样写入 `logs/longrun/daily/YYYY-MM-DD.jsonl`，带时间戳的原始串口写入 `logs/longrun/serial/YYYY-MM-DD.log`，状态变化写入 `events.jsonl`，每日截图与汇总在 `screenshots/`、`daily/*.md`。

**云端补记（经用户确认的特别口径）**：2026-12-26 01:22:26–15:14:46 串口采集缺失，但云端仍持续更新。基于 `daily/2026-12-26.jsonl` 的统计，该窗口 4901 条采样中 4897 条云端 `ONLINE`；影子 `event_time` 有 4892 个不同值，最大采样滞后 33.8 秒，4 条轮询失败。经用户确认，该段以云端记录代替串口证据，补记 **49,940.0 秒**（`state.json` 的 `cloud_credits`），原始串口、daily 与 events 未修改；详见 `logs/longrun/CLOUD_CREDIT.md`。

> **脚注：12/26 01:22–15:14 按华为云 IoTDA 历史记录计为有效。**

### 7.2 实测结果

- **起止**：有效计时起点为 2026-12-24 13:03:32（Asia/Shanghai）；2026-12-30 12:19:23 达到目标，`phase=completed`、`effective_seconds=259200.000`、`remaining_seconds=0`，监测器自动冻结计时并停止采集。
- **墙钟历时**：143:15:51（515751 s）。其中累计有效 72:00:00；未计入 256551 s，含用户暂停 18 次共 179639 s（49:53:59），以及串口/MQTT 中断、板端重启、电脑休眠/重启等其余时段 76912 s（21:21:52）。
- **有效时长构成**：串口证据支持 **209260 s（58:07:40）**，云端补记 **49940 s（13:52:20）**。若不采用该云端补记，串口单独支持的有效时长为 58:07:40。
- **事件统计**：`valid_lost` 32 次、用户 `paused/resumed` 各 18 次、`monitor_restart` 3 次、`reboot_detected` 70 条（含同一重启的重复告警）；未出现 `dropped_increased` 或 `alarm_asserted` 事件，`CHUNK total_fail` 增量告警 5 次（合计 +17 片）。
- **最终快照**：云端 `ONLINE`，影子 `event_time=20261230T041915Z`（12:19:15）；`mqtt_phase=3`、`dropped=0`、`alarm=0`、`frame=18084`、`mem_free=174856`、`t4_mqtt` 栈余量 1380 B。
- **证据清单**：`state.json`；`daily/2026-12-24.jsonl`–`2026-12-30.jsonl` 与 7 份 `daily/*.md`；`serial/2026-12-24.log`–`2026-12-30.log` 共 7 份原始串口日志；`events.jsonl`；`screenshots/` 共 18 张，含最终截图 `2026-12-30_123710_final-complete.png`。

![2026-12-30 最终网页与设备影子截图](../logs/longrun/screenshots/2026-12-30_123710_final-complete.png)

### 7.3 异常、偏差与限制

1. **多次中断与重启，不是连续运行**：长稳期间发生多次 MQTT 断线、串口采集中断、板端重启、电脑休眠和重启。主要空档包括 12/26 01:22–15:14（云端补记段）、12/27–12/28 夜间及 12/29 夜间的电脑休眠；`valid_lost` 共 32 次。所有非有效时段均冻结计时，未计入 72 h。
2. **`state.json` 掉电丢失与恢复**：2026-12-26 00:25 异常断电重启后 `state.json` 丢失并被初始化为 0。依据 `daily/2026-12-25.jsonl` 最后有效值（51758.009 s）、`events.jsonl` 与该时刻前已观测状态重建旧 12 个有效段，并恢复 `pause_count/resume_count`；重置后 00:25:09–00:26:02 的 53.469 s 保守未计入。`daily/2026-12-25.jsonl` 尾部 1915 字节零、`serial/2026-12-25.log` 尾部 657 字节零均已备份后截除，后者恢复为 190900 行、覆盖 09:28:01–17:57:14 的原始串口日志。
3. **任务栈未持续满足 ≤70% 指标**：对 7 份串口日志共 63007 条 `t4_mqtt` 栈采样统计，高水位范围为 **79.2%–87.3%**，最高 **5812/6656 B（87.3%）**、最小余量 844 B，`ovf` 始终为 0。该结果显著高于第 4.2 节优化阶段短测的 50.0%，也不满足 ≤70% 的验收指标；建议将 `t4_mqtt` 栈扩至 8192–9216 B（或降低 TLS 握手阶段栈占用）后复测。
4. **其他已记录异常**：出现 5 次 `CHUNK total_fail` 增量告警；云端查询曾因 IAM 密码 401 不可用，后改用 AK/SK 派生签名恢复；个别日期的 09:00/21:00 自动截图因电脑休眠或服务刚启动而缺失/延迟，已补拍或保留当日采样记录。

### 7.4 结论

在明确列出的有效口径与云端补记前提下，监测器于 **2026-12-30 12:19:23** 自动判定累计有效时长达到 **72:00:00** 并停止计时，满足任务书允许的分段累计时长要求。该结果**不能写成“连续 72 小时无中断、无掉线”**：期间有多次暂停、掉线、重启和休眠，且其中 13:52:20 为已披露的云端补记。此外，`t4_mqtt` 栈峰值在长稳复测中超过 70% 目标，是尚未关闭的稳定性风险。

> 注：`fault-5` 的 Git 提交摘要中写的 “768B” 为提交信息笔误，实际代码（`topic4_main.c`）和原始日志（`logs/05_fault5_stack_overflow.log`）中的任务栈均为 `0x600`（1536 B）。

---

## 八、组员分工与贡献

### 8.1 分工总览

| 成员 | 承担模块 | 贡献占比 | 对应提交 / 文件 |
| :--- | :--- | :--- | :--- |
| 组员 A（zou-git07） | 设备端固件：1 kHz 定时采样中断、特征提取、FFT、IoTDA MQTT 上报；五个故障复现；四项优化（中断计算卸载、乒乓双缓冲与静态特征池、栈高水位核算、分片静态发送缓冲） | 70% | `3ac81fd`、`5930fd4`、`1de982c`、`00010d8`、`453e26f`、`8c1b4e9`、`14ab194`、`d8c7a66`、`6a5d6b8`、`442c876`、`f902ae5`、`b57156e`；`firmware/` |
| 组员 D（______，姓名待补） | Web 查询端：IoTDA 设备影子 REST 查询、AK/SK 派生签名鉴权、凭据持久化、后端设备详情缓存与分片重组、前端指标/趋势曲线/原始波形展示 | 30% | `9e853fc`、`0d79279`、`aefb411`、`cb6264b`、`072099e`；`mobile_web/` |
| 组员 C（Summerkk-Li） | 72 h 长稳观测、原始串口与云端日志、截图证据包、报告第七章长稳测试 | — | `ab57675`；`logs/longrun/` |
| 组员 B（权俐亨） | 端到端复测（正常态/告警态/恢复态）、网页与手机截图留证、文档与原始日志数值核对、网页轮询提速与分片重组修复 | — | `106b9f3`、`ba68adf`、`e1a270a`、`9588199`、`6b92dae`、`2e75adf`；`docs/verification_B.md` |

### 8.2 拆分口径与如实说明

设备端固件与 Web 查询端是两条相互独立的工程线，本次按模块边界划分组员 A 与组员 D 之间的贡献：固件端约占组员 A 个人工作的 70%，Web 查询端约占 30%；该分配已经组员 A 本人同意。

需要如实说明的是：Web 查询端的初版代码与鉴权相关提交由组员 A 完成，组员 D 在项目后期承接该模块，通读 `mobile_web/server.py` 与 `mobile_web/static/index.html`，梳理影子查询、鉴权签名、后端缓存、分片重组与前端展示各自的设计理由，并在报告撰写与答辩环节负责该模块的说明。复测阶段，组员 B 对网页轮询周期与分片重组逻辑做过针对性修复（`e1a270a`）。长稳观测与证据整理由组员 C 独立完成，端到端复测、截图留证与文档核对由组员 B 独立完成。

### 8.3 组员 D 需掌握的 Web 查询端设计要点

组员 D 需能够对照下列代码位置讲清“为什么这样设计”，以便答辩时独立回答该模块相关提问：

| 模块 | 需要理解的设计理由 | 代码位置 |
| :--- | :--- | :--- |
| 后端代理前端 | 浏览器不能直接持有 AK/SK 调用 IoTDA，也存在跨域限制；由本地 Python 后端持凭据转发影子查询，凭据不暴露在前端页面 | `server.py` `fetch_iotda_live()`、`/api/live` 路由 |
| 三种鉴权方式 | AK/SK 走 SDK-HMAC-SHA256 派生签名，永久有效、不受 MFA 影响；账号密码方式自动换取并缓存 `X-Subject-Token`；手动粘贴 Token 作为兜底 | `server.py` `sign_hwc_aksk()`、`get_iam_token()`、`build_auth_headers()` |
| 凭据持久化 | 配置一次后写入 `iotda_credentials.json`，下次打开免输；该文件已被 `.gitignore` 忽略，不上传仓库 | `server.py` `load_saved_config()`、`save_config_to_disk()` |
| 设备详情缓存 | 设备详情信息在 30 s 内复用本地缓存，避免每次轮询都重复发起鉴权与请求；影子属性仍每次实时拉取 | `server.py` `STATE["dev_cache_ts"]` / `dev_cache_body` |
| 分片重组 | 按 `wave_frame_id` 聚合 8 片数据；仅在收到 0 号分片时新建帧，避免上一帧残留的旧分片序号被误判为新帧；分片带校验，凑齐总数后拼接 256 点时域波形 | `server.py` `ingest_shadow_properties()`、`decode_chunk_hex()` |
| 前端轮询与渲染 | 前端 300 ms 轮询 `/api/live`，用 `polling` 标志防止上一次请求未返回时重叠发起；收到最新波形后在 canvas 上绘制 256 点曲线，并显示已重组帧数与校验错误数 | `static/index.html` `pollNow()`、`setInterval(pollNow, 300)`、`drawLines()` |
| 瞬断容错 | TLS EOF 等瞬时网络错误在后端做重试与错误处理，避免一次抖动就把页面打成空白 | `server.py` `http_json_request()`；提交 `072099e` |
