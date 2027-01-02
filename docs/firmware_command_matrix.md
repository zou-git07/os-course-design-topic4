# 预编译固件（`ws63-liteos-app_load_only.fwpkg`）能力核对表

- 核对人：组员 D（Hyy_2007212）
- 核对日期：2026-12-31
- 核对目的：确认组内流转的**预编译固件**是否就是课题四最终优化版、是否内置了联网与故障演示所需能力，用于判断「答辩现场能否直接用这份固件演示」。
- 说明：本文档只做字符串级别的能力核对，**不记录设备密钥、热点口令等敏感信息**，也不包含固件二进制本身（`.gitignore` 已忽略 `*.fwpkg`）。

## 一、被核对文件标识

| 项目 | 值 |
|---|---|
| 文件名 | `ws63-liteos-app_load_only.fwpkg` |
| 大小 | 1,439,700 字节（资源管理器显示 1.37 MB） |
| MD5 | `761D1A8753D07C2711BC58BE1DDCF93D` |
| 包类型 | `load_only`：只含 2 个镜像 —— `root_loaderboot_sign.bin`、`ws63-liteos-app-sign.bin`（不含 bootloader 与分区表，适用于已烧过完整包的板子） |
| 烧录参数 | BurnTool，芯片 WS63（`config_all_chip_type.ini` 中 CONFIG_ID10=13），COM5，921600 |
| 烧录结果 | 2026-12-31 13:24:03~13:24:36 成功（日志原文见 `verification_D_burn_log.txt`） |

## 二、核对方法（可复现）

固件包体未加密、未压缩，字符串可直接检索。Windows PowerShell 命令：

```powershell
$p = 'ws63-liteos-app_load_only.fwpkg'
$s = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($p))
foreach ($k in @('OPT_4_FINAL_ALL_OPTIMIZED','[T4][BOOT]','VibrationMonitor','T4STAT','T4F5')) {
    Write-Output ($k + ' : ' + $s.Contains($k))
}
```

需要查看某段字符串上下文时，定位偏移后截取前后若干字节即可（本次命令关键字表位于偏移约 1,291,500 附近）。

## 三、关键能力核对结果

| 检索串 | 结果 | 结论 |
|---|---|---|
| `OPT_4_FINAL_ALL_OPTIMIZED` | 存在 | 是课题四**最终优化版**（opt-1~opt-4 全部落实后的构建） |
| `[T4][BOOT]` | 存在 | 启动阶段会打印 `stage=...` 自检日志，便于串口确认版本 |
| `VibrationMonitor` | 存在 | 设备影子服务 ID 正确，与 `mobile_web` 读取的服务名一致 |
| `t4_mqtt` | 存在 | 通信任务已编入（任务名可用于栈水位观测） |
| `BEGIN CERTIFICATE` | 存在 | 内置 PEM 格式根证书，MQTTS 8883 可做服务端校验，无需外挂证书文件 |
| `iotda-device` | 存在 | 设备侧接入域名已内置（`*.iotda-device.cn-north-4.myhuaweicloud.com`） |
| `117.78.5.125` | 存在 | 内置了固定 IP 路由（实验室网络下的 `TCP route -> %s` 处理）。**移植到其他网络时若出现「Wi-Fi 连上但 MQTT TCP 失败」，应优先怀疑该固定路由假设不成立** |
| `Magic6_Pro` | 存在 | 内置测试热点 SSID（热点口令不在此记录）。换热点需重新编译固件 |
| `T4STAT` / `T4FAULT` / `T4NORM` / `T4F1`~`T4F5` / `T4R500` / `T4R1000` / `T4R2000` / `T4WAVE` | 存在（同一张命令关键字表） | 见第四节命令清单 |

未检索到 `AT+` 前缀的完整命令串，推测 `AT+` 前缀由 AT 框架统一处理、命令体按关键字分发表匹配；实际可用性仍需串口实机验证（见第五节局限）。

## 四、命令关键字表（据固件内字符串还原）

固件内命令表原文顺序如下：

```
T4STAT  T4FAULT  T4NORM  T4F1  T4F2  T4F3  T4F4  T4F5  T4R500  T4R1000  T4R2000  T4WAVE
```

结合 `docs/fault_reproduction_log.md` 的复现步骤，对应用途与现场风险：

| 命令 | 用途 | 现场风险 | 依据 |
|---|---|---|---|
| `AT+T4STAT` | 打印运行状态（栈高水位、内存等） | 安全 | 关键字存在 |
| `AT+T4NORM` | 切回正常波形 | 安全 | 关键字存在 |
| `AT+T4WAVE` | 触发一次原始波形分片上传 | 安全 | 关键字存在 |
| `AT+T4R500` / `AT+T4R1000` / `AT+T4R2000` | 采样率切 500 / 1000 / 2000 Hz | 安全 | 关键字存在 |
| `AT+T4FAULT` | 直接切到故障波形（与 GPIO0 点按等效） | 安全 | 关键字存在 |
| `AT+T4F3` | 故障 3：单缓冲无同步（16 秒自动退出） | 较安全 | `logs/03_fault3_single_buf_race.log` |
| `AT+T4F4` | 故障 4：整帧大包发送（内存尖峰 +45.26%） | 较安全 | `logs/04_fault4_big_packet_spike.log` |
| `AT+T4F1` | 故障 1：中断内跑 DFT → 看门狗 NMI **重启** | **会重启整机** | `logs/01_fault1_isr_fft.log` |
| `AT+T4F2` | 故障 2：每帧 8KB 申请至堆耗尽 → **崩溃重启** | **会重启整机** | `logs/02_fault2_malloc_fail.log` |
| `AT+T4F5` | 故障 5：任务栈溢出 → **重启** | **会重启整机** | `logs/05_fault5_stack_overflow.log` |

## 五、局限与待确认项

1. **字符串存在 ≠ 命令一定可用**。本核对只能证明命令体被编入固件，不能替代实机测试。建议演示前在串口逐条试 `AT+T4STAT`（安全项）确认命令通路正常。
2. **AT 前缀未直接检索到**。若串口发 `AT+T4STAT` 无响应，可尝试省略前缀（`T4STAT`）或确认 SDK 的 AT 框架是否在该构建中启用。
3. **热点与固定路由已固化**。该固件绑定了特定测试热点与 `117.78.5.125` 固定路由，换实验室/换热点需重新编译，不能只改路由器名字。
4. 本文档不涉及、也不应记录设备密钥与热点口令；如需核对密钥是否内置，只需确认固件中不存在占位串 `REPLACE_WITH_DEVICE_SECRET`（本次核对结果为不存在占位串）。

## 六、结论

这份预编译固件确认为**课题四最终优化版**，且内置了物联网接入、根证书、命令关键字表等演示所需能力，**答辩现场可直接使用，无需重新编译**。

唯一需要提前准备的是：热点必须与固件内置 SSID 一致且为 2.4 GHz；若要现场演示故障 1/2/5，需预留板子重启并重新上线的时间。
