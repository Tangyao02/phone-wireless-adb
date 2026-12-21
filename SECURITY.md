# Security policy

## What this tool does to your phone

- `adb tcpip 5555` (used by `fixport`, `bootstrap` and `verify`) makes the phone's `adbd` listen on TCP port 5555 on its network interfaces **until the phone reboots or wireless debugging is turned off**.
- Anyone who can reach that port on the same network and whose ADB key is authorized on the phone may install apps, read the screen, or run shell commands.
- Only use it on a trusted Wi-Fi / LAN, on your own phone hotspot, or over a private Tailscale network. Turn off 「开发者选项 → 无线调试」 when you are done, or run `adb usb` to switch `adbd` back to USB.

## What this tool does on your PC

- It only invokes local `adb`, `tailscale` and `warp-cli`. It does not make network connections itself and does not upload any data.
- When WARP is detected as `Connected` (and `-NoWarp` is not passed), it runs `warp-cli disconnect` because WARP's `100.64.0.0/10` range conflicts with Tailscale's `100.x` addresses.
- State is stored locally in `%USERPROFILE%\.phone-adb\last-phone.json`.

## Reporting a vulnerability

Please **do not** open a public issue for security problems. Use GitHub's private vulnerability reporting (Security tab → Report a vulnerability) or contact the maintainer via GitHub. Never include real device serials, IP addresses, tokens or personal data in reports, issues or screenshots.

This project is provided under the MIT License, without warranty. See [`LICENSE`](LICENSE).