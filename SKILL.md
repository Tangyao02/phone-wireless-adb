---
name: phone-wireless-adb-generic
description: 通用可移植版：任意 Android 11+ 手机 + 任意 Windows 电脑的无线调试 adb 一站式 SOP 与脚本。含新手从零接入（只有一根 USB 线 → 有线授权 → 装/登 Tailscale（可选）→ 钉固定端口 5555 → 拔线验收 wireless-only）、配对 / 连接 / 固定端口 / 装 APK / 跑 shell / 截屏、mDNS 发现（discover）/ 保活重连（watch）/ 重置重连（reset）、以及给脚本和 AI Agent 用的 tap / swipe / key / text / open。脚本只依赖 adb，Tailscale 与 WARP 均为可选且自动探测；不含任何特定机型、IP、用户名、盘符硬编码，靠 profile JSON 或命令行参数适配。
whenToUse: 新用户/新手第一次把手机交给电脑控制（之前从没做过 USB 调试或无线 adb、手里只有一根数据线）要照着做接入流程时用；或任意 Android 11+ 手机 + Windows 电脑要无线 adb 配对、连接、固定端口、截屏、装 APK、跑 shell、掉线保活重连、或让 Agent 点击/滑动/输入时用。
enabled: true
---

# 手机无线调试 ADB（通用可移植模板）

> 这份是给「任意手机 + 任意电脑」用的模板，**不含任何特定机器的事实**（IP、机型代号、用户名、盘符都没有写死）。
> 新手只看 §1 就能从一根数据线走到拔线后无线控制；会的人直接看 §3。

## 0. 它做什么 / 不做什么

- 做：从零接入（USB 有线 → 无线固定端口，`bootstrap` / `verify`）；`adb pair` 首次配对 → `adb connect` 连上随机端口 → `adb tcpip <端口>` 把无线调试钉成固定端口（默认 5555，重启手机前有效）→ 之后 `adb connect <IP>` 不带端口即可 → 装 APK / 跑 shell / 截屏。
- 不做：免 root 的「重启后仍固定端口」（Android 11+ 系统层面不提供，见 §6）；跨网段的端口扫描（慢且端口会变）。

## 1. 从零开始：新用户接入（只有一根 USB 数据线）

> 目标：**手机之前从没连过电脑** → 拔掉数据线后，电脑仍能无线控制手机。
> 先把 `profile.example.json` 复制为 `%USERPROFILE%\.phone-adb\profile.json`（可只填 `adbPath`，其余留空自动探测；下文 `$S` 指 `scripts\phone-adb-generic.ps1` 的路径）。

### 阶段 0：插线，建立有线连接（唯一需要动手的环节 ①②）

1. 手机：`设置 → 关于手机 → 连点「版本号」7 次` 打开开发者选项。
2. 手机：`设置 → 开发者选项` → 打开 **USB 调试**（小米/红米同时打开 **USB 调试（安全设置）**）。
3. 用**支持数据传输的数据线**把手机插到电脑（有的线只能充电）。
4. 📱 **人工步骤 ①**：手机弹「允许 USB 调试吗？」→ 勾选「一律允许」→ 允许（不点就一直是 `unauthorized`）。
5. 验收（电脑执行）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action status
   ```
   `adb devices -l` 里出现一行不带冒号的 serial + `device` 即通过。

### 阶段 1：有线下发无线前置（一条命令全做）

- 手机先连上 Wi-Fi（或手机开热点给电脑连）——脚本会读 `wlan0` 的 IP。
- 如果要**跨网/远程**控制（电脑和手机不在同一个 Wi-Fi）：在电脑和手机都装 Tailscale 并登录同一账号；📱 **人工步骤 ②**：手机上打开 Tailscale 登录、把开关拨到 ON。
- 电脑执行：
  ```powershell
  # 同一 Wi-Fi 的最短路径
  powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action bootstrap
  # 需要远程（Tailscale），顺带用 USB 装手机端 APK
  powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action bootstrap -WithTailscale -TailscaleApk C:\path\tailscale.apk
  ```
- `bootstrap` 按顺序做：查 USB 设备与授权 → 读手机 Wi-Fi IP（以及 Tailscale 在线安卓节点 IP）→ 可选装/提示 Tailscale → `adb -s <usb> tcpip 5555` → `adb connect <手机IP>:5555` → 看到 `[ok] wireless path is up: <IP>:5555`。
- ⚠️ 电脑和手机**不在同一个 Wi-Fi** 时（脚本能读到手机 Wi-Fi IP 但 connect 超时）：加 `-Ip <手机 Tailscale 100.x IP>`（两端都登录 Tailscale），或让电脑连手机热点。`tcpip` 那步已经生效，只是网络不通。
- 若提示 `phone is plugged in but NOT authorized` → 回到阶段 0 第 4 步；若提示 `no USB device found` → 按屏幕打印的 5 步检查。

### 阶段 2：拔线，验收「无线-only」

**物理拔掉 USB 数据线**，然后执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action verify
```

