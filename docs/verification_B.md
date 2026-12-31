# 课题四：端到端复测与文档一致性核对记录（组员 B）

- 核对人：权俐亨（组员 B）
- 核对日期：2026-12-24；告警状态补充复测：2026-12-29
- 核对对象：仓库 `docs/`、`firmware/` 注释、`logs/00_baseline.log` ~ `logs/06_opt_all_verified.log`

## 一、文档与原始日志一致性核对

逐项将文档中引用的实测数值与 `logs/` 下原始日志比对，核对结果与修正如下。

1. **文档内绝对路径死链已修正**：`docs/fault_reproduction_log.md` 与 `docs/course_design_report_draft.md` 中共 13 处 `file:///home/zou/project/os-course-design-topic4/...` 链接为作者本机路径，他人无法打开，已全部改为仓库相对路径（`../firmware/...`、`../logs/...`、同目录文档直接引用）。

2. **`firmware/topic4_config.h` 注释中的栈峰值数据已修正**：原注释写 `t4_ctrl` 峰值 2228 B、54.4%、余量 1868 B，`t4_mqtt` 峰值 3588 B、53.9%、余量 3068 B；与 `logs/06_opt_all_verified.log` 中 `[T4][STACK]` 实测行（`t4_ctrl peak=2212 margin=1884 ratio=54.0%`、`t4_mqtt peak=3328 margin=3328 ratio=50.0%`）不一致，已按日志实测值统一为 2212 B / 54.0% / 余量 1884 B 与 3328 B / 50.0% / 余量 3328 B，与 `docs/optimization_comparison.md` 和报告正文保持一致。

3. **故障 5 栈大小注释已修正**：`firmware/topic4_main.c` 中 `f5` 注释原写 `768B`，实际代码按 `0x600`（1536 B）创建任务，日志 `logs/05_fault5_stack_overflow.log` 首行也明确为 `stack=0x600 (1536B)`，注释已改为 `0x600 = 1536B`。此外 Git 提交 `8c1b4e9` 的提交信息里也写了 “768B”，因提交信息不可修改，已在报告提交追溯表下方加注说明实际值为 0x600（1536 B）。

4. **内存峰值波动范围已修正**：`docs/optimization_comparison.md` 与报告原写 `0.84% ~ 3.08%`，但 `logs/06_opt_all_verified.log` 的 `[T4][MEM]` 行中实际出现的 `fluc` 值为 `1.05%`（13 次）、`2.86%`（3 次）、`3.08%`（3 次），日志中不存在 0.84%，已统一改为 `1.05% ~ 3.08%`。

## 二、原始日志关键数据逐项复核（均可在 `logs/` 中检索到）

- 故障 1：`logs/01_fault1_isr_fft.log` 中 `[T4][F1] CPU_STARVE loops=900 isr_dropped=8292 isr_max=8073us`，与文档的 8,073 μs、8,292 个丢点一致；后续 `APP|Oops:NMI` 与重启日志可见。
- 故障 2：`logs/02_fault2_malloc_fail.log` 中 `ALLOC_FAIL_NULL! elapsed=5147ms alloc_cnt=19 req=8192 free=4828 max_free_blk=3624`，与文档 5,147 ms、第 19 次后失败、剩余 4,828 B 一致。
- 故障 3：`logs/03_fault3_single_buf_race.log` 帧 453 `overwritten=128/256 ... ref(rms=32.85 f=50.78Hz hf=0.67) vs torn(rms=70.73 f=50.78Hz hf=3375.44)`；帧 454 `overwritten=121/256`，`ref(...f=250.00Hz...)` 被撕裂为 `f=50.78Hz`，与文档一致。
- 故障 4：`logs/04_fault4_big_packet_spike.log` round=1 `before_used=181076 peak_used=263044 (+81968 B, +45.26%)`、`whole-frame publish len=12432 rc=0`、`after_free used=196756 ... free_blks=15`，与文档一致。
- 故障 5：`logs/05_fault5_stack_overflow.log` 中 `stack=0x600 (1536B)`、`depth=1 peak=1080 ratio=70.3%`、`depth=2 peak=1344 ratio=87.5%`、`CURRENT task ID: t4_f5_small:0 stack overflow!`，与文档一致。
- 优化后：`logs/06_opt_all_verified.log` 共 60 条 `[T4][FEAT]`，`calc` 平均 388.65 μs（范围 369 ~ 731 μs），`dyn_alloc=0`；`[T4][STACK]` 为 `t4_ctrl peak=2212 / 4096 B (54.0%)`、`t4_mqtt peak=3328 / 6656 B (50.0%)`；分片日志共 56 条（7 帧 × 8 片）全部 `ok len=275 tx_buf=0xa2b444`，与优化对比表 56/56 一致；`[T4][MEM]` 中 used 范围 181,076 ~ 186,664 B、fluc 1.05% ~ 3.08%，与“≤ ±5%”结论一致。

