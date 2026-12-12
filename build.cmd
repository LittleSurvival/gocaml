@echo off
setlocal
python -X utf8 "%~dp0scripts\windows.py" %*
exit /b %errorlevel%
