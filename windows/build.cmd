@echo off
setlocal
cd /d "%~dp0.."
if not exist build mkdir build
if not exist dist mkdir dist
where cl.exe >nul 2>&1
if errorlevel 1 (
  for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do call "%%i\VC\Auxiliary\Build\vcvars64.bat"
)
python tools\shader.py || exit /b 1
copy /y assets\*.png build\ >nul || exit /b 1
rc /nologo /i windows /fo build\icon.res windows\icon.rc || exit /b 1
cl /nologo /EHsc /O2 /std:c++17 /utf-8 /MT tests\gaze.cpp /Fobuild\test.obj /Febuild\gaze.exe || exit /b 1
build\gaze.exe || exit /b 1
cl /nologo /EHsc /O2 /std:c++17 /utf-8 /MT windows\main.cpp build\icon.res /Fobuild\main.obj /Febuild\AmberEye.exe /link /SUBSYSTEM:WINDOWS d3d11.lib dxgi.lib d3dcompiler.lib windowscodecs.lib ole32.lib shell32.lib user32.lib advapi32.lib uuid.lib wtsapi32.lib || exit /b 1
if not exist build\AmberEye.exe (dir build & exit /b 1)
set "NSIS=%ProgramFiles(x86)%\NSIS\makensis.exe"
if not exist "%NSIS%" set "NSIS=makensis.exe"
"%NSIS%" /V2 windows\setup.nsi || exit /b 1
