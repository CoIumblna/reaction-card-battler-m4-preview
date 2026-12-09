@echo off
setlocal EnableExtensions EnableDelayedExpansion
REM ============================================================
REM  M4 preview - launch the game in a normal window
REM
REM  Usage: double-click, or run "play_game.bat" from anywhere
REM         (including a shortcut placed on the Desktop).
REM
REM  Godot exe lookup order:
REM    1) tools\godot_path.txt  (one line: full path to a Godot exe)
REM    2) environment variable GODOT (only if it is the WINDOWED build)
REM    3) walking up from this folder looking for a Godot install:
REM       <folder>\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe
REM       <folder>\Godot_v4.7.2-stable_win64.exe
REM       (up to 8 levels, so it works wherever the repo is copied to)
REM    4) a few common install locations
REM
REM  NOTE: this launcher uses the WINDOWED exe (no _console suffix).
REM  The console build keeps a black cmd window on top of the game and
REM  steals focus for a second at start-up; for actually playing you
REM  want the windowed one. Tests and tools still use _console because
REM  they need stdout.
REM
REM  FIX 2026-12-10: the old version only tried a fixed 5-levels-up
REM  relative path, which is one level too many for this copy
REM  (Desktop\...\whk\test\M4-preview -> Desktop is FOUR levels up),
REM  so it only ever worked thanks to the hard-coded absolute path.
REM  Now it walks up and stops at the first real install.
REM ============================================================

set "HERE=%~dp0"
set "CFG=%HERE%tools\godot_path.txt"

REM ---- 1) explicit config file (highest priority) ----
if exist "%CFG%" (
    for /f "usebackq delims=" %%L in ("%CFG%") do (
        if not defined GODOT call :try "%%~L"
    )
)

REM ---- 2) GODOT environment variable (windowed build only) ----
if defined GODOT call :try "%GODOT%"

REM ---- 3) walk up the tree looking for a Godot install ----
set "WALK=%HERE%"
for /L %%I in (1,1,8) do (
    if not defined GODOT call :try "!WALK!Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
    if not defined GODOT call :try "!WALK!Godot_v4.7.2-stable_win64.exe"
    if not defined GODOT call :try "!WALK!Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64.exe"
    set "WALK=!WALK!..\"
)

REM ---- 4) the known-good absolute path on this machine ----
call :try "C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

REM ---- 5) other common install locations ----
call :try "C:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
call :try "D:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
call :try "C:\Program Files\Godot\Godot_v4.7.2-stable_win64.exe"

if not defined GODOT goto :not_found

:have_exe
if not exist "!GODOT!" goto :not_found
echo [INFO] Godot  : !GODOT!
echo [INFO] Project: %HERE%.
start "" "!GODOT!" --path "%HERE%."
exit /b 0

:not_found
echo [ERROR] Godot 4.7 windowed exe not found.
echo.
echo   Fix it either way:
echo     a) create tools\godot_path.txt containing one line:
echo        C:\path\to\Godot_v4.7.2-stable_win64.exe
echo     b) or set the GODOT environment variable
echo     c) or install Godot so that this exists:
echo        %HERE%....\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe
pause
exit /b 2

REM ---------------------------------------------------------------
REM  :try <path>
REM  Accept the path only if it exists AND is the windowed build.
REM  A _console exe is rejected here so that step 1 never picks the
REM  test build when GODOT points at it.
REM ---------------------------------------------------------------
:try
if defined GODOT exit /b 0
if "%~1"=="" exit /b 0
if not exist "%~1" exit /b 0
echo %~nx1 | findstr /I "_console" >nul && exit /b 0
set "GODOT=%~1"
exit /b 0
