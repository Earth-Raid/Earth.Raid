@echo off
title Rally-Maps local (Earth.Raid)
cd /d "%~dp0"
rem Carpeta de importacion de Earth.Raid. Para otra ruta, crea config.bat con: set "RALLYMAPS_EXPORT_DIR=..."
if exist config.bat call config.bat
if not defined RALLYMAPS_EXPORT_DIR set "RALLYMAPS_EXPORT_DIR=%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\settings\earthRaid\import"
set "PY=py"
py --version >"%TEMP%\er_py.txt" 2>&1 || set "PY=python"
echo Python: %PY%   Carpeta de importacion: %RALLYMAPS_EXPORT_DIR%
echo Comprobando lo necesario (la primera vez descarga unos 150 MB)...
%PY% -m pip install -q -r requirements.txt
%PY% -m playwright install chromium
echo.
echo Listo: http://127.0.0.1:8000/docs  (cierra esta ventana para pararlo)
%PY% -m uvicorn rallymaps_api.server:app --host 127.0.0.1 --port 8000
pause
