@echo off
chcp 65001 >nul
cd /d "%~dp0"
set PY=
where py >nul 2>nul && set PY=py -3
if not defined PY (where python >nul 2>nul && set PY=python)
if not defined PY (
  echo [ERROR] Python not found. Install Python 3.9+ from python.org and tick "Add python.exe to PATH".
  pause
  exit /b 1
)
%PY% --version
echo.
echo ===== 1/2 Emby survey =====
%PY% tools\survey_emby.py
echo.
echo ===== 2/2 NAS survey =====
%PY% tools\survey_nas.py
echo.
echo Done. Please zip the "_survey" folder and send it back.
pause
