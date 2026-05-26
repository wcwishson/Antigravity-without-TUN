# Antigravity without TUN

Use Google Antigravity on Windows with Clash/Mihomo, without turning on TUN mode.

This project is for people who already use Clash Verge, Mihomo, or another local Clash-compatible proxy, but cannot enable TUN because it breaks their internet, office VPN, intranet, or other network tools.

## Download and Use

1. Go to the latest GitHub release.
2. Download `AntigravityWithoutTun-win-x64.zip`.
3. Extract the ZIP.
4. Double-click `Install.cmd`.
5. Approve the Windows administrator prompt.
6. The installer will detect your local Clash/Mihomo proxy port.
7. Press Enter if the detected port looks right, or type the correct port.
8. Open Antigravity normally from your Desktop or Start Menu shortcut.

To remove everything, double-click `Uninstall.cmd`.

## What It Does

The installer:

- Finds your Antigravity installation.
- Detects your local Clash/Mihomo proxy port.
- Creates backups before changing anything.
- Installs a small local bridge process.
- Starts that bridge at Windows login.
- Updates Antigravity shortcuts so normal launching uses the helper.
- Creates a fallback shortcut named `Antigravity without TUN`.
- Provides rollback through `Uninstall.cmd`.

## What You Need

- Windows 10 or later.
- Google Antigravity already installed.
- Clash/Mihomo already running locally.
- Administrator permission during install.

You do not need to enable TUN mode.

## If Something Looks Wrong

Run `Uninstall.cmd` from the extracted folder. It removes the helper, stops the startup task, restores updated shortcuts, removes this project's hosts-file block, and restores the original Antigravity language server when possible.

Backups are kept under:

```text
%APPDATA%\AntigravityWithoutTun\backups
```

## Current Status

This is an early release. It is based on a workaround that fixed one real Windows + Clash Verge Rev + Antigravity setup.

It is intentionally narrow:

- Windows only.
- Antigravity only.
- Clash/Mihomo-style local proxy only.
- No TUN.
- No universal per-process proxying.

Please open an issue if it does not work on your machine. Include your Windows version, Antigravity version, Clash/Mihomo app, local proxy port, and the installer message you saw.

## Technical Appendix

The tool uses two helper components:

- `AgyProxyBridge`: listens on loopback port `443`, reads the TLS SNI hostname, and forwards selected Antigravity-related HTTPS traffic through your local proxy with HTTP `CONNECT`.
- `LanguageServerWrapper`: replaces Antigravity's `language_server.exe` with a wrapper that starts the original binary as `language_server.real.exe` while passing proxy environment variables and Antigravity proxy flags.

The installer also writes managed hosts-file entries for known Antigravity Google endpoints. It does not decrypt TLS traffic.

Known limitations:

- If Antigravity changes its backend domains, the hosts list may need updating.
- If another local program already uses `127.0.0.1:443`, install may fail.
- If Antigravity starts using direct IPs, QUIC/HTTP3-only traffic, or encrypted client hello, this approach may miss that traffic.
- This is not a replacement for tools like Proxifier or ProxiFyre.

## Build From Source

Developers can build the solution with:

```powershell
dotnet build AntigravityWithoutTun.sln
```

Create a user ZIP with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-release.ps1
```

The release ZIP is written to:

```text
artifacts\AntigravityWithoutTun-win-x64.zip
```
