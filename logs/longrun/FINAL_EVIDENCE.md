# 长稳测试最终证据摘要

## 最终结论

- 目标：累计有效时长 72:00:00（259200 s）
- 完成时间：**2026-12-30T12:19:23+08:00**
- 最终状态：`phase=completed`，`effective_seconds=259200.0`，`remaining_seconds=0.0`
- 计时起点：2026-12-24T13:03:32+08:00
- 墙钟历时：143:15:51（515751 s）
- 未计入：256551 s，其中用户暂停 18 次共 179639 s，其余 76912 s 为串口/MQTT 中断、板端重启、电脑休眠/重启等
- 最终记录：segment 52，`end_reason=target_reached`；`events.jsonl` 有唯一 `target_reached` 事件
- 权威状态文件：[state.json](state.json)

## 有效时长构成

| 项目 | 秒数 | 时长 |
|---|---:|---:|
| 串口证据支持 | 209260.0 | 58:07:40 |
| 云端补记 | 49940.0 | 13:52:20 |
| **合计（目标值）** | **259200.0** | **72:00:00** |

云端补记区间：2026-12-26 01:22:26–15:14:46（+08:00）。

> **12/26 01:22–15:14 按华为云 IoTDA 历史记录计为有效。**

该段云端依据：`daily/2026-12-26.jsonl` 该窗口 4901 条采样中 4897 条 ONLINE；影子 `event_time` 有 4892 个不同值；最大采样滞后 33.8 秒；4 条云端轮询失败。补记详情和备份见 [CLOUD_CREDIT.md](CLOUD_CREDIT.md)、[state.json](state.json) 的 `cloud_credits`。

## 事件统计

- `paused` / `resumed`：各 18 次
- `valid_lost`：32 次
- `monitor_restart`：3 次
- `reboot_detected`：70 条（含同一重启的重复告警）
- `CHUNK total_fail` 增量告警：5 次（合计 +17 片）
- `dropped_increased`：0 次；`alarm_asserted`：0 次
- `target_reached`：1 次（2026-12-30T12:19:23+08:00）

## 证据文件

- [state.json](state.json)：最终状态、52 个段的记录、`cloud_credits`、暂停/恢复计数
- `daily/2026-12-24.jsonl` – `daily/2026-12-30.jsonl`：每 10 秒采样（7 份）
- `daily/2026-12-24.md` – `daily/2026-12-30.md`：每日汇总（7 份）
- `serial/2026-12-24.log` – `serial/2026-12-30.log`：带时间戳的原始串口（7 份）
- [events.jsonl](events.jsonl)：状态变化、异常、恢复、暂停/继续、云端补记
- [monitor.log](monitor.log)、[alerts.log](alerts.log)：采集器日志与告警记录
- [screenshots/](screenshots)：共 18 张网页截图，含最终截图 [2026-12-30_123710_final-complete.png](screenshots/2026-12-30_123710_final-complete.png)
- [CLOUD_CREDIT.md](CLOUD_CREDIT.md)：云端补记说明

## 需要保留的偏差与风险

1. **不是连续 72 h 无中断**：期间发生多次暂停、MQTT/串口断开、板端重启、电脑休眠和重启。`effective_seconds` 只累计有效时间。
2. **13:52:20 为云端补记**：该段串口采集缺失，按用户确认的例外口径以云端记录替代；原串口/daily/events 没有被改写。
3. **t4_mqtt 栈未持续满足 ≤70%**：对 7 份串口日志共 63007 条栈采样统计，使用率 79.2%–87.3%，最高峰值 5812/6656 B（余量844 B），`ovf=0`。早期优化短测曾为50.0%，但长稳复测偏差必须如实记录；建议将栈扩到 ≥8192 B 后复测。
4. **state.json 曾掉电丢失并已重建**：2026-12-26 00:25 断电重启后状态被初始化；由 `daily/2026-12-25.jsonl` 最后有效值 51758.009 s 与 `events.jsonl` 重建旧12个段。重置后 00:25:09–00:26:02 的53.469 s保守未计入；详见 `events.jsonl` 的 `state_recovered_from_logs`。
5. **日志清理**：`daily/2026-12-25.jsonl` 尾部1915字节零、`serial/2026-12-25.log` 尾部657字节零已备份到工程根 `longrun/recovery/` 后截除；25日串口日志恢复后为190900行、覆盖09:28:01–17:57:14。

## 最终快照

- 云端设备状态：`ONLINE`；影子 `event_time=20261230T041915Z`（2026-12-30 12:19:15 +08）
- `mqtt_phase=3`，`dropped=0`，`alarm=0`
- `frame=18084`，`mem_free=174856`
- `t4_mqtt` 栈余量 1380 B
- 最终网页截图：[2026-12-30_123710_final-complete.png](screenshots/2026-12-30_123710_final-complete.png)
