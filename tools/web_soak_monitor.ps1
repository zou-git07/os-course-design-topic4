# ============================================================
# 课题四 Web 查询端 —— 长时间在线观测（长稳留证）
#
# 用途：周期性调用本地 /api/live，记录服务存活、设备在线状态、帧号连续性、
#       告警事件、波形分片重组统计与接口往返时延，用于补充"网页端长时间观测"证据。
#
# 特点：
#   - 只访问 127.0.0.1 本地服务，不接触任何云端凭据；
#   - 默认 5 秒一次，避免频繁请求触发 IoTDA 限流（切勿同时开着 300ms 轮询的网页）；
#   - 每轮写一行 CSV，退出时自动生成 summary.md / summary.json；
#   - 支持中途停止：在输出目录下建一个名为 STOP 的空文件即可。
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\web_soak_monitor.ps1
#   powershell -ExecutionPolicy Bypass -File tools\web_soak_monitor.ps1 -DurationMinutes 30 -IntervalSeconds 5
# ============================================================

[CmdletBinding()]
param(
    [int]$Port = 8088,
    [int]$DurationMinutes = 240,
    [int]$IntervalSeconds = 5,
    [string]$OutDir = "",
    [string]$RestartServerPath = "",
    [string]$RestartPython = "",
    [int]$MaxRestarts = 5
)

$ErrorActionPreference = "Continue"

# ---------- 输出目录 ----------
if (-not $OutDir) {
    $stamp  = Get-Date -Format "yyyyMMdd-HHmmss"
    $OutDir = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) "logs\websoak") $stamp
}
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$csvPath  = Join-Path $OutDir "soak_samples.csv"
$jsonPath = Join-Path $OutDir "summary.json"
$mdPath   = Join-Path $OutDir "summary.md"
$stopFlag = Join-Path $OutDir "STOP"

$header = "timestamp,elapsed_s,ok,http_status,device_status,frame,rms,dom_freq,hf,alarm,seen_frames,complete_frames,crc_errors,rtt_ms,note"
Set-Content -Path $csvPath -Value $header -Encoding UTF8

Write-Host "[开始] 端口=$Port 时长=${DurationMinutes}分钟 间隔=${IntervalSeconds}秒" -ForegroundColor Cyan
Write-Host "       输出目录：$OutDir" -ForegroundColor Gray

# ---------- 统计变量 ----------
$startTime      = Get-Date
$endTime        = $startTime.AddMinutes($DurationMinutes)
$total          = 0
$okCount        = 0
$failCount      = 0
$rtts           = New-Object System.Collections.ArrayList
$outages        = New-Object System.Collections.ArrayList
$alarmEpisodes  = New-Object System.Collections.ArrayList
$frameResets    = 0
$restarts       = 0

$lastFrame      = $null
$lastAlarm      = $null
$failStreak     = 0
$outageStart    = $null
$alarmStart     = $null
$frameMin       = $null
$frameMax       = $null
$firstFrame     = $null
$lastFrameSeen  = $null

function Invoke-LiveProbe {
    param([int]$P)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$P/api/live" -TimeoutSec 15 -UseBasicParsing
        $sw.Stop()
        $obj = $resp.Content | ConvertFrom-Json
        return [pscustomobject]@{
            Ok = $true; HttpStatus = [int]$resp.StatusCode; Rtt = [int]$sw.ElapsedMilliseconds; Data = $obj; Err = ""
        }
    } catch {
        $sw.Stop()
        return [pscustomobject]@{
            Ok = $false; HttpStatus = 0; Rtt = [int]$sw.ElapsedMilliseconds; Data = $null; Err = $_.Exception.Message
        }
    }
}

function Try-RestartServer {
    if (-not $RestartServerPath) { return $false }
    if ($restarts -ge $MaxRestarts) { return $false }
    if (-not (Test-Path $RestartServerPath)) { return $false }

    $py = $RestartPython
    if (-not $py -or -not (Test-Path $py)) {
        $py = "$env:LOCALAPPDATA\Programs\Python\Python314\python.exe"
        if (-not (Test-Path $py)) { return $false }
    }

    $cmd = "`"$py`" `"$RestartServerPath`""
    try {
        $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd }
        if ($r.ReturnValue -eq 0) { $script:restarts++; return $true }
    } catch { }
    return $false
}

