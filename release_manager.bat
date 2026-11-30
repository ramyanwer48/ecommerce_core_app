@echo off
title Ramy Store ERP - Release & Update Manager
setlocal enabledelayedexpansion
set "PATH=%USERPROFILE%\.shorebird\bin;%PATH%"

if not exist "pubspec.yaml" (
    echo [ERROR] Please place this file inside your Flutter project root folder next to pubspec.yaml!
    pause
    exit /b 1
)

:MENU
cls
echo ========================================================
echo          RAMY STORE ERP - RELEASE MANAGER
echo ========================================================
for /f "tokens=*" %%a in ('findstr /r "^version:" pubspec.yaml') do set "CURRENT_VER=%%a"
echo  Current pubspec.yaml -^> !CURRENT_VER!
echo ========================================================
echo.
echo  [1] Build Standard Release APK (Flutter -^> GitHub)
echo  [2] Build Shorebird Release APK (Supports Silent Patch -^> GitHub)
echo  [3] Push Silent Dart Update (Shorebird Patch - No APK)
echo  [4] Exit
echo.
set "CHOICE="
set /p "CHOICE=Choose an option (1-4): "

if "%CHOICE%"=="1" goto BUILD_FLUTTER
if "%CHOICE%"=="2" goto BUILD_SHOREBIRD
if "%CHOICE%"=="3" goto PATCH_SHOREBIRD
if "%CHOICE%"=="4" exit /b 0
goto MENU

:ASK_VERSION
set "NEW_VER="
echo.
echo  Example: 1.0.5+5  (Must increase the number after +)
set /p "NEW_VER=Enter new version (or press Enter to keep current): "
if "!NEW_VER!"=="" exit /b 0
echo !NEW_VER! | findstr "+" >nul
if errorlevel 1 (
    echo [ERROR] Version must include + build number, e.g. 1.0.5+5
    goto ASK_VERSION
)
powershell -NoProfile -Command "$lines = Get-Content 'pubspec.yaml'; $out = foreach ($l in $lines) { if ($l.TrimStart().StartsWith('version:')) { 'version: ' + $env:NEW_VER } else { $l } }; [System.IO.File]::WriteAllLines((Resolve-Path 'pubspec.yaml').Path, $out)"
echo [OK] pubspec.yaml updated to version: !NEW_VER!
exit /b 0

:COPY_APK
set "OUT_DIR=%~dp0release_output"
if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"
set "APK_SRC="
if exist "build\app\outputs\flutter-apk\app-release.apk" set "APK_SRC=build\app\outputs\flutter-apk\app-release.apk"
if not defined APK_SRC if exist "build\app\outputs\apk\release\app-release.apk" set "APK_SRC=build\app\outputs\apk\release\app-release.apk"

if not defined APK_SRC (
    echo [ERROR] Built APK file not found!
    pause
    goto MENU
)

copy /Y "%APK_SRC%" "%OUT_DIR%\RamyStoreERP.apk" >nul
echo.
echo ========================================================
echo  [SUCCESS] Ready for GitHub:
echo  %OUT_DIR%\RamyStoreERP.apk
echo ========================================================
explorer "%OUT_DIR%"
pause
goto MENU

:BUILD_FLUTTER
call :ASK_VERSION
if exist "build\app\outputs\flutter-apk\app-release.apk" del /Q "build\app\outputs\flutter-apk\app-release.apk"
if exist "build\app\outputs\apk\release\app-release.apk" del /Q "build\app\outputs\apk\release\app-release.apk"
echo.
echo [1/2] Running flutter pub get...
call flutter pub get
if errorlevel 1 (
    echo [ERROR] flutter pub get failed!
    pause
    goto MENU
)
echo [2/2] Building Release APK...
call flutter build apk --release
if errorlevel 1 (
    echo [ERROR] Build failed!
    pause
    goto MENU
)
goto COPY_APK

:BUILD_SHOREBIRD
where shorebird >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Shorebird is not installed yet. Install it first in PowerShell!
    pause
    goto MENU
)
call :ASK_VERSION
if exist "build\app\outputs\flutter-apk\app-release.apk" del /Q "build\app\outputs\flutter-apk\app-release.apk"
if exist "build\app\outputs\apk\release\app-release.apk" del /Q "build\app\outputs\apk\release\app-release.apk"
echo.
echo [1/2] Running flutter pub get...
call flutter pub get
echo [2/2] Building Shorebird Release APK (Flutter 3.47.2)...
call shorebird release android --artifact apk --flutter-version=3.47.2
set "SB_ERR=!errorlevel!"
call flutter pub get >nul 2>&1
if not "!SB_ERR!"=="0" (
    echo [ERROR] Shorebird release failed!
    pause
    goto MENU
)
goto COPY_APK

:PATCH_SHOREBIRD
where shorebird >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Shorebird is not installed yet. Install it first in PowerShell!
    pause
    goto MENU
)
echo.
echo [INFO] Pushing silent Dart patch to customers...
call shorebird patch android
set "SB_ERR=!errorlevel!"
call flutter pub get >nul 2>&1
if not "!SB_ERR!"=="0" (
    echo [ERROR] Shorebird patch failed!
    pause
    goto MENU
)
echo.
echo ========================================================
echo  [SUCCESS] Silent patch published!
echo  Customers will receive it automatically on next restart.
echo ========================================================
pause
goto MENU
)
echo.
echo ========================================================
echo  [SUCCESS] Silent patch published!
echo  Customers will receive it automatically on next restart.
echo ========================================================
pause
goto MENU
