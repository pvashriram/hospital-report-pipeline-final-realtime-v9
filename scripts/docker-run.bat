@echo off
setlocal enabledelayedexpansion
rem Builds the hospital-pipeline-cli image and runs deploy/validate/teardown inside it.

set IMAGE=hospital-pipeline-cli
set ACTION=%~1
set ALERT_EMAIL=%~2
set ROOT=%~dp0..

if "%ACTION%"=="" (
  echo Usage: docker-run.bat ^<deploy^|validate^|teardown^> [alert-email]
  exit /b 1
)

docker build -t %IMAGE% "%ROOT%"
if errorlevel 1 exit /b 1

set MOUNTS=-v "%ROOT%:/workspace" -v "%USERPROFILE%\.aws:/root/.aws:ro"

if /I "%ACTION%"=="deploy" (
  if "%ALERT_EMAIL%"=="" (
    echo Usage: docker-run.bat deploy your-email@example.com
    exit /b 1
  )
  docker run --rm -it %MOUNTS% %IMAGE% ./scripts/deploy.ps1 -AlertEmail "%ALERT_EMAIL%"
) else if /I "%ACTION%"=="validate" (
  docker run --rm -it %MOUNTS% %IMAGE% ./scripts/validate.ps1
) else if /I "%ACTION%"=="teardown" (
  docker run --rm -it %MOUNTS% %IMAGE% ./scripts/teardown.ps1
) else (
  echo Unknown action "%ACTION%". Use deploy, validate, or teardown.
  exit /b 1
)
