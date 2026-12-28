@echo off
title Passerelle Apple HLS PINCEFLIX (MKV -> Safari iPhone)
set PATH=%PATH%;%USERPROFILE%\.local\bin
cd /d "%~dp0"
echo Demarrage du moteur Apple HLS PINCEFLIX sur le port 8787...
start "Tunnel HTTPS PINCEFLIX" cmd /k "cloudflared tunnel --url http://127.0.0.1:8787"
uv run --with av --with imageio-ffmpeg --with edge-tts python start_remuxer.py
pause
