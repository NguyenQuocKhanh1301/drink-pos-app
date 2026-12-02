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
  timeout /t 3 >nul
  exit /b 0
)

set "HELPER_DIR=%APPDATA%\DrinkPOS"
set "PS1_PATH=%HELPER_DIR%\pos_local_helper.ps1"
set "VBS_PATH=%HELPER_DIR%\start_pos_helper.vbs"
set "STARTUP_VBS=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DrinkPOS_LocalHelper.vbs"

if not exist "%HELPER_DIR%" mkdir "%HELPER_DIR%"

> "%PS1_PATH%" (
  echo $ErrorActionPreference = 'SilentlyContinue'
  echo $port = 8090
  echo try {
  echo   $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::IPv6Any, $port^)
  echo   $listener.Server.DualMode = $true
  echo   $listener.Start(^)
  echo } catch {
  echo   $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $port^)
  echo   $listener.Start(^)
  echo }
  echo.
  echo function Get-LocalIpv4List {
  echo   $list = @(^)
  echo   try {
  echo     $ifaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces(^)
  echo     foreach ($nic in $ifaces^) {
  echo       if ($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback'^) { continue }
  echo       foreach ($ua in $nic.GetIPProperties(^).UnicastAddresses^) {
  echo         if ($ua.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork^) {
  echo           $ipStr = $ua.Address.ToString(^)
  echo           if ($ipStr -and -not $ipStr.StartsWith('169.254.'^)^) { $list += $ipStr }
  echo         }
  echo       }
  echo     }
  echo   } catch {}
  echo   return $list
  echo }
  echo.
  echo function Test-TcpPort([string]$ip, [int]$p, [int]$ms^) {
  echo   $c = New-Object System.Net.Sockets.TcpClient
  echo   try {
  echo     $ar = $c.BeginConnect($ip, $p, $null, $null^)
  echo     if ($ar.AsyncWaitHandle.WaitOne($ms^)^) {
  echo       $c.EndConnect($ar^)
  echo       return @{ ok = $true; err = '' }
  echo     }
  echo     return @{ ok = $false; err = 'Timeout' }
  echo   } catch {
  echo     return @{ ok = $false; err = $_.Exception.Message }
  echo   } finally {
  echo     try { $c.Close(^) } catch {}
  echo   }
  echo }
  echo.
  echo function Send-RawTcp([string]$ip, [int]$p, [byte[]]$bytes^) {
  echo   $c = New-Object System.Net.Sockets.TcpClient
  echo   $c.SendTimeout = 4000
  echo   $c.ReceiveTimeout = 4000
  echo   try {
  echo     $ar = $c.BeginConnect($ip, $p, $null, $null^)
  echo     if (-not $ar.AsyncWaitHandle.WaitOne(2500^)^) { throw "Khong ket noi duoc toi $ip`:$p" }
  echo     $c.EndConnect($ar^)
  echo     $ns = $c.GetStream(^)
  echo     $ns.Write($bytes, 0, $bytes.Length^)
  echo     $ns.Flush(^)
  echo     return $bytes.Length
  echo   } finally {
  echo     try { $c.Close(^) } catch {}
  echo   }
  echo }
  echo.
  echo function Send-HttpResponse($stream, [int]$code, [string]$statusText, [string]$origin, [string]$jsonBody^) {
  echo   $allowOrigin = if ($origin^) { $origin } else { '*' }
  echo   $bodyBytes = if ($jsonBody^) { [System.Text.Encoding]::UTF8.GetBytes($jsonBody^) } else { [byte[]]@(^) }
  echo   $hdr = "HTTP/1.1 $code $statusText`r`n" +
  echo     "Access-Control-Allow-Origin: $allowOrigin`r`n" +
  echo     "Vary: Origin`r`n" +
  echo     "Access-Control-Allow-Methods: GET, POST, OPTIONS`r`n" +
  echo     "Access-Control-Allow-Headers: Content-Type, Accept, Origin, X-Requested-With, Access-Control-Request-Private-Network`r`n" +
  echo     "Access-Control-Allow-Private-Network: true`r`n" +
  echo     "Access-Control-Max-Age: 86400`r`n" +
  echo     "Cache-Control: no-store`r`n" +
  echo     "Connection: close`r`n"
  echo   if ($bodyBytes.Length -gt 0^) {
  echo     $hdr += "Content-Type: application/json; charset=utf-8`r`nContent-Length: $($bodyBytes.Length^)`r`n`r`n"
  echo   } else {
  echo     $hdr += "Content-Length: 0`r`n`r`n"
  echo   }
  echo   $hdrBytes = [System.Text.Encoding]::ASCII.GetBytes($hdr^)
  echo   $stream.Write($hdrBytes, 0, $hdrBytes.Length^)
  echo   if ($bodyBytes.Length -gt 0^) { $stream.Write($bodyBytes, 0, $bodyBytes.Length^) }
  echo   $stream.Flush(^)
  echo }
  echo.
  echo while ($true^) {
  echo   $client = $null
  echo   try {
  echo     $client = $listener.AcceptTcpClient(^)
  echo     $client.ReceiveTimeout = 5000
  echo     $stream = $client.GetStream(^)
  echo     $ms = New-Object System.IO.MemoryStream
  echo     $buf = New-Object byte[] 8192
  echo     $headerEnd = -1
  echo     while ($headerEnd -lt 0^) {
  echo       $read = $stream.Read($buf, 0, $buf.Length^)
  echo       if ($read -le 0^) { break }
  echo       $ms.Write($buf, 0, $read^)
  echo       $all = $ms.ToArray(^)
  echo       for ($i = 0; $i -le $all.Length - 4; $i++^) {
  echo         if ($all[$i] -eq 13 -and $all[$i+1] -eq 10 -and $all[$i+2] -eq 13 -and $all[$i+3] -eq 10^) {
  echo           $headerEnd = $i + 4; break
  echo         }
  echo       }
  echo     }
  echo     if ($headerEnd -lt 0^) { continue }
  echo     $rawData = $ms.ToArray(^)
  echo     $hdrText = [System.Text.Encoding]::ASCII.GetString($rawData, 0, $headerEnd^)
  echo     $lines = $hdrText -split "`r`n"
  echo     $reqParts = ($lines[0] -split ' '^)
  echo     $method = if ($reqParts.Length -ge 1^) { $reqParts[0].ToUpper(^) } else { 'GET' }
  echo     $targetUrl = if ($reqParts.Length -ge 2^) { $reqParts[1] } else { '/' }
  echo     $origin = ''; $contentLen = 0
  echo     foreach ($ln in $lines[1..($lines.Length - 1^)]^) {
  echo       $colon = $ln.IndexOf(':'^)
  echo       if ($colon -gt 0^) {
  echo         $k = $ln.Substring(0, $colon^).Trim(^).ToLower(^)
  echo         $v = $ln.Substring($colon + 1^).Trim(^)
  echo         if ($k -eq 'origin'^) { $origin = $v }
  echo         elseif ($k -eq 'content-length'^) { [int]::TryParse($v, [ref]$contentLen^) ^| Out-Null }
  echo       }
  echo     }
  echo     while (($ms.Length - $headerEnd^) -lt $contentLen^) {
  echo       $read = $stream.Read($buf, 0, $buf.Length^)
  echo       if ($read -le 0^) { break }
  echo       $ms.Write($buf, 0, $read^)
  echo     }
  echo     $allBytes = $ms.ToArray(^)
  echo     $bodyStr = if ($contentLen -gt 0 -and $allBytes.Length -ge ($headerEnd + $contentLen^)^) {
  echo       [System.Text.Encoding]::UTF8.GetString($allBytes, $headerEnd, $contentLen^)
  echo     } else { '{}' }
  echo     if ($method -eq 'OPTIONS'^) {
  echo       Send-HttpResponse $stream 204 'No Content' $origin ''
  echo       continue
  echo     }
  echo     $qIdx = $targetUrl.IndexOf('?'^)
  echo     $path = if ($qIdx -ge 0^) { $targetUrl.Substring(0, $qIdx^) } else { $targetUrl }
  echo     $query = if ($qIdx -ge 0^) { $targetUrl.Substring($qIdx + 1^) } else { '' }
  echo     $qParams = @{}
  echo     foreach ($pair in ($query -split '&'^)^) {
  echo       if (-not $pair^) { continue }
  echo       $eq = $pair.IndexOf('='^)
  echo       if ($eq -ge 0^) { $qParams[[System.Uri]::UnescapeDataString($pair.Substring(0, $eq^)^)] = [System.Uri]::UnescapeDataString($pair.Substring($eq + 1^)^) }
  echo     }
  echo     $localIps = @(Get-LocalIpv4List^)
  echo     if ($method -eq 'GET' -and $path -eq '/api/printer/status'^) {
  echo       $lanIp = if ($qParams['lanIp']^) { $qParams['lanIp'].Trim(^) } else { '192.168.1.111' }
  echo       $lanPort = if ($qParams['lanPort']^) { [int]$qParams['lanPort'] } else { 9100 }
  echo       $tRes = Test-TcpPort $lanIp $lanPort 1200
  echo       $resp = @{
  echo         ok = $true; connected = $tRes.ok; usbConnected = $false; tcpConnected = $tRes.ok;
  echo         tcpError = $tRes.err; connectionMode = 'LAN_DIRECT'; printerModel = 'ANTECH AP3120USE';
  echo         localLanIps = $localIps; helperMode = 'windows_ps_bat'
  echo       } ^| ConvertTo-Json -Compress
  echo       Send-HttpResponse $stream 200 'OK' $origin $resp
  echo     } elseif ($method -eq 'GET' -and $path -eq '/api/printer/scan'^) {
  echo       $scanPort = if ($qParams['port']^) { [int]$qParams['port'] } else { 9100 }
  echo       $hits = @(^)
  echo       $baseIp = if ($localIps.Count -gt 0^) { $localIps[0] } else { '192.168.1.1' }
  echo       $parts = $baseIp.Split('.'^)
  echo       if ($parts.Length -eq 4^) {
  echo         $prefix = "$($parts[0]^).$($parts[1]^).$($parts[2]^)"
  echo         $tasks = @(^)
  echo         for ($h = 1; $h -le 254; $h++^) {
  echo           $ip = "$prefix.$h"
  echo           $c = New-Object System.Net.Sockets.TcpClient
  echo           $tasks += @{ ip = $ip; client = $c; ar = $c.BeginConnect($ip, $scanPort, $null, $null^) }
  echo         }
  echo         Start-Sleep -Milliseconds 420
  echo         foreach ($t in $tasks^) {
  echo           try {
  echo             if ($t.ar.IsCompleted -and $t.client.Connected^) { $t.client.EndConnect($t.ar^); $hits += @{ ip = $t.ip; port = $scanPort } }
  echo           } catch {} finally { try { $t.client.Close(^) } catch {} }
  echo         }
  echo       }
  echo       $resp = @{ ok = $true; port = $scanPort; printers = $hits; localLanIps = $localIps } ^| ConvertTo-Json -Compress
  echo       Send-HttpResponse $stream 200 'OK' $origin $resp
  echo     } elseif ($method -eq 'POST' -and ($path -eq '/api/printer/print' -or $path -eq '/api/printer/feed' -or $path -eq '/api/printer/raw'^)^) {
  echo       $payload = $bodyStr ^| ConvertFrom-Json
  echo       $lanIp = if ($payload.lanIp^) { [string]$payload.lanIp } else { '192.168.1.111' }
  echo       $lanPort = if ($payload.lanPort^) { [int]$payload.lanPort } else { 9100 }
  echo       $rawB64 = if ($payload.rawBase64^) { [string]$payload.rawBase64 } else { '' }
  echo       if (-not $rawB64^) {
  echo         Send-HttpResponse $stream 400 'Bad Request' $origin '{"ok":false,"error":"Thieu rawBase64 de in"}'
  echo       } else {
  echo         $bytes = [System.Convert]::FromBase64String($rawB64^)
  echo         $written = Send-RawTcp $lanIp $lanPort $bytes
  echo         $cnt = if ($payload.orders^) { @($payload.orders^).Count } else { 1 }
  echo         $resp = @{
  echo           ok = $true; ticketsPrinted = $cnt; bytesWritten = $written;
  echo           paperSize = ($payload.paperSize -as [string]^); command = ($payload.command -as [string]^);
  echo           leftOffsetMm = 22; gapMm = 2
  echo         } ^| ConvertTo-Json -Compress
  echo         Send-HttpResponse $stream 200 'OK' $origin $resp
  echo       }
  echo     } else {
  echo       Send-HttpResponse $stream 404 'Not Found' $origin '{"ok":false,"error":"Not found"}'
  echo     }
  echo   } catch {
  echo     try { if ($stream^) { Send-HttpResponse $stream 500 'Error' '' (@{ ok = $false; error = $_.Exception.Message } ^| ConvertTo-Json -Compress^) } } catch {}
  echo   } finally {
  echo     if ($client^) { try { $client.Close(^) } catch {} }
  echo   }
  echo }
)

> "%VBS_PATH%" (
  echo Set sh = CreateObject("WScript.Shell"^)
  echo sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ ^& "%PS1_PATH%" ^& """", 0, False
)

copy /Y "%VBS_PATH%" "%STARTUP_VBS%" >nul
wscript.exe "%VBS_PATH%"
timeout /t 2 >nul

echo.
echo [THANH CONG] Da kich hoat dich vu ket noi may in cho Windows va tu bat cung may!
echo Hay quay lai trinh duyet (hoac Tab an danh^):
echo 1. Neu Chrome hoi "Cho phep truy cap mang cuc bo", bam CHO PHEP (Allow^).
echo 2. Bam "Kiem tra & Luu ket noi Wi-Fi :9100".
echo.
pause
