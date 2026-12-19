@echo off
REM ui_smoke.bat -- M4 UI smoke runner (pure ASCII; CRLF; no BOM).
REM Runs tests/ui_*_test.gd (main) and tests/pending/ui_*_test.gd (pending),
REM one by one, aggregates verdicts; any [FAIL]/[HUNG]/[SCRIPT ERROR] -> exit 1.
setlocal EnableDelayedExpansion
chcp 65001 >nul

set "PROJ=%~dp0.."
set "GODOT=%GODOT%"
if "%GODOT%"=="" set "GODOT=%~dp0..\godot\Godot_v4.7.2-stable_win64_console.exe"
if not exist "%GODOT%" (
  echo [ui_smoke] Godot not found: %GODOT%
  echo   Set the GODOT environment variable to a Godot console exe.
  exit /b 2
)
if not exist "%PROJ%\logs" mkdir "%PROJ%\logs"
set "OUTDIR=%PROJ%\logs\ui_smoke"
if not exist "%OUTDIR%" mkdir "%OUTDIR%"

set /a TOTAL=0
set /a FAILED=0
set /a REDLIST=0
set /a PEND=0
set /a PEND_RED=0
set /a PEND_READY=0
REM ASCII-only marker that every test prints when EXPECTED_CHECKS did not match
REM the number of checks actually executed (a skipped section / early crash).
set "COV_MARK=[COVERAGE]"

echo ===== UI SMOKE =====

call :run_dir "%PROJ%\tests\ui_*_test.gd" "main"
call :run_dir "%PROJ%\tests\pending\ui_*_test.gd" "pending"
REM NOTE: the globs need a trailing '*' before '_test' so that bare names like
REM save_test.gd / settings_test.gd are matched too ('save_*_test.gd' would NOT
REM match 'save_test.gd' -- there is no char between the underscore and 'test').
call :run_dir "%PROJ%\tests\pending\save*_test.gd" "pending"
call :run_dir "%PROJ%\tests\pending\settings*_test.gd" "pending"

echo ===== SUMMARY =====
echo total=%TOTAL% failed=%FAILED%
echo pending=%PEND% pending_red=%PEND_RED% pending_ready=%PEND_READY%
REM Pending baselines are REPORT ONLY (same policy as run_tests.bat PART 1.5).
REM A red baseline means "that block is not implemented yet" -- it must NOT
REM turn the smoke red, otherwise this script is unconditionally red during M4.
if %FAILED% GTR 0 (
  echo ===== UI SMOKE RED =====
  exit /b 1
)
if %PEND_RED% GTR 0 (
  echo ===== UI SMOKE GREEN ^(main only; %PEND_RED% pending baseline^(s^) still red^) =====
  exit /b 0
)
echo ===== UI SMOKE GREEN =====
exit /b 0

:run_dir
set "PATTERN=%~1"
set "TAG=%~2"
for %%F in (%PATTERN%) do (
  set /a TOTAL+=1
  call :run_one "%%~fF" "%%~nF" "%TAG%"
)
exit /b 0

:run_one
set "SCRIPT=%~1"
set "NAME=%~2"
set "TAG=%~3"
set "LOG=%OUTDIR%\%TAG%_%NAME%.log"
REM stale logs would make the content-based verdict read the previous run
del /q "%LOG%" 2>nul
del /q "%LOG%.err" 2>nul
echo [RUN    ] %TAG% %NAME%
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "[Console]::OutputEncoding=[Text.Encoding]::UTF8;" ^
  "$sec=90;" ^
  "$p=Start-Process -FilePath '%GODOT%' -ArgumentList '--headless','--path','%PROJ%.','--script','%SCRIPT%' -RedirectStandardOutput '%LOG%' -RedirectStandardError '%LOG%.err' -PassThru -NoNewWindow;" ^
  "if(-not $p.WaitForExit($sec*1000)){ try{$p.Kill()}catch{}; $p.WaitForExit(); Start-Sleep -Milliseconds 300;" ^
  "[IO.File]::AppendAllText('%LOG%','`n[HUNG] ui_smoke killed after 90s',(New-Object Text.UTF8Encoding $false)); exit 3 }" ^
  "exit $p.ExitCode"
set "RC=%errorlevel%"
REM ---------------------------------------------------------------------------
REM VERDICT IS CONTENT-BASED, NOT EXIT-CODE-BASED.
REM   Why: Start-Process -PassThru -NoNewWindow returns an EMPTY $p.ExitCode in
REM   this environment even when HasExited is true, so "exit $p.ExitCode" exits 0
REM   and every red baseline looked green. run_tests.bat survives the same quirk
REM   only because it also greps the log; this script now does the same.
REM   Also: printerr() output goes to the .err file, NOT the stdout log -- so the
REM   student-visible '[FAIL]' lines live in %LOG%.err and must be folded in.
REM ---------------------------------------------------------------------------
if exist "%LOG%.err" (
  for %%s in ("%LOG%.err") do if %%~zs GTR 0 type "%LOG%.err" >> "%LOG%"
)
set "BAD=0"
if not "%RC%"=="3" (
  findstr /C:"PASS" "%LOG%" >nul
  if errorlevel 1 set "BAD=1"
)
findstr /C:"[FAIL]" "%LOG%" >nul
if not errorlevel 1 set "BAD=1"
findstr /C:"SCRIPT ERROR" "%LOG%" >nul
if not errorlevel 1 set "BAD=1"
findstr /C:"[HUNG]" "%LOG%" >nul
if not errorlevel 1 set "BAD=1"
if "%RC%"=="3" set "BAD=2"

if "%BAD%"=="0" (
  echo [PASS   ] %TAG% %NAME%
  if "%TAG%"=="pending" (
    set /a PEND+=1
    set /a PEND_READY+=1
    echo [READY  ] %NAME%  0 failed -- move it: git mv tests/pending/%NAME%.gd tests/
  )
  exit /b 0
)
if "%BAD%"=="2" (
  echo [HUNG   ] %TAG% %NAME%  killed on timeout -- no verdict
  if "%TAG%"=="pending" (
    set /a PEND+=1
    set /a PEND_RED+=1
  ) else (
    set /a FAILED+=1
    set "RL_%REDLIST%=%NAME% [HUNG]" & set /a REDLIST+=1
  )
  exit /b 0
)
echo [FAIL   ] %TAG% %NAME%  see %LOG%
if "%TAG%"=="pending" (
  set /a PEND+=1
  set /a PEND_RED+=1
  REM Coverage-mismatch check without a CJK literal (this file must stay pure
  REM ASCII so it runs under any console code page). The test prints
  REM "[FAIL] ... : should run N checks" when a section got skipped.
  findstr /C:"%COV_MARK%" "%LOG%" >nul 2>nul && echo [DANGER ] %NAME%  expected-checks mismatch -- see %LOG%
) else (
  set /a FAILED+=1
  set "RL_%REDLIST%=%NAME%" & set /a REDLIST+=1
)
exit /b 0
