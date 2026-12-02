@echo off
setlocal
title Kich hoat Quyen Ket Noi May In Windows - POS Ban Nuoc

echo ==============================================================
echo   KICH HOAT QUYEN KET NOI MAY IN (WINDOWS - KHONG CAN PYTHON)
echo ==============================================================
echo.

powershell -NoProfile -Command "try { $c = New-Object System.Net.Sockets.TcpClient; $ar = $c.BeginConnect('127.0.0.1', 8090, $null, $null); if ($ar.AsyncWaitHandle.WaitOne(500)) { $c.EndConnect($ar); $c.Close(); exit 0 }; $c.Close(); exit 1 } catch { exit 1 }"
if %errorlevel%==0 (
  echo [OK] Dich vu ket noi may in dang chay san tren cong 8090!
  echo Hay quay lai trinh duyet va bam "Kiem tra & Luu ket noi Wi-Fi :9100".
  ping -n 3 127.0.0.1 >nul
  exit /b 0
)

set "HELPER_DIR=%APPDATA%\DrinkPOS"
set "PS1_PATH=%HELPER_DIR%\pos_local_helper.ps1"
set "VBS_PATH=%HELPER_DIR%\start_pos_helper.vbs"
set "STARTUP_VBS=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DrinkPOS_LocalHelper.vbs"

if not exist "%HELPER_DIR%" mkdir "%HELPER_DIR%"

set "__BAT_SELF=%~f0"
set "__PS1_OUT=%PS1_PATH%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$sep = 'REM ' + '___POWERSHELL_BELOW___'; $raw = [System.IO.File]::ReadAllText($env:__BAT_SELF); $idx = $raw.IndexOf($sep); if ($idx -lt 0) { exit 1 }; $code = $raw.Substring($idx + $sep.Length).TrimStart(); [System.IO.File]::WriteAllText($env:__PS1_OUT, $code, [System.Text.Encoding]::ASCII)"
if not %errorlevel%==0 (
  echo [LOI] Khong tao duoc bo kich hoat may in.
  pause
  exit /b 1
)

