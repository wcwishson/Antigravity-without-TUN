Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:AppName = 'AntigravityWithoutTun'
$script:InstallRoot = Join-Path $env:APPDATA $script:AppName
$script:BackupRoot = Join-Path $script:InstallRoot 'backups'
$script:ShortcutBackupRoot = Join-Path $script:BackupRoot 'shortcuts'
$script:ShortcutManifestPath = Join-Path $script:ShortcutBackupRoot 'manifest.json'
$script:BridgeTaskName = 'Antigravity Without TUN Bridge'
$script:HostsBegin = '# BEGIN ANTIGRAVITY WITHOUT TUN'
$script:HostsEnd = '# END ANTIGRAVITY WITHOUT TUN'
$script:HostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$script:ProxyHost = '127.0.0.1'
$script:DefaultProxyPort = 47397
$script:BridgeListenPort = 443
$script:AntigravityDomains = @(
  'cloudcode-pa.googleapis.com',
  'daily-cloudcode-pa.googleapis.com',
  'generativelanguage.googleapis.com',
  'play.googleapis.com',
  'www.googleapis.com'
)

function Write-Info {
  param([string]$Message)
  Write-Host "[info] $Message" -ForegroundColor Cyan
}

function Write-Warn {
  param([string]$Message)
  Write-Host "[warn] $Message" -ForegroundColor Yellow
}

function Write-Fail {
  param([string]$Message)
  Write-Host "[error] $Message" -ForegroundColor Red
}

