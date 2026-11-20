@echo off
rem Starts the IMS desktop app without a console window. Double-click to run.
rem Which database it uses (this PC or Supabase) is set with "ims connect" / "ims use-local".
cd /d "%~dp0"
if exist ".venv\Scripts\pythonw.exe" (
    start "" ".venv\Scripts\pythonw.exe" -m ims
) else (
    echo The app is not installed yet. In this folder run:  uv sync
    pause
)