三条都要 `[PASS]`：
1. `[PASS] network device: <IP>:5555 ... service.adb.tcp.port=5555`（设备列表里不再有 USB 设备，只有 `<IP>:5555`）
2. `adb connect <手机IP>`（不带端口）能连上
3. 出现 `[PASS] wireless-only control verified`

### 阶段 3：交接给新用户

- 日常只用一条命令：`adb connect <手机IP>`（同 LAN 用局域网 IP；远程用 Tailscale `100.x` 的 IP，电脑开着 WARP 要先 `warp-cli disconnect`）。
- **手机重启后 5555 失效**，恢复两条路：① 再插一次数据线重跑 `-Action bootstrap`；② 在手机「开发者选项 → 无线调试」打开开关，看屏幕上的随机端口，`-Action connect -Port <随机口>` 后再 `-Action fixport`。所以数据线留作「重置线」。
- 两个必须人工的点只有：手机上的 USB 调试授权弹窗、手机上的 Tailscale 登录（仅远程需要）。其余脚本全包。

## 2. 前置条件（已经会开无线调试的人可直接看这里）

1. **手机**：Android 11 及以上；`设置 → 开发者选项 → 无线调试` 打开。
2. **网络**：手机与电脑在同一 Wi-Fi/局域网（直连最简单）；或两边都装 Tailscale 并登录同一账号（脚本自动从 `tailscale status` 取手机 100.x IP）；或手动给 `-Ip`。
3. **电脑**：装好 Android platform-tools（adb）。脚本查找顺序：`-AdbPath` → profile `adbPath` → PATH 里的 `adb` → 常见安装目录（`%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe` 等）。
4. **首次配对**（每台手机+每台电脑的组合只需一次；换电脑要重配）：
   - 手机「无线调试」页 → 点「使用配对码配对设备」→ 弹出 **6 位配对码 + IP:配对端口**（一次性，会过期）。
   - 注意：**配对端口 ≠ 连接端口**。连接端口看「无线调试」主页的「IP 地址和端口」。
5. **可选**：电脑装了 Cloudflare WARP 的话，它占 `100.64.0.0/10`，会吞掉 Tailscale 的 `100.x` 流量 → 脚本检测到 `Connected` 会自动 `warp-cli disconnect`；没装则跳过。

## 3. 三步上手（不走 USB 的无线路径）

先在技能目录填一份 profile（只填需要的字段；全用命令行参数也行）：

```powershell
# Windows 下复制模板（路径：%USERPROFILE%\.phone-adb\profile.json），或直接 -Profile 指向任意 json
mkdir "$env:USERPROFILE\.phone-adb" -Force
copy .\profile.example.json "$env:USERPROFILE\.phone-adb\profile.json"
# 最少填：ip（手机局域网 IP 或 Tailscale IP）；adb 不在 PATH 时再填 adbPath
```

```powershell
$S = "<本技能目录>\scripts\phone-adb-generic.ps1"

# ① 状态自检：看 adb 路径 / Tailscale 在线安卓节点 / WARP / 当前设备
powershell -NoProfile -ExecutionPolicy Bypass -File $S

# ② 首次配对（拿手机弹窗上的配对端口 + 6 位码，一次性，尽快）
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action pair -PairPort 37123 -Code 123456

# ③ 连接（-Port 换成手机「无线调试」主页「IP 地址和端口」里的端口；-Ip 可省则用 profile/tailscale）
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action connect -Port 42817

# ④ 钉固定端口 5555（已连上任意端口时；也可直接 -Port 42817 一步到位）
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action fixport
```

之后统一用 `adb connect <手机IP>`（不带端口）即可；脚本 `-Action connect` 不带 `-Port` 时也会先试固定端口。

## 4. 脚本动作表

