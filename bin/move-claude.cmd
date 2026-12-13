@echo off
rem Runs the Bash script move-claude (next to this file) with Git Bash, so that
rem move-claude works from PowerShell and cmd. Git Bash is looked up like setup.ps1
rem does: CLAUDE_CODE_GIT_BASH_PATH, the Git for Windows registry key (HKLM, then
rem HKCU), Program Files, LOCALAPPDATA\Programs\Git, then bash.exe on the PATH.
rem Each folder variable is checked first: an empty one would point at the root of
rem the current drive.
setlocal
rem The folder of this file comes from a subroutine: when cmd runs a batch file
rem found on the PATH through a quoted name ("move-claude" ...), %~dp0 in the main
rem body can resolve against the current folder instead; in a called label it
rem is always the folder of the batch file.
call :here
set "GITBASH="
if defined CLAUDE_CODE_GIT_BASH_PATH if exist "%CLAUDE_CODE_GIT_BASH_PATH%" set "GITBASH=%CLAUDE_CODE_GIT_BASH_PATH%"
for %%K in (HKLM HKCU) do if not defined GITBASH for /f "tokens=1,2,*" %%A in ('reg query "%%K\SOFTWARE\GitForWindows" /v InstallPath 2^>nul') do if /i "%%A"=="InstallPath" if not "%%C"=="" if exist "%%C\bin\bash.exe" set "GITBASH=%%C\bin\bash.exe"
if not defined GITBASH if defined ProgramFiles if exist "%ProgramFiles%\Git\bin\bash.exe" set "GITBASH=%ProgramFiles%\Git\bin\bash.exe"
if not defined GITBASH if defined ProgramW6432 if exist "%ProgramW6432%\Git\bin\bash.exe" set "GITBASH=%ProgramW6432%\Git\bin\bash.exe"
if not defined GITBASH if not "%ProgramFiles(x86)%"=="" if exist "%ProgramFiles(x86)%\Git\bin\bash.exe" set "GITBASH=%ProgramFiles(x86)%\Git\bin\bash.exe"
if not defined GITBASH if defined LOCALAPPDATA if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "GITBASH=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
rem Last resort: bash.exe in a PATH folder only ($PATH: keeps "where" out of the
rem current folder, and the file name check rules out bash.bat, bash.cmd and the
rem like), skipping WSL's launcher (System32) and the Store aliases (WindowsApps).
if not defined GITBASH for /f "delims=" %%B in ('where "$PATH:bash.exe" 2^>nul ^| findstr /V /I /C:"\\System32\\" /C:"\\SysNative\\" /C:"\\SysWOW64\\" /C:"\\WindowsApps\\"') do if not defined GITBASH if /i "%%~nxB"=="bash.exe" set "GITBASH=%%B"
if not defined GITBASH (
  echo move-claude: error: Git Bash not found. Install Git for Windows from https://git-scm.com/download/win or set CLAUDE_CODE_GIT_BASH_PATH to your bash.exe 1>&2
  exit /b 1
)
"%GITBASH%" "%HERE%move-claude" %*
exit /b %errorlevel%

:here
set "HERE=%~dp0"
goto :eof
