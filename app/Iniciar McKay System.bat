@echo off
rem Abre McKay System (la app pide permiso de administrador sola)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File "%~dp0McKaySystem.ps1"
