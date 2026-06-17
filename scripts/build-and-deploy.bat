@echo off
REM Wrapper so build-and-deploy.ps1 can be run from cmd / double-click.
REM Passes through any args, e.g.:  build-and-deploy.bat -SkipBuild
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-and-deploy.ps1" %*
exit /b %ERRORLEVEL%