| Action | 必填参数 | 做什么 |
|---|---|---|
| `status`（默认） | 无 | 打印 adb/tailscale/warp 探测结果、`adb devices -l`、当前设备型号/分辨率/`service.adb.tcp.port` |
| `bootstrap` | 无（USB 已插） | **新手从零**：查 USB/授权 → 读 Wi-Fi IP → 可选 Tailscale → `adb tcpip <FixPort>` → `adb connect <ip>:<FixPort>`；提示拔线后跑 `verify` |
| `verify` | 无 | **拔线后验收**：确认没有 USB 设备、`<ip>:<FixPort>` 是 `device`、`service.adb.tcp.port` 对、裸 `adb connect <ip>` 能连 |
| `pair` | `-PairPort` `-Code`（`-Ip` 可选） | `adb pair <ip>:<配对端口> <6位码>` |
| `connect` | `-Port`（手机屏幕上的随机口）；已固定后可不带 | `adb connect <ip>:<port>`，校验 `device`，写 `~/.phone-adb/last-phone.json` |
| `fixport` | 无（已连上）或 `-Port`（只有随机口时） | `adb tcpip <FixPort>` → disconnect → `adb connect <ip>:<FixPort>` → 校验 `device` + `service.adb.tcp.port` |
| `discover` | 无（`-Ip` 可选，按 IP 过滤） | 同局域网下 `adb mdns services` 找 `_adb-tls-connect._tcp` 并自动 `adb connect`（随机口；跨网/Tailscale 不适用，仍用固定口） |
| `watch` | 无（`-IntervalSec` 默认 30，`-MaxLoops` 默认 0=常驻，1=单次巡检） | 保活循环：目标 `<ip>:<FixPort>` 不是 `device` 就重连，只在状态变化时打印；适合常驻窗口/任务计划/cron |
| `reset` | 无 | `adb kill-server` → `adb start-server` → `adb connect <ip>:<FixPort>`（治 stale/offline 假连接） |
| `tap` | `-X` `-Y` | `input tap <X> <Y>`（像素坐标，分辨率用 `wm size` 看） |
| `swipe` | `-X` `-Y` `-X2` `-Y2`（`-DurationMs` 默认 300） | `input swipe` |
| `key` | `-Key HOME\|BACK\|ENTER\|POWER\|MENU\|VOLUME_UP\|VOLUME_DOWN\|WAKEUP\|SLEEP\|APP_SWITCH\|TAB\|DEL\|SPACE` 或 `KEYCODE_*`/数字 | `input keyevent` |
| `text` | `-Text "..."` | `input text`（ASCII，空格自动转 `%s`，单引号已转义） |
| `open` | `-Url <https://... 或 包名>` | 链接走 `am start -a android.intent.action.VIEW -d <url>`；合法包名走 `monkey -p <pkg> ... 1` 启动 App |
| `install` | `-Apk <路径>` | `adb install -r -g`（小米等机型可能弹「USB 安装」确认框，见 §7） |
| `shell` | `-Cmd "..."` | `adb shell "<Cmd>"` |
| `screencap` | `-Out <png 路径>` | 截屏并 pull 到本地 |

通用参数：`-Ip`、`-Port`、`-FixPort`（默认 5555）、`-Serial`（多设备时指定）、`-Model`（按 `adb devices -l` 行里的型号子串筛设备）、`-Profile`、`-AdbPath`、`-TailscalePath`、`-WarpCliPath`、`-NoWarp`、`-NoTailscale`、`-TryDisableWifiToggle`（可选，把 `adb_wifi_enabled` 设 0，部分 ROM 会自动改回 1，不计入成功判据）；`bootstrap` 专属：`-WithTailscale`（打印/引导 Tailscale 登录）、`-TailscaleApk <apk 路径>`（用 USB 顺手装手机端 Tailscale）。**命令行参数优先于 profile。**

## 5. profile JSON 字段（`profile.example.json`）

