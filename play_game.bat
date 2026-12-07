@echo off
setlocal EnableExtensions
REM ============================================================
REM  M4 preview - launch the game in a normal window
REM
REM  Godot exe lookup order:
REM    1) environment variable GODOT
REM    2) <this folder>\..\..\..\..\Godot_v4.7.2-stable_win64.exe\
REM    3) a few common install locations
REM
REM  NOTE: this launcher uses the WINDOWED exe (no _console suffix).
REM  The console build keeps a black cmd window on top of the game and
REM  steals focus for a second at start-up; for actually playing you
REM  want the windowed one. Tests and tools still use _console because
REM  they need stdout.
REM
REM  History: the old version walked only three levels up, which landed
REM  on ...\whk\Godot_v4.7.2-stable_win64.exe\ - a folder that does not
REM  exist - so double-clicking always printed "[ERROR] Godot not found".
REM ============================================================

if defined GODOT goto :have_exe

set "ROOT=%~dp0..\..\..\..\Godot_v4.7.2-stable_win64.exe"
call :try "%ROOT%\Godot_v4.7.2-stable_win64.exe"
call :try "C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
call :try "C:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
call :try "D:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

REM The four call :try lines above only TRY. If one of them succeeded we
REM must not fall through into the error block below, so re-check here.
if defined GODOT goto :have_exe

echo [ERROR] Godot 4.7 windowed exe not found.
echo   Tried: %ROOT%\Godot_v4.7.2-stable_win64.exe
echo   Tried: C:\\Users\\LD\\Desktop\\Godot_v4.7.2-stable_win64.exe\\
echo.
echo   Fix it either way:
echo     a) set the GODOT environment variable to your windowed Godot 4.7 exe, or
echo     b) edit the "call :try" lines in this file.
pause
exit /b 2

:try
if defined GODOT exit /b 0
if not exist %1 exit /b 0
set "GODOT=%~1"
exit /b 0

:have_exe
if not exist "%GODOT%" (
    echo [ERROR] GODOT is set but does not exist: %GODOT%
    pause
    exit /b 2
)

echo [INFO] Godot  : %GODOT%
echo [INFO] Project: %~dp0.
start "" "%GODOT%" --path "%~dp0."
exit /b 0
