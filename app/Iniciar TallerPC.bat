@echo off
rem Abre Taller PC (la app pide permiso de administrador sola)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File "%~dp0TallerPC.ps1"
