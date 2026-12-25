@echo off
rem Installs and updates the project: see setup.ps1. Double-click it, or: setup.cmd -GameDir "C:\Games\<game folder>"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
if errorlevel 1 pause