> "%VBS_PATH%" (
  echo Set sh = CreateObject("WScript.Shell"^)
  echo sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ ^& "%PS1_PATH%" ^& """", 0, False
)

copy /Y "%VBS_PATH%" "%STARTUP_VBS%" >nul
wscript.exe "%VBS_PATH%"
ping -n 3 127.0.0.1 >nul

echo.
echo [THANH CONG] Da kich hoat dich vu ket noi may in cho Windows va tu bat cung may!
echo Hay quay lai trinh duyet (hoac Tab an danh):
echo 1. Neu Chrome hoi "Cho phep truy cap mang cuc bo", bam CHO PHEP (Allow).
echo 2. Bam "Kiem tra & Luu ket noi Wi-Fi :9100".
echo.
pause
exit /b 0

REM ___POWERSHELL_BELOW___
$ErrorActionPreference = 'SilentlyContinue'
$port = 8090
$listeners = @()
$l4 = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $port)
$l4.Start()
$listeners += $l4
try {
  $l6 = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::IPv6Loopback, $port)
  $l6.Start()
  $listeners += $l6
} catch {}

function Get-LocalIpv4List {
  $list = @()
  try {
    $ifaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
    foreach ($nic in $ifaces) {
      if ($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback') { continue }
      foreach ($ua in $nic.GetIPProperties().UnicastAddresses) {
        if ($ua.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
          $ipStr = $ua.Address.ToString()
          if ($ipStr -and -not $ipStr.StartsWith('169.254.')) { $list += $ipStr }
        }
      }
    }
  } catch {}
  return @($list)
}

function Test-TcpPort([string]$ip, [int]$p, [int]$ms) {
  $c = New-Object System.Net.Sockets.TcpClient
  try {
    $ar = $c.BeginConnect($ip, $p, $null, $null)
    if ($ar.AsyncWaitHandle.WaitOne($ms)) {
      $c.EndConnect($ar)
      return @{ ok = $true; err = '' }
    }
    return @{ ok = $false; err = 'Timeout' }
  } catch {
    return @{ ok = $false; err = $_.Exception.Message }
  } finally {
    try { $c.Close() } catch {}
  }
}

function Send-RawTcp([string]$ip, [int]$p, [byte[]]$bytes) {
  $c = New-Object System.Net.Sockets.TcpClient
  $c.SendTimeout = 4000
  $c.ReceiveTimeout = 4000
  try {
    $ar = $c.BeginConnect($ip, $p, $null, $null)
    if (-not $ar.AsyncWaitHandle.WaitOne(2500)) { throw "Khong ket noi duoc toi ${ip}:${p}" }
    $c.EndConnect($ar)
    $ns = $c.GetStream()
    $ns.Write($bytes, 0, $bytes.Length)
    $ns.Flush()
    return $bytes.Length
  } finally {
    try { $c.Close() } catch {}
  }
}

function Send-HttpResponse($stream, [int]$code, [string]$statusText, [string]$origin, [string]$jsonBody) {
  $allowOrigin = if ($origin) { $origin } else { '*' }
  $bodyBytes = if ($jsonBody) { [System.Text.Encoding]::UTF8.GetBytes($jsonBody) } else { [byte[]]@() }
  $hdr = "HTTP/1.1 $code $statusText`r`n" +
    "Access-Control-Allow-Origin: $allowOrigin`r`n" +
    "Vary: Origin`r`n" +
    "Access-Control-Allow-Methods: GET, POST, OPTIONS`r`n" +
    "Access-Control-Allow-Headers: Content-Type, Accept, Origin, X-Requested-With, Access-Control-Request-Private-Network`r`n" +
    "Access-Control-Allow-Private-Network: true`r`n" +
    "Access-Control-Max-Age: 86400`r`n" +
    "Cache-Control: no-store`r`n" +
    "Connection: close`r`n"
  if ($bodyBytes.Length -gt 0) {
    $hdr += "Content-Type: application/json; charset=utf-8`r`nContent-Length: $($bodyBytes.Length)`r`n`r`n"
  } else {
    $hdr += "Content-Length: 0`r`n`r`n"
  }
  $hdrBytes = [System.Text.Encoding]::ASCII.GetBytes($hdr)
  $stream.Write($hdrBytes, 0, $hdrBytes.Length)
  if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
  $stream.Flush()
}

while ($true) {
  $client = $null
  $stream = $null
  try {
    $readSockets = New-Object System.Collections.ArrayList
    foreach ($ls in $listeners) { [void]$readSockets.Add($ls.Server) }
    [System.Net.Sockets.Socket]::Select($readSockets, $null, $null, 1000000)
    if ($readSockets.Count -eq 0) { continue }
    $activeLs = $null
    foreach ($ls in $listeners) { if ($ls.Server -eq $readSockets[0]) { $activeLs = $ls; break } }
    if (-not $activeLs) { continue }
    $client = $activeLs.AcceptTcpClient()
    $client.ReceiveTimeout = 5000
    $stream = $client.GetStream()
    $ms = New-Object System.IO.MemoryStream
    $buf = New-Object byte[] 8192
    $headerEnd = -1
    while ($headerEnd -lt 0) {
      $read = $stream.Read($buf, 0, $buf.Length)
      if ($read -le 0) { break }
      $ms.Write($buf, 0, $read)
      $all = $ms.ToArray()
      for ($i = 0; $i -le $all.Length - 4; $i++) {
        if ($all[$i] -eq 13 -and $all[$i+1] -eq 10 -and $all[$i+2] -eq 13 -and $all[$i+3] -eq 10) {
          $headerEnd = $i + 4
          break
        }
      }
    }
    if ($headerEnd -lt 0) { continue }
    $rawData = $ms.ToArray()
    $hdrText = [System.Text.Encoding]::ASCII.GetString($rawData, 0, $headerEnd)
    $lines = $hdrText -split "`r`n"
    $reqParts = $lines[0] -split ' '
    $method = if ($reqParts.Length -ge 1) { $reqParts[0].ToUpper() } else { 'GET' }
    $targetUrl = if ($reqParts.Length -ge 2) { $reqParts[1] } else { '/' }
    $origin = ''
    $contentLen = 0
    foreach ($ln in $lines[1..($lines.Length - 1)]) {
      $colon = $ln.IndexOf(':')
      if ($colon -gt 0) {
        $k = $ln.Substring(0, $colon).Trim().ToLower()
        $v = $ln.Substring($colon + 1).Trim()
        if ($k -eq 'origin') { $origin = $v }
        elseif ($k -eq 'content-length') { [int]::TryParse($v, [ref]$contentLen) | Out-Null }
      }
    }
    while (($ms.Length - $headerEnd) -lt $contentLen) {
      $read = $stream.Read($buf, 0, $buf.Length)
      if ($read -le 0) { break }
      $ms.Write($buf, 0, $read)
    }
    $allBytes = $ms.ToArray()
    $bodyStr = if ($contentLen -gt 0 -and $allBytes.Length -ge ($headerEnd + $contentLen)) {
      [System.Text.Encoding]::UTF8.GetString($allBytes, $headerEnd, $contentLen)
    } else { '{}' }

    if ($method -eq 'OPTIONS') {
      Send-HttpResponse $stream 204 'No Content' $origin ''
      continue
    }

    $qIdx = $targetUrl.IndexOf('?')
    $path = if ($qIdx -ge 0) { $targetUrl.Substring(0, $qIdx) } else { $targetUrl }
    $query = if ($qIdx -ge 0) { $targetUrl.Substring($qIdx + 1) } else { '' }
    $qParams = @{}
    foreach ($pair in ($query -split '&')) {
      if (-not $pair) { continue }
      $eq = $pair.IndexOf('=')
      if ($eq -ge 0) {
        $kName = [System.Uri]::UnescapeDataString($pair.Substring(0, $eq))
        $kVal = [System.Uri]::UnescapeDataString($pair.Substring($eq + 1))
        $qParams[$kName] = $kVal
      }
    }

    $localIps = @(Get-LocalIpv4List)
    if ($method -eq 'GET' -and $path -eq '/api/printer/status') {
      $lanIp = if ($qParams['lanIp']) { $qParams['lanIp'].Trim() } else { '192.168.1.111' }
      $lanPort = if ($qParams['lanPort']) { [int]$qParams['lanPort'] } else { 9100 }
      $tRes = Test-TcpPort $lanIp $lanPort 1200
      $resp = @{
        ok = $true
        connected = $tRes.ok
        usbConnected = $false
        tcpConnected = $tRes.ok
        tcpError = $tRes.err
        connectionMode = 'LAN_DIRECT'
        printerModel = 'ANTECH AP3120USE'
        localLanIps = $localIps
        helperMode = 'windows_ps_bat'
      } | ConvertTo-Json -Depth 5 -Compress
      Send-HttpResponse $stream 200 'OK' $origin $resp
    } elseif ($method -eq 'GET' -and $path -eq '/api/printer/scan') {
      $scanPort = if ($qParams['port']) { [int]$qParams['port'] } else { 9100 }
      $hits = @()
      $baseIp = if ($localIps.Count -gt 0) { $localIps[0] } else { '192.168.1.1' }
      $parts = $baseIp.Split('.')
      if ($parts.Length -eq 4) {
        $prefix = "$($parts[0]).$($parts[1]).$($parts[2])"
        $tasks = @()
        for ($h = 1; $h -le 254; $h++) {
          $ip = "$prefix.$h"
          $c = New-Object System.Net.Sockets.TcpClient
          $tasks += @{ ip = $ip; client = $c; ar = $c.BeginConnect($ip, $scanPort, $null, $null) }
        }
        Start-Sleep -Milliseconds 420
        foreach ($t in $tasks) {
          try {
            if ($t.ar.IsCompleted -and $t.client.Connected) {
              $t.client.EndConnect($t.ar)
              $hits += @{ ip = $t.ip; port = $scanPort }
            }
          } catch {} finally {
            try { $t.client.Close() } catch {}
          }
        }
      }
      $resp = @{ ok = $true; port = $scanPort; printers = $hits; localLanIps = $localIps } | ConvertTo-Json -Depth 5 -Compress
      Send-HttpResponse $stream 200 'OK' $origin $resp
    } elseif ($method -eq 'POST' -and ($path -eq '/api/printer/print' -or $path -eq '/api/printer/feed' -or $path -eq '/api/printer/raw')) {
      $payload = $bodyStr | ConvertFrom-Json
      $lanIp = if ($payload.lanIp) { [string]$payload.lanIp } else { '192.168.1.111' }
      $lanPort = if ($payload.lanPort) { [int]$payload.lanPort } else { 9100 }
      $rawB64 = if ($payload.rawBase64) { [string]$payload.rawBase64 } else { '' }
      if (-not $rawB64) {
        Send-HttpResponse $stream 400 'Bad Request' $origin '{"ok":false,"error":"Thieu rawBase64 de in"}'
      } else {
        $bytes = [System.Convert]::FromBase64String($rawB64)
        $written = Send-RawTcp $lanIp $lanPort $bytes
        $cnt = if ($payload.orders) { @($payload.orders).Count } else { 1 }
        $resp = @{
          ok = $true
          ticketsPrinted = $cnt
          bytesWritten = $written
          paperSize = ($payload.paperSize -as [string])
          command = ($payload.command -as [string])
          leftOffsetMm = 22
          gapMm = 2
        } | ConvertTo-Json -Depth 5 -Compress
        Send-HttpResponse $stream 200 'OK' $origin $resp
      }
    } else {
      Send-HttpResponse $stream 404 'Not Found' $origin '{"ok":false,"error":"Not found"}'
    }
  } catch {
    try {
      if ($stream) {
        $errJson = @{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json -Depth 5 -Compress
        Send-HttpResponse $stream 500 'Error' '' $errJson
      }
    } catch {}
  } finally {
    if ($client) { try { $client.Close() } catch {} }
  }
}
