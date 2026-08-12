@echo off
setlocal enabledelayedexpansion

title WireGuard VPS Helper
cls
echo ======================================================================
echo           WireGuard VPS Server - Windows Helper Tool
echo ======================================================================
echo.

echo [1] Upload this project to your Linux VPS via SCP
echo [2] SSH into your Linux VPS
echo [3] View Quick Instructions
echo [4] Exit
echo.

set /p choice="Select an option (1-4): "

if "%choice%"=="1" goto upload
if "%choice%"=="2" goto ssh_connect
if "%choice%"=="3" goto instructions
if "%choice%"=="4" goto end
goto end

:upload
cls
echo ----------------------------------------------------------------------
echo Uploading project files to Linux VPS...
echo ----------------------------------------------------------------------
set /p vps_user="Enter VPS SSH username (default: root): "
if "%vps_user%"=="" set vps_user=root

set /p vps_ip="Enter your VPS IP address: "
if "%vps_ip%"=="" (
    echo Error: VPS IP cannot be empty.
    pause
    goto end
)

echo.
echo Uploading files via scp...
REM Use quotes around source path to handle spaces in directory names
scp -r "%~dp0." "%vps_user%@%vps_ip%:~/wireguard-vpn"

if %errorlevel% equ 0 (
    echo.
    echo ======================================================================
    echo Files uploaded successfully to ~/wireguard-vpn on your VPS!
    echo.
    echo Next steps:
    echo 1. SSH into your VPS: ssh %vps_user%@%vps_ip%
    echo 2. Run: cd ~/wireguard-vpn ^&^& chmod +x *.sh ^&^& sudo bash deploy.sh
    echo ======================================================================
) else (
    echo.
    echo Upload failed. Check your IP and SSH credentials.
)
pause
goto end

:ssh_connect
cls
set /p vps_user="Enter VPS SSH username (default: root): "
if "%vps_user%"=="" set vps_user=root
set /p vps_ip="Enter your VPS IP address: "
if "%vps_ip%"=="" (
    echo Error: VPS IP cannot be empty.
    pause
    goto end
)
echo Connecting to %vps_user%@%vps_ip%...
ssh "%vps_user%@%vps_ip%"
goto end

:instructions
cls
type "%~dp0quick-deploy.txt"
pause
goto end

:end
endlocal
exit /b
