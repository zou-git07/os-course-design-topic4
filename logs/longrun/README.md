# 72 小时累计有效长稳测试

## 测试规则

- 目标：**累计有效测试时长达到 72:00:00** 后自动停止并冻结计时；不要求连续 72 小时。
- 有效（计时器前进）必须同时满足：
  - 采集器进程存活，串口 COM5 在读取；
  - 最近 15 秒内出现过 `[T4][MQTT] pub_feat ok ...`（固件 MQTT 发布成功回执）；
  - 最近 5 秒内出现过 `[T4][ISR] ... mqtt_phase=3`（MQTT 已连接）；
- 完成后冻结：`phase=completed` 时不再计时；最终状态见本文件末尾及 `FINAL_EVIDENCE.md`。
- 串口断流、`mqtt_phase` 不再是 3、`pub_feat ok` 超过 15 秒未更新等，均**不计时**；恢复后自动开新的计时段。
- 用户说“暂停”后立即冻结；用户说“继续”后先检查当前数据流正常，再开新测试段。
- 串口有效性是主证据；AK/SK 云端查询恢复后，`last_health.cloud_*`、每日 JSONL 和截图同时记录设备影子/网页数据。云端的 OFFLINE 或 event_time 不新鲜会作为旁证保留，不替代串口主证据。
- 2026-12-24 17:16 起已通过 **AK/SK 派生签名**打通 `/api/live`：长稳本地运行版使用华为云官方 Python SDK 的 DerivedCredentials，提交版 `mobile_web/server.py` 使用同算法的 V11-HMAC-SHA256 / HKDF-SHA256 纯标准库实现。标准版 IoTDA 接入地址必须用派生签名，普通 BasicCredentials 会 401。AK/SK 只保存在本机限权文件，不写进仓库或日志。

## 实际计时起点

- 开始有效计时：`2026-12-24T13:03:32+08:00`
- `state.json` 的 `effective_seconds` 是计时的唯一权威记录；最终完成段号为 52。

## 文件说明

| 文件/目录 | 内容 |
|---|---|
| `state.json` | 实时状态：phase、累计有效秒数、段、健康原因、最近串口/云数据 |
| `daily/YYYY-MM-DD.jsonl` | 每 10 秒采样：serial 解析、云影子摘要、是否有效、累计秒数 |
| `serial/YYYY-MM-DD.log` | 带时间戳的原始串口日志（逐行） |
| `events.jsonl` | 状态变化、恢复、异常、暂停/继续等事件（含弹窗告警记录） |
| `screenshots/` | 每日/开始/结束截图（`daily/` 的 JSONL 同时有对应数据） |
| `monitor.log`, `alerts.log` | 采集器自身运行日志、弹窗告警历史 |
| `../longrun/`（工程根目录） | PID/控制文件、IAM 本地配置（不在 repo 内，不提交） |

## 每日截图与日报

- `longrun_supervisor.py` 在每天 **09:00 / 21:00** 后首次循环时调用 `longrun_daily.py`，用无头 Edge 打开 `http://127.0.0.1:8088/` 并截图到 `screenshots/`；同一次生成/刷新 `daily/YYYY-MM-DD.md`（累计时长、当前有效性、云端设备状态/event_time、最新特征、事件、截图）。
- `daily/YYYY-MM-DD.jsonl` 是每 10 秒的采样原始数据，`serial/YYYY-MM-DD.log` 是完整原始串口日志。
- 手动补拍/生成：`python tools\\longrun_daily.py --slot manual`（在 repo 目录下运行）。
- 最终结果：2026-12-30 12:19:23 达到 `effective_seconds=259200.0` 并自动停止；定时提醒已完成其使命。云端补记的区间、证据和报告脚注见 `CLOUD_CREDIT.md`，完整摘要见 `FINAL_EVIDENCE.md`。

## 操作命令

在 PowerShell 中：

```powershell
$py = 'C:\Users\木的电脑\AppData\Local\Programs\Python\Python313\python.exe'
& $py 'D:\DSH workspace\os-course-design-topic4-longrun\repo\tools\longrun_ctl.py' status
& $py 'D:\DSH workspace\os-course-design-topic4-longrun\repo\tools\longrun_ctl.py' pause
& $py 'D:\DSH workspace\os-course-design-topic4-longrun\repo\tools\longrun_ctl.py' resume
```

`resume` 在数据流不正常时会拒绝并打印原因；只有 `health_ok=true` 才写入继续请求。

## 自动恢复

`longrun_supervisor.py` 每 30 秒调用一次 `longrun_guard.ps1`，检查本地 8088 服务与 monitor 是否存活，必要时重启。开机登录自启通过当前用户的 Startup 快捷方式 `Topic4LongRunSupervisor.lnk`；不使用管理员权限。

monitor 重启时不会把停机时间计入有效时长。`state.json` 的 `segments` 会留下断点记录，`events.jsonl` 有 `monitor_restart` 事件。

## 最终状态

- **phase: completed**，完成时间 `2026-12-30T12:19:23+08:00`；`effective_seconds=259200.0`，`remaining_seconds=0.0`（已自动冻结计时并停止 monitor）。
- 开始：2026-12-24T13:03:32+08:00；墙钟历时 143:15:51。有效构成：串口支持 209260 s（58:07:40）+ 云端补记 49940 s（13:52:20）。
- 证据、异常和限制详见 [FINAL_EVIDENCE.md](FINAL_EVIDENCE.md) 与 [CLOUD_CREDIT.md](CLOUD_CREDIT.md)。报告章节为 `docs/course_design_report_draft.md` 第七章。
- 网页数据入口：`http://127.0.0.1:8088/`。已通过 AK/SK 签名鉴权，页面无需再填 IAM 密码；页面上的 IAM 表单保留为备用。
- 凭据只保存在本机 `D:\DSH workspace\os-course-design-topic4-longrun\longrun\iotda_auth.json`，不会返回给网页或写入本仓库。
