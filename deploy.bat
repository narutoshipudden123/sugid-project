@echo off
setlocal EnableExtensions

cd /d "%~dp0"

set "FIREBASE_PROJECT=sugid-5f349"
set "HOSTING_SITE=sugid-5f349-e1b41"
set "FLUTTER_CMD=flutter"
if exist "C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat" (
    where flutter >nul 2>&1
    if errorlevel 1 set "FLUTTER_CMD=C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat"
)

set "ACTION=%~1"
set "FLAG=%~2"
set "EXTRA_ARG=%~3"
set "DRY_RUN=0"

if not "%EXTRA_ARG%"=="" (
    echo [ERROR] Unexpected extra argument: %EXTRA_ARG%
    echo.
    goto :usage_error
)

if "%ACTION%"=="" goto :usage
if /I "%ACTION%"=="help" goto :usage
if /I "%ACTION%"=="-h" goto :usage
if /I "%ACTION%"=="--help" goto :usage

if /I "%FLAG%"=="--dry-run" (
    set "DRY_RUN=1"
) else if not "%FLAG%"=="" (
    echo [ERROR] Unknown option: %FLAG%
    echo.
    goto :usage_error
)

if not exist "firebase.json" (
    echo [ERROR] firebase.json not found in %CD%.
    exit /b 1
)
if not exist ".firebaserc" (
    echo [ERROR] .firebaserc not found in %CD%.
    exit /b 1
)

if /I "%ACTION%"=="build-web" goto :action_build_web
if /I "%ACTION%"=="hosting" goto :action_hosting
if /I "%ACTION%"=="storage-rules" goto :action_storage_rules
if /I "%ACTION%"=="firestore-rules" goto :action_firestore_rules

echo [ERROR] Unknown command: %ACTION%
echo.
goto :usage_error

:build_web_impl
echo [BUILD] Building fresh Flutter Web release bundle...
if "%DRY_RUN%"=="1" (
    echo [DRY-RUN] Would run: call "%FLUTTER_CMD%" build web --release
    echo [DRY-RUN] Would verify: build\web\index.html, build\web\flutter_bootstrap.js, and build\web\main.dart.js
    exit /b 0
)

call "%FLUTTER_CMD%" build web --release
if errorlevel 1 (
    echo [ERROR] Flutter web build failed. Deployment aborted.
    exit /b 1
)

if not exist "build\web\index.html" (
    echo [ERROR] Expected build output missing: build\web\index.html
    exit /b 1
)
if not exist "build\web\flutter_bootstrap.js" (
    echo [ERROR] Expected build output missing: build\web\flutter_bootstrap.js
    exit /b 1
)
if not exist "build\web\main.dart.js" (
    echo [ERROR] Expected build output missing: build\web\main.dart.js
    exit /b 1
)

echo [OK] Verified fresh Flutter Web build output in build\web.
exit /b 0

:action_build_web
call :build_web_impl
exit /b %ERRORLEVEL%

:action_hosting
echo ========================================================
echo   SUGID Hosting-Only Deployment
echo   Project: %FIREBASE_PROJECT%
echo   Site:    %HOSTING_SITE%
echo   Scope:   hosting:%HOSTING_SITE% ONLY (no rules deployed)
echo ========================================================
call :build_web_impl
if errorlevel 1 exit /b 1

if "%DRY_RUN%"=="1" (
    echo [DRY-RUN] Would run: call firebase deploy --project %FIREBASE_PROJECT% --only hosting:%HOSTING_SITE%
    exit /b 0
)

call firebase deploy --project %FIREBASE_PROJECT% --only hosting:%HOSTING_SITE%
if errorlevel 1 (
    echo [ERROR] Firebase Hosting deployment failed.
    exit /b 1
)
echo [OK] Hosting deployment complete: https://%HOSTING_SITE%.web.app
exit /b 0

:action_storage_rules
echo ========================================================
echo   SUGID Storage Rules Deployment
echo   Project: %FIREBASE_PROJECT%
echo   Scope:   storage rules ONLY (storage.rules)
echo ========================================================
if not exist "storage.rules" (
    echo [ERROR] storage.rules not found in %CD%.
    exit /b 1
)

if "%DRY_RUN%"=="1" (
    echo [DRY-RUN] Would run: call firebase deploy --project %FIREBASE_PROJECT% --only storage
    exit /b 0
)

call firebase deploy --project %FIREBASE_PROJECT% --only storage
if errorlevel 1 (
    echo [ERROR] Firebase Storage rules deployment failed.
    exit /b 1
)
echo [OK] Storage rules deployment complete.
exit /b 0

:action_firestore_rules
echo ========================================================
echo   SUGID Firestore Rules Deployment
echo   Project: %FIREBASE_PROJECT%
echo   Scope:   firestore:rules ONLY (firestore.rules)
echo ========================================================
echo [NOTICE] Ensure updated web and mobile clients sending incidentTime
echo          are deployed before enabling required incidentTime rules.
if not exist "firestore.rules" (
    echo [ERROR] firestore.rules not found in %CD%.
    exit /b 1
)

if "%DRY_RUN%"=="1" (
    echo [DRY-RUN] Would run: call firebase deploy --project %FIREBASE_PROJECT% --only firestore:rules
    exit /b 0
)

call firebase deploy --project %FIREBASE_PROJECT% --only firestore:rules
if errorlevel 1 (
    echo [ERROR] Firebase Firestore rules deployment failed.
    exit /b 1
)
echo [OK] Firestore rules deployment complete.
exit /b 0

:usage
echo ========================================================
echo   SUGID Safe Deployment Script (No Auto-Deploy)
echo   Project: %FIREBASE_PROJECT% ^| Hosting: %HOSTING_SITE%
echo ========================================================
echo.
echo Usage:
echo   deploy.bat build-web [--dry-run]
echo       Build fresh Flutter Web release bundle and verify output.
echo   deploy.bat hosting [--dry-run]
echo       Build fresh Flutter Web bundle, then deploy Hosting ONLY.
echo   deploy.bat storage-rules [--dry-run]
echo       Deploy storage.rules ONLY.
echo   deploy.bat firestore-rules [--dry-run]
echo       Deploy firestore.rules ONLY.
echo.
echo Recommended rollout order:
echo   1. deploy.bat hosting
echo   2. deploy.bat storage-rules
echo   3. deploy.bat firestore-rules
echo.
echo No deployment was executed. Pass an explicit target command.
exit /b 0

:usage_error
call :usage
exit /b 1
