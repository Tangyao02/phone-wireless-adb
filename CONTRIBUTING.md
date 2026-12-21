# Contributing

Thanks for taking a look! Issues and pull requests are welcome.

## Before you open an issue

1. Run `.\scripts\phone-adb-generic.ps1 -Action status` and include the output — **remove your device serial, IP addresses, hostnames and any account names first**.
2. Check the troubleshooting table in [`SKILL.md`](SKILL.md) §7 and the FAQ in [`NEWBIE_GUIDE.md`](NEWBIE_GUIDE.md).
3. Tell us: phone model + Android version, Windows version, PowerShell version, connection type (USB / same Wi-Fi / Tailscale), and the exact command + error text.

## Pull requests

- Keep `scripts/phone-adb-generic.ps1` **pure ASCII** — Windows PowerShell 5.1 reads BOM-less `.ps1` files as ANSI, so non-ASCII characters break parsing.
- Keep it dependency-free: only `adb`, plus optional `tailscale` / `warp-cli`.
- Do not hard-code device models, IPs, usernames, drive letters or personal paths. Put configurable values in `profile.example.json` / CLI parameters.
- Test on PowerShell 5.1 if you can (`powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\phone-adb-generic.ps1 -Action status`).
- Update `SKILL.md` (action table / troubleshooting) and `README.md` if behaviour or parameters change.
- Do not commit real device serials, IPs, `profile.json`, `last-phone.json`, APKs or screenshots.

## Security

Please report security problems privately — see [`SECURITY.md`](SECURITY.md).

By contributing you agree that your contributions are licensed under the MIT License.