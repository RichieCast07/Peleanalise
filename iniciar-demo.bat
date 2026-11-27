@echo off
rem Doble clic para levantar el servicio de IA y el tunel de ngrok (ver iniciar-demo.ps1)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0iniciar-demo.ps1" %*
pause
