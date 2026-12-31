# ============================================================
# 课题四 Web 查询端 —— Windows 启动/守护脚本
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1
#   powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1 -Restart
#   powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1 -Port 8090
#   powershell -ExecutionPolicy Bypass -File tools\start_web_windows.ps1 -Python "C:\...\python.exe"
#
# 说明：
#   - 只做进程管理，不包含任何云端凭据；
#   - 鉴权配置由页面 POST /api/config 写入 mobile_web/iotda_credentials.json；
#   - 该文件被 .gitignore 忽略，不会提交到仓库。
# ============================================================

[CmdletBinding()]
param(
    [int]$Port = 8088,
    [switch]$Restart,
    [string]$Python = ""
)

$ErrorActionPreference = "Stop"

# ---------- 1. 定位仓库与入口文件 ----------
$repoRoot = Split-Path -Parent $PSScriptRoot
$serverPy = Join-Path $repoRoot "mobile_web\server.py"

if (-not (Test-Path $serverPy)) {
    Write-Host "[错误] 找不到入口文件：$serverPy" -ForegroundColor Red
    Write-Host "       请确认本脚本位于仓库的 tools\ 目录下。" -ForegroundColor Red
    exit 1
}

# ---------- 2. 定位 Python 解释器 ----------
# 注意：Windows 10/11 自带一个「应用执行别名」占位程序
#       %LOCALAPPDATA%\Microsoft\WindowsApps\python.exe，
#       它不会真正执行脚本（无窗口调用时静默失败），必须排除。
function Resolve-PythonInterpreter {
    param([string]$Explicit)

    $result = [pscustomobject]@{ Exe = $null; Args = @() }

    if ($Explicit) {
        if ((Test-Path $Explicit) -and ($Explicit -notlike "*WindowsApps*")) {
            $result.Exe = $Explicit
            return $result
        }
        Write-Host "[警告] -Python 指定的路径不可用或为系统占位程序：$Explicit" -ForegroundColor Yellow
    }

    # 2.1 优先使用已知的真实安装路径
    $candidates = @(
        "$env:LOCALAPPDATA\Programs\Python\Python314\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python313\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python310\python.exe",
        "$env:ProgramFiles\Python314\python.exe",
        "$env:ProgramFiles\Python312\python.exe",
        "C:\Python314\python.exe",
        "C:\Python312\python.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $result.Exe = $c; return $result }
    }

    # 2.2 其次使用 py 启动器（py.exe -3）
    $pyCmd = Get-Command py -ErrorAction SilentlyContinue
    if ($pyCmd -and ($pyCmd.Source -notlike "*WindowsApps*")) {
        $result.Exe = $pyCmd.Source
        $result.Args = @("-3")
        return $result
    }

    # 2.3 最后使用 PATH 中的 python（排除 WindowsApps 占位程序）
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd -and ($cmd.Source -notlike "*WindowsApps*")) {
        $result.Exe = $cmd.Source
        return $result
    }

    return $null
}

$pyInfo = Resolve-PythonInterpreter -Explicit $Python
if (-not $pyInfo) {
    Write-Host "[错误] 未找到可用的 python.exe。" -ForegroundColor Red
    Write-Host "       请用 -Python 指定真实解释器路径，例如：" -ForegroundColor Yellow
    Write-Host "       -Python `"C:\Users\me\AppData\Local\Programs\Python\Python314\python.exe`"" -ForegroundColor Yellow
    exit 1
}

$pyExe   = $pyInfo.Exe
$pyArgs  = ""
if ($pyInfo.Args.Count -gt 0) { $pyArgs = ($pyInfo.Args -join " ") + " " }

# ---------- 3. 探测服务是否已在运行 ----------
function Test-ServiceAlive {
    param([int]$P)
    try {
        $r = Invoke-WebRequest -Uri "http://127.0.0.1:$P/api/config" -TimeoutSec 3 -UseBasicParsing
        return ($r.StatusCode -eq 200)
    } catch {
        return $false
    }
}

# ---------- 4. 找出监听指定端口的进程 ----------
function Get-ListenerPid {
    param([int]$P)
    try {
        $conn = Get-NetTCPConnection -LocalPort $P -State Listen -ErrorAction Stop | Select-Object -First 1
        if ($conn) { return [int]$conn.OwningProcess }
    } catch {
        $line = netstat -ano | Select-String ":$P\s+.*LISTENING" | Select-Object -First 1
        if ($line) {
            $parts = ($line.ToString().Trim() -split '\s+')
            return [int]$parts[-1]
        }
    }
    return $null
}

$alive = Test-ServiceAlive -P $Port

if ($alive -and -not $Restart) {
    Write-Host "[信息] 服务已在 http://127.0.0.1:$Port 运行，无需重复启动。" -ForegroundColor Green
    Write-Host "       需要强制重启请加 -Restart 参数。" -ForegroundColor Gray
    exit 0
}

# ---------- 5. 停止旧进程 ----------
if ($Restart) {
    $oldPid = Get-ListenerPid -P $Port
    if ($oldPid) {
        Write-Host "[信息] 停止旧进程 PID=$oldPid ..." -ForegroundColor Yellow
        try {
            Stop-Process -Id $oldPid -Force -ErrorAction Stop
        } catch {
            taskkill /PID $oldPid /F 2>&1 | Out-Null
        }
        Start-Sleep -Milliseconds 800
    }
}

# ---------- 6. 端口占用检查 ----------
$busyPid = Get-ListenerPid -P $Port
if ($busyPid) {
    Write-Host "[错误] 端口 $Port 已被 PID=$busyPid 占用。" -ForegroundColor Red
    Write-Host "       换端口：-Port 8090；或先结束占用进程：taskkill /PID $busyPid /F" -ForegroundColor Yellow
    exit 1
}

# ---------- 7. 后台启动（脱离当前终端） ----------
$inner   = "[Environment]::SetEnvironmentVariable('PORT','$Port'); & '$pyExe' $pyArgs'$serverPy'"
$cmdline = "powershell -NoProfile -WindowStyle Hidden -Command `"$inner`""

Write-Host "[信息] 解释器：$pyExe $pyArgs" -ForegroundColor Cyan
Write-Host "[信息] 启动服务：$serverPy (PORT=$Port)" -ForegroundColor Cyan

$create = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmdline }

if ($create.ReturnValue -ne 0) {
    Write-Host "[错误] 进程创建失败，ReturnValue=$($create.ReturnValue)" -ForegroundColor Red
    exit 1
}

# ---------- 8. 等待就绪 ----------
$ok = $false
for ($i = 1; $i -le 20; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-ServiceAlive -P $Port) { $ok = $true; break }
}

if ($ok) {
    Write-Host "[成功] 服务已就绪：http://127.0.0.1:$Port" -ForegroundColor Green
    $svcPid = Get-ListenerPid -P $Port
    if ($svcPid) {
        Write-Host "       监听进程 PID=$svcPid" -ForegroundColor Gray
        Write-Host "       停止服务：taskkill /PID $svcPid /F" -ForegroundColor Gray
    }
    Write-Host "       查看状态：Invoke-RestMethod http://127.0.0.1:$Port/api/live" -ForegroundColor Gray
    exit 0
} else {
    Write-Host "[失败] 进程已创建（PID=$($create.ProcessId)）但 10 秒内未响应。" -ForegroundColor Red
    Write-Host "       请手动前台运行排查：$pyExe $pyArgs`"$serverPy`"" -ForegroundColor Yellow
    exit 1
}
