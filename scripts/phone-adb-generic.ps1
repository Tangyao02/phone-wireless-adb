# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Tangyao02 - https://github.com/Tangyao02/phone-wireless-adb
#
# phone-adb-generic.ps1 - portable one-stop wireless adb helper for ANY Android phone + Windows host.
# Works with plain adb. Tailscale and Cloudflare WARP are OPTIONAL: auto-detected, skipped when absent.
# PowerShell 5.1 / 7 compatible. Keep this file pure ASCII (PS 5.1 reads BOM-less .ps1 as ANSI).
#
# Usage:
#   .\phone-adb-generic.ps1                              -> status
#   .\phone-adb-generic.ps1 -Ip 192.168.1.50 -Action pair -PairPort 37123 -Code 123456
#   .\phone-adb-generic.ps1 -Ip 192.168.1.50 -Action connect -Port 37123
#   .\phone-adb-generic.ps1 -Action fixport              # pin current wireless connection to fixed port (default 5555)
#   .\phone-adb-generic.ps1 -Action install -Apk C:\path\app.apk
#   .\phone-adb-generic.ps1 -Action shell -Cmd "pm list packages | grep foo"
#   .\phone-adb-generic.ps1 -Action screencap -Out C:\path\shot.png
#   .\phone-adb-generic.ps1 -Action bootstrap                     # NEW USER: from USB cable to wireless 5555 in one go
#   .\phone-adb-generic.ps1 -Action bootstrap -WithTailscale -TailscaleApk C:\path\tailscale.apk
#   .\phone-adb-generic.ps1 -Action verify                        # after unplugging USB: prove wireless works without cable
#   .\phone-adb-generic.ps1 -Action discover                      # same Wi-Fi: find the random wireless-debugging port via mDNS and connect
#   .\phone-adb-generic.ps1 -Action watch -IntervalSec 30         # keep-alive loop: reconnect the fixed port whenever it drops (MaxLoops 1 = single ensure)
#   .\phone-adb-generic.ps1 -Action reset                         # adb kill-server + reconnect fixed port (fix stale/offline entries)
#   .\phone-adb-generic.ps1 -Action tap -X 540 -Y 1200            # simple phone control for scripts/AI agents: tap / swipe / key / text / open
#   .\phone-adb-generic.ps1 -Action swipe -X 500 -Y 1800 -X2 500 -Y2 600
#   .\phone-adb-generic.ps1 -Action key -Key HOME
#   .\phone-adb-generic.ps1 -Action text -Text "hello world"
#   .\phone-adb-generic.ps1 -Action open -Url "https://example.com"   (or a package name to launch its app)
#
# Config: -Profile <json> | $env:PHONE_ADB_PROFILE | %USERPROFILE%\.phone-adb\profile.json
# See ../profile.example.json for every profile field. CLI arguments override profile values.
# No phone model, IP, user name or game-specific path is hard-coded in this file.

param(
  [ValidateSet('status','connect','pair','fixport','install','shell','screencap','bootstrap','verify','discover','watch','reset','tap','swipe','key','text','open')]
  [string]$Action = 'status',
  [string]$Ip = '',
  [int]$Port = 0,
  [int]$PairPort = 0,
  [int]$FixPort = 0,
  [string]$Code = '',
  [string]$Apk = '',
  [string]$Cmd = '',
  [string]$Out = '',
  [int]$X = -1,
  [int]$Y = -1,
  [int]$X2 = -1,
  [int]$Y2 = -1,
  [int]$DurationMs = 300,
  [string]$Key = '',
  [string]$Text = '',
  [string]$Url = '',
  [int]$IntervalSec = 30,
  [int]$MaxLoops = 0,
  [string]$Serial = '',
  [string]$Model = '',
  [string]$Profile = '',
  [string]$AdbPath = '',
  [string]$TailscalePath = '',
  [string]$WarpCliPath = '',
  [switch]$NoWarp,
  [switch]$NoTailscale,
  [switch]$TryDisableWifiToggle,
  [switch]$WithTailscale,
  [string]$TailscaleApk = ''
)

$HomeDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }

# ---------- optional profile (JSON, flat object) ----------
$ProfilePath = $Profile
if (-not $ProfilePath -and $env:PHONE_ADB_PROFILE) { $ProfilePath = $env:PHONE_ADB_PROFILE }
if (-not $ProfilePath) { $ProfilePath = Join-Path $HomeDir '.phone-adb\profile.json' }

$Cfg = @{}
if (Test-Path -LiteralPath $ProfilePath) {
  try {
    $j = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j) { foreach ($p in $j.PSObject.Properties) { $Cfg[$p.Name] = $p.Value } }
    Write-Host ("[profile] " + $ProfilePath)
  } catch {
    throw ("profile is not valid JSON: " + $ProfilePath + " -> " + $_.Exception.Message)
  }
}

