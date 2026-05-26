@echo off
setlocal

set "SCRIPT=%~dp0scripts\uninstall.ps1"
if not exist "%SCRIPT%" (
  echo Uninstaller script not found: %SCRIPT%
  pause
  exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process PowerShell -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','%SCRIPT%')"

