@echo off
setlocal EnableExtensions
REM ============================================================
REM  M4 preview -- launch the game in a normal window.
REM
REM  Usage: double-click, or run from anywhere (shortcut friendly).
REM
REM  WHY THIS FILE NOW DELEGATES TO POWERSHELL
REM  -----------------------------------------
REM  The portable engine shipped inside godot\ cannot write user:// when its
REM  own path contains non-ASCII characters (e.g. the Chinese folder name). Godot then fails
REM  every save/settings write with ERR_FILE_CANT_OPEN(12) -- the game runs,
REM  but saving silently does nothing. Proven by probe: same exe copied to
REM  an ASCII folder writes fine; from this folder it never does.
REM  So we resolve the engine, and if its path is non-ASCII we copy it once
REM  to %LOCALAPPDATA%\whk-preview-godot\ (pure ASCII) and launch from there.
REM  Pure batch cannot inspect characters above 127 reliably, hence PowerShell.
REM
REM  Engine lookup order (first hit wins):
REM    1) tools\godot_path.txt   one line, absolute or relative to this folder
REM    2) %GODOT%                environment variable
REM    3) godot\Godot_v4.7.2-stable_win64.exe   (bundled, windowed build)
REM    4) walk up to 8 levels for a Godot install folder / bare exe
REM ============================================================

set "HERE=%~dp0"
if "%HERE:~-1%"=="\" set "HERE=%HERE:~0,-1%"

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$here='%HERE%';" ^
  "$cands=@();" ^
  "$cfg=Join-Path $here 'tools\godot_path.txt';" ^
  "if (Test-Path $cfg) { foreach ($l in (Get-Content $cfg)) { $t=$l.Trim(); if ($t -ne '' -and -not $t.StartsWith('#')) { if ($t -notmatch '^[A-Za-z]:' -and -not $t.StartsWith('\\')) { $t = Join-Path $here $t }; $cands += $t } } }" ^
  "if ($env:GODOT) { $cands += $env:GODOT }" ^
  "$cands += (Join-Path $here 'godot\Godot_v4.7.2-stable_win64.exe');" ^
  "$w=$here; for ($i=0; $i -lt 8; $i++) { $cands += (Join-Path $w 'Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe'); $cands += (Join-Path $w 'Godot_v4.7.2-stable_win64.exe'); $w = Join-Path $w '..' }" ^
  "$exe=$null;" ^
  "foreach ($c in $cands) { if ($exe) { break }; if ($c -and (Test-Path $c -PathType Leaf) -and ($c -notmatch '_console')) { $exe=(Resolve-Path $c).Path } }" ^
  "if (-not $exe) { Write-Host '[ERROR] Godot 4.7 windowed exe not found.' -ForegroundColor Red; Write-Host '  Fix: create tools\godot_path.txt with one line pointing at Godot_v4.7.2-stable_win64.exe'; Write-Host '       or set the GODOT environment variable.' -ForegroundColor Yellow; exit 2 }" ^
  "$nonAscii = $false; foreach ($ch in $exe.ToCharArray()) { if ([int]$ch -gt 127) { $nonAscii = $true; break } }" ^
  "if ($nonAscii) {" ^
  "  $dir = Join-Path $env:LOCALAPPDATA 'whk-preview-godot';" ^
  "  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }" ^
  "  $dst = Join-Path $dir 'Godot_v4.7.2-stable_win64.exe';" ^
  "  $need = $true;" ^
  "  if (Test-Path $dst) { if ((Get-Item $dst).Length -eq (Get-Item $exe).Length) { $need = $false } }" ^
  "  if ($need) { Write-Host ('[INFO] Engine path has non-ASCII chars, copying once to ' + $dst) -ForegroundColor Yellow; Copy-Item $exe $dst -Force }" ^
  "  $exe = $dst" ^
  "}" ^
  "Write-Host ('[INFO] Godot  : ' + $exe);" ^
  "Write-Host ('[INFO] Project: ' + $here);" ^
  "Start-Process -FilePath $exe -ArgumentList @('--path', $here)"

if errorlevel 2 (
    echo.
    pause
    exit /b 2
)
exit /b 0
