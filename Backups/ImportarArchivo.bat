@echo off
powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0ImportarArchivo.ps1" %1
pause
