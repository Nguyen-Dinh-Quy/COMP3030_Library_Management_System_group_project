@echo off
rem Start the Library Management System. Double-click this file, or run
rem     start-windows.bat -Setup
rem to rebuild the database and demo data first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start_windows.ps1" %*
if errorlevel 1 pause