# ---------- 主循环 ----------
while ((Get-Date) -lt $endTime) {

    if (Test-Path $stopFlag) {
        Write-Host "[信息] 检测到 STOP 标记，提前结束。" -ForegroundColor Yellow
        break
    }

    $now     = Get-Date
    $elapsed = [int]($now - $startTime).TotalSeconds
    $probe   = Invoke-LiveProbe -P $Port
    $note    = ""

    if ($probe.Ok) {
        $total++
        $okCount++
        $failStreak = 0
        [void]$rtts.Add($probe.Rtt)

        $d = $probe.Data
        $p = $d.properties
        $cs = $d.chunk_stats
        $status = ""
        if ($d.device_api) { $status = [string]$d.device_api.status }

        $frame = $null
        if ($p -and $null -ne $p.wave_frame_id) { $frame = [int64]$p.wave_frame_id }
        $alarm = $null
        if ($p -and $null -ne $p.alarm) { $alarm = [int]$p.alarm }

        # 帧号统计与回退检测（设备重启会导致帧号归零）
        if ($null -ne $frame) {
            if ($null -eq $firstFrame) { $firstFrame = $frame }
            if ($null -eq $frameMin -or $frame -lt $frameMin) { $frameMin = $frame }
            if ($null -eq $frameMax -or $frame -gt $frameMax) { $frameMax = $frame }
            if ($null -ne $lastFrame -and $frame -lt ($lastFrame - 10)) {
                $frameResets++
                $note = "frame_reset(from=$lastFrame,to=$frame)"
            }
            $lastFrame = $frame
            $lastFrameSeen = $frame
        }

        # 告警事件（边沿记录）
        if ($null -ne $alarm) {
            if ($null -eq $lastAlarm) {
                $lastAlarm = $alarm
            } elseif ($alarm -ne $lastAlarm) {
                if ($alarm -eq 1) {
                    $alarmStart = $now
                    $note = "alarm_on"
                } else {
                    $dur = 0
                    if ($alarmStart) { $dur = [int]($now - $alarmStart).TotalSeconds }
                    [void]$alarmEpisodes.Add([pscustomobject]@{ Start = $alarmStart; End = $now; Seconds = $dur })
                    $alarmStart = $null
                    $note = "alarm_off(dur=${dur}s)"
                }
                $lastAlarm = $alarm
            }
        }

        $rms = ""; $freq = ""; $hf = ""
        $seen = ""; $done = ""; $crc = ""
        if ($p) {
            if ($null -ne $p.rms)         { $rms  = [string]$p.rms }
            if ($null -ne $p.dom_freq)    { $freq = [string]$p.dom_freq }
            if ($null -ne $p.hf_energy)   { $hf   = [string]$p.hf_energy }
        }
        if ($cs) {
            if ($null -ne $cs.seen_frames)     { $seen = [string]$cs.seen_frames }
            if ($null -ne $cs.complete_frames) { $done = [string]$cs.complete_frames }
            if ($null -ne $cs.crc_errors)      { $crc  = [string]$cs.crc_errors }
        }

        $row = "{0},{1},1,{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},{13}" -f `
            ($now.ToString("yyyy-MM-dd HH:mm:ss")), $elapsed, $probe.HttpStatus, $status,
            $frame, $rms, $freq, $hf, $alarm, $seen, $done, $crc, $probe.Rtt, $note
        Add-Content -Path $csvPath -Value $row -Encoding UTF8

    } else {
        # 探测失败：连续 3 次记为一次中断
        $total++
        $failCount++
        $failStreak++

        if ($failStreak -eq 3) {
            $outageStart = $now
            $note = "outage_start"
            Write-Host ("[告警] 服务不可达：" + $probe.Err) -ForegroundColor Red
        }

        if ($failStreak -ge 5 -and $RestartServerPath -and ($failStreak % 5 -eq 0)) {
            $ok = Try-RestartServer
            $note = "restart_attempt(" + $(if ($ok) { "ok" } else { "failed" }) + ")"
        }

        $row = "{0},{1},0,0,,{2},,,,,,,,{3},{4}" -f `
            ($now.ToString("yyyy-MM-dd HH:mm:ss")), $elapsed, "", $probe.Rtt, $note
        Add-Content -Path $csvPath -Value $row -Encoding UTF8
    }

    # 恢复：上一次中断结束
    if ($probe.Ok -and $outageStart) {
        $dur = [int]($now - $outageStart).TotalSeconds
        [void]$outages.Add([pscustomobject]@{ Start = $outageStart; End = $now; Seconds = $dur })
        Write-Host ("[恢复] 中断持续 ${dur} 秒") -ForegroundColor Green
        $outageStart = $null
    }

    Start-Sleep -Seconds $IntervalSeconds
}

# ---------- 收尾：未闭合的中断/告警 ----------
$stopTime = Get-Date
if ($outageStart) {
    [void]$outages.Add([pscustomobject]@{ Start = $outageStart; End = $stopTime; Seconds = [int]($stopTime - $outageStart).TotalSeconds })
}
if ($alarmStart) {
    [void]$alarmEpisodes.Add([pscustomobject]@{ Start = $alarmStart; End = $stopTime; Seconds = [int]($stopTime - $alarmStart).TotalSeconds })
}

