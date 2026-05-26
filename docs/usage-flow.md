# Usage Flow

This document describes how a Windows user with Antigravity already installed uses the release ZIP.

## Normal User Flow

1. User confirms Clash/Mihomo is already running.
2. User downloads and extracts `AntigravityWithoutTun-win-x64.zip`.
3. User double-clicks `Install.cmd`.
4. Windows asks for administrator permission.
5. Installer finds Antigravity.
6. Installer detects the likely local Clash/Mihomo proxy port.
7. User presses Enter to accept the detected port, or types a different port.
8. Installer checks whether the proxy port is reachable.
9. Installer checks whether loopback port `443` is available.
10. Installer creates backups before changing anything.
11. Installer installs the bridge and language-server wrapper.
12. Installer updates normal Antigravity shortcuts when it can find them.
13. Installer creates a fallback desktop shortcut named `Antigravity without TUN`.
14. User launches Antigravity normally from Desktop or Start Menu.

## Rollback Flow

1. User double-clicks `Uninstall.cmd`.
2. Windows asks for administrator permission.
3. Uninstaller stops the bridge.
4. Uninstaller removes the startup task.
5. Uninstaller removes this project's hosts-file block.
6. Uninstaller restores retargeted Antigravity shortcuts.
7. Uninstaller restores the original Antigravity language server when possible.

Backups are kept under:

```text
%APPDATA%\AntigravityWithoutTun\backups
```

## What the Tool Does Not Do

- It does not enable Clash/Mihomo TUN mode.
- It does not replace Clash/Mihomo.
- It does not decrypt or inspect HTTPS content beyond reading the TLS SNI hostname.
- It does not provide universal per-process routing.
