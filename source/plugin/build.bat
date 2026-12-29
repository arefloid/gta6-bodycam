@echo off
rem Builds BodycamLens.asi. Run it in "x64 Native Tools Command Prompt for VS 2022".
rem VICEHOOK_SDK is the SDK folder of the ViceHook release: set VICEHOOK_SDK=C:\path\to\ViceHook\SDK
setlocal
cd /d "%~dp0"
if not exist "%VICEHOOK_SDK%\lib\ViceHook.lib" echo Set VICEHOOK_SDK to the SDK folder of ViceHook first.& exit /b 1
if not exist build mkdir build
fxc /nologo /O3 /T vs_5_0 /E vs /Vn g_vs /Fh build\vs.h lens.hlsl >nul || exit /b 1
for %%e in (light bright record wipe) do fxc /nologo /O3 /T ps_5_0 /E %%e /Vn g_%%e /Fh build\%%e.h lens.hlsl >nul || exit /b 1
cl /nologo /std:c++17 /EHsc /O2 /MT /W3 /utf-8 /LD /Ibuild /I. /I"%VICEHOOK_SDK%\inc" plugin.cpp /Fobuild\ /Fe:build\BodycamLens.asi /link /IMPLIB:build\BodycamLens.lib "%VICEHOOK_SDK%\lib\ViceHook.lib" d3d12.lib user32.lib || exit /b 1
echo Done: build\BodycamLens.asi