# ---------- 汇总 ----------
$avgRtt = 0; $maxRtt = 0; $p95Rtt = 0
if ($rtts.Count -gt 0) {
    $sorted = $rtts | Sort-Object
    $avgRtt = [int](($rtts | Measure-Object -Average).Average)
    $maxRtt = [int]($sorted[-1])
    $idx = [int][Math]::Floor($sorted.Count * 0.95)
    if ($idx -ge $sorted.Count) { $idx = $sorted.Count - 1 }
    $p95Rtt = [int]$sorted[$idx]
}

$durationMin = [Math]::Round(($stopTime - $startTime).TotalMinutes, 2)
$successRate = 0
if ($total -gt 0) { $successRate = [Math]::Round(($okCount / $total) * 100, 2) }
$totalOutageSec = 0
foreach ($o in $outages) { $totalOutageSec += $o.Seconds }
$uptimePct = 0
$totalSec = ($stopTime - $startTime).TotalSeconds
if ($totalSec -gt 0) { $uptimePct = [Math]::Round((1 - ($totalOutageSec / $totalSec)) * 100, 2) }

$summary = [pscustomobject]@{
    StartTime        = $startTime.ToString("yyyy-MM-dd HH:mm:ss")
    EndTime          = $stopTime.ToString("yyyy-MM-dd HH:mm:ss")
    DurationMinutes  = $durationMin
    IntervalSeconds  = $IntervalSeconds
    TotalSamples     = $total
    SuccessSamples   = $okCount
    FailedSamples    = $failCount
    SuccessRatePct   = $successRate
    OutageCount      = $outages.Count
    OutageTotalSec   = $totalOutageSec
    UptimePct        = $uptimePct
    RestartAttempts  = $restarts
    AlarmEpisodes    = $alarmEpisodes.Count
    FrameResets      = $frameResets
    FirstFrame       = $firstFrame
    LastFrame        = $lastFrameSeen
    FrameMin         = $frameMin
    FrameMax         = $frameMax
    AvgRttMs         = $avgRtt
    P95RttMs         = $p95Rtt
    MaxRttMs         = $maxRtt
}
$summary | ConvertTo-Json -Depth 4 | Set-Content -Path $jsonPath -Encoding UTF8

$outageLines = "- 无"
if ($outages.Count -gt 0) {
    $outageLines = ($outages | ForEach-Object {
        "- " + $_.Start.ToString("HH:mm:ss") + " ~ " + $_.End.ToString("HH:mm:ss") + "（" + $_.Seconds + " 秒）"
    }) -join "`n"
}
$alarmLines = "- 无"
if ($alarmEpisodes.Count -gt 0) {
    $alarmLines = ($alarmEpisodes | ForEach-Object {
        "- " + $_.Start.ToString("HH:mm:ss") + " ~ " + $_.End.ToString("HH:mm:ss") + "（" + $_.Seconds + " 秒）"
    }) -join "`n"
}

$md = @"
# Web 查询端在线观测汇总

- 观测开始：$($summary.StartTime)
- 观测结束：$($summary.EndTime)
- 观测时长：$durationMin 分钟（采样间隔 $IntervalSeconds 秒）
- 采样总数：$total（成功 $okCount，失败 $failCount）

## 一、可用性

| 指标 | 数值 |
|---|---|
| 请求成功率 | $successRate % |
| 本地服务可用率 | $uptimePct % |
| 中断次数 | $($outages.Count) |
| 中断累计时长 | $totalOutageSec 秒 |
| 自动拉起尝试次数 | $restarts |

## 二、接口时延（本地 /api/live，含云端往返）

| 指标 | 数值 |
|---|---|
| 平均 | $avgRtt ms |
| P95 | $p95Rtt ms |
| 最大 | $maxRtt ms |

## 三、设备与数据连续性

| 指标 | 数值 |
|---|---|
| 首帧号 | $firstFrame |
| 末帧号 | $lastFrameSeen |
| 帧号范围 | $frameMin ~ $frameMax |
| 帧号回退（疑似重启）次数 | $frameResets |
| 告警事件次数 | $($alarmEpisodes.Count) |

## 四、中断明细

$outageLines

## 五、告警明细

$alarmLines

## 六、原始数据

- `soak_samples.csv`：逐次采样原始记录
- `summary.json`：机器可读汇总
"@
Set-Content -Path $mdPath -Value $md -Encoding UTF8

Write-Host "[完成] 观测结束，耗时 $durationMin 分钟" -ForegroundColor Green
Write-Host "       成功率 $successRate %，可用率 $uptimePct %，中断 $($outages.Count) 次" -ForegroundColor Green
Write-Host "       汇总：$mdPath" -ForegroundColor Gray
