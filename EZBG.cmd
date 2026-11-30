@echo off
rem EZBG launcher: opens the settings window (needs PowerShell 7, pwsh).
start "" pwsh -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0launcher\ezbg-launcher.ps1"
