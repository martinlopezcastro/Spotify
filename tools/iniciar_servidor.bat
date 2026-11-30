@echo off
cd /d "%~dp0"
pip install -q -r requirements-servidor.txt
pip install -q -U yt-dlp
python servidor_youtube.py
pause
