@echo off
rem Double-click to run every automated Windows check, install and launch.
rem Pass -NoInstall to stop after the installer build, or -Quick to skip it.
rem No prompts: the window stays open only while the checks run.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0verify-windows.ps1" %*
