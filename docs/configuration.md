# Configuration

## Local Proxy

The project assumes the user already has a local Clash/Mihomo-compatible proxy running.

Default:

- Host: `127.0.0.1`
- Port: `47397`

Override with environment variables:

```powershell
$env:AGY_PROXY_URL = "http://127.0.0.1:7897"
$env:AGY_BRIDGE_PROXY_HOST = "127.0.0.1"
$env:AGY_BRIDGE_PROXY_PORT = "7897"
$env:AGY_PROXY_HOST = "127.0.0.1"
$env:AGY_PROXY_PORT = "7897"
```

## Bridge Listener

The bridge listens on loopback port `443` by default, because the hosts-file redirect sends HTTPS traffic to localhost.

Override:

```powershell
$env:AGY_BRIDGE_LISTEN_PORT = "443"
```

Changing this port also requires a different redirect mechanism, because a hosts-file entry cannot specify a port.

## Logs

Default bridge log:

```text
%APPDATA%\AntigravityWithoutTun\agy-proxy-bridge.log
```

Override:

```powershell
$env:AGY_BRIDGE_LOG_FILE = "C:\path\to\agy-proxy-bridge.log"
```
