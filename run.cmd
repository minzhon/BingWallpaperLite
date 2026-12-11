@echo off
rem Manual run: refresh the wallpaper now (console output visible).
rem Extra arguments are passed through, e.g.  run.cmd -Force  /  run.cmd -Market en-US
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0BingWallpaperLite.ps1" %*
echo.
pause
