@echo off
setlocal
title 99SAK v3 - Swiss Army Knife for IT
if "%~1"=="" mode con: cols=120 lines=45

:: Elevation check via fltMC (reliable on all Windows 10/11 SKUs and domain machines)
fltMC.exe >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo   Requesting Administrator rights...
    if "%~1"=="" (
        PowerShell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" 2>nul
    ) else (
        PowerShell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs" 2>nul
    )
    if errorlevel 1 (
        echo   Elevation was declined. Right-click 99SAK.bat and choose "Run as administrator".
        pause
    )
    exit /b
)

:: Prefer Windows PowerShell 5.1 (always present); the script also runs on pwsh 7
PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp099SAK.ps1" %*
set "RC=%errorlevel%"

if "%~1"=="" (
    echo.
    echo   Session ended. Press any key to close.
    pause >nul
)
exit /b %RC%
