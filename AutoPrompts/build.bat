@echo off
rem Builds with the C# compiler that comes with Windows. Nothing to install.
setlocal
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
cd /d "%~dp0"
"%CSC%" /nologo /optimize /platform:x64 /target:winexe /r:System.ServiceProcess.dll /out:AC6-Prompts.exe Source\AC6-Prompts.cs || exit /b 1
"%CSC%" /nologo /optimize /unsafe /platform:x64 /target:winexe /out:FindSetting.exe Source\FindSetting.cs || exit /b 1
echo Done: AC6-Prompts.exe and FindSetting.exe
