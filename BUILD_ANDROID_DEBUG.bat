@echo off
set CI=true
set BOT=true
set FLUTTER_SUPPRESS_ANALYTICS=true
cd /d "%~dp0mobile"
set /p GRINO_API_URL=Enter your backend HTTPS URL (no trailing slash): 
if "%GRINO_API_URL%"=="" (echo Backend URL is required. & pause & exit /b 1)
flutter build apk --debug --dart-define=API_URL=%GRINO_API_URL%
if errorlevel 1 (pause & exit /b 1)
echo APK: mobile\build\app\outputs\flutter-apk\app-debug.apk
pause
