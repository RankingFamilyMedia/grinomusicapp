@echo off
cd /d "%~dp0"
where python >nul 2>nul
if errorlevel 1 (echo Install Python 3.12 and add it to PATH first. & pause & exit /b 1)
if not exist .venv python -m venv .venv
call .venv\Scripts\activate.bat
python -m pip install -r server\requirements.txt
if errorlevel 1 (pause & exit /b 1)
if not exist .env copy .env.example .env
where ffmpeg >nul 2>nul
if errorlevel 1 (echo Install FFmpeg with flite support and add it to PATH for audio previews. & pause & exit /b 1)
echo Open http://127.0.0.1:8000 after the server starts.
python scripts\run_server.py
pause
