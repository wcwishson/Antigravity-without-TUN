. "$PSScriptRoot\common.ps1"

Write-Host ''
Write-Host 'Antigravity without TUN installer' -ForegroundColor Green
Write-Host 'This installs a local helper for Antigravity + Clash/Mihomo without enabling TUN.'
Write-Host ''

if (-not (Test-IsAdmin)) {
  Write-Fail 'Please run this installer as Administrator.'
  Read-Host 'Press Enter to exit'
  exit 1
}

$antigravityRoot = Get-AntigravityRoot
if (-not $antigravityRoot) {
  Write-Fail 'Could not find Antigravity.exe. Please install Antigravity first.'
  Read-Host 'Press Enter to exit'
  exit 1
}

$antigravityExe = Join-Path $antigravityRoot 'Antigravity.exe'
$binRoot = Join-Path $antigravityRoot 'resources\bin'
$languageServer = Join-Path $binRoot 'language_server.exe'
$realLanguageServer = Join-Path $binRoot 'language_server.real.exe'
if (-not (Test-Path -LiteralPath $languageServer) -and -not (Test-Path -LiteralPath $realLanguageServer)) {
  Write-Fail "Could not find Antigravity language_server.exe under $binRoot"
  Read-Host 'Press Enter to exit'
  exit 1
}

$proxyPort = Read-ProxyPort
if (-not (Test-TcpPort -HostName $script:ProxyHost -Port $proxyPort -TimeoutMs 1200)) {
  Write-Warn "Nothing answered on $($script:ProxyHost):$proxyPort."
  $continue = Read-Host 'Continue anyway? Type y to continue'
  if ($continue -notin @('y','Y','yes','YES')) {
    Write-Info 'Cancelled without making changes.'
    exit 0
  }
}

$bridgeListeners = Get-NetTCPConnection -State Listen -LocalPort $script:BridgeListenPort -ErrorAction SilentlyContinue |
  Where-Object {
    $_.LocalAddress -in @('127.0.0.1', '::1') -and
    ((Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName -ne 'AgyProxyBridge')
  }
if ($bridgeListeners) {
  Write-Fail "Loopback port $script:BridgeListenPort is already in use by another process. Cannot install safely."
  $bridgeListeners | Format-Table LocalAddress,LocalPort,OwningProcess
  Read-Host 'Press Enter to exit'
  exit 1
}

$repoRoot = Get-RepoRoot
$bridgeProject = Join-Path $repoRoot 'src\AgyProxyBridge\AgyProxyBridge.csproj'
$wrapperProject = Join-Path $repoRoot 'src\LanguageServerWrapper\LanguageServerWrapper.csproj'
$publishRoot = Join-Path $script:InstallRoot 'bin'
$bridgePublish = Join-Path $publishRoot 'AgyProxyBridge'
$wrapperPublish = Join-Path $publishRoot 'LanguageServerWrapper'
$bridgeExe = Join-Path $bridgePublish 'AgyProxyBridge.exe'
$wrapperExe = Join-Path $wrapperPublish 'LanguageServerWrapper.exe'
$bundledBridgeExe = Get-BundledBridgeExe
$bundledWrapperExe = Get-BundledWrapperExe
$configPath = Join-Path $script:InstallRoot 'config.json'
$launcherPath = Join-Path $script:InstallRoot 'Launch Antigravity without TUN.cmd'
$logPath = Join-Path $script:InstallRoot 'agy-proxy-bridge.log'

New-Item -ItemType Directory -Force -Path $script:InstallRoot,$publishRoot | Out-Null

if ($bundledBridgeExe -and $bundledWrapperExe) {
  Write-Info 'Using bundled helper executables...'
  New-Item -ItemType Directory -Force -Path $bridgePublish,$wrapperPublish | Out-Null
  Copy-Item -LiteralPath $bundledBridgeExe -Destination $bridgeExe -Force
  Copy-Item -LiteralPath $bundledWrapperExe -Destination $wrapperExe -Force
}
else {
  Write-Info 'Bundled helper executables were not found. Building from source...'
  if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Write-Fail 'This source checkout needs the .NET SDK to build. For normal use, download the release ZIP that includes bundled executables.'
    Read-Host 'Press Enter to exit'
    exit 1
  }

  dotnet publish $bridgeProject -c Release -r win-x64 --self-contained false -o $bridgePublish | Out-Host
  dotnet publish $wrapperProject -c Release -r win-x64 --self-contained false -o $wrapperPublish | Out-Host
}

