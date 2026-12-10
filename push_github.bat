@echo off
echo ========================================================
echo   SUGID Disaster Incident Dispatch - Push to GitHub
echo ========================================================
echo.

cd /d "%~dp0"

set /p REPO_URL="Paste your GitHub Repository URL (e.g. https://github.com/username/sugid.git): "

if "%REPO_URL%"=="" (
    echo [ERROR] No repository URL provided.
    pause
    exit /b
)

echo.
echo Setting remote to: %REPO_URL%
git remote remove origin 2>nul
git remote add origin %REPO_URL%
git branch -M main
echo Pushing commits to GitHub...
git push -u origin main

echo.
echo ========================================================
echo   GIT PUSH FINISHED!
echo ========================================================
echo.
pause