function Get-Cfg([string]$key, $default) {
  if ($Cfg.ContainsKey($key) -and $null -ne $Cfg[$key]) { return $Cfg[$key] }
  return $default
}

if (-not $Ip) { $Ip = [string](Get-Cfg 'ip' '') }
if ($Port -le 0) { $Port = [int](Get-Cfg 'port' 0) }
if (-not $Model) { $Model = [string](Get-Cfg 'model' '') }
if (-not $Serial) { $Serial = [string](Get-Cfg 'serial' '') }
if ($FixPort -le 0) { $FixPort = [int](Get-Cfg 'fixedPort' 5555) }
if ($FixPort -le 0) { $FixPort = 5555 }
if (-not $AdbPath) { $AdbPath = [string](Get-Cfg 'adbPath' '') }
if (-not $TailscalePath) { $TailscalePath = [string](Get-Cfg 'tailscalePath' '') }
if (-not $WarpCliPath) { $WarpCliPath = [string](Get-Cfg 'warpCliPath' '') }
if ([bool](Get-Cfg 'noWarp' $false)) { $NoWarp = $true }
if ([bool](Get-Cfg 'noTailscale' $false)) { $NoTailscale = $true }

# ---------- locate executables ----------
function Find-Exe([string]$explicit, [string]$cmdName, [string[]]$cands) {
  if ($explicit) {
    if (Test-Path -LiteralPath $explicit) { return $explicit }
    throw ("executable not found at given path: " + $explicit)
  }
  $c = Get-Command $cmdName -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) {
    $src = $c.Source
    if (-not $src) { $src = $c.Definition }
    if ($src -and (Test-Path -LiteralPath $src)) { return $src }
  }
  foreach ($p in $cands) {
    $q = [Environment]::ExpandEnvironmentVariables($p)
    if (Test-Path -LiteralPath $q) { return $q }
  }
  return $null
}

$Adb = Find-Exe $AdbPath 'adb' @(
  '%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe',
  '%ANDROID_HOME%\platform-tools\adb.exe',
  '%ANDROID_SDK_ROOT%\platform-tools\adb.exe',
  'C:\platform-tools\adb.exe',
  'C:\adb\adb.exe',
  'C:\Program Files\platform-tools\adb.exe',
  'D:\platform-tools\adb.exe',
  'D:\adb\adb.exe'
)
if (-not $Adb) {
  throw 'adb.exe not found. Install Android platform-tools and add it to PATH, or pass -AdbPath <adb.exe>, or set "adbPath" in the profile JSON.'
}

$Ts = $null
if (-not $NoTailscale) {
  $Ts = Find-Exe $TailscalePath 'tailscale' @(
    'C:\Program Files\Tailscale\tailscale.exe',
    'C:\Program Files (x86)\Tailscale\tailscale.exe',
    '/usr/bin/tailscale',
    '/usr/local/bin/tailscale'
  )
}

$WarpCli = $null
if (-not $NoWarp) {
  $WarpCli = Find-Exe $WarpCliPath 'warp-cli' @(
    'C:\Program Files\Cloudflare\Cloudflare WARP\warp-cli.exe'
  )
}

$StateDir = Join-Path $HomeDir '.phone-adb'
$StatePath = Join-Path $StateDir 'last-phone.json'

# ---------- helpers ----------
function Get-WarpStatus {
  if (-not $WarpCli) { return 'not installed (skipped)' }
  return ((& $WarpCli status 2>&1 | Out-String) -replace "`r?`n", ' | ').Trim()
}

function Disable-WarpIfNeeded {
  if (-not $WarpCli) { return }
  $s = Get-WarpStatus
  if ($s -match 'Status update:\s*Connected') {
    Write-Host '[warp] Connected -> disconnect (WARP owns 100.64.0.0/10 and can swallow Tailscale 100.x traffic)'
    & $WarpCli disconnect | Out-Null
    Start-Sleep -Milliseconds 800
    Write-Host ('[warp] ' + (Get-WarpStatus))
  }
}

