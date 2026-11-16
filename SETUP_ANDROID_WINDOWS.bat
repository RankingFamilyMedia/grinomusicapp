@echo off
set CI=true
set BOT=true
set FLUTTER_SUPPRESS_ANALYTICS=true
cd /d "%~dp0"
python scripts\bootstrap_mobile.py
if errorlevel 1 (pause & exit /b 1)
cd mobile
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
pause
