> 本文件说明如何在 **Windows 物理机**上部署与运行 `mobile_web/` 查询端。仓库内既有的复测记录（`docs/verification_B.md`）基于 Ubuntu 虚拟机，本文档补充 Windows 路线，两条路线互不影响。

# 一、适用范围与前置条件

| 项目 | 要求 | 本次实测 |
|---|---|---|
| 操作系统 | Windows 10 / 11（无需 WSL、无需 Docker） | Windows 物理机 |
| Python | 3.8 及以上 | 3.14.5 |
| 第三方依赖 | **无**，`server.py` 只用标准库，不需要 `pip install` | 未安装任何包 |
| 磁盘 | 仓库本身即可，无额外数据文件 | — |
| 网络 | 能访问华为云 IoTDA 应用侧域名（HTTPS 443） | 校园网直连可用 |

`server.py` 内部用 `Path(__file__).parent` 定位静态资源与配置文件（第 27~29 行），因此**启动时的当前目录不影响运行**，可以从任意目录用绝对路径启动。

# 二、首次部署

## 1. 获取代码

```powershell
git clone https://github.com/zou-git07/os-course-design-topic4.git
cd os-course-design-topic4
```

如果拿到的是压缩包，解压后进入 `os-course-design-topic4-main` 目录即可。

## 2. 启动服务

```powershell
python mobile_web\server.py
```

如果 `python` 不在 PATH，用绝对路径：

```powershell
& "C:\Users\<用户名>\AppData\Local\Programs\Python\Python314\python.exe" mobile_web\server.py
```

启动成功时终端会打印监听地址与当前鉴权方式，例如：

```
  Saved AuthMode : AK/SK (iotda_credentials.json)
```

默认监听 `0.0.0.0:8088`。端口可通过环境变量修改：

```powershell
$env:PORT = "8090"; python mobile_web\server.py
```

## 3. 浏览器访问

打开 `http://127.0.0.1:8088`。

> 只用本机访问时**不需要**添加防火墙规则：`127.0.0.1` 走本地回环，不经过防火墙。若要让同一局域网内的手机访问，才需要放行 `8088` 入站，属于可选项。

## 4. 配置鉴权

首次打开页面时 `GET /api/config` 返回 `has_auth:false`，在页面底部填写 **AK/SK**、`project_id`、`device_id`、`endpoint` 后提交（前端 `POST /api/config`）。服务端会把配置写入：

```
mobile_web/iotda_credentials.json
```

- 该文件已被 `.gitignore` 忽略（见仓库根目录 `.gitignore` 第 5 行 `iotda_credentials.json`），**不会进入 Git**；
- 服务端在类 Unix 上会尝试 `chmod 600`；Windows 下不生效，建议把仓库放在个人目录而非共享目录；
- 配置成功后 `GET /api/config` 返回 `has_auth:true`、`auth_mode:"AK/SK"`，之后启动免重复填写。

**鉴权方式选择建议**：优先用 AK/SK（V11-HMAC-SHA256 派生签名）。本项目账号用「IAM 账号密码」方式实测返回 `HTTP 401 The username or password is wrong.`，因此页面底部的账号密码输入框在演示时不要动，否则可能覆盖掉可用的 AK/SK 配置。

## 5. 验收自检

服务起来后，用一条命令确认云端链路真的通了：

```powershell
(Invoke-RestMethod -Uri 'http://127.0.0.1:8088/api/live' -TimeoutSec 20) |
  Select-Object ok, @{n='status';e={$_.device_api.status}}, @{n='frame';e={$_.properties.wave_frame_id}}
```

正常输出形如：

```
ok status frame
-- ------ -----
True ONLINE 4854
```

- `ok=True` 且 `status=ONLINE`：端到端链路正常；
- `ok=True` 但 `status=OFFLINE`：云端可访问，但开发板没上线（检查供电、Wi-Fi、串口日志）；
- 抛异常「无法连接到远程服务器」：本地服务进程已退出，按第四节重启。

