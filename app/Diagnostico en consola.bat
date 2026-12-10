@echo off
rem Diagnostico en consola, sin la ventana de la app
chcp 65001 >nul
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0modules\Diagnostico.ps1" -Anonimizar
pause