## 三、端到端网页复测记录

复测环境：Ubuntu 虚拟机（IP 192.168.223.128），`python3 mobile_web/server.py` 监听 `0.0.0.0:8088`，Windows 浏览器访问 `http://192.168.223.128:8088`。

鉴权过程：早期版本使用账号密码调用 IAM 返回 HTTP 401（The username or password is wrong）；升级到仓库最新版 `mobile_web` 后改用 AK/SK（V11-HMAC-SHA256）鉴权。注意 SK 第 3 位是小写字母 `l`（`r0lWHC...`）而不是大写 `I`，且虚拟机系统时钟偏差会导致签名失败，服务端补了按华为云 HTTP Date 校准时间后连接成功。

实测结果（2026-12-24，设备 `6af680797f2e6c302fad01ef_device_001`）：

- 设备状态：`ONLINE`，影子接口 `HTTP 200`，`event_time=20261224T055604Z`，最新帧号 `#14068`；
- 实时值：有效值 RMS 29.88、主频 50.78 Hz、主频幅值 93.86、高频故障能量 0.69、均值/峰值 499.34 / 99、采样率 1000 Hz，告警状态“运行正常”（alarm=0）；
- 特征趋势曲线：累计 40 点，RMS 与高频故障能量曲线连续更新；
- 原始波形分片重组：`已重组 4/6 帧（CRC错 0）`，256 点时域波形成功还原（50 Hz 连续波形）。

截图见 `docs/verification_B_web.png`：

![网页端实时监控复测截图](verification_B_web.png)

移动端自适应复测：在浏览器设备仿真视图（400 × 1359，手机竖屏）下页面自动切换为两列指标卡片、曲线与波形均自适应宽度，无横向溢出，显示 `已重组 27/34 帧（CRC错 0）`。该截图拍摄时设备状态为 `OFFLINE`（设备在 20261224T060051Z 后临时离线，页面展示的是设备影子最后一次上报数据，帧号 #15191），仅用于验证移动端布局；在线状态证据见上方桌面端截图。

![移动端自适应页面复测截图](verification_B_mobile.png)

告警（alarm=1）复测：2026-12-29 在板端串口发送 `AT+T4FAULT` 注入故障波形后，设备保持 `ONLINE`，影子接口 `HTTP 200`，`event_time=20261229T112029Z`，最新帧号 `#1123`；实时值为 RMS 93.62、主频 250.00 Hz、主频幅值 568.84、高频故障能量 35727.19、均值/峰峰值 499.63 / 445、采样率 1000 Hz，页面徽标切换为红色“高频振动预警 (ALARM)”（alarm=1）；特征趋势曲线累计 40 点，原始波形分片重组 `1/6 帧`，CRC 错 0。

![告警状态网页复测截图](verification_B_alarm.png)

## 四、端到端复测发现的问题与修复

复测首先发现“原始波形分片重组”始终显示 `已重组 0/4 帧`。定位原因：固件每 10 秒发送一帧波形，8 个分片间隔 350 ms，一帧全部发完约需 2.5 秒；而原网页每 2 秒才查询一次设备影子，且影子接口每次只返回当前最新的一个分片，并且每次 `/api/live` 还额外查询一次设备详情接口（约 0.7 秒），导致 8 个分片无法凑齐。

修复内容（`mobile_web/server.py`、`mobile_web/static/index.html`，另修正移动端长 URL 横向溢出并补空 favicon 消除控制台 404）：

1. 前端轮询间隔由 2000 ms 调整为 300 ms，并增加防重叠保护，保证波形上传窗口内能按序采到每个分片；
2. 服务端缓存设备详情查询结果 30 秒，`/api/live` 主要只查询影子接口，单次耗时由约 0.7 秒降至约 0.2 秒；
3. 分片重组仅在收到 `wave_chunk_idx=0` 时创建新帧记录，避免 2 秒周期特征上报时设备影子中残留的旧分片（`chunk_idx=7`）被误判为新帧。

修复后实测约 10 秒即完成一帧重组（`1/1 帧`、256 点），持续运行后截图显示 `4/6 帧`、CRC 错 0，波形曲线正常显示。


长稳测试证据：72 小时分段累计有效测试由组员 Summerkk-Li 完成，证据包（7 份原始串口日志、daily JSONL/MD、events/monitor/alerts 日志、18 张截图、`FINAL_EVIDENCE.md`）与报告第七章见 PR #1（commit `ab57675`，合并提交 `fcd7524`）；最终截图 `logs/longrun/screenshots/2026-12-30_123710_final-complete.png`，最终快照 ONLINE、`dropped=0`、`alarm=0`、`frame=18084`。组员 B 未承担长稳期间观测。