# 三、后台常驻（关闭终端后继续运行）

演示时常用：让服务脱离终端运行，关掉 PowerShell 窗口也不影响。

```powershell
$cmd = "$((Get-Command python).Source) $((Resolve-Path 'mobile_web\server.py').Path)"
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{CommandLine=$cmd}
```

返回 `ReturnValue=0` 且给出 `ProcessId` 即成功，例如 `ReturnValue=0 PID=9624`。

> 这种方式启动的进程不依附于当前终端，属于"无窗口后台进程"。要停止它，见下一节。

# 四、查看状态、停止与重启

```powershell
# 查看谁在监听 8088
netstat -ano | Select-String ":8088"

# 停止（把 <PID> 换成上一步查到的进程号）
taskkill /PID <PID> /F

# 重启：先停后起
python mobile_web\server.py
```

Windows 没有 `nohup`，也不需要；上面的 `Win32_Process.Create` 就是等价手段。

# 五、守护脚本

仓库提供 `tools/start_web_windows.ps1`，封装了「探测存活 → 占用检查 → 后台启动 → 等待就绪」四步：

```powershell
# 启动（若已在运行则什么都不做）
powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1

# 强制重启
powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1 -Restart

# 指定端口
powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1 -Port 8090
```

脚本不含任何凭据，只做进程管理。

# 六、已知限制（实测发现，非本机特例）

1. **进程无自恢复**。`server.py` 是普通常驻进程，验收期间出现过一次进程自行退出（端口不再监听），需手动重启。建议演示前先跑第二节第 5 步的自检命令；长时间挂机时用守护脚本周期性拉起。
2. **不要放系统临时目录运行**。若把 `mobile_web/` 解压到 `%TEMP%` 下运行，系统清理临时文件会连带删除 `iotda_credentials.json`，导致下次要重新填鉴权。请固定在仓库目录内。
3. **`/api/live` 是同步请求**。每次调用都会实时向 IoTDA 查询一次设备影子，页面轮询越快、云端请求越多。多开浏览器标签会成倍放大请求量。
4. **端口冲突**。若 `8088` 已被其他程序占用，启动会抛 `OSError: [WinError 10048]`，用 `netstat -ano | Select-String ":8088"` 找到占用者，或换端口。

# 七、常见问题对照表

| 现象 | 原因 | 处理 |
|---|---|---|
| 页面打不开，浏览器报「拒绝连接」 | 服务未启动或已退出 | 跑自检命令；确认 `netstat` 里 8088 有监听 |
| 页面能开，但徽标显示 401 / `IOTDA.000002 Authentication failed` | AK/SK 抄错（SK 第 3 位是小写字母 `l`，AK 第 6 位是数字 `5`，截图抄写极易看错） | 重新 `POST /api/config` 校正；这是录入错误，不是权限问题 |
| 页面能开，但数据不刷新 | 设备离线 | 查串口是否有 `[T4][MQTT] connect success`；查热点是否 2.4GHz |
| 只显示旧数据、帧号不动 | 设备离线时页面展示的是影子最后一次上报值 | 这是 `mobile_web` 的既有行为，不代表数据实时 |
| 波形区域显示「已重组 0 帧」 | 轮询有效周期大于分片间隔，导致分片被跳过 | 详见 `docs/issue_D_chunk_reassembly.md`，与该文档的 A/B 对照实验一致 |
| 服务隔一段时间自己没了 | 进程无自恢复（见第六节第 1 条） | 用守护脚本重启，或演示前重新自检 |

# 八、与其他文档的关系

- 模块设计原理与答辩问答：`docs/member_D_web_module_notes.md`
- 本机 Windows 端到端验收实测记录：`docs/member_D_web_verification.md`
- 波形分片重组缺陷定位：`docs/issue_D_chunk_reassembly.md`
- Ubuntu 虚拟机路线复测记录：`docs/verification_B.md`
