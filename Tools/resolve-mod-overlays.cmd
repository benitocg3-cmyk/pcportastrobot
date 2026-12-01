@echo off
rem Called by Run-AstroHybrid.bat; exports only APS5_PATH_OVERLAYS.
rem Keep user routing and the full-root fallback for other mod layouts.
if defined APS5_PATH_OVERLAYS exit /b 0
if "%~1"=="" exit /b 1
if not exist "%~f1\" exit /b 0
set "_ASTRO_MOD_ENTRIES="
set "_ASTRO_MOD_GFX_ONLY=1"
for /f "delims=" %%E in ('dir /b /a "%~f1\*" 2^>nul') do (
    set "_ASTRO_MOD_ENTRIES=1"
    if /i not "%%E"=="data" set "_ASTRO_MOD_GFX_ONLY="
)
if not defined _ASTRO_MOD_ENTRIES goto :done
for /f "delims=" %%E in ('dir /b /a "%~f1\data\*" 2^>nul') do if /i not "%%E"=="prein" set "_ASTRO_MOD_GFX_ONLY="
for /f "delims=" %%E in ('dir /b /a "%~f1\data\prein\*" 2^>nul') do if /i not "%%E"=="effects" set "_ASTRO_MOD_GFX_ONLY="
for /f "delims=" %%E in ('dir /b /a "%~f1\data\prein\effects\*" 2^>nul') do if /i not "%%E"=="gfx" set "_ASTRO_MOD_GFX_ONLY="
if not exist "%~f1\data\prein\effects\gfx\" set "_ASTRO_MOD_GFX_ONLY="
if defined _ASTRO_MOD_GFX_ONLY (
    set "_ASTRO_MOD_ENTRIES="
    for /f "delims=" %%E in ('dir /b /a "%~f1\data\prein\effects\gfx\*" 2^>nul') do set "_ASTRO_MOD_ENTRIES=1"
    if defined _ASTRO_MOD_ENTRIES set "APS5_PATH_OVERLAYS=/app0/data/prein/effects/gfx=%~f1\data\prein\effects\gfx"
) else (
    set "APS5_PATH_OVERLAYS=/app0=%~f1"
)
:done
set "_ASTRO_MOD_ENTRIES="
set "_ASTRO_MOD_GFX_ONLY="
exit /b 0
