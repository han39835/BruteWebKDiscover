@echo off
setlocal
cd /d "%~dp0"
echo.
echo ============================================================
echo    Akatsuki / PhantomHEN — FW 14.04 primary host
echo ============================================================
echo.
echo Kernel freezes remain possible on experimental builds.
echo Close any older server windows first.
echo.
set "PORT=%~1"
if not defined PORT set "PORT=8000"
set "PYCMD="
where py >nul 2>nul && set "PYCMD=py -3"
if not defined PYCMD (where python >nul 2>nul && set "PYCMD=python")
if not defined PYCMD (
  echo ERROR: Python 3 was not found.
  pause
  exit /b 1
)
if not exist "hen1404.bin" if not exist "hen1402_184.bin" (
  echo ERROR: place hen1404.bin and/or hen1402_184.bin next to this BAT.
  pause
  exit /b 2
)
echo.
echo Starting 14.04 host on port %PORT%.
echo Use ONLY the fresh PS4 URL printed by THIS window.
echo.
if not defined CF_TUNNEL set "CF_TUNNEL="
%PYCMD% server.py %PORT%
if errorlevel 1 (
  echo.
  echo HOST ERROR. If port is busy, close old server or:
  echo   START_HEN_1404.bat 8765
)
echo.
pause
endlocal
