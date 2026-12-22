@echo off
chcp 65001 >nul
cd /d "%~dp0"
set "DART_BIN=C:\src\flutter\bin\dart.bat"
if not exist "%DART_BIN%" set "DART_BIN=dart"

echo ============================================================
echo   Khoi dong TLQLG Cloud Server (http://localhost:8787)
echo   Tai khoan Quan tri mac dinh: admin@tlqlg.local / admin123456
echo ============================================================
"%DART_BIN%" run bin/server.dart --host=0.0.0.0 --port=8787 --data=data/tlqlg_cloud.json --web=web
pause
