@echo off
title PIRATEFLIX Bureau PC
cd /d "%~dp0"

powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri 'http://127.0.0.1:8787/health' -TimeoutSec 2; if ($r.ok) { exit 0 } } catch { exit 1 }"
if %ERRORLEVEL% NEQ 0 (
  echo Demarrage du moteur Apple HLS Multi-Audio PIRATEFLIX v3.0...
  start "PIRATEFLIX HLS Server" /min cmd /c "cd /d \"%~dp0remux-server\" && uv run --with av --with imageio-ffmpeg python start_remuxer.py"
  timeout /t 3 /nobreak >nul
)

set "URL=http://127.0.0.1:8787/"
if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" (
  start "" "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" --app=%URL% --window-size=1280,800
  exit /b 0
)
if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" (
  start "" "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" --app=%URL% --window-size=1280,800
  exit /b 0
)
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" (
  start "" "%ProgramFiles%\Google\Chrome\Application\chrome.exe" --app=%URL% --window-size=1280,800
  exit /b 0
)
start "" "%URL%"
