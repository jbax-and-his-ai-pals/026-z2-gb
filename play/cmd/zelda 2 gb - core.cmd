@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\..\tools\launch_set.ps1" -Set core
if errorlevel 1 pause
