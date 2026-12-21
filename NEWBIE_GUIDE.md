# 新手教程：只有一根数据线，把手机交给电脑无线控制

> 适用：从来没在手机上开过 USB 调试、没用过 adb 的人。目标是从「手机插线」走到「拔线后电脑还能无线控制手机」。
> 配套：`SKILL.md`（完整说明）、`scripts/phone-adb-generic.ps1`（脚本）、`profile.example.json`（配置模板）。
> 下文 `$S` 指 `scripts\phone-adb-generic.ps1` 的完整路径。

## 你只需要准备 3 样

1. 一台 Windows 电脑（装好 adb，或让脚本/Agent 帮你装）。
2. 一根**能传数据**的 USB 线（很多充电线只能充电，插上电脑没反应就换一根）。
3. 手机：Android 11 及以上。

## 流程总览（5 步）

| 步骤 | 谁做 | 做什么 | 通过标志 |
|---|---|---|---|
| 0. 开 USB 调试 | 你（手机点 2 下） | 开发者选项 → USB 调试（小米系再开「USB 调试（安全设置）」） | 电脑 `adb devices` 出现 `device` |
| 1. 插线授权 | 你（手机点 1 下）📱 | 插数据线 → 弹窗点「一律允许」+ 允许 | `adb devices -l` 有一行不带冒号的 serial + `device` |
| 2. 一条命令配好无线 | 电脑（脚本） | `-Action bootstrap`：读手机 IP → `adb tcpip 5555` → `adb connect IP:5555` | 看到 `[ok] wireless path is up` |
| 3. 拔线验收 | 你拔线 + 电脑跑脚本 | 拔掉数据线 → `-Action verify` | 三条 `[PASS]`，最后 `wireless-only control verified` |
| 4. 日常使用 | 电脑 | `adb connect <手机IP>` | 一条命令连上 |

**全程只有 2 个地方必须人动手**：手机上的「允许 USB 调试」弹窗；如果要跨网远程控制，手机上还要点一次 Tailscale 登录并把开关拨到 ON。其余脚本全包。

## 一步步做

### 第 0 步：打开 USB 调试（手机）

1. `设置 → 关于手机` → 连点「版本号」7 次（会提示"您已处于开发者模式"）。
2. 返回 `设置 → 开发者选项` → 打开 **USB 调试**。
3. 小米 / 红米再加开一个 **USB 调试（安全设置）**（否则装 APK 会被拦）。

### 第 1 步：插线 + 授权

1. 用数据线把手机插到电脑。
2. 手机屏幕会弹「允许 USB 调试吗？」→ 勾选 **一律允许** → 点 **允许**。
   （没弹窗就拔了重插，或把通知栏下拉看有没有"正在通过 USB 充电"，改成「传输文件」模式。）
3. 电脑上验证：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action status
   ```
   看到类似这样一行就对了（serial 不带冒号 = USB）：
   ```
   ABC1234567   device product:xxx model:XXX device:xxx
   ```
   如果是 `unauthorized`，回第 2 步点允许。

### 第 2 步：一条命令配好无线

先确认手机连上了 Wi-Fi（要跨网远程则手机和电脑都装 Tailscale 并登录同一账号、手机端开关打开）。

```powershell
# 同一个 Wi-Fi 的最短路径
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action bootstrap

# 需要跨网远程（顺带用 USB 装手机端 Tailscale APK，再在手机上点登录）
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action bootstrap -WithTailscale -TailscaleApk C:\path\tailscale.apk
```

脚本会依次打印 `[step1]`…`[step5]`，最后看到：
```
[ok] wireless path is up: 192.168.x.x:5555 (service.adb.tcp.port=5555)
[next] UNPLUG the USB cable now, then run:  -Action verify
```

如果报 `phone is plugged in but NOT authorized` → 回第 1 步点允许；`no USB device found` → 按屏幕打印的 5 步检查（十有八九是没开 USB 调试或线只能充电）。
如果 `[step5] adb connect` 超时（`wireless connect not confirmed`）→ 说明电脑和手机不在同一个 Wi-Fi：让电脑连手机热点，或两端都登录 Tailscale 后加 `-Ip <手机 100.x IP>` 重跑 `bootstrap`（`tcpip` 那步已经生效，不用重来）。

### 第 3 步：拔线验收

**把 USB 线拔掉**，然后：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File $S -Action verify
```

三条全 `[PASS]` 即成功：
```
[PASS] network device: 192.168.x.x:5555 model=... service.adb.tcp.port=5555
[PASS] adb connect 192.168.x.x works -> 192.168.x.x:5555 is device
[PASS] wireless-only control verified. Day-to-day command: adb connect <phone IP>
```

### 第 4 步：日常使用 & 以后掉线怎么办

- 日常：`adb connect <手机IP>`；同 Wi-Fi 用局域网 IP（如 `192.168.x.x`），远程用 Tailscale 的 `100.x` 地址。
- **手机重启后固定端口会失效**（Android 11+ 不 root 没法永久记住），两条恢复路：
  1. 再插一次数据线，重跑 `-Action bootstrap`（约 20 秒）；
  2. 不插线：手机「设置 → 开发者选项 → 无线调试」打开，把屏幕上「IP 地址和端口」的随机端口传给 `-Action connect -Port <随机口>`，再跑 `-Action fixport` 钉回 5555。
- 所以那根数据线请留着，当「重置线」。

## 常见问题

**Q：为什么要钉 5555？直接用无线调试显示的端口不行吗？**
A：无线调试每次开关或重启都会换一个 30000–49999 的随机端口，每次都要看屏幕。`adb tcpip 5555` 把端口钉成 adb 官方默认口 5555，之后 `adb connect <IP>` 不带端口就行。

**Q：同 Wi-Fi 和跨网远程怎么选？**
A：同一个 Wi-Fi 最简单，不需要装任何额外软件；跨网才需要 Tailscale（两边登录同一账号）。跨网时数据经过中继，速度慢（截屏可能要一两分钟），大文件建议同网或走 USB。

**Q：电脑上开着 VPN / 代理连不上？**
A：如果开着 Cloudflare WARP，它会占用 `100.64.0.0/10` 网段、把 Tailscale 的 100.x 流量吞掉——脚本会自动 `warp-cli disconnect`。其他代理同理，先关掉再试。

**Q：手机是小米/红米，装 App 时提示失败？**
A：会弹「USB 安装」确认框，8 秒不点就自动拒绝（报 `INSTALL_FAILED_USER_RESTRICTED`）。在手机上关掉「USB 安装需确认」，或让脚本/Agent 自动点「继续安装」。

**Q：我电脑上的 adb 在哪？脚本说找不到？**
A：装 Android platform-tools 并把目录加进 PATH；或在 `%USERPROFILE%\.phone-adb\profile.json` 里填 `"adbPath": "C:\\...\\adb.exe"`，或每次加 `-AdbPath <路径>`。

## 一句话交给 AI

> 「我是新手，手机用数据线插在电脑上了。按 `phone-wireless-adb-generic` 技能的新手流程（§1）带我把手机配成无线控制：该我点的告诉我点哪里，其余你来做，最后用 `-Action verify` 给我验收结果。」

## 你最后会得到什么

- 拔掉数据线后电脑仍能：装 APK、跑 shell 命令、截屏、看设备信息。
- 一条 `adb connect <手机IP>` 的日常连接命令。
- 一条已知的恢复路径（重启手机后插线重跑 `bootstrap`），不需要重新学。