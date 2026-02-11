
@echo off
echo --- Starting ASIC Flow (OpenLane 2) ---
echo Target Image: efabless/openlane:latest

rem Check Docker
docker info >nul 2>&1
if %errorlevel% neq 0 (
    echo ERROR: Docker is not running or not installed.
    echo Please start Docker Desktop and try again.
    pause
    exit /b
)

echo.
echo Pulling latest OpenLane image...
docker pull efabless/openlane:latest

echo.
echo Running Flow...
echo This may take 10-30 minutes depending on your PC.
echo.

rem Run Docker
rem Mount current dir to /work
rem Run python module openlane.cli
docker run --rm -v "%~dp0.":/work -w /work efabless/openlane:latest python3 -m openlane.cli --config config.json

if %errorlevel% neq 0 (
    echo.
    echo ERROR: Flow Failed. Check logs in 'runs/' directory.
) else (
    echo.
    echo SUCCESS: GDSII Generated in 'runs/' directory!
)

pause
