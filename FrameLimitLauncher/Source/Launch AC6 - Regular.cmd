@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0AC6-AutoLaunch.ps1" -Mode Regular
if errorlevel 1 (
  echo.
  echo Launch failed. Review the error above.
  pause
)