| 字段 | 说明 | 默认 |
|---|---|---|
| `adbPath` | adb.exe 绝对路径 | 空 = PATH / 常见目录自动找 |
| `tailscalePath` | tailscale.exe 路径 | 空 = PATH / 标准安装路径自动找 |
| `warpCliPath` | warp-cli.exe 路径 | 空 = PATH / 标准安装路径自动找 |
| `ip` | 手机 IP（局域网或 Tailscale） | 空 = 从 Tailscale 在线 android 节点取第一个 |
| `port` | 无线调试主页显示的连接端口（易变，建议留空每次传） | 0 |
| `model` | 机型子串过滤（多台安卓设备共用一台电脑时用，如 `Pixel`、`SM-S9180`） | 空 = 不筛，多设备取第一个并警告 |
| `serial` | 直接指定 adb serial（如 `192.168.1.50:5555`） | 空 |
| `fixedPort` | 固定端口 | 5555 |
| `noWarp` / `noTailscale` | 跳过 WARP / Tailscale 探测 | false |

状态文件：`%USERPROFILE%\.phone-adb\last-phone.json`（Windows）或 `~/.phone-adb/last-phone.json`，记录上次 serial 与 fixedPort。

## 6. 固定端口：原理、边界、判据

- **原理**：`adb -s <serial> tcpip 5555` 让手机上的 adbd 重启并监听 TCP 5555。**对无线连接直接发也有效，不需要插 USB**；执行后旧随机端口立刻失效，改连 `<ip>:5555`。
- **生命期**：重启手机后失效（`service.adb.tcp.port` 不持久）；部分 ROM 关闭「无线调试」开关也会失效。Android 14+ 的增强安全机制还可能在一段时间休眠或切换网络后停用无线调试/换端口（Android 17 对「始终允许」的网络有改善）。失效后重跑 `fixport` / `bootstrap` 即可；掉线先用 `-Action reset` 或 `-Action watch -MaxLoops 1` 判断是假连接还是端口真的没了。
- **能不能重启后还固定**：
  - 不 root：不能。Android 11+ 的无线调试端口由系统随机分配（30000–49999 区间），没有可写的持久化设置项。
  - 有 root：可改 `persist.adb.tcp.port` / `build.prop`（`service.adb.tcp.port=5555`）实现开机生效——本模板不覆盖 root 流程。
  - 不固定端口的两条官方替代：① mDNS 自动发现（`adb mdns services`，**仅同局域网可用**，跨 VPN/Tailscale 中继无效）；② Android 17 + 新版 adb 的 Wi-Fi 2.0 自动连接（旧系统没有）。
- **成功判据**（`verify` 自动校验）：`adb devices -l` 里 `<ip>:5555` 是 `device`；`getprop service.adb.tcp.port` = `5555`；`adb connect <ip>`（不带端口）成功；`adb kill-server` 后重新 `adb connect <ip>` 仍 `device`。
- **多会话冲突**：同一台手机同时被多个会话/工具操作时，任何一方执行 `adb tcpip <别的端口>` 都会把 5555 顶掉。发现 `adb devices -l` 出现别的随机口 → 重跑一次 `fixport`；共享环境里约定统一用 5555。
- **速度预期**：跨公网中继（如 Tailscale DERP）时 `adb pull` 可能只有几十 KB/s，大文件截屏慢是正常的；同局域网可达数 MB/s。

## 7. 排错表

