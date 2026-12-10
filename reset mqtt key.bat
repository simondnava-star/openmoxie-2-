@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%CD%"
set "BACKUP="
set "CREATED="
set "SSL="

echo ============================================================
echo  Reset MQTT key
echo ============================================================
echo.
echo This makes brand-new OpenMoxie broker keys in the "keys"
echo folder next to this file:
echo.
echo     ca.crt  mosquitto.crt  mosquitto.csr  mosquitto.key
echo.
echo Your old keys are backed up first. If anything fails, your
echo old keys are put back.
echo.
echo Run this file from your OpenMoxie folder - the folder with
echo mqtt.Dockerfile in it.
echo.
echo WARNING: never upload the keys folder, or a keys-backup
echo folder, to GitHub. They contain a private key.
echo.
set /p "CONFIRM=Type RESET and press Enter to continue: "
if /i "%CONFIRM%"=="RESET" goto confirmed
echo.
echo Cancelled. Nothing was changed.
pause
exit /b 0

:confirmed
rem --- Find OpenSSL: PATH first, then Git for Windows, then Docker ---
where openssl >nul 2>nul
if not errorlevel 1 set "SSL=openssl"
if defined SSL goto ssl_found
if exist "%ProgramFiles%\Git\usr\bin\openssl.exe" set SSL="%ProgramFiles%\Git\usr\bin\openssl.exe"
if defined SSL goto ssl_found
if exist "%ProgramFiles(x86)%\Git\usr\bin\openssl.exe" set SSL="%ProgramFiles(x86)%\Git\usr\bin\openssl.exe"
if defined SSL goto ssl_found
where docker >nul 2>nul
if errorlevel 1 goto no_openssl
docker info >nul 2>nul
if errorlevel 1 goto docker_off
set SSL=docker run --rm -v "%ROOT%\keys:/keys" -w /keys alpine/openssl
echo No OpenSSL found on this PC, so Docker will run it instead.
echo The first run may download a small OpenSSL image. That is normal.
echo.

:ssl_found
rem --- Back up the old keys ---
for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "STAMP=%%i"
if not defined STAMP set "STAMP=backup"
if not exist keys goto make_keys
set "BACKUPNAME=keys-backup-%STAMP%"
echo Backing up old keys to %BACKUPNAME% ...
xcopy /e /i /y /q keys "%BACKUPNAME%" >nul
if errorlevel 1 goto fail
set "BACKUP=%BACKUPNAME%"
goto keys_ready

:make_keys
mkdir keys
if errorlevel 1 goto fail
set "CREATED=1"

:keys_ready
cd /d "%ROOT%\keys"
if errorlevel 1 goto fail

echo Making new CA...
%SSL% req -x509 -newkey rsa:2048 -keyout ca.key -out ca.crt -days 3650 -nodes -subj "/CN=OpenMoxie CA"
if errorlevel 1 goto fail

echo Making new broker key...
%SSL% req -newkey rsa:2048 -keyout mosquitto.key -out mosquitto.csr -nodes -subj "/CN=localhost"
if errorlevel 1 goto fail

> mosquitto-ext.cnf echo subjectAltName=DNS:localhost,DNS:openmoxie-mqtt,IP:127.0.0.1

echo Signing broker certificate...
%SSL% x509 -req -in mosquitto.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out mosquitto.crt -days 3650 -sha256 -extfile mosquitto-ext.cnf
if errorlevel 1 goto fail

echo Checking new certificate...
%SSL% verify -CAfile ca.crt mosquitto.crt
if errorlevel 1 goto fail

rem --- The CA private key must not stay in keys: it would be baked
rem --- into the broker image and could leak. Delete it. ---
if exist ca.key del /q ca.key
if exist ca.srl del /q ca.srl
if exist mosquitto-ext.cnf del /q mosquitto-ext.cnf

cd /d "%ROOT%"
echo.
echo ============================================================
echo  Done. New MQTT keys are in:
echo  %ROOT%\keys
echo ============================================================
dir /b keys
echo.
if defined BACKUP echo Old keys are backed up in %BACKUP%.
if defined BACKUP echo Keep that folder private. Once Moxie reconnects fine, delete it.
echo.
echo Next step: rebuild the MQTT broker so it picks up the new
echo keys. Run this from the folder with the docker-compose.yml
echo you normally start OpenMoxie with:
echo.
echo     docker compose up -d --build mqtt
echo.
echo Then check that Moxie reconnects. She connects with
echo certificate checking off, so she should reconnect on her own.
echo.
pause
exit /b 0

:no_openssl
echo.
echo Could not find OpenSSL, and Docker was not found either.
echo Install Docker Desktop or Git for Windows, then run this
echo file again. Nothing was changed.
pause
exit /b 1

:docker_off
echo.
echo Could not find OpenSSL, and Docker Desktop is not running.
echo Start Docker Desktop, wait for it to finish loading, then
echo run this file again. Nothing was changed.
pause
exit /b 1

:fail
echo.
echo Something failed while making the new keys.
cd /d "%ROOT%"
if defined BACKUP goto restore_backup
if defined CREATED goto remove_incomplete
echo Your old keys were not touched.
goto fail_end

:restore_backup
echo Putting your old keys back from %BACKUP% ...
if exist keys rmdir /s /q keys
xcopy /e /i /y /q "%BACKUP%" keys >nul
echo Old keys restored. The backup folder is still there too.
goto fail_end

:remove_incomplete
if exist keys rmdir /s /q keys
echo Removed the incomplete new keys folder.

:fail_end
echo Do not rebuild the broker until this file finishes with "Done".
pause
exit /b 1