function Test-IsAdmin {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = [Security.Principal.WindowsPrincipal]::new($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RepoRoot {
  return (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

function Get-BundledBridgeExe {
  $repoRoot = Get-RepoRoot
  $candidate = Join-Path $repoRoot 'bin\AgyProxyBridge\AgyProxyBridge.exe'
  if (Test-Path -LiteralPath $candidate) {
    return $candidate
  }

  return $null
}

function Get-BundledWrapperExe {
  $repoRoot = Get-RepoRoot
  $candidate = Join-Path $repoRoot 'bin\LanguageServerWrapper\LanguageServerWrapper.exe'
  if (Test-Path -LiteralPath $candidate) {
    return $candidate
  }

  return $null
}

function Get-AntigravityRoot {
  $candidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Antigravity'),
    (Join-Path $env:ProgramFiles 'Antigravity')
  )

  if (${env:ProgramFiles(x86)}) {
    $candidates += Join-Path ${env:ProgramFiles(x86)} 'Antigravity'
  }

  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath (Join-Path $candidate 'Antigravity.exe')) {
      return $candidate
    }
  }

  return $null
}

function Test-TcpPort {
  param(
    [Parameter(Mandatory)][string]$HostName,
    [Parameter(Mandatory)][int]$Port,
    [int]$TimeoutMs = 800
  )

  try {
    $client = [Net.Sockets.TcpClient]::new()
    $task = $client.ConnectAsync($HostName, $Port)
    if (-not $task.Wait($TimeoutMs)) {
      $client.Dispose()
      return $false
    }

    $client.Dispose()
    return $true
  }
  catch {
    return $false
  }
}

function Find-ClashConfigPorts {
  $ports = New-Object System.Collections.Generic.List[int]
  $paths = @(
    (Join-Path $env:APPDATA 'io.github.clash-verge-rev.clash-verge-rev'),
    (Join-Path $env:APPDATA 'clash-verge'),
    (Join-Path $env:APPDATA 'Clash Verge'),
    (Join-Path $env:USERPROFILE '.config\mihomo'),
    (Join-Path $env:USERPROFILE '.config\clash')
  )

  foreach ($path in $paths) {
    if (-not (Test-Path -LiteralPath $path)) {
      continue
    }

    Get-ChildItem -LiteralPath $path -Recurse -File -Include '*.yaml','*.yml','*.json' -ErrorAction SilentlyContinue |
      Select-Object -First 80 |
      ForEach-Object {
        try {
          $text = Get-Content -LiteralPath $_.FullName -Raw -ErrorAction Stop
          foreach ($pattern in @('mixed-port\s*:\s*(\d+)', 'port\s*:\s*(\d+)', 'socks-port\s*:\s*(\d+)', '"mixed_port"\s*:\s*(\d+)', '"mixed-port"\s*:\s*(\d+)')) {
            foreach ($match in [regex]::Matches($text, $pattern, 'IgnoreCase')) {
              $port = [int]$match.Groups[1].Value
              if ($port -gt 0 -and $port -le 65535 -and -not $ports.Contains($port)) {
                $ports.Add($port)
              }
            }
          }
        }
        catch {
        }
      }
  }

  return $ports.ToArray()
}

function Find-LoopbackListeningPorts {
  $names = @('clash','mihomo','verge','clash-verge','clash-meta')
  $ports = New-Object System.Collections.Generic.List[int]
  try {
    Get-NetTCPConnection -State Listen -ErrorAction Stop |
      Where-Object { $_.LocalAddress -in @('127.0.0.1', '::1') } |
      ForEach-Object {
        $processName = ''
        try {
          $processName = (Get-Process -Id $_.OwningProcess -ErrorAction Stop).ProcessName
        }
        catch {
        }

        if ($names | Where-Object { $processName -like "*$_*" }) {
          $port = [int]$_.LocalPort
          if ($port -gt 0 -and $port -le 65535 -and -not $ports.Contains($port)) {
            $ports.Add($port)
          }
        }
      }
  }
  catch {
  }

  return $ports.ToArray()
}

function Get-DetectedProxyPort {
  $candidates = New-Object System.Collections.Generic.List[int]
  foreach ($port in Find-ClashConfigPorts) {
    if (-not $candidates.Contains($port)) {
      $candidates.Add($port)
    }
  }

  foreach ($port in Find-LoopbackListeningPorts) {
    if (-not $candidates.Contains($port)) {
      $candidates.Add($port)
    }
  }

  foreach ($port in @(47397, 7897, 7890, 7891, 1080, 10808)) {
    if ((Test-TcpPort -HostName $script:ProxyHost -Port $port) -and -not $candidates.Contains($port)) {
      $candidates.Add($port)
    }
  }

  foreach ($port in $candidates) {
    if (Test-TcpPort -HostName $script:ProxyHost -Port $port) {
      return $port
    }
  }

  return $script:DefaultProxyPort
}

function Read-ProxyPort {
  $detected = Get-DetectedProxyPort
  Write-Host ''
  Write-Info "Detected likely local Clash/Mihomo proxy: $($script:ProxyHost):$detected"
  Write-Host 'Press Enter to use this port, or type the correct port and press Enter.'

  while ($true) {
    $answer = Read-Host "Proxy port [$detected]"
    if ([string]::IsNullOrWhiteSpace($answer)) {
      return [int]$detected
    }

    $answer = $answer.Trim()
    $port = 0
    if ([int]::TryParse($answer, [ref]$port) -and $port -gt 0 -and $port -le 65535) {
      return $port
    }

    Write-Warn 'Please enter a number between 1 and 65535.'
  }
}

function Backup-File {
  param([Parameter(Mandatory)][string]$Path)

  if (-not (Test-Path -LiteralPath $Path)) {
    return $null
  }

  New-Item -ItemType Directory -Force -Path $script:BackupRoot | Out-Null
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $leaf = Split-Path -Leaf $Path
  $backup = Join-Path $script:BackupRoot "$leaf.$stamp.bak"
  Copy-Item -LiteralPath $Path -Destination $backup -Force
  return $backup
}

function Get-ShortcutSearchRoots {
  $roots = [System.Collections.Generic.List[string]]::new()
  foreach ($path in @(
      [Environment]::GetFolderPath('DesktopDirectory'),
      [Environment]::GetFolderPath('CommonDesktopDirectory'),
      [Environment]::GetFolderPath('Programs'),
      [Environment]::GetFolderPath('CommonPrograms')
    )) {
    if (-not [string]::IsNullOrWhiteSpace($path) -and (Test-Path -LiteralPath $path) -and -not $roots.Contains($path)) {
      $roots.Add($path)
    }
  }

  return @($roots.ToArray())
}

function Get-AntigravityShortcuts {
  param([Parameter(Mandatory)][string]$AntigravityExe)

  $shell = New-Object -ComObject WScript.Shell
  $shortcutMatches = [System.Collections.Generic.List[string]]::new()
  foreach ($root in Get-ShortcutSearchRoots) {
    Get-ChildItem -LiteralPath $root -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue |
      ForEach-Object {
        try {
          $shortcut = $shell.CreateShortcut($_.FullName)
          $target = [Environment]::ExpandEnvironmentVariables($shortcut.TargetPath)
          $nameLooksRight = $_.BaseName -match 'Antigravity'
          $targetLooksRight = $target -and [string]::Equals($target, $AntigravityExe, [StringComparison]::OrdinalIgnoreCase)
          if (($nameLooksRight -or $targetLooksRight) -and -not $shortcutMatches.Contains($_.FullName)) {
            $shortcutMatches.Add($_.FullName)
          }
        }
        catch {
        }
      }
  }

  return @($shortcutMatches.ToArray())
}

function ConvertTo-BackupFileName {
  param([Parameter(Mandatory)][string]$Path)
  $invalid = [IO.Path]::GetInvalidFileNameChars()
  $name = $Path
  foreach ($char in $invalid) {
    $name = $name.Replace($char, '_')
  }
  return $name.Replace(':', '_').Replace('\', '_').Replace('/', '_') + '.lnk'
}

function Backup-Shortcut {
  param([Parameter(Mandatory)][string]$ShortcutPath)

  New-Item -ItemType Directory -Force -Path $script:ShortcutBackupRoot | Out-Null
  $backupPath = Join-Path $script:ShortcutBackupRoot (ConvertTo-BackupFileName -Path $ShortcutPath)
  if (-not (Test-Path -LiteralPath $backupPath)) {
    Copy-Item -LiteralPath $ShortcutPath -Destination $backupPath -Force
  }

  return $backupPath
}

function Save-ShortcutManifest {
  param([Parameter(Mandatory)][array]$Entries)

  New-Item -ItemType Directory -Force -Path $script:ShortcutBackupRoot | Out-Null
  $Entries | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $script:ShortcutManifestPath -Encoding utf8
}

function Retarget-AntigravityShortcuts {
  param(
    [Parameter(Mandatory)][string]$AntigravityExe,
    [Parameter(Mandatory)][string]$LauncherPath
  )

  $shell = New-Object -ComObject WScript.Shell
  $shortcuts = @(Get-AntigravityShortcuts -AntigravityExe $AntigravityExe)
  $manifest = [System.Collections.Generic.List[object]]::new()
  foreach ($shortcutPath in $shortcuts) {
    try {
      $backupPath = Backup-Shortcut -ShortcutPath $shortcutPath
      $manifest.Add([ordered]@{
        path = $shortcutPath
        backup = $backupPath
      })
      $shortcut = $shell.CreateShortcut($shortcutPath)
      $shortcut.TargetPath = $LauncherPath
      $shortcut.Arguments = ''
      $shortcut.WorkingDirectory = $script:InstallRoot
      $shortcut.IconLocation = "$AntigravityExe,0"
      $shortcut.Save()
      Write-Info "Updated shortcut: $shortcutPath"
    }
    catch {
      Write-Warn "Could not update shortcut: $shortcutPath"
    }
  }

  if ($manifest.Count -gt 0) {
    Save-ShortcutManifest -Entries $manifest.ToArray()
  }

  return $shortcuts.Count
}

function Restore-BackedUpShortcuts {
  if (-not (Test-Path -LiteralPath $script:ShortcutManifestPath)) {
    return 0
  }

  $restored = 0
  $entries = Get-Content -LiteralPath $script:ShortcutManifestPath -Raw | ConvertFrom-Json
  foreach ($entry in @($entries)) {
    try {
      if (-not $entry.path -or -not $entry.backup) {
        continue
      }

      $parent = Split-Path -Parent $entry.path
      if ($parent -and (Test-Path -LiteralPath $parent) -and (Test-Path -LiteralPath $entry.backup)) {
        Copy-Item -LiteralPath $entry.backup -Destination $entry.path -Force
        $restored++
      }
    }
    catch {
    }
  }

  return $restored
}

function Remove-ManagedHostsBlock {
  if (-not (Test-Path -LiteralPath $script:HostsPath)) {
    return
  }

  $text = Get-Content -LiteralPath $script:HostsPath -Raw
  $begin = [regex]::Escape($script:HostsBegin)
  $end = [regex]::Escape($script:HostsEnd)
  $pattern = "(?ms)^$begin\r?\n.*?^$end\r?\n?"
  $updated = [regex]::Replace($text, $pattern, '')
  if ($updated -ne $text) {
    Set-Content -LiteralPath $script:HostsPath -Value $updated -Encoding utf8
  }
}

function Add-ManagedHostsBlock {
  Remove-ManagedHostsBlock
  $lines = New-Object System.Collections.Generic.List[string]
  $lines.Add($script:HostsBegin)
  foreach ($domain in $script:AntigravityDomains) {
    $lines.Add("127.0.0.1 $domain")
  }
  foreach ($domain in $script:AntigravityDomains) {
    $lines.Add("::1 $domain")
  }
  $lines.Add($script:HostsEnd)
  Add-Content -LiteralPath $script:HostsPath -Value ($lines -join [Environment]::NewLine) -Encoding utf8
}

function Stop-BridgeTaskAndProcess {
  try {
    Stop-ScheduledTask -TaskName $script:BridgeTaskName -ErrorAction SilentlyContinue
  }
  catch {
  }

  Get-Process -Name AgyProxyBridge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