| 现象 | 原因 | 处理 |
|---|---|---|
| `adb.exe not found` | adb 不在 PATH、也不在常见目录 | 装 platform-tools，或 `-AdbPath`，或写 profile `adbPath` |
| `phone is plugged in but NOT authorized` | 手机上没点「允许 USB 调试」 | 解锁手机勾选「一律允许」点允许，重跑 |
| `no USB device found` | 没开 USB 调试 / 充电线 / 没装驱动 | 按 `bootstrap` 打印的 5 步做；换一条数据线 |
| `phone has no Wi-Fi IP (wlan0)` | 手机没连 Wi-Fi | 手机连 Wi-Fi 或开热点给电脑；或改用 Tailscale 后 `-Ip` 传 100.x |
| `No -Ip given and Tailscale is not available` | 没传 IP 且本机没装 Tailscale | 传 `-Ip <手机IP>` 或 profile 填 `ip` |
| `No online Android peer found in "tailscale status"` | 手机没开 Tailscale / 不同账号 / 断网 | 手机端检查 Tailscale，或直接 `-Ip` 用局域网 IP |
| `connection refused` / 超时 / `100.x` 全不通 | 电脑开着 WARP 抢占 100.64.0.0/10；或手机端口已变 | `warp-cli disconnect`；端口以手机屏幕当前显示为准重新 `connect` |
| `unauthorized`（无线） | 手机上没点授权弹窗 | 解锁手机点允许后重试 |
| `failed to pair` / 配对失败 | 配对码或配对端口过期（一次性） | 重新点「使用配对码配对设备」拿新的码和端口，立刻执行 `pair` |
| `connect` 被拒 | 用了配对端口而不是连接端口；或无线调试开关重开过 | 看「无线调试」主页的「IP 地址和端口」 |
| 装 APK 报 `INSTALL_FAILED_USER_RESTRICTED` | 小米 HyperOS 的「USB 安装」确认弹窗 8 秒倒计时自动拒绝 | 同一条命令里轮询 `dumpsys window | grep mCurrentFocus`，命中 `AdbInstallActivity` 时自动点「继续安装」；或手动在手机上关掉「USB安装需确认」 |
| `fixport not confirmed` | `tcpip` 后 4 秒没起来 / 被别的会话顶掉 | 再跑一次 `fixport`；`adb devices -l` 看有没有别的随机口 |
| `verify` 提示 USB 仍在 | 还没拔线 | 物理拔掉数据线再跑 `verify` |
| 重启手机后连不上 5555 | `adb tcpip` 不持久 | 插 USB 重跑 `bootstrap`；或无线调试页拿随机口 `connect` 后再 `fixport` |
| `discover` 看不到任何服务 | PC 与手机不在同一 Wi-Fi / 没开无线调试页 / 走的是 Tailscale | 同 LAN 才用 mDNS；跨网用 `-Action connect`（固定口）
| 设备显示 `offline` 假连接、重连无效 | adb server 状态陈旧 | `-Action reset`（`adb kill-server` 后重连固定口）
| 掉线后不想人工重连 | 手机休眠/切网导致连接断 | `-Action watch`（常驻）或 `-Action watch -MaxLoops 1`（任务计划定时巡检）
| `tap`/`swipe` 坐标不对 | 用了别台设备的分辨率 | 先 `-Action status` 看 `wm size`，按真实像素传 `-X -Y` |

## 8. 换一台手机 / 换一台电脑，最少要改什么

1. **电脑**：装 adb（PATH 里或 profile 填 `adbPath`）；可选装 Tailscale（不装就填 `ip`）。
2. **手机**：新用户走 §1 的 `bootstrap`；已开无线调试的直接 `pair` → `connect`。
3. **多设备**：profile 填 `model`（型号子串）或每次 `-Serial`。
4. **小米/红米**：注意「USB 安装」确认弹窗；华为/荣耀/OPPO 注意 USB 连接模式选「传输文件」。
5. 换手机后固定端口一样是 5555（adb 官方默认口）；想用别的端口传 `-FixPort`。

## 9. 安全边界（重要）

- `adb tcpip 5555` 会让手机在网络接口上监听 5555 端口：**同一网络内任何能连到该端口的人**（在已授权的前提下）都可以安装应用、读屏、执行 shell。只在可信 Wi-Fi 或自己的 Tailscale 网络里开启；不用时在手机「开发者选项 → 无线调试」关掉开关，或执行 `adb usb` 把 adbd 切回 USB。
- 不要把 `%USERPROFILE%\.phone-adb\profile.json`、`last-phone.json`、设备 serial、内网 IP / Tailscale IP 提交到公开仓库或贴到 issue 里。
- 脚本只调用本机的 `adb` / `tailscale` / `warp-cli`，自身不联网、不上传任何数据；WARP 断开仅在检测到 `Connected` 且未传 `-NoWarp` 时执行。
- 换机/公共电脑用完建议 `adb disconnect` 并在手机上「撤销 USB 调试授权」。

## 10. 调研来源（固定端口结论依据）

- Android 官方 adb 文档（无线调试 / `adb tcpip` / Wi-Fi 2.0）：https://developer.android.com/tools/adb
- ADB Over Wi-Fi on Windows (Android 11+) 端口变化问题：https://www.tutorialpedia.org/blog/adb-over-wi-fi-android-11-on-windows-how-to-keep-a-fixed-port-or-connect-automatically/
- adb tcpip 与无线调试开关冲突经验：https://dev.to/alsrkal/adb-tcpip-kept-breaking-my-android-wireless-debugging-so-i-built-a-tool-that-never-uses-it-dd5
- 小众软件论坛：真机 adb 无线调试端口每次变：https://meta.appinn.com/t/topic/31669/6
- CSDN：adb 网络连接重启失效与 root 持久化：https://blog.csdn.net/ezconn/article/details/103358710