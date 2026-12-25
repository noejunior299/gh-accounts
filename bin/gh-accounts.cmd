@echo off
rem gh-accounts launcher for cmd.exe. Prefers the native gh-accounts.exe
rem shipped next to this file and falls back to Windows PowerShell.
if exist "%~dp0gh-accounts.exe" (
  "%~dp0gh-accounts.exe" %*
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0gh-accounts.ps1" %*
)
exit /b %ERRORLEVEL%
