@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-ThalAranaPOS.ps1"
if errorlevel 1 pause
