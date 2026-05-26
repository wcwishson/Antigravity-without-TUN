Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$packageRoot = Join-Path $repoRoot 'artifacts\AntigravityWithoutTun'

if (Test-Path -LiteralPath $packageRoot) {
  Remove-Item -LiteralPath $packageRoot -Recurse -Force
}

New-Item -ItemType Directory -Force -Path $packageRoot | Out-Null

$bridgeOut = Join-Path $packageRoot 'bin\AgyProxyBridge'
$wrapperOut = Join-Path $packageRoot 'bin\LanguageServerWrapper'
New-Item -ItemType Directory -Force -Path $bridgeOut,$wrapperOut | Out-Null

dotnet publish (Join-Path $repoRoot 'src\AgyProxyBridge\AgyProxyBridge.csproj') -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o $bridgeOut | Out-Host
dotnet publish (Join-Path $repoRoot 'src\LanguageServerWrapper\LanguageServerWrapper.csproj') -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o $wrapperOut | Out-Host
Get-ChildItem -LiteralPath (Join-Path $packageRoot 'bin') -Recurse -Filter '*.pdb' -ErrorAction SilentlyContinue | Remove-Item -Force

Copy-Item -LiteralPath (Join-Path $repoRoot 'Install.cmd') -Destination $packageRoot -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'Uninstall.cmd') -Destination $packageRoot -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'README.md') -Destination $packageRoot -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'RELEASE_NOTES.md') -Destination $packageRoot -Force
New-Item -ItemType Directory -Force -Path (Join-Path $packageRoot 'scripts') | Out-Null
Copy-Item -LiteralPath (Join-Path $repoRoot 'scripts\common.ps1') -Destination (Join-Path $packageRoot 'scripts') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'scripts\install.ps1') -Destination (Join-Path $packageRoot 'scripts') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'scripts\uninstall.ps1') -Destination (Join-Path $packageRoot 'scripts') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'docs') -Destination $packageRoot -Recurse -Force

$zipPath = Join-Path $repoRoot 'artifacts\AntigravityWithoutTun-win-x64.zip'
if (Test-Path -LiteralPath $zipPath) {
  Remove-Item -LiteralPath $zipPath -Force
}

Compress-Archive -Path (Join-Path $packageRoot '*') -DestinationPath $zipPath -Force
Write-Host "Release package written to $zipPath" -ForegroundColor Green
