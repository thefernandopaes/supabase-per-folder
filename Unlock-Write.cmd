@echo off
chcp 65001 >nul
title Supabase per folder - WRITE ACCESS
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0plugins\supabase-per-folder\scripts\connect.ps1" -UnlockWrite
echo.
pause
