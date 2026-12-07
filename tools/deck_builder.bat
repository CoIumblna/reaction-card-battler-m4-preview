@echo off
REM Deck builder launcher.
REM Usage: tools\deck_builder.bat
setlocal
set "PROJ=%~dp0.."
if defined GODOT (
  set "EXE=%GODOT%"
) else (
  set "EXE=%~dp0..\..\..\..\..\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
)
if not exist "%EXE%" (
  echo [ERROR] Godot not found: %EXE%
  echo Set the GODOT environment variable to the Godot executable.
  pause
  exit /b 1
)
"%EXE%" --path "%PROJ%" tools/deck_builder.tscn --resolution 1240x800 -- %*