function Get-TailscaleAndroidPeers {
  if (-not $Ts) { return @() }
  try {
    $j = & $Ts status --json 2>$null | ConvertFrom-Json
  } catch { return @() }
  if (-not $j -or -not $j.Peer) { return @() }
  $peers = @($j.Peer.PSObject.Properties | ForEach-Object { $_.Value })
  $out = @()
  foreach ($p in $peers) {
    if ($p.OS -ne 'android' -or -not $p.Online) { continue }
    $v4 = @($p.TailscaleIPs | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
    if ($v4.Count -eq 0) { continue }
    $out += [pscustomobject]@{ Host = [string]$p.HostName; IP = [string]$v4[0]; Relay = [string]$p.Relay; DNSName = [string]$p.DNSName }
  }
  return $out
}

function Get-PhoneIp {
  if ($Ip) { return $Ip }
  if (-not $Ts) {
    throw 'No -Ip given and Tailscale is not available on this host. Pass -Ip <phone LAN/Tailscale IP>, or set "ip" in profile JSON (optional: install Tailscale on PC + phone and sign in on both).'
  }
  $peers = @(Get-TailscaleAndroidPeers)
  if ($peers.Count -eq 0) { throw 'No online Android peer found in "tailscale status" (is Tailscale running and logged in on the phone?). Or pass -Ip.' }
  if ($Model) {
    $f = @($peers | Where-Object { $_.Host -match [regex]::Escape($Model) -or $_.DNSName -match [regex]::Escape($Model) })
    if ($f.Count -gt 0) { $peers = $f }
  }
  foreach ($c in $peers) { Write-Host ("[tailscale] online android peer: " + $c.Host + " " + $c.IP) }
  if ($peers.Count -gt 1) { Write-Host '[warn] multiple online android peers; using the first one (pass -Ip to choose)' }
  return $peers[0].IP
}

function Get-ConnectedSerial {
  # Picks a device in state "device". Order: -Serial > (optional -Model substring filter) > first device.
  $lines = & $Adb devices -l 2>&1
  $cands = @()
  foreach ($l in $lines) {
    $s = [string]$l
    $m = [regex]::Match($s, '^(\S+)\s+device\b')
    if (-not $m.Success) { continue }
    $cands += [pscustomobject]@{ Serial = $m.Groups[1].Value; Line = $s }
  }
  if ($Serial) {
    $hit = @($cands | Where-Object { $_.Serial -eq $Serial })
    if ($hit.Count -gt 0) { return $hit[0].Serial }
    return $null
  }
  if ($Model) {
    $cands = @($cands | Where-Object { $_.Line -match [regex]::Escape($Model) })
  }
  if ($cands.Count -eq 0) { return $null }
  if ($cands.Count -gt 1) {
    $all = ($cands | ForEach-Object { $_.Serial }) -join ', '
    Write-Host ('[warn] multiple adb devices: ' + $all + ' -> using ' + $cands[0].Serial + ' (pass -Serial to choose, or set "model"/"serial" in profile)')
  }
  return $cands[0].Serial
}

function Get-UsbSerial {
  # USB-attached device = serial without ':' (network serials look like ip:port).
  $lines = & $Adb devices -l 2>&1
  $out = @()
  foreach ($l in $lines) {
    $s = [string]$l
    $m = [regex]::Match($s, '^(\S+)\s+device\b')
    if (-not $m.Success) { continue }
    if ($m.Groups[1].Value -match ':') { continue }
    if ($Model -and ($s -notmatch [regex]::Escape($Model))) { continue }
    $out += $m.Groups[1].Value
  }
  if ($Serial -and ($out -contains $Serial)) { return $Serial }
  if ($out.Count -gt 0) { return $out[0] }
  return $null
}

function Test-Unauthorized {
  $lines = & $Adb devices 2>&1
  foreach ($l in $lines) { if ([string]$l -match '\bunauthorized\b') { return $true } }
  return $false
}

function Get-PhoneWifiIp([string]$usbSerial) {
  $txt = (& $Adb -s $usbSerial shell ip addr show wlan0 2>&1 | Out-String)
  $m = [regex]::Match($txt, 'inet\s+(\d+\.\d+\.\d+\.\d+)/')
  if ($m.Success) { return $m.Groups[1].Value }
  $txt2 = (& $Adb -s $usbSerial shell ip route 2>&1 | Out-String)
  $m2 = [regex]::Match($txt2, 'src\s+(\d+\.\d+\.\d+\.\d+)')
  if ($m2.Success) { return $m2.Groups[1].Value }
  return ''
}

function Save-State([string]$serial, [int]$fixed = 0) {
  if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
  $obj = [ordered]@{ serial = $serial; updatedAt = (Get-Date).ToString('s') }
  if ($fixed -gt 0) { $obj.fixedPort = $fixed }
  $obj | ConvertTo-Json | Set-Content -LiteralPath $StatePath -Encoding UTF8
}

Write-Host ("[host] " + $env:COMPUTERNAME)

switch ($Action) {

  'status' {
    Write-Host ('[adb] ' + $Adb)
    if ($Ts) { Write-Host ('[tailscale] ' + $Ts) } else { Write-Host '[tailscale] not found (optional, skipped)' }
    Write-Host ('[warp] ' + (Get-WarpStatus))
    if ($Ts) {
      foreach ($p in @(Get-TailscaleAndroidPeers)) {
        Write-Host ("[tailscale] android " + $p.Host + " ip=" + $p.IP + " relay=" + $p.Relay)
      }
    }
    $dev = & $Adb devices -l 2>&1
    Write-Host '[adb devices]'
    $dev | ForEach-Object { Write-Host ('  ' + $_) }
    $serial = Get-ConnectedSerial
    if ($serial) {
      $model  = (& $Adb -s $serial shell getprop ro.product.model 2>&1 | Out-String).Trim()
      $size   = (& $Adb -s $serial shell wm size 2>&1 | Out-String).Trim()
      $tcp    = (& $Adb -s $serial shell getprop service.adb.tcp.port 2>&1 | Out-String).Trim()
      Write-Host ("[ok] connected serial=" + $serial + " model=" + $model + " size=" + $size + " service.adb.tcp.port=" + $tcp)
    } else {
      Write-Host '[--] no adb device in state "device"'
    }
  }

  'pair' {
    Disable-WarpIfNeeded
    if ($PairPort -le 0 -or -not $Code) {
      throw 'pair needs -PairPort <port from the phone pairing popup> -Code <6-digit code>'
    }
    $ip = Get-PhoneIp
    Write-Host ("[pair] " + $ip + ":" + $PairPort)
    & $Adb pair ("$ip`:$PairPort") $Code 2>&1 | ForEach-Object { Write-Host $_ }
  }

  'connect' {
    Disable-WarpIfNeeded
    $cur = Get-ConnectedSerial
    if ($cur -and $Port -le 0 -and -not $Serial) {
      Write-Host ("[ok] already connected: " + $cur)
      Save-State $cur
      break
    }
    $ip = Get-PhoneIp
    if ($Port -le 0) {
      $try = "$ip`:$FixPort"
      Write-Host ("[connect] no -Port given; trying fixed port " + $try)
      & $Adb connect $try 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      Start-Sleep -Milliseconds 1200
      $dev = & $Adb devices -l 2>&1
      $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($try) + '\s+device\b') })
      if ($hit.Count -gt 0) { Save-State $try; Write-Host ("[ok] connected " + $try); break }
      throw 'connect needs -Port <port shown on phone: Settings > Developer options > Wireless debugging > IP address and port>'
    }
    $target = "$ip`:$Port"
    Write-Host ("[connect] " + $target)
    & $Adb connect $target 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 1200
    $dev = & $Adb devices -l 2>&1
    $dev | ForEach-Object { Write-Host ('  ' + $_) }
    $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+device\b') })
    if ($hit.Count -gt 0) {
      Save-State $target
      Write-Host ("[ok] connected " + $target)
    } else {
      $unauth = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+unauthorized') })
      if ($unauth.Count -gt 0) { Write-Host '[!] unauthorized: accept the debug prompt on the phone screen, then rerun' }
      else { Write-Host '[!] not connected. The port changes every time Wireless debugging is toggled/reopened - re-read it from the phone screen.' }
    }
  }

  # Pin adbd from the random wireless-debugging port to a fixed TCP port (default 5555) until the phone reboots.
  # Core steps: adb -s <serial> tcpip <FixPort>  ->  adb disconnect <serial>  ->  adb connect <ip>:<FixPort>
  # Works from an existing wireless connection too (USB is not required).
  'fixport' {
    Disable-WarpIfNeeded
    $ip = Get-PhoneIp
    $serial = Get-ConnectedSerial
    if ($Port -gt 0) {
      $src = "$ip`:$Port"
      Write-Host ("[fixport] connect source " + $src)
      & $Adb connect $src 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      Start-Sleep -Milliseconds 1500
      $serial = Get-ConnectedSerial
    }
    if (-not $serial) {
      $tryFixed = "$ip`:$FixPort"
      Write-Host ("[fixport] no phone connected; trying fixed port " + $tryFixed)
      & $Adb connect $tryFixed 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      Start-Sleep -Milliseconds 1500
      $serial = Get-ConnectedSerial
    }
    if (-not $serial) {
      throw 'no phone connected. Turn on Wireless debugging on the phone, then run: -Action fixport -Port <port on phone screen> (or -Ip ... -Port ...)'
    }
    Write-Host ("[fixport] source serial=" + $serial + " -> target port " + $FixPort)
    & $Adb -s $serial tcpip $FixPort 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Seconds 4
    & $Adb disconnect $serial 2>&1 | Out-Null
    $target = "$ip`:$FixPort"
    & $Adb connect $target 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 1500
    if ($TryDisableWifiToggle) {
      # Optional, best-effort, vendor dependent: some ROMs flip the global switch back to 1 on their own.
      Write-Host '[fixport] optional: settings put global adb_wifi_enabled 0 (best-effort, not part of the success check)'
      & $Adb -s $target shell settings put global adb_wifi_enabled 0 2>&1 | Out-Null
      Start-Sleep -Milliseconds 800
    }
    $portNow = (& $Adb -s $target shell getprop service.adb.tcp.port 2>&1 | Out-String).Trim()
    $dev = & $Adb devices -l 2>&1
    $dev | ForEach-Object { Write-Host ('  ' + $_) }
    $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+device\b') })
    if ($hit.Count -gt 0 -and $portNow -eq "$FixPort") {
      Save-State $target $FixPort
      Write-Host ("[ok] fixed port active: " + $target + " (service.adb.tcp.port=" + $portNow + ")")
      Write-Host '[note] adb tcpip does NOT survive a phone reboot. After reboot: turn on Wireless debugging once and rerun this action.'
      Write-Host '[note] if adb devices later shows another port, another session ran adb tcpip; just rerun -Action fixport.'
    } else {
      Write-Host ("[!] fixport not confirmed: deviceMatch=" + [bool]($hit.Count -gt 0) + " tcp.port=" + $portNow)
    }
  }

  # NEW USER onboarding: start with ONLY a USB cable, end with a pinned wireless port (default 5555).
  # Stages: check USB + authorization -> read phone Wi-Fi IP -> optional Tailscale guidance ->
  #         adb -s <usb> tcpip <FixPort> -> adb connect <ip>:<FixPort> -> tell user to unplug and run -Action verify
  'bootstrap' {
    Disable-WarpIfNeeded
    Write-Host '=== bootstrap: from USB cable to wireless adb ==='
    $usb = Get-UsbSerial
    if (-not $usb -and (Test-Unauthorized)) {
      Write-Host '[!] phone is plugged in but NOT authorized.'
      Write-Host '[!] Unlock the phone -> tap "Allow USB debugging" (tick "Always allow") -> rerun -Action bootstrap.'
      break
    }
    if (-not $usb) {
      $cur = Get-ConnectedSerial
      if ($cur) {
        Write-Host ("[ok] already connected over network: " + $cur + " (no USB needed). Run -Action verify.")
      } else {
        Write-Host '[!] no USB device found. Steps:'
        Write-Host '    1) Phone: Settings -> About phone -> tap "Build number" 7 times (Developer options)'
        Write-Host '    2) Phone: Settings -> Developer options -> enable "USB debugging" (+ "USB debugging (Security settings)" on Xiaomi/Redmi)'
        Write-Host '    3) Plug a DATA cable (some cables only charge) into this PC'
        Write-Host '    4) Accept the "Allow USB debugging" prompt on the phone'
        Write-Host '    5) Rerun: -Action bootstrap'
      }
      break
    }
    $model = (& $Adb -s $usb shell getprop ro.product.model 2>&1 | Out-String).Trim()
    Write-Host ("[step1] USB device: " + $usb + " model=" + $model)

    $wifiIp = Get-PhoneWifiIp $usb
    if ($wifiIp) { Write-Host ("[step2] phone Wi-Fi IP (wlan0): " + $wifiIp) }
    else { Write-Host '[!] phone has no Wi-Fi IP (wlan0). Connect the phone to Wi-Fi (or phone hotspot) first; continuing anyway.' }

    if ($WithTailscale -or $TailscaleApk) {
      Write-Host '[step3] Tailscale (optional; needed only when PC and phone are NOT on the same LAN):'
      $pkgs = (& $Adb -s $usb shell pm list packages 2>&1 | Out-String)
      if ($pkgs -match 'com\.tailscale\.ipn') {
        Write-Host '[tailscale] app already installed on phone'
      } elseif ($TailscaleApk -and (Test-Path -LiteralPath $TailscaleApk)) {
        Write-Host ("[tailscale] installing " + $TailscaleApk + " via USB")
        & $Adb -s $usb install -r -g $TailscaleApk 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      } else {
        Write-Host '[tailscale] app not installed on phone. Pass -TailscaleApk <tailscale.apk> to install via USB, or install it on the phone manually.'
      }
      Write-Host '[tailscale] MANUAL STEP: open Tailscale on the phone, sign in with the SAME account as the PC, turn the switch ON, wait ~10 s.'
      if (-not $Ts) { Write-Host '[tailscale] WARNING: tailscale.exe not found on this PC; install Tailscale on the PC too for remote access.' }
    }

    $ipForWire = ''
    if ($Ip) { $ipForWire = $Ip; Write-Host ("[step3] using -Ip/profile IP: " + $ipForWire) }
    if (-not $ipForWire -and $Ts) {
      $peers = @(Get-TailscaleAndroidPeers)
      if ($peers.Count -gt 0) {
        $ipForWire = $peers[0].IP
        Write-Host ("[step3] Tailscale android peer: " + $peers[0].Host + " " + $ipForWire + " (online)")
      }
    }
    if (-not $ipForWire -and $wifiIp) { $ipForWire = $wifiIp; Write-Host ("[step3] will use phone Wi-Fi IP: " + $ipForWire) }
    if (-not $ipForWire) {
      Write-Host '[!] cannot determine a phone IP. Pass -Ip <phone LAN IP or Tailscale IP> and rerun.'
      break
    }

    Write-Host ("[step4] pin fixed port: adb -s " + $usb + " tcpip " + $FixPort)
    & $Adb -s $usb tcpip $FixPort 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Seconds 4

    $target = "$ipForWire`:$FixPort"
    Write-Host ("[step5] adb connect " + $target)
    & $Adb connect $target 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 1500
    $dev = & $Adb devices -l 2>&1
    $dev | ForEach-Object { Write-Host ('  ' + $_) }
    $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+device\b') })
    $portNow = '(not connected)'
    if ($hit.Count -gt 0) { $portNow = (& $Adb -s $target shell getprop service.adb.tcp.port 2>&1 | Out-String).Trim() }
    if ($hit.Count -gt 0 -and $portNow -eq "$FixPort") {
      Save-State $target $FixPort
      Write-Host ("[ok] wireless path is up: " + $target + " (service.adb.tcp.port=" + $portNow + ")")
      Write-Host '[next] UNPLUG the USB cable now, then run:  -Action verify'
      Write-Host '[note] after a phone reboot the fixed port is lost: plug USB again and rerun -Action bootstrap, or use Wireless debugging on the phone + -Action fixport.'
    } else {
      Write-Host ("[!] wireless connect not confirmed: deviceMatch=" + [bool]($hit.Count -gt 0) + " tcp.port=" + $portNow)
      Write-Host '[!] The tcpip step already ran on the phone; what failed is reaching that port over the network.'
      Write-Host '[!] If this PC is NOT on the same Wi-Fi as the phone: rerun with -Ip <phone Tailscale 100.x IP> (PC + phone both signed in), or join the phone hotspot, or use a PC on the same Wi-Fi.'
      Write-Host '[!] If same Wi-Fi: check PC firewall / AP isolation, then retry -Action connect (no -Port) and -Action verify.'
    }
  }

  # Post-unplug acceptance: no USB device, network serial in state "device", fixed port set, bare "adb connect <ip>" works.
  'verify' {
    Disable-WarpIfNeeded
    Write-Host '=== verify: wireless control WITHOUT USB ==='
    $dev = & $Adb devices -l 2>&1
    $dev | ForEach-Object { Write-Host ('  ' + $_) }
    $lines = @($dev | ForEach-Object { [string]$_ })
    $usbPresent = $false
    $pick = ''
    $pickLine = ''
    foreach ($l in $lines) {
      $m = [regex]::Match($l, '^(\S+)\s+device\b')
      if (-not $m.Success) { continue }
      if ($m.Groups[1].Value -notmatch ':') { $usbPresent = $true; continue }
      if ($Model -and ($l -notmatch [regex]::Escape($Model))) { continue }
      if (-not $pick) { $pick = $m.Groups[1].Value; $pickLine = $l }
    }
    if ($usbPresent) { Write-Host '[warn] a USB device is still attached. Unplug the cable, then rerun -Action verify for a true wireless-only test.' }
    if (-not $pick) { Write-Host '[FAIL] no network adb device in state "device". Run -Action connect (or -Action fixport) first.'; break }

    $ip = ($pick -split ':')[0]
    $modelNow = (& $Adb -s $pick shell getprop ro.product.model 2>&1 | Out-String).Trim()
    $tcp = (& $Adb -s $pick shell getprop service.adb.tcp.port 2>&1 | Out-String).Trim()
    $passPort = ($pick -match (':' + [regex]::Escape("$FixPort") + '$'))
    if ($passPort) { Write-Host ("[PASS] network device: " + $pick + " model=" + $modelNow + " service.adb.tcp.port=" + $tcp) }
    else {
      Write-Host ("[WARN] connected on a non-fixed port: " + $pick + " (service.adb.tcp.port=" + $tcp + "). Run -Action fixport to pin " + $FixPort + ".")
    }

    Write-Host ("[verify] bare adb connect " + $ip + " (no port)")
    & $Adb connect $ip 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 1200
    $dev2 = & $Adb devices -l 2>&1
    $hit = @($dev2 | Where-Object { [string]$_ -match ('^' + [regex]::Escape("$ip`:$FixPort") + '\s+device\b') })
    if ($hit.Count -gt 0) {
      Save-State "$ip`:$FixPort" $FixPort
      Write-Host ("[PASS] adb connect " + $ip + " works -> " + $ip + ":" + $FixPort + " is device")
      Write-Host '[PASS] wireless-only control verified. Day-to-day command: adb connect <phone IP>'
    } else {
      Write-Host ("[FAIL] bare adb connect " + $ip + " did not reach " + $ip + ":" + $FixPort + ". Run -Action fixport (with -Port <random port on phone screen> if needed).")
    }
  }

  # Same-LAN convenience (inspired by mDNS discovery in phantom-droid / KeepADB):
  # Android advertises its random wireless-debugging port as _adb-tls-connect._tcp.
  # Works only when PC and phone share the Wi-Fi/LAN; across Tailscale use the fixed port instead.
  'discover' {
    Write-Host '=== discover: find wireless-debugging services on the LAN (mDNS) ==='
    $raw = @(& $Adb mdns services 2>&1 | ForEach-Object { [string]$_ })
    $raw | ForEach-Object { Write-Host ('  ' + $_) }
    $svc = @()
    foreach ($l in $raw) {
      $m = [regex]::Match($l, '^(\S+)\s+(\S+)\s+(\d+\.\d+\.\d+\.\d+):(\d+)\s*$')
      if ($m.Success) {
        $svc += [pscustomobject]@{ Name = $m.Groups[1].Value; Host = $m.Groups[2].Value; IP = $m.Groups[3].Value; Port = [int]$m.Groups[4].Value }
      }
    }
    $conn = @($svc | Where-Object { $_.Name -match '_adb-tls-connect\._tcp' })
    if ($conn.Count -eq 0) {
      Write-Host '[--] no _adb-tls-connect._tcp service seen.'
      Write-Host '[note] mDNS only works when PC and phone are on the SAME Wi-Fi/LAN and the phone Wireless debugging page was opened recently.'
      Write-Host '[note] Across networks (Tailscale): use -Action connect (fixed port) or read the port on the phone screen.'
      break
    }
    foreach ($s in $conn) {
      if ($Ip -and $s.IP -ne $Ip) { continue }
      $target = "$($s.IP):$($s.Port)"
      Write-Host ("[discover] connect " + $target + " (" + $s.Name + ")")
      & $Adb connect $target 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      Start-Sleep -Milliseconds 1200
      $dev = & $Adb devices -l 2>&1
      $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+device\b') })
      if ($hit.Count -gt 0) {
        Save-State $target
        Write-Host ("[ok] connected " + $target + " (random wireless port; run -Action fixport to pin " + $FixPort + ")")
      } else {
        Write-Host ('[!] ' + $target + ' did not reach state "device" (pair first with -Action pair, or accept the prompt on the phone).')
      }
    }
  }

  # Keep-alive watchdog (inspired by phantom-droid / KeepADB): poll the fixed-port target and reconnect when it drops.
  # -MaxLoops 1 = one-shot "ensure connected" (good for Task Scheduler / cron); 0 = run until Ctrl+C.
  'watch' {
    Disable-WarpIfNeeded
    $ip = Get-PhoneIp
    $target = "$ip`:$FixPort"
    if ($IntervalSec -le 0) { $IntervalSec = 30 }
    Write-Host ("[watch] target=" + $target + " interval=" + $IntervalSec + "s maxLoops=" + $MaxLoops + " (0 = until stopped; Ctrl+C to stop)")
    $last = ''
    $n = 0
    while ($true) {
      $n++
      $dev = & $Adb devices -l 2>&1
      $state = 'offline'
      foreach ($l in $dev) {
        $s = [string]$l
        if ($s -match ('^' + [regex]::Escape($target) + '\s+(device|offline|unauthorized)\b')) { $state = $Matches[1] }
      }
      if ($state -ne 'device') {
        & $Adb connect $target 2>&1 | Out-Null
        Start-Sleep -Milliseconds 1200
        $dev = & $Adb devices -l 2>&1
        $state = 'offline'
        foreach ($l in $dev) {
          $s = [string]$l
          if ($s -match ('^' + [regex]::Escape($target) + '\s+(device|offline|unauthorized)\b')) { $state = $Matches[1] }
        }
      }
      if ($state -eq 'device') { Save-State $target $FixPort }
      $stamp = (Get-Date).ToString('HH:mm:ss')
      if ($state -ne $last) {
        Write-Host ("[watch] " + $stamp + " state=" + $state)
        $last = $state
      } elseif ($MaxLoops -gt 0) {
        Write-Host ("[watch] " + $stamp + " state=" + $state)
      }
      if ($state -eq 'unauthorized') { Write-Host '[!] unauthorized: accept the prompt on the phone screen.' }
      if ($MaxLoops -gt 0 -and $n -ge $MaxLoops) { break }
      Start-Sleep -Seconds $IntervalSec
    }
  }

  # Reset a stale adb server / offline entry (inspired by phantom-droid -r), then reconnect the fixed port.
  'reset' {
    Disable-WarpIfNeeded
    Write-Host '[reset] adb kill-server'
    & $Adb kill-server 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 800
    Write-Host '[reset] adb start-server'
    & $Adb start-server 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
    Start-Sleep -Milliseconds 800
    $ip = ''
    try { $ip = Get-PhoneIp } catch { Write-Host ('[reset] no phone IP: ' + $_.Exception.Message) }
    if ($ip) {
      $target = "$ip`:$FixPort"
      Write-Host ("[reset] adb connect " + $target)
      & $Adb connect $target 2>&1 | ForEach-Object { Write-Host ('  ' + $_) }
      Start-Sleep -Milliseconds 1500
      $dev = & $Adb devices -l 2>&1
      $hit = @($dev | Where-Object { [string]$_ -match ('^' + [regex]::Escape($target) + '\s+device\b') })
      if ($hit.Count -gt 0) {
        Save-State $target $FixPort
        Write-Host ("[ok] connected " + $target)
      } else {
        Write-Host ('[!] ' + $target + ' not connected after reset. If the phone rebooted or Wireless debugging was toggled, the fixed port is gone: rerun -Action bootstrap (USB) or -Action fixport -Port <random port on phone>.')
      }
    }
  }

  # Thin phone-control wrappers (same idea as aow / tailshell): handy for scripts and AI agents.
  'tap' {
    if ($X -lt 0 -or $Y -lt 0) { throw 'tap needs -X <px> -Y <px>' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    & $Adb -s $serial shell input tap $X $Y 2>&1 | ForEach-Object { Write-Host $_ }
    Write-Host ("[ok] tap " + $X + " " + $Y + " -> " + $serial)
  }

  'swipe' {
    if ($X -lt 0 -or $Y -lt 0 -or $X2 -lt 0 -or $Y2 -lt 0) { throw 'swipe needs -X -Y -X2 -Y2 (pixel coordinates)' }
    if ($DurationMs -le 0) { $DurationMs = 300 }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    & $Adb -s $serial shell input swipe $X $Y $X2 $Y2 $DurationMs 2>&1 | ForEach-Object { Write-Host $_ }
    Write-Host ("[ok] swipe " + $X + "," + $Y + " -> " + $X2 + "," + $Y2 + " (" + $DurationMs + "ms) -> " + $serial)
  }

  'key' {
    if (-not $Key) { throw 'key needs -Key HOME|BACK|ENTER|POWER|MENU|VOLUME_UP|VOLUME_DOWN|WAKEUP|SLEEP|APP_SWITCH|TAB|DEL|SPACE or a raw KEYCODE_* name' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    $map = @{
      HOME = 'KEYCODE_HOME'; BACK = 'KEYCODE_BACK'; ENTER = 'KEYCODE_ENTER'; POWER = 'KEYCODE_POWER'
      MENU = 'KEYCODE_MENU'; VOLUME_UP = 'KEYCODE_VOLUME_UP'; VOLUME_DOWN = 'KEYCODE_VOLUME_DOWN'
      WAKEUP = 'KEYCODE_WAKEUP'; SLEEP = 'KEYCODE_SLEEP'; APP_SWITCH = 'KEYCODE_APP_SWITCH'
      TAB = 'KEYCODE_TAB'; DEL = 'KEYCODE_DEL'; SPACE = 'KEYCODE_SPACE'
    }
    $k = $Key.ToUpper()
    if ($map.ContainsKey($k)) { $k = $map[$k] }
    & $Adb -s $serial shell input keyevent $k 2>&1 | ForEach-Object { Write-Host $_ }
    Write-Host ("[ok] key " + $k + " -> " + $serial)
  }

  'text' {
    if (-not $Text) { throw 'text needs -Text "..." (ASCII text; spaces become %s)' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    # Android input text uses %s for spaces; wrap in single quotes for the device shell and escape embedded quotes.
    $safe = ($Text -replace ' ', '%s') -replace "'", "'\''"
    & $Adb -s $serial shell ("input text '" + $safe + "'") 2>&1 | ForEach-Object { Write-Host $_ }
    Write-Host ("[ok] text sent (" + $Text.Length + " chars) -> " + $serial)
  }

  'open' {
    if (-not $Url) { throw 'open needs -Url <https://... | package.name>' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    if ($Url -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') {
      $safe = $Url -replace '"', ''
      & $Adb -s $serial shell ("am start -a android.intent.action.VIEW -d `"" + $safe + "`"") 2>&1 | ForEach-Object { Write-Host $_ }
      Write-Host ("[ok] open url -> " + $serial)
    } elseif ($Url -match '^[A-Za-z0-9_.]+$') {
      & $Adb -s $serial shell monkey -p $Url -c android.intent.category.LAUNCHER 1 2>&1 | ForEach-Object { Write-Host $_ }
      Write-Host ("[ok] launch package " + $Url + " -> " + $serial)
    } else {
      throw 'open needs a URL (scheme://...) or a valid package name (letters, digits, dots, underscores)'
    }
  }

  'install' {
    if (-not $Apk -or -not (Test-Path -LiteralPath $Apk)) { throw 'install needs -Apk <path to apk>' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    Write-Host ("[install] " + $Apk + " -> " + $serial)
    & $Adb -s $serial install -r -g $Apk 2>&1 | ForEach-Object { Write-Host $_ }
  }

  'shell' {
    if (-not $Cmd) { throw 'shell needs -Cmd "..."' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    & $Adb -s $serial shell $Cmd 2>&1 | ForEach-Object { Write-Host $_ }
  }

  'screencap' {
    if (-not $Out) { throw 'screencap needs -Out <png path>' }
    $serial = Get-ConnectedSerial
    if (-not $serial) { throw 'no adb device connected; run -Action connect first' }
    & $Adb -s $serial shell screencap -p /data/local/tmp/_adb_shot.png | Out-Null
    & $Adb -s $serial pull /data/local/tmp/_adb_shot.png $Out 2>&1 | ForEach-Object { Write-Host $_ }
  }
}