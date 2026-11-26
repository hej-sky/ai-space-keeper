@echo off
REM AI SpaceKeeper launcher
REM Prefer the native green exe (no console window). Fallback to PowerShell.

cd /d "%~dp0"

if exist "%~dp0AI-SpaceKeeper.exe" (
    start "" "%~dp0AI-SpaceKeeper.exe"
    exit /b
)

set AI_CLEANER_HIDE_CONSOLE=1
start "" powershell -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Normal -File "%~dp0GUI\AI-SpaceKeeper-GUI.ps1"
