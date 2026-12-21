# phone-wireless-adb

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Tangyao02/phone-wireless-adb)](https://github.com/Tangyao02/phone-wireless-adb/releases)
[![Platform](https://img.shields.io/badge/platform-Windows%20%C2%B7%20PowerShell%205.1%2B-blue)](#requirements)
[![Stars](https://img.shields.io/github/stars/Tangyao02/phone-wireless-adb)](https://github.com/Tangyao02/phone-wireless-adb/stargazers)

One-stop **Android wireless ADB for Windows** (PowerShell 5.1 / 7): from a single USB cable to a pinned wireless port (default `5555`), then pair / connect / fixport / install APK / shell / screencap — with optional [Tailscale](https://tailscale.com/) and Cloudflare WARP awareness. Ships as a portable script + an AI-agent-ready skill (`SKILL.md` + newbie guide).

> 中文简介：给任意 Android 11+ 手机 + Windows 电脑用的无线调试 ADB 工具。只有一根 USB 线的新手可以一条命令 `bootstrap` 完成「有线授权 → 钉固定端口 5555 → 拔线 `verify` 无线验收」；已会无线调试的人用 `pair → connect → fixport` 三步。脚本只依赖 adb，不写死任何机型 / IP / 用户名 / 盘符。

## Why

Android 11+ 的「无线调试」每次开关或重启都会分配 **30000–49999 的随机端口**，每次都要看手机屏幕。`adb tcpip 5555` 可以把 adbd 钉到固定口 5555，之后 `adb connect <手机IP>` 不带端口即可。本项目把这件事连同新手引导、Tailscale 远程、验收检查、装 APK / shell / 截屏封装成一个零依赖的 PowerShell 脚本。

## Features

- **`bootstrap`** — 新用户只有一根 USB 线：检查 USB 授权 → 读手机 `wlan0` IP → 可选安装/引导登录 Tailscale → `adb tcpip <port>` → `adb connect <ip>:<port>` → 校验 `service.adb.tcp.port`
- **`verify`** — 拔线后验收：必须无 USB 设备、`<ip>:5555` 为 `device`、`service.adb.tcp.port=5555`、裸 `adb connect <ip>` 可连
- **`fixport`** — 把已连接的随机端口重钉为固定端口（默认 5555，`-FixPort` 可改）
- **`pair` / `connect`** — 首次配对与连接（端口只认手机屏幕）
- **`discover`** — 同 Wi-Fi 下用 `adb mdns services` 自动发现无线调试的随机端口并连接（跨网/Tailscale 仍走固定口）
- **`watch`** — 保活守护循环：固定口掉线自动 `adb connect` 重连；`-MaxLoops 1` 为单次巡检（适合任务计划/cron），`-IntervalSec` 调间隔
- **`reset`** — `adb kill-server` → `start-server` → 重连固定口，专治 stale/offline 假连接
- **`tap` / `swipe` / `key` / `text` / `open`** — 给脚本和 AI Agent 用的手机控制一行命令（点击、滑动、按键、输入、开链接/开 App）
- **`install` / `shell` / `screencap` / `status`** — 日常操作与自检
- **自动探测** adb / Tailscale / WARP：没有 Tailscale 用局域网 IP，没有 WARP 跳过；WARP 为 `Connected` 时自动 `warp-cli disconnect`（会占用 `100.64.0.0/10` 吞掉 Tailscale 流量；可 `-NoWarp` 关闭）
- **多设备**：`-Model <型号子串>` 或 `-Serial <serial>` 过滤；`-Profile <json>` / `%USERPROFILE%\.phone-adb\profile.json` 保存本机配置
- **AI Agent Skill**：`SKILL.md` 自带 YAML frontmatter，可整个目录放进 Claude / 其他支持 Agent Skills 的技能的目录直接用

## Requirements

| 项目 | 要求 |
|---|---|
| 电脑 | Windows 10/11，PowerShell 5.1 或 7+ |
| 手机 | Android 11+（API 30+），开启开发者选项 |
| adb | Android platform-tools（PATH 中，或 profile 填 `adbPath`，或 `-AdbPath`） |
| 网络 | 同 Wi-Fi / 局域网；跨网远程可选装 Tailscale（电脑 + 手机登录同一账号） |
| 可选 | Cloudflare WARP（仅自动断开用），Tailscale APK（`bootstrap -WithTailscale -TailscaleApk` 通过 USB 安装） |

## Quick start

```powershell
# 0) 取脚本（Windows 自带 PowerShell 即可）
git clone https://github.com/Tangyao02/phone-wireless-adb.git
cd phone-wireless-adb

# 1) 状态自检（自动找 adb / tailscale / warp，列出设备）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\phone-adb-generic.ps1

# 2) 新用户：手机开 USB 调试 → 数据线插电脑 → 手机上点「允许 USB 调试」
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\phone-adb-generic.ps1 -Action bootstrap

# 3) 拔掉 USB 线，验收无线可独立工作
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\phone-adb-generic.ps1 -Action verify

# 4) 日常
adb connect <手机IP>
```

已经开过「无线调试」的人（不走 USB）：

```powershell
# 手机：开发者选项 → 无线调试 → 使用配对码配对设备（拿配对端口 + 6 位码）
.\scripts\phone-adb-generic.ps1 -Ip 192.168.1.50 -Action pair -PairPort 37123 -Code 123456
# 手机：无线调试主页的「IP 地址和端口」里的连接端口
.\scripts\phone-adb-generic.ps1 -Ip 192.168.1.50 -Action connect -Port 42817
# 钉固定端口 5555
.\scripts\phone-adb-generic.ps1 -Ip 192.168.1.50 -Action fixport
```

完整新手图文步骤见 [`NEWBIE_GUIDE.md`](NEWBIE_GUIDE.md)；原理、排错、换机清单见 [`SKILL.md`](SKILL.md)。

## Actions

| Action | 参数 | 说明 |
|---|---|---|
| `status`（默认） | — | 探测 adb/tailscale/warp、`adb devices -l`、当前设备型号/分辨率/`service.adb.tcp.port` |
| `bootstrap` | `-WithTailscale` `-TailscaleApk <apk>` | 新用户 USB → 无线固定端口 |
| `verify` | — | 拔线后验收无线-only |
| `pair` | `-PairPort` `-Code` | `adb pair <ip>:<port> <code>` |
| `connect` | `-Port`（已固定可省） | `adb connect` 并校验 `device` |
| `fixport` | `-Port`（可选） | `adb tcpip <FixPort>` → 重连 → 校验 |
| `discover` | `-Ip`（可选，过滤） | 同局域网 mDNS 找 `_adb-tls-connect._tcp` 并自动连接随机端口 |
| `watch` | `-IntervalSec`（默认 30）`-MaxLoops`（0=常驻，1=单次巡检） | 守护循环：固定口掉线自动重连，状态变化才打印 |
| `reset` | — | `adb kill-server` → `start-server` → 重连固定口 |
| `tap` | `-X` `-Y` | `input tap`（像素坐标） |
| `swipe` | `-X` `-Y` `-X2` `-Y2` `-DurationMs`（默认 300） | `input swipe` |
| `key` | `-Key HOME\|BACK\|ENTER\|POWER\|...` 或 `KEYCODE_*` | `input keyevent` |
| `text` | `-Text "..."` | `input text`（ASCII，空格自动转 `%s`） |
| `open` | `-Url <https://... \| 包名>` | 打开链接（VIEW intent）或启动 App |
| `install` | `-Apk <path>` | `adb install -r -g` |
| `shell` | `-Cmd "..."` | `adb shell` |
| `screencap` | `-Out <png>` | 截屏并 pull |

通用参数：`-Ip` `-Port` `-FixPort`（默认 5555）`-Serial` `-Model` `-Profile` `-AdbPath` `-TailscalePath` `-WarpCliPath` `-NoWarp` `-NoTailscale` `-TryDisableWifiToggle`。**命令行参数优先于 profile。**

## Profile

复制 `profile.example.json` 到 `%USERPROFILE%\.phone-adb\profile.json`，只填需要的字段（或 `-Profile <path>` / 环境变量 `PHONE_ADB_PROFILE`）：

```json
{
  "adbPath": "",
  "tailscalePath": "",
  "warpCliPath": "",
  "ip": "192.168.1.50",
  "port": 0,
  "model": "",
  "serial": "",
  "fixedPort": 5555,
  "noWarp": false,
  "noTailscale": false
}
```

状态文件：`%USERPROFILE%\.phone-adb\last-phone.json`（上次 serial / fixedPort）。

## Limits & notes

- **重启手机后 5555 失效**：`adb tcpip` 不持久（不 root 无法开机生效）。恢复：插 USB 重跑 `bootstrap`，或在手机无线调试页拿随机端口 `connect -Port <port>` 再 `fixport`。
- **Android 14+ 增强安全**：除了重启，长时间休眠 / 切换网络后系统也可能停用无线调试或换掉端口（Android 17 对「始终允许的网络」有改善）。固定口掉了先跑 `-Action reset` 或 `-Action watch -MaxLoops 1`，仍不行就按上面重启后的恢复路径处理。
- **必须人工的两步**：手机 USB 调试授权弹窗；跨网时手机端 Tailscale 登录。
- **多会话冲突**：同一台手机多个会话时，任何一方 `adb tcpip <别的端口>` 会顶掉 5555，重跑 `fixport` 即可。
- **跨网慢**：经 Tailscale DERP 中继时 `adb pull` 可能只有几十 KB/s；同局域网可达数 MB/s。
- **不同 ROM**：小米 / 红米装 APK 可能弹「USB 安装」确认框（8 秒自动拒绝）；华为 / 荣耀 / OPPO 需把 USB 模式设为「传输文件」。
- **安全**：`adb tcpip 5555` 会让 5555 端口暴露在当前网络里，**只在可信 Wi-Fi 或自己的 Tailscale 网络使用**，不用时关掉手机「无线调试」。详见 [`SECURITY.md`](SECURITY.md)。

## Ecosystem: what we learned from neighbours

| Project | What it does well | What this repo borrowed (ideas only, no code copied) |
|---|---|---|
| [Smooth-E/wireless-adb-switch](https://github.com/Smooth-E/wireless-adb-switch) | Phone-side widget/QS tile to toggle wireless debugging (root/Shizuku), zh-CN README | Keep docs bilingual with a concise 中文简介; phone-side companion app is out of scope for a PC script |
| [mouldybread/adb-auto-enable](https://github.com/mouldybread/adb-auto-enable) | No-root auto re-enable on every boot + fixed 5555, web UI on the phone | Documented Android 14+ enhanced-security behaviour (port may be randomized after sleep/reboot); trusted-network warning carried in README / SECURITY |
| [m-awadi/phantom-droid](https://github.com/m-awadi/phantom-droid) | Watchdog auto-reconnect, mDNS + port discovery, port persistence, `-r` reset, pairing wizard | `-Action watch` (keep-alive loop / one-shot ensure), `-Action discover` (mDNS), `-Action reset` (stale server), state file remembers the last working serial |
| [m00sfett/KeepADB](https://github.com/m00sfett/KeepADB) | Keep-alive service, fixed TCP port, mDNS discovery, plain-TCP security caveat | Fixed-port + keep-alive combo; “fixed port is unencrypted TCP → trusted networks only” wording |
| [theabbie/tailshell](https://github.com/theabbie/tailshell) | Turns a Tailscale-paired phone into an AI-agent tool (screen, tap, swipe, type, shell) | Agent-friendly one-liners: `tap` / `swipe` / `key` / `text` / `open` on top of the same wireless transport; docs stress “the connection is the credential” |
| [KaustubhPatange/aow](https://github.com/KaustubhPatange/aow) | Multi-device CLI, screenshots, deep links, helpful error hints | `open` (deep link / launch package) and clearer failure hints |
| [lx200916/ADB_Pair_Go](https://github.com/lx200916/ADB_Pair_Go) | QR-code pairing like Android Studio (Sixel) | On the roadmap; pairing-code flow stays the dependency-free default |
| [Palccod/adb-wireless-tui](https://github.com/Palccod/adb-wireless-tui) | Interactive pairing wizard, remembers last IP/port | Non-interactive script keeps the wizard in `NEWBIE_GUIDE.md` + `bootstrap`; parameters can be entered step by step |
| [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy) (`--tcpip`) | Screen mirroring + control baseline | This script is the transport/bootstrap layer that scrcpy and other tools can reuse (`adb connect <ip>` afterwards) |

## Use as an AI Agent Skill

把整个目录复制到你的 Agent skills 目录（例如 Claude Code 的 `~/.claude/skills/phone-wireless-adb/`），然后把下面这句丢给 Agent：

> 我是新手，手机用数据线插在电脑上了。按 `phone-wireless-adb` 技能的新手流程（§1）带我把手机配成无线控制：该我点的告诉我点哪里，其余你来做，最后用 `-Action verify` 给我验收结果。

## Repo layout

```
phone-wireless-adb/
├─ README.md                  # 本文件
├─ SKILL.md                   # 完整说明书（原理 / 动作表 / 排错 / 换机适配 / 安全边界）
├─ NEWBIE_GUIDE.md            # 新手单页：一根 USB 线到无线控制
├─ scripts/phone-adb-generic.ps1   # 全部逻辑，纯 ASCII，PS 5.1/7 兼容
├─ profile.example.json       # 配置模板
├─ SECURITY.md / CONTRIBUTING.md / CODE_OF_CONDUCT.md
└─ LICENSE                    # MIT
```

## License

[MIT](LICENSE) © 2026 Tangyao02

---

### English summary

A zero-dependency PowerShell helper for **wireless ADB on Windows** with any Android 11+ phone. `bootstrap` takes you from a USB cable to a pinned TCP port (`5555`) and `verify` proves wireless-only control after unplugging; `fixport` re-pins a random wireless-debugging port; `discover` (mDNS, same LAN), `watch` (keep-alive reconnect), `reset` (stale server), `tap` / `swipe` / `key` / `text` / `open` (agent-friendly control), plus `pair` / `connect` / `install` / `shell` / `screencap` cover daily use. Tailscale and Cloudflare WARP are optional and auto-detected. No model, IP, username, or drive letter is hard-coded — configure via CLI flags or a profile JSON. Includes a skill (`SKILL.md`) for AI agents and a step-by-step newbie guide (`NEWBIE_GUIDE.md`, Chinese). MIT licensed.