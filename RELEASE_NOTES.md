# Release Notes

## v0.1.0 - First Public Preview

This is the first public preview of Antigravity without TUN.

It is meant for Windows users who:

- Use Google Antigravity.
- Use Clash/Mihomo locally.
- Cannot enable TUN mode because it breaks internet access, VPN, intranet, or other network tools.

### How to Use

1. Download `AntigravityWithoutTun-win-x64.zip`.
2. Extract it.
3. Double-click `Install.cmd`.
4. Approve the Windows administrator prompt.
5. Confirm the detected Clash/Mihomo proxy port.
6. Launch Antigravity normally from Desktop or Start Menu.

To undo the installation, double-click `Uninstall.cmd`.

### What Is Included

- Click-to-run installer and uninstaller.
- Automatic Clash/Mihomo local proxy port detection.
- Backup before changing hosts file or Antigravity language server.
- Hidden bridge startup task.
- Existing Antigravity shortcut retargeting.
- Fallback desktop shortcut named `Antigravity without TUN`.
- Release ZIP with bundled Windows x64 helper binaries.

### Important Notes

This is an early preview. It does not enable TUN and it is not a universal per-process proxy. It only targets the Antigravity no-TUN login/networking problem with a local Clash/Mihomo proxy.

If anything breaks, run `Uninstall.cmd` first.

### Known Limitations

- Windows only.
- Requires administrator permission during install.
- Requires Clash/Mihomo or compatible local proxy to already be running.
- Assumes Antigravity still uses the known Google backend domains included in this release.
- May fail if another local app is already using loopback port `443`.
