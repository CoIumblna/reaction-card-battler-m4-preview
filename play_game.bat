@echo off
setlocal
REM Launch the M4 preview build as a normal windowed game.
REM Godot path: env GODOT first, else relative default used by the other scripts.
if not defined GODOT set "GODOT=%~dp0..\..\..\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT%" (
    echo [ERROR] Godot not found: %GODOT%
    echo Set the GODOT environment variable to your Godot 4.7 console exe.
    pause
    exit /b 2
)
start "" "%GODOT%" --path "%~dp0." 