if (-not (Test-Path -LiteralPath $bridgeExe) -or -not (Test-Path -LiteralPath $wrapperExe)) {
  Write-Fail 'Build did not produce expected helper executables.'
  Read-Host 'Press Enter to exit'
  exit 1
}

Write-Info 'Backing up files...'
$hostsBackup = Backup-File -Path $script:HostsPath
if ($hostsBackup) {
  Write-Info "Hosts backup: $hostsBackup"
}

if ((Test-Path -LiteralPath $languageServer) -and -not (Test-Path -LiteralPath $realLanguageServer)) {
  $lsBackup = Backup-File -Path $languageServer
  if ($lsBackup) {
    Write-Info "Language server backup: $lsBackup"
  }
  Rename-Item -LiteralPath $languageServer -NewName 'language_server.real.exe'
}

if (-not (Test-Path -LiteralPath $realLanguageServer)) {
  Write-Fail 'Could not create or find language_server.real.exe.'
  Read-Host 'Press Enter to exit'
  exit 1
}

Write-Info 'Installing language-server wrapper...'
Copy-Item -LiteralPath $wrapperExe -Destination $languageServer -Force

Write-Info 'Updating hosts redirects...'
Add-ManagedHostsBlock
ipconfig /flushdns | Out-Null

Write-Info 'Writing config and launcher...'
$config = [ordered]@{
  proxyHost = $script:ProxyHost
  proxyPort = $proxyPort
  antigravityRoot = $antigravityRoot
  installedAt = (Get-Date).ToString('O')
}
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding utf8
[Environment]::SetEnvironmentVariable('AGY_PROXY_URL', "http://$($script:ProxyHost):$proxyPort", 'User')

$launcher = @"
@echo off
setlocal
set "AGY_PROXY_URL=http://$($script:ProxyHost):$proxyPort"
set "HTTP_PROXY=http://$($script:ProxyHost):$proxyPort"
set "HTTPS_PROXY=http://$($script:ProxyHost):$proxyPort"
set "ALL_PROXY=http://$($script:ProxyHost):$proxyPort"
set "NO_PROXY=localhost,127.0.0.1,::1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Start-ScheduledTask -TaskName '$script:BridgeTaskName' -ErrorAction SilentlyContinue" >nul 2>nul
start "" "$antigravityExe" --proxy-server="http://$($script:ProxyHost):$proxyPort" --proxy-bypass-list="localhost;127.0.0.1;::1;<local>"
"@
$launcher | Set-Content -LiteralPath $launcherPath -Encoding ascii

Write-Info 'Registering hidden bridge startup task...'
Stop-BridgeTaskAndProcess
$action = New-ScheduledTaskAction -Execute $bridgeExe -Argument "--proxy-host $script:ProxyHost --proxy-port $proxyPort --listen-port $script:BridgeListenPort --log-file `"$logPath`""
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $script:BridgeTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $script:BridgeTaskName
Start-Sleep -Seconds 2

$desktop = [Environment]::GetFolderPath('DesktopDirectory')
$shortcutPath = Join-Path $desktop 'Antigravity without TUN.lnk'
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $launcherPath
$shortcut.WorkingDirectory = $script:InstallRoot
$shortcut.IconLocation = "$antigravityExe,0"
$shortcut.Save()

Write-Info 'Updating existing Antigravity shortcuts to use the networking launcher...'
$updatedShortcutCount = Retarget-AntigravityShortcuts -AntigravityExe $antigravityExe -LauncherPath $launcherPath
if ($updatedShortcutCount -eq 0) {
  Write-Warn 'No existing Antigravity shortcuts were found to retarget. The fallback desktop shortcut was created.'
}

Write-Host ''
Write-Host 'Install complete.' -ForegroundColor Green
Write-Host "Detected/selected proxy: $($script:ProxyHost):$proxyPort"
Write-Host "Desktop shortcut: $shortcutPath"
Write-Host "Existing Antigravity shortcuts updated: $updatedShortcutCount"
Write-Host "Rollback: run Uninstall.cmd from this folder."
Write-Host ''
Read-Host 'Press Enter to exit'
