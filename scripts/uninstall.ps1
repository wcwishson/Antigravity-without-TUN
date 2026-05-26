. "$PSScriptRoot\common.ps1"

Write-Host ''
Write-Host 'Antigravity without TUN uninstaller' -ForegroundColor Green
Write-Host ''

if (-not (Test-IsAdmin)) {
  Write-Fail 'Please run this uninstaller as Administrator.'
  Read-Host 'Press Enter to exit'
  exit 1
}

$antigravityRoot = Get-AntigravityRoot
$binRoot = if ($antigravityRoot) { Join-Path $antigravityRoot 'resources\bin' } else { $null }
$languageServer = if ($binRoot) { Join-Path $binRoot 'language_server.exe' } else { $null }
$realLanguageServer = if ($binRoot) { Join-Path $binRoot 'language_server.real.exe' } else { $null }

Write-Info 'Stopping bridge and removing startup task...'
Stop-BridgeTaskAndProcess
Unregister-ScheduledTask -TaskName $script:BridgeTaskName -Confirm:$false -ErrorAction SilentlyContinue
[Environment]::SetEnvironmentVariable('AGY_PROXY_URL', $null, 'User')

Write-Info 'Removing hosts redirects...'
Backup-File -Path $script:HostsPath | Out-Null
Remove-ManagedHostsBlock
ipconfig /flushdns | Out-Null

if ($languageServer -and $realLanguageServer -and (Test-Path -LiteralPath $realLanguageServer)) {
  Write-Info 'Restoring Antigravity language server...'
  Remove-Item -LiteralPath $languageServer -Force -ErrorAction SilentlyContinue
  Rename-Item -LiteralPath $realLanguageServer -NewName 'language_server.exe' -Force
}
else {
  Write-Warn 'Could not find language_server.real.exe to restore. Antigravity may have been updated or moved.'
}

$desktop = [Environment]::GetFolderPath('DesktopDirectory')
$shortcutPath = Join-Path $desktop 'Antigravity without TUN.lnk'
Remove-Item -LiteralPath $shortcutPath -Force -ErrorAction SilentlyContinue
$restoredShortcuts = Restore-BackedUpShortcuts

Write-Host ''
Write-Host 'Uninstall complete.' -ForegroundColor Green
Write-Host "Restored Antigravity shortcuts: $restoredShortcuts"
Write-Host 'Backups, if any, are kept under:'
Write-Host $script:BackupRoot
Write-Host ''
Read-Host 'Press Enter to exit'
