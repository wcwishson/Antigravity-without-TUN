# Compatibility Notes

## Known Working Shape

The local prototype worked on one Windows machine with:

- Antigravity 2.x installed under `%LOCALAPPDATA%\Programs\Antigravity`.
- Clash Verge Rev exposing a local mixed port on `127.0.0.1:47397`.
- Clash TUN disabled.
- A separate VPN/corporate adapter present.

## Portable Pieces

- Forwarding HTTPS by reading TLS SNI and issuing an HTTP `CONNECT` request to a local proxy.
- Passing proxy environment variables to the Antigravity language server.
- Starting helper processes at logon or before launching Antigravity.

## Environment-Specific Pieces

- Local proxy port.
- Antigravity install path.
- Antigravity backend domain list.
- Whether loopback port `443` is already occupied.
- Whether the user has admin rights.
- Whether corporate/VPN software blocks loopback listeners or hosts-file changes.

## Unsupported or Risky Cases

- Antigravity changes backend domains.
- Antigravity uses direct IP connections, QUIC/HTTP3, non-443 traffic, or encrypted client hello.
- Another local service already binds `127.0.0.1:443` or `[::1]:443`.
- Security software blocks hosts-file edits or helper executables.
- Users expect universal per-process routing. This prototype is not that.
