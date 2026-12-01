@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "APP_NAME=Easy Minecraft Server Installer"
set "APP_VERSION=1.7.2"
set "MODE=install"
set "MODE_SET=0"
set "MODE_LABEL=interactive"
set "EULA_ACCEPTED=0"
set "ASSUME_YES=0"
set "NON_INTERACTIVE=0"
set "ACCEPT_JDK=0"
set "JSON_MODE=0"
set "JSON_FD_READY=0"
set "JSON_DONE=0"
set "QUIET=0"
set "NO_COLOR_FLAG=0"
set "LOG_FILE="
set "LOG_BUFFER="
set "TMP_DIR="
set "NAME="
set "NAME_EXPLICIT=0"
set "SERVER_DIR="
set "SERVER_DIR_OPT="
set "VERSION="
set "LOADER="
set "RAM_GB="
set "JAR_NAME="
set "JAR_URL="
set "JAR_SHA1="
set "JAR_SIZE=0"
set "LOADER_DETAIL="
set "JAVA_REQUIRED="
set "MC_META="
set "JAVA_MODE=system"
set "JAVA_BIN=java"
set "JAVA_DETAIL="
set "SYS_JAVA_MAJOR="
set "LOCAL_JAVA_MAJOR="
set "JDK_FEATURE="
set "LOCAL_JAVA_HOME="
set "PS_OUT="
set "PS_EXPR="
set "EXIT_CODE=0"
set "INTERACTIVE=0"
set "TARGET_SPECIFIED=0"
set "TARGET_EXISTS=0"
set "TARGET_IS_DIR=0"
set "JAVA_SATISFIED=0"
set "JAVA_LOCAL_NEEDED=0"
set "JAVA_LOCAL_FEATURE="
set "DISK_FREE_MB="
set "JSON_FILE="
set "WARN_FILE=%TEMP%\mc-installer-warn-%RANDOM%-%RANDOM%.txt"
type nul > "%WARN_FILE%" 2>nul


call :scan_json %*

if /i "%~1"=="--help" goto :usage
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="/?" goto :usage
if /i "%~1"=="--mc-installer-child" goto :run
if "%~1"=="" set "INTERACTIVE=1"

call :parse_args %*
if "%MODE%"=="help" goto :usage
if "%JSON_MODE%"=="1" set "NON_INTERACTIVE=1"
if "%JSON_MODE%"=="1" set "MODE_LABEL=non-interactive"

if "%JSON_MODE%"=="1" (
  cmd /c ""%~f0" --mc-installer-child" 3>&1 1>&2
) else (
  cmd /c ""%~f0" --mc-installer-child"
)
set "RC=%errorlevel%"
if exist "%WARN_FILE%" del /f /q "%WARN_FILE%" >nul 2>&1
if not "%RC%"=="0" if "%INTERACTIVE%"=="1" pause
exit /b %RC%

:scan_json
if "%~1"=="" goto :eof
if /i "%~1"=="--json" set "JSON_MODE=1"
shift
goto :scan_json

:run
title Easy Minecraft Server Installer
set "PARSED=1"
if "%JSON_MODE%"=="1" set "JSON_FD_READY=1"
if "%NON_INTERACTIVE%"=="1" set "MODE_LABEL=non-interactive"

rem Easy Minecraft Server Installer
rem Creates a ready-to-run Minecraft server (vanilla, Fabric, Forge, NeoForge)
rem by downloading the correct files from official sources and preparing the folder.

set "VERSIONS=26.3 26.2 26.1.2 26.1.1 26.1 1.21.11 1.21.10 1.21.9 1.21.8 1.21.7 1.21.6 1.21.5 1.21.4 1.21.3 1.21.2 1.21.1 1.21 1.20.6 1.20.5 1.20.4 1.20.3 1.20.2 1.20.1 1.20 1.19.4 1.19.3 1.19.2 1.19.1 1.19 1.18.2"

set "MANIFEST_URL=https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
set "FORGE_PROMOS_URL=https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
set "FABRIC_LOADER_URL=https://meta.fabricmc.net/v2/versions/loader"
set "FABRIC_INSTALLER_URL=https://meta.fabricmc.net/v2/versions/installer"
set "NEOFORGE_MAVEN=https://maven.neoforged.net/releases/net/neoforged"
set "ADOPTIUM_ASSETS_URL=https://api.adoptium.net/v3/assets/latest"
set "EULA_URL=https://www.minecraft.net/eula"


call :require_https "%MANIFEST_URL%"
call :require_https "%FORGE_PROMOS_URL%"
call :require_https "%FABRIC_LOADER_URL%"
call :require_https "%FABRIC_INSTALLER_URL%"
call :require_https "%NEOFORGE_MAVEN%"
call :require_https "%ADOPTIUM_ASSETS_URL%"

where curl.exe >nul 2>&1
if errorlevel 1 call :die "curl.exe is required but was not found." 4
where powershell.exe >nul 2>&1
if errorlevel 1 call :die "powershell.exe is required but was not found." 6

set "TMP_DIR=%TEMP%\mc-installer-%RANDOM%-%RANDOM%"
mkdir "%TMP_DIR%" >nul 2>&1
if errorlevel 1 call :die "Could not create a temporary directory." 7
set "LOG_BUFFER=%TMP_DIR%\install-server.log"
type nul > "%LOG_BUFFER%" 2>nul
call :log "Starting %APP_NAME% v%APP_VERSION%"
call :log "Mode: %MODE%"
call :log "Working directory: %CD%"
call :log "Script: %~f0"

call :validate_provided_args
if "%MODE%"=="install" if defined NAME if defined VERSION if defined LOADER if defined RAM_GB if "%EULA_ACCEPTED%"=="1" set "NON_INTERACTIVE=1"
if "%NON_INTERACTIVE%"=="1" set "MODE_LABEL=non-interactive"
call :validate_mode_requirements

if "%MODE%"=="list-versions" goto :run_list_versions
if "%MODE%"=="list-loaders" goto :run_list_loaders
if "%MODE%"=="resolve" goto :run_resolve
if "%MODE%"=="check" goto :run_check
if "%MODE%"=="update" goto :run_update
goto :main

:main
call :print_banner
call :ask_name
call :ask_version
call :ask_loader
call :ask_memory
call :resolve_jar
call :assess_java
call :print_summary
call :confirm
if errorlevel 1 (
  call :log "Creation declined"
  call :cancel
)
call :log "Creation confirmed"
call :accept_eula
if errorlevel 1 (
  call :log "EULA declined"
  call :warn "You must accept the Minecraft EULA to continue."
  call :cancel
)
call :log "EULA accepted"

call :log "Creating server folder: %SERVER_DIR%"
mkdir "%SERVER_DIR%" >nul 2>&1
if errorlevel 1 call :die "Could not create the server folder." 7
cd /d "%SERVER_DIR%"
if errorlevel 1 call :die "Could not enter the server folder." 7
call :start_logging
if errorlevel 1 call :warn "Could not create the log file in %SERVER_DIR%."
call :log "Entered server folder: %SERVER_DIR%"

if "%JAVA_MODE%"=="local" if defined JDK_FEATURE call :download_local_jdk

call :download_server_jar "%JAR_NAME%"

if "%LOADER%"=="forge" goto :main_install_forge
if "%LOADER%"=="neoforge" goto :main_install_forge
call :write_run_bat
if not exist "run.bat" call :die "Could not create run.bat." 7
call :write_eula
goto :main_done

:main_install_forge
call :section "Installing server (%LOADER%)"
call :log "Running %LOADER% installer: %JAR_NAME%"
"%JAVA_BIN%" -jar "%JAR_NAME%" --installServer
if errorlevel 1 call :die "Server installation failed." 7
call :apply_forge_memory
call :write_eula
call :wrap_forge_run_script
call :log "%LOADER% installation finished"

:main_done
call :log "Server ready: %SERVER_DIR%"
if not "%QUIET%"=="1" (
  echo.
  echo Server ready in "%SERVER_DIR%"
  echo   Start: cd /d "%SERVER_DIR%" ^&^& run.bat
  if defined LOG_FILE echo   Log: !LOG_FILE!
)
call :json_server_success
goto :cleanup_ok

:print_banner
if not "%QUIET%"=="1" (
  echo.
  echo %APP_NAME% v%APP_VERSION%
  echo Create a Minecraft server in a few steps.
)
goto :eof

:section
set "MSG=%~1"
if not "%QUIET%"=="1" (
  echo.
  echo === !MSG! ===
)
call :log "== %~1 =="
goto :eof

:ok
set "MSG=%~1"
if not "%QUIET%"=="1" echo !MSG!
call :log "%~1"
goto :eof

:warn
set "MSG=%~1"
>&2 echo Warning: !MSG!
call :log "Warning: %~1"
if defined WARN_FILE >>"!WARN_FILE!" echo !MSG!
goto :eof

:die
set "MSG=%~1"
set "CODE=%~2"
if not defined CODE set "CODE=%EXIT_CODE%"
if "%CODE%"=="0" set "CODE=1"
set "EXIT_CODE=%CODE%"
>&2 echo Error: !MSG!
call :log "Error: %~1"
if defined LOG_FILE >&2 echo Log: !LOG_FILE!
call :json_error "%CODE%" "!MSG!"
goto :cleanup_fail

:cancel
set "EXIT_CODE=130"
if "%~1"=="" (
  if not "%QUIET%"=="1" echo Cancelled.
  call :log "Cancelled."
  call :json_error "130" "Cancelled"
) else (
  set "MSG=%~1"
  >&2 echo Cancelled: !MSG!
  call :log "Cancelled: %~1"
  call :json_error "130" "!MSG!"
)
if defined LOG_FILE if not "%QUIET%"=="1" echo Log: !LOG_FILE!
goto :cleanup_fail

:log
set "LOG_MSG=%~1"
if defined LOG_FILE (
  >>"%LOG_FILE%" echo [%DATE% %TIME%] !LOG_MSG!
) else if defined LOG_BUFFER (
  >>"%LOG_BUFFER%" echo [%DATE% %TIME%] !LOG_MSG!
)
goto :eof

:start_logging
set "LOG_FILE=%SERVER_DIR%\install-server-%NAME%.log"
if /i "%~1"=="append" (
  type "%LOG_BUFFER%" >> "%LOG_FILE%" 2>nul
) else (
  type "%LOG_BUFFER%" > "%LOG_FILE%" 2>nul
)
if errorlevel 1 (
  set "LOG_FILE="
  exit /b 1
)
exit /b 0

:require_https
set "URL=%~1"
if /i not "%URL:~0,8%"=="https://" call :die "Refusing non-HTTPS URL: %URL%" 4
goto :eof

:accept_eula
if "%EULA_ACCEPTED%"=="1" exit /b 0
if "%NON_INTERACTIVE%"=="1" call :die "EULA not accepted; add --accept-eula in non-interactive mode." 2
set "ANSWER="
set /p "ANSWER=Do you accept the Minecraft EULA? %EULA_URL% [y/N] "
call :ps_yes
if errorlevel 1 exit /b 1
set "EULA_ACCEPTED=1"
exit /b 0

:write_eula
if not "%EULA_ACCEPTED%"=="1" call :die "The Minecraft EULA must be accepted before creating eula.txt." 2
> eula.txt echo eula=true
if not exist "eula.txt" call :die "Could not create eula.txt." 7
call :log "Wrote eula.txt"
goto :eof

:ps_run
set "PS_OUT="
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"`) do (
  if not defined PS_OUT set "PS_OUT=%%A"
)
goto :eof

:ps_match
powershell -NoProfile -Command "if ([Environment]::GetEnvironmentVariable($env:PS_NAME) -match $env:PS_PATTERN) { exit 0 } else { exit 1 }"
exit /b %errorlevel%

:ps_in_list
powershell -NoProfile -Command "if (($env:PS_LIST -split ' ') -contains [Environment]::GetEnvironmentVariable($env:PS_NAME)) { exit 0 } else { exit 1 }"
exit /b %errorlevel%

:ps_yes
powershell -NoProfile -Command "if ($env:ANSWER -imatch '^(y|yes)$') { exit 0 } else { exit 1 }"
exit /b %errorlevel%

:show_versions
echo   26.x     26.1 - 26.3
echo   1.21.x   1.21 - 1.21.11
echo   1.20.x   1.20 - 1.20.6
echo   1.19.x   1.19 - 1.19.4
echo   1.18.x   1.18.2
goto :eof

:ask_name
if defined NAME if defined SERVER_DIR goto :eof
if "%NON_INTERACTIVE%"=="1" call :die "Missing --name in non-interactive mode." 2
:ask_name_loop
set "NAME="
set /p "NAME=Server name (folder name): "
if not defined NAME (
  call :warn "Invalid name."
  goto :ask_name_loop
)
set "PS_NAME=NAME"
set "PS_PATTERN=^[A-Za-z0-9._-]+$"
call :ps_match
if errorlevel 1 (
  call :warn "Use only letters, digits, '.', '_' and '-'."
  goto :ask_name_loop
)
if "%NAME%"=="." (
  call :warn "Invalid name."
  goto :ask_name_loop
)
if "%NAME%"==".." (
  call :warn "Invalid name."
  goto :ask_name_loop
)
set "SERVER_DIR=%CD%\%NAME%"
if exist "%SERVER_DIR%" (
  call :warn "Folder '.\%NAME%' already exists."
  goto :ask_name_loop
)
goto :eof

:ask_version
if defined VERSION goto :eof
if "%NON_INTERACTIVE%"=="1" call :die "Missing --version in non-interactive mode." 2
call :section "Game version"
echo Available versions (snapshots excluded):
call :show_versions
:ask_version_loop
set "VERSION="
set /p "VERSION=Version [26.3]: "
if not defined VERSION set "VERSION=26.3"
set "PS_NAME=VERSION"
set "PS_PATTERN=^[0-9][0-9.]*$"
call :ps_match
if errorlevel 1 (
  call :warn "Invalid version format. Use digits and dots (e.g. 1.21.1)."
  goto :ask_version_loop
)
set "PS_LIST=%VERSIONS%"
call :ps_in_list
if errorlevel 1 (
  call :warn "'%VERSION%' is not a valid release from the list."
  goto :ask_version_loop
)
call :ok "Selected version: %VERSION%"
goto :eof

:ask_loader
if defined LOADER goto :eof
if "%NON_INTERACTIVE%"=="1" call :die "Missing --modloader in non-interactive mode." 2
call :section "Mod loader"
echo   1 vanilla   official server
echo   2 fabric    lightweight mods
echo   3 forge     classic mods
echo   4 neoforge  modern Forge fork
:ask_loader_loop
set "LOADER="
set "LOADER_INPUT="
set /p "LOADER_INPUT=Mod loader [vanilla]: "
if not defined LOADER_INPUT set "LOADER_INPUT=vanilla"
set "PS_NAME=LOADER_INPUT"
set "PS_PATTERN=^(1|2|3|4|vanilla|fabric|forge|neoforge)$"
call :ps_match
if errorlevel 1 (
  call :warn "Invalid choice (1-4 or vanilla/fabric/forge/neoforge)."
  goto :ask_loader_loop
)
if /i "%LOADER_INPUT%"=="1" set "LOADER=vanilla"
if /i "%LOADER_INPUT%"=="2" set "LOADER=fabric"
if /i "%LOADER_INPUT%"=="3" set "LOADER=forge"
if /i "%LOADER_INPUT%"=="4" set "LOADER=neoforge"
if /i "%LOADER_INPUT%"=="vanilla" set "LOADER=vanilla"
if /i "%LOADER_INPUT%"=="fabric" set "LOADER=fabric"
if /i "%LOADER_INPUT%"=="forge" set "LOADER=forge"
if /i "%LOADER_INPUT%"=="neoforge" set "LOADER=neoforge"
call :ok "Selected mod loader: %LOADER%"
goto :eof

:ask_memory
if defined RAM_GB goto :eof
if "%NON_INTERACTIVE%"=="1" call :die "Missing --memory in non-interactive mode." 2
call :section "Memory"
:ask_memory_loop
set "MEM_INPUT="
set /p "MEM_INPUT=Maximum memory in GB [2]: "
if not defined MEM_INPUT set "MEM_INPUT=2"
set "PS_NAME=MEM_INPUT"
set "PS_PATTERN=^[1-9][0-9]*$"
call :ps_match
if errorlevel 1 (
  call :warn "Enter a whole number of gigabytes (1 or more)."
  goto :ask_memory_loop
)
set "RAM_GB=%MEM_INPUT%"
call :ok "Maximum memory: %RAM_GB% GB"
goto :eof

:resolve_jar
call :fetch_mc_meta
if "%LOADER%"=="vanilla" call :resolve_vanilla
if "%LOADER%"=="fabric" call :resolve_fabric
if "%LOADER%"=="forge" call :resolve_forge
if "%LOADER%"=="neoforge" call :resolve_neoforge
goto :eof

:fetch_mc_meta
set "MANIFEST=%TMP_DIR%\manifest.json"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%MANIFEST%" "%MANIFEST_URL%"
if errorlevel 1 call :die "Could not download the Mojang manifest." 4
set "JSON_FILE=%MANIFEST%"
set "MC_VERSION=%VERSION%"
set "PS_EXPR=$d=Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json; $e=$d.versions | Where-Object { $_.id -eq $env:MC_VERSION -and $_.type -eq 'release' } | Select-Object -First 1; if ($e) { $e.url }"
call :ps_run
if not defined PS_OUT call :die "Version %VERSION% was not found in the Mojang manifest." 3
set "MC_META=%TMP_DIR%\mc-%VERSION%.json"
call :require_https "%PS_OUT%"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%MC_META%" "%PS_OUT%"
if errorlevel 1 call :die "Could not download metadata for %VERSION%." 4
set "JSON_FILE=%MC_META%"
set "PS_EXPR=$d=Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json; $d.javaVersion.majorVersion"
call :ps_run
set "JAVA_REQUIRED=%PS_OUT%"
goto :eof

:resolve_vanilla
set "JSON_FILE=%MC_META%"
set "PS_EXPR=$d=Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json; $d.downloads.server.url"
call :ps_run
if not defined PS_OUT call :die "Vanilla server URL not found for %VERSION%." 3
set "JAR_URL=%PS_OUT%"
call :require_https "%JAR_URL%"
set "PS_EXPR=$d=Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json; $s=$d.downloads.server.sha1; if ($s -match '^[0-9a-fA-F]{40}$') { $s.ToLower() }"
call :ps_run
set "JAR_SHA1=%PS_OUT%"
set "JAR_NAME=server.jar"
set "LOADER_DETAIL=Vanilla"
goto :eof

:resolve_fabric
set "LOADER_JSON=%TMP_DIR%\fabric-loader.json"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%LOADER_JSON%" "%FABRIC_LOADER_URL%/%VERSION%" 2>nul
if errorlevel 1 call :die "Fabric does not support Minecraft %VERSION%." 3
set "JSON_FILE=%LOADER_JSON%"
set "PS_EXPR=$d=@(Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json); if ($d.Count -eq 0) { exit 1 }; $s=$d | Where-Object { $_.loader.stable } | Select-Object -First 1; if ($s) { $s.loader.version } else { ($d | Select-Object -First 1).loader.version }"
call :ps_run
if not defined PS_OUT call :die "No Fabric loader is available for Minecraft %VERSION%." 3
set "FABRIC_LOADER=%PS_OUT%"
set "INSTALLER_JSON=%TMP_DIR%\fabric-installer.json"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%INSTALLER_JSON%" "%FABRIC_INSTALLER_URL%"
if errorlevel 1 call :die "Could not fetch the Fabric installer." 4
set "JSON_FILE=%INSTALLER_JSON%"
set "PS_EXPR=$d=@(Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json); if ($d.Count -eq 0) { exit 1 }; $s=$d | Where-Object { $_.stable } | Select-Object -First 1; if ($s) { $s.version } else { ($d | Select-Object -First 1).version }"
call :ps_run
if not defined PS_OUT call :die "Fabric installer version not found." 3
set "FABRIC_INSTALLER=%PS_OUT%"
set "JAR_URL=%FABRIC_LOADER_URL%/%VERSION%/%FABRIC_LOADER%/%FABRIC_INSTALLER%/server/jar"
call :require_https "%JAR_URL%"
set "JAR_SHA1="
set "JAR_NAME=fabric-server-mc.%VERSION%-loader.%FABRIC_LOADER%-launcher.%FABRIC_INSTALLER%.jar"
set "LOADER_DETAIL=Fabric loader %FABRIC_LOADER% (installer %FABRIC_INSTALLER%)"
goto :eof

:resolve_forge
set "PROMOS=%TMP_DIR%\forge-promos.json"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%PROMOS%" "%FORGE_PROMOS_URL%"
if errorlevel 1 call :die "Could not fetch Forge versions." 4
set "JSON_FILE=%PROMOS%"
set "MC_VERSION=%VERSION%"
set "PS_EXPR=$d=Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json; $k=$env:MC_VERSION + '-recommended'; $v=$d.promos.$k; if (-not $v) { $k=$env:MC_VERSION + '-latest'; $v=$d.promos.$k }; $v"
call :ps_run
if not defined PS_OUT call :die "Forge has no build for Minecraft %VERSION%." 3
set "FORGE_VERSION=%PS_OUT%"
set "JAR_URL=https://maven.minecraftforge.net/net/minecraftforge/forge/%VERSION%-%FORGE_VERSION%/forge-%VERSION%-%FORGE_VERSION%-installer.jar"
call :require_https "%JAR_URL%"
set "JAR_NAME=forge-%VERSION%-%FORGE_VERSION%-installer.jar"
call :fetch_sha1 "%JAR_URL%"
set "LOADER_DETAIL=Forge %FORGE_VERSION%"
goto :eof

:fetch_sha1
set "JAR_SHA1="
set "SHA1_FILE=%TMP_DIR%\sha1.txt"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%SHA1_FILE%" "%~1.sha1" >nul 2>&1
if errorlevel 1 goto :eof
set "PS_EXPR=$h=((Get-Content -Raw -LiteralPath $env:SHA1_FILE) -split '\s+' | Where-Object { $_ } | Select-Object -First 1); if ($h -match '^[0-9a-fA-F]{40}$') { $h.ToLower() }"
call :ps_run
if defined PS_OUT set "JAR_SHA1=%PS_OUT%"
goto :eof

:resolve_neoforge
if "%VERSION%"=="1.20.1" (
  set "ARTIFACT=forge"
  set "XML_FILE=%TMP_DIR%\neoforge-forge.xml"
  set "NEOFORGE_URL=%NEOFORGE_MAVEN%/forge/maven-metadata.xml"
) else (
  set "ARTIFACT=neoforge"
  set "XML_FILE=%TMP_DIR%\neoforge.xml"
  set "NEOFORGE_URL=%NEOFORGE_MAVEN%/neoforge/maven-metadata.xml"
)
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%XML_FILE%" "%NEOFORGE_URL%"
if errorlevel 1 call :die "Could not fetch NeoForge versions." 4
set "MC_VERSION=%VERSION%"
set "PS_EXPR=[xml]$x=Get-Content -Raw -LiteralPath $env:XML_FILE; $mc=$env:MC_VERSION; if ($mc -eq '1.20.1') { $p='1.20.1-' } elseif ($mc.StartsWith('1.')) { $b=$mc.Substring(2); if (-not $b.Contains('.')) { $b=$b+'.0' }; $p=$b+'.' } else { if (($mc -split '\.').Count -eq 3) { $p=$mc+'.' } else { $p=$mc+'.0.' } }; $v=@($x.metadata.versioning.versions.version | Where-Object { $_.StartsWith($p) -and $_ -notmatch '-(beta|alpha)|snapshot' }); if ($v.Count -gt 0) { $v | Sort-Object { [int](($_ -split '\.')[-1]) } | Select-Object -Last 1 }"
call :ps_run
if not defined PS_OUT call :die "NeoForge has no stable build for Minecraft %VERSION% (1.20.1 minimum; some versions are not supported)." 3
set "NEOFORGE_VERSION=%PS_OUT%"
if "%ARTIFACT%"=="forge" (
  set "JAR_URL=%NEOFORGE_MAVEN%/forge/%NEOFORGE_VERSION%/forge-%NEOFORGE_VERSION%-installer.jar"
) else (
  set "JAR_URL=%NEOFORGE_MAVEN%/neoforge/%NEOFORGE_VERSION%/neoforge-%NEOFORGE_VERSION%-installer.jar"
)
call :require_https "%JAR_URL%"
set "JAR_NAME=%ARTIFACT%-%NEOFORGE_VERSION%-installer.jar"
call :fetch_sha1 "%JAR_URL%"
set "LOADER_DETAIL=NeoForge %NEOFORGE_VERSION%"
goto :eof

:detect_system_java
set "SYS_JAVA_MAJOR="
where java >nul 2>&1
if errorlevel 1 goto :eof
set "PS_EXPR=try { $q=[char]34; $v=(& java -version 2>&1 | Select-Object -First 1); $s=$v.Split($q); if ($s.Count -lt 2) { exit 1 }; $r=$s[1]; if ($r.StartsWith('1.')) { [int](($r.Substring(2) -split '\.')[0]) } else { [int](($r -split '\.')[0]) } } catch { exit 1 }"
call :ps_run
if defined PS_OUT set "SYS_JAVA_MAJOR=%PS_OUT%"
goto :eof

:next_jdk_feature
set "JDK_FEATURE="
for %%F in (17 21 25) do (
  if not defined JDK_FEATURE if %%F GEQ %JAVA_REQUIRED% set "JDK_FEATURE=%%F"
)
if not defined JDK_FEATURE exit /b 1
exit /b 0

:assess_java
call :section "Java"
if not defined JAVA_REQUIRED set "JAVA_REQUIRED=17"
set "JAVA_MODE=local"
set "JAVA_BIN=%SERVER_DIR%\.jdk\home\bin\java.exe"
set "JAVA_DETAIL="
set "JDK_FEATURE="
call :detect_local_java
if defined LOCAL_JAVA_MAJOR if %LOCAL_JAVA_MAJOR% GEQ %JAVA_REQUIRED% (
  set "JAVA_DETAIL=Java %LOCAL_JAVA_MAJOR% (local)"
  call :ok "Local Java %LOCAL_JAVA_MAJOR% detected (required: %JAVA_REQUIRED%+)."
  goto :eof
)
set "JAVA_MODE=system"
set "JAVA_BIN=java"
call :detect_system_java
if not defined SYS_JAVA_MAJOR goto :assess_no_java
if %SYS_JAVA_MAJOR% GEQ %JAVA_REQUIRED% goto :assess_ok
call :warn "Java %SYS_JAVA_MAJOR% detected, but Minecraft %VERSION% requires Java %JAVA_REQUIRED%+."
goto :assess_need_jdk

:assess_no_java
call :warn "Java was not found on this system."

:assess_need_jdk
call :next_jdk_feature
if errorlevel 1 call :die "No local JDK is available for Java %JAVA_REQUIRED%+. Install it manually." 6
if "%ASSUME_YES%"=="1" goto :assess_local
if "%ACCEPT_JDK%"=="1" goto :assess_local
if "%NON_INTERACTIVE%"=="1" call :die "Java %JAVA_REQUIRED%+ is required; add --accept-jdk." 6
set "ANSWER="
set /p "ANSWER=Download a local Temurin %JDK_FEATURE% JDK into the server folder? [y/N] "
call :ps_yes
if errorlevel 1 call :cancel "JDK download declined."
goto :assess_local

:assess_local
set "JAVA_MODE=local"
set "JAVA_BIN=%SERVER_DIR%\.jdk\home\bin\java.exe"
set "JAVA_DETAIL=Temurin %JDK_FEATURE% (local, to download)"
goto :eof

:assess_ok
set "JAVA_DETAIL=Java %SYS_JAVA_MAJOR% (system)"
call :ok "Java %SYS_JAVA_MAJOR% detected (required: %JAVA_REQUIRED%+)."
goto :eof

:download_local_jdk
set "FEATURE=%JDK_FEATURE%"
set "ARCH_RAW=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "ARCH_RAW=%PROCESSOR_ARCHITEW6432%"
set "ARCH="
if /i "%ARCH_RAW%"=="AMD64" set "ARCH=x64"
if /i "%ARCH_RAW%"=="ARM64" set "ARCH=aarch64"
if not defined ARCH call :die "Unsupported architecture for JDK download: %ARCH_RAW%." 6
call :section "Downloading Java %FEATURE%"
call :log "Downloading local Temurin %FEATURE% JDK"
set "API_URL=%ADOPTIUM_ASSETS_URL%/%FEATURE%/hotspot?architecture=%ARCH%&image_type=jdk&os=windows&vendor=eclipse"
call :require_https "%API_URL%"
set "JSON_FILE=%TMP_DIR%\adoptium-%FEATURE%.json"
curl.exe --proto "=https" --proto-redir "=https" -fsSL --retry 3 -o "%JSON_FILE%" "%API_URL%"
if errorlevel 1 call :die "The Adoptium API is unreachable." 4
set "PS_EXPR=$d=@(Get-Content -Raw -LiteralPath $env:JSON_FILE | ConvertFrom-Json); $p=($d | Where-Object { $_.binary.package.name -like '*.zip' } | Select-Object -First 1).binary.package; if (-not $p) { exit 1 }; $t=$env:TMP_DIR; [IO.File]::WriteAllText((Join-Path $t 'jdk-link.txt'), [string]$p.link); [IO.File]::WriteAllText((Join-Path $t 'jdk-checksum.txt'), [string]$p.checksum); [IO.File]::WriteAllText((Join-Path $t 'jdk-name.txt'), [string]$p.name); [IO.File]::WriteAllText((Join-Path $t 'jdk-size.txt'), [string]$p.size)"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
if errorlevel 1 call :die "No Temurin %FEATURE% JDK is available for this platform." 6
set "JDK_LINK="
set "JDK_CHECKSUM="
set "JDK_FILENAME="
set "JDK_SIZE="
set /p "JDK_LINK=" < "%TMP_DIR%\jdk-link.txt"
set /p "JDK_CHECKSUM=" < "%TMP_DIR%\jdk-checksum.txt"
set /p "JDK_FILENAME=" < "%TMP_DIR%\jdk-name.txt"
set /p "JDK_SIZE=" < "%TMP_DIR%\jdk-size.txt"
if not defined JDK_CHECKSUM call :die "No Temurin %FEATURE% JDK is available for this platform." 6
if not defined JDK_SIZE set "JDK_SIZE=0"
set /a SIZE_MB=%JDK_SIZE%/1048576
set "ARCHIVE=%SERVER_DIR%\.jdk.zip"
if not "%QUIET%"=="1" echo Downloading "%JDK_FILENAME%" (%SIZE_MB% MB)...
call :log "Downloading %JDK_FILENAME% (%SIZE_MB% MB)"
call :require_https "%JDK_LINK%"
curl.exe --proto "=https" --proto-redir "=https" -fL --retry 3 --progress-bar -o "%ARCHIVE%" "%JDK_LINK%"
if errorlevel 1 call :die "JDK download failed." 4
set "FILE=%ARCHIVE%"
set "PS_EXPR=(Get-FileHash -Algorithm SHA256 -LiteralPath $env:FILE).Hash.ToLower()"
call :ps_run
if not defined PS_OUT call :die "Could not compute the JDK checksum." 5
if /i not "%PS_OUT%"=="%JDK_CHECKSUM%" (
  del /f /q "%ARCHIVE%" >nul 2>&1
  call :die "Invalid SHA-256 checksum for the downloaded JDK." 5
)
call :ok "SHA-256 checksum verified."
set "LOCAL_JAVA_HOME=%SERVER_DIR%\.jdk"
if exist "%LOCAL_JAVA_HOME%" rmdir /s /q "%LOCAL_JAVA_HOME%"
mkdir "%LOCAL_JAVA_HOME%"
if errorlevel 1 call :die "Could not create the local JDK folder." 7
set "DEST=%LOCAL_JAVA_HOME%"
set "PS_EXPR=$ErrorActionPreference='Stop'; Expand-Archive -LiteralPath $env:ARCHIVE -DestinationPath $env:DEST -Force"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
if errorlevel 1 call :die "JDK extraction failed." 7
del /f /q "%ARCHIVE%" >nul 2>&1
set "FOUND_HOME="
for /d %%D in ("%LOCAL_JAVA_HOME%\*") do (
  if exist "%%~D\bin\java.exe" if not defined FOUND_HOME set "FOUND_HOME=%%~D"
)
if not defined FOUND_HOME call :die "The extracted JDK is invalid." 6
if exist "%LOCAL_JAVA_HOME%\home" rmdir /s /q "%LOCAL_JAVA_HOME%\home"
move /y "%FOUND_HOME%" "%LOCAL_JAVA_HOME%\home" >nul
set "JAVA_BIN=%LOCAL_JAVA_HOME%\home\bin\java.exe"
if not exist "%JAVA_BIN%" call :die "The extracted JDK is invalid." 6
set "JAVA_HOME=%LOCAL_JAVA_HOME%\home"
set "PATH=%JAVA_HOME%\bin;%PATH%"
set "JAVA_DETAIL=Temurin %FEATURE% (local)"
call :log "Local JDK ready: %LOCAL_JAVA_HOME%\home"
call :ok "JDK %FEATURE% installed in .jdk"
goto :eof

:print_summary
if not "%QUIET%"=="1" (
  call :section "Summary"
  echo   Name        %NAME%
  echo   Folder      "%SERVER_DIR%"
  echo   Version     %VERSION%
  echo   Mod loader  %LOADER%
  echo   Detail      %LOADER_DETAIL%
  echo   Jar file    "%JAR_NAME%"
  echo   Max memory  %RAM_GB% GB
  echo   Java        %JAVA_DETAIL%
  echo   Source
  echo     "%JAR_URL%"
)
call :log "Summary: name=%NAME% version=%VERSION% loader=%LOADER% detail=%LOADER_DETAIL% jar=%JAR_NAME% memory=%RAM_GB%GB java=%JAVA_DETAIL% source=%JAR_URL%"
goto :eof

:confirm
if "%ASSUME_YES%"=="1" exit /b 0
if "%NON_INTERACTIVE%"=="1" exit /b 0
set "ANSWER="
set /p "ANSWER=Create this server? [y/N] "
call :ps_yes
if errorlevel 1 exit /b 1
exit /b 0

:write_run_bat
if exist "run.bat" attrib -r "run.bat" >nul 2>&1
> run.bat echo @echo off
>> run.bat echo cd /d "%%~dp0"
if "%JAVA_MODE%"=="local" (
  >> run.bat echo set "JAVA_HOME=%%~dp0.jdk\home"
  >> run.bat echo set "PATH=%%JAVA_HOME%%\bin;%%PATH%%"
  >> run.bat echo "%%JAVA_HOME%%\bin\java.exe" -Xmx%RAM_GB%G -jar "%JAR_NAME%" nogui
) else (
  >> run.bat echo java -Xmx%RAM_GB%G -jar "%JAR_NAME%" nogui
)
goto :eof

:apply_forge_memory
if not exist "user_jvm_args.txt" (
  call :warn "user_jvm_args.txt not found; memory settings were not applied."
  goto :eof
)
set "ARGS_FILE=%CD%\user_jvm_args.txt"
set "PS_EXPR=$ErrorActionPreference='Stop'; $p=$env:ARGS_FILE; $l=@(Get-Content -LiteralPath $p | Where-Object { $_ -notmatch '^\s*-Xm[sx]' }); $l += ('-Xmx' + $env:RAM_GB + 'G'); [IO.File]::WriteAllLines($p, [string[]]$l)"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
if errorlevel 1 call :die "Could not update user_jvm_args.txt." 7
goto :eof

:wrap_forge_run_script
if not "%JAVA_MODE%"=="local" goto :eof
if not exist "run.bat" goto :eof
attrib -r "run.bat" >nul 2>&1
if exist "run-server.bat" attrib -r "run-server.bat" >nul 2>&1
move /y "run.bat" "run-server.bat" >nul
if errorlevel 1 call :die "Could not rename the Forge launch script." 7
> run.bat echo @echo off
>> run.bat echo cd /d "%%~dp0"
>> run.bat echo set "JAVA_HOME=%%~dp0.jdk\home"
>> run.bat echo set "PATH=%%JAVA_HOME%%\bin;%%PATH%%"
>> run.bat echo call "%%~dp0run-server.bat" %%*
if not exist "run.bat" call :die "Could not create run.bat." 7
goto :eof

:usage
echo Easy Minecraft Server Installer v%APP_VERSION%
echo.
echo Usage:
echo   install-server.bat
echo   install-server.bat --name ^<name^> --version ^<mc^> --modloader ^<loader^> --memory ^<gb^> --accept-eula
echo   install-server.bat --update --server-dir ^<dir^> --version ^<mc^> --modloader ^<loader^>
echo   install-server.bat --check --version ^<mc^> --modloader ^<loader^> [--server-dir ^<dir^>]
echo   install-server.bat --list-versions
echo   install-server.bat --list-loaders
echo.
echo Options:
echo   --name ^<name^>          Server folder name (default: ask interactively^)
echo   --version ^<mc^>        Minecraft version, e.g. 1.21.11
echo   --modloader ^<loader^>  vanilla, fabric, forge, or neoforge
echo   --memory ^<gb^>         Maximum memory in GB
echo   --server-dir ^<dir^>    Target folder (alias: --path^)
echo   --accept-eula          Accept the Minecraft EULA without prompting
echo   --accept-jdk           Allow downloading a local Temurin JDK
echo   --non-interactive      Fail instead of prompting for missing values
echo   --json                 Emit one JSON object on file descriptor 3
echo   -q, --quiet            Suppress normal human-readable output
echo   -y, --yes              Answer yes and allow local JDK download
echo   --check, --dry-run     Validate and report without creating files
echo   --resolve-only         Resolve the download without installing
echo   --update               Update an existing server, preserving its data
echo   --list-versions        List supported Minecraft versions
echo   --list-loaders         List supported mod loaders
echo   --no-color             Accepted for compatibility; no color is used
echo   -h, --help, /?         Show this help and exit
echo.
echo What it does:
echo   Downloads official files and creates or updates a ready-to-run server.
echo   Writes run.bat and a log in the server folder. EULA is never auto-written.
echo.
echo Exit codes:
echo   0 success, 2 usage, 3 unsupported version/loader, 4 network, 5 checksum,
echo   6 Java, 7 filesystem, 8 target conflict, 130 cancelled.
echo.
echo Windows requirements:
echo   Windows 10/11, curl.exe, PowerShell 5.1, and HTTPS access.
echo   Java 17, 21, or 25, or let the installer download a local JDK.
echo.
echo Output:
echo   ^<server^>\run.bat
echo   ^<server^>\install-server-^<server^>.log
echo   ^<server^>\eula.txt ^(only after accepting the EULA^)
echo   ^<server^>\.jdk ^(only when a local JDK is downloaded^)
if exist "%WARN_FILE%" del /f /q "%WARN_FILE%" >nul 2>&1
endlocal
exit /b 0

:cleanup_ok
if defined TMP_DIR if exist "%TMP_DIR%" rmdir /s /q "%TMP_DIR%" >nul 2>&1
endlocal
exit 0

:cleanup_fail
if defined TMP_DIR if exist "%TMP_DIR%" rmdir /s /q "%TMP_DIR%" >nul 2>&1
if defined WARN_FILE del /f /q "%WARN_FILE%" >nul 2>&1
set "RC=%EXIT_CODE%"
if not defined RC set "RC=1"
endlocal & exit /b %RC%


:parse_args
if "%~1"=="" goto :eof
set "ARG=%~1"
if /i "!ARG!"=="--help" ( set "MODE=help" & goto :eof )
if /i "!ARG!"=="-h" ( set "MODE=help" & goto :eof )
if /i "!ARG!"=="/?" ( set "MODE=help" & goto :eof )
if /i "!ARG!"=="--json" ( set "JSON_MODE=1" & shift & goto :parse_args )
if /i "!ARG!"=="-q" ( set "QUIET=1" & shift & goto :parse_args )
if /i "!ARG!"=="--quiet" ( set "QUIET=1" & shift & goto :parse_args )
if /i "!ARG!"=="--no-color" ( set "NO_COLOR_FLAG=1" & shift & goto :parse_args )
if /i "!ARG!"=="--non-interactive" ( set "NON_INTERACTIVE=1" & shift & goto :parse_args )
if /i "!ARG!"=="--accept-eula" ( set "EULA_ACCEPTED=1" & shift & goto :parse_args )
if /i "!ARG!"=="--eula" ( set "EULA_ACCEPTED=1" & shift & goto :parse_args )
if /i "!ARG!"=="--accept-jdk" ( set "ACCEPT_JDK=1" & shift & goto :parse_args )
if /i "!ARG!"=="--download-jdk" ( set "ACCEPT_JDK=1" & shift & goto :parse_args )
if /i "!ARG!"=="-y" ( set "ASSUME_YES=1" & shift & goto :parse_args )
if /i "!ARG!"=="--yes" ( set "ASSUME_YES=1" & shift & goto :parse_args )
if /i "!ARG!"=="--list-versions" ( call :set_mode list-versions & shift & goto :parse_args )
if /i "!ARG!"=="--list-loaders" ( call :set_mode list-loaders & shift & goto :parse_args )
if /i "!ARG!"=="--check" ( call :set_mode check & shift & goto :parse_args )
if /i "!ARG!"=="--dry-run" ( call :set_mode check & shift & goto :parse_args )
if /i "!ARG!"=="--resolve-only" ( call :set_mode resolve & shift & goto :parse_args )
if /i "!ARG!"=="--update" ( call :set_mode update & shift & goto :parse_args )
if /i "!ARG!"=="--name" (
  if "%~2"=="" call :die "Missing value for --name." 2
  set "NAME=%~2"
  set "NAME_EXPLICIT=1"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,7!"=="--name=" (
  set "NAME=!ARG:~7!"
  if not defined NAME call :die "Missing value for --name." 2
  set "NAME_EXPLICIT=1"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--server-dir" (
  if "%~2"=="" call :die "Missing value for --server-dir." 2
  set "SERVER_DIR_OPT=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG!"=="--path" (
  if "%~2"=="" call :die "Missing value for --path." 2
  set "SERVER_DIR_OPT=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,13!"=="--server-dir=" (
  set "SERVER_DIR_OPT=!ARG:~13!"
  if not defined SERVER_DIR_OPT call :die "Missing value for --server-dir." 2
  shift
  goto :parse_args
)
if /i "!ARG:~0,7!"=="--path=" (
  set "SERVER_DIR_OPT=!ARG:~7!"
  if not defined SERVER_DIR_OPT call :die "Missing value for --path." 2
  shift
  goto :parse_args
)
if /i "!ARG!"=="--version" (
  if "%~2"=="" call :die "Missing value for --version." 2
  set "VERSION=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG!"=="--mc-version" (
  if "%~2"=="" call :die "Missing value for --mc-version." 2
  set "VERSION=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,10!"=="--version=" (
  set "VERSION=!ARG:~10!"
  if not defined VERSION call :die "Missing value for --version." 2
  shift
  goto :parse_args
)
if /i "!ARG!"=="--modloader" (
  if "%~2"=="" call :die "Missing value for --modloader." 2
  set "LOADER=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG!"=="--loader" (
  if "%~2"=="" call :die "Missing value for --loader." 2
  set "LOADER=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,12!"=="--modloader=" (
  set "LOADER=!ARG:~12!"
  if not defined LOADER call :die "Missing value for --modloader." 2
  shift
  goto :parse_args
)
if /i "!ARG:~0,9!"=="--loader=" (
  set "LOADER=!ARG:~9!"
  if not defined LOADER call :die "Missing value for --loader." 2
  shift
  goto :parse_args
)
if /i "!ARG!"=="--memory" (
  if "%~2"=="" call :die "Missing value for --memory." 2
  set "RAM_GB=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG!"=="--ram" (
  if "%~2"=="" call :die "Missing value for --ram." 2
  set "RAM_GB=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,9!"=="--memory=" (
  set "RAM_GB=!ARG:~9!"
  if not defined RAM_GB call :die "Missing value for --memory." 2
  shift
  goto :parse_args
)
if /i "!ARG:~0,6!"=="--ram=" (
  set "RAM_GB=!ARG:~6!"
  if not defined RAM_GB call :die "Missing value for --ram." 2
  shift
  goto :parse_args
)
if "!ARG!"=="--" goto :parse_end
call :die "Unknown option: !ARG! (use --help)" 2

:parse_end
shift
if not "%~1"=="" call :die "Unexpected argument: %~1 (use --help)" 2
goto :eof

:set_mode
if "%MODE_SET%"=="1" if /i not "%MODE%"=="%~1" call :die "Conflicting modes: %MODE% and %~1." 2
set "MODE=%~1"
set "MODE_SET=1"
goto :eof

:normalize_loader
if /i "%LOADER%"=="1" set "LOADER=vanilla"
if /i "%LOADER%"=="2" set "LOADER=fabric"
if /i "%LOADER%"=="3" set "LOADER=forge"
if /i "%LOADER%"=="4" set "LOADER=neoforge"
if /i "%LOADER%"=="neo-forge" set "LOADER=neoforge"
if /i not "%LOADER%"=="vanilla" if /i not "%LOADER%"=="fabric" if /i not "%LOADER%"=="forge" if /i not "%LOADER%"=="neoforge" call :die "Invalid mod loader: %LOADER% (use vanilla, fabric, forge, or neoforge)." 3
goto :eof

:validate_version
set "FOUND=0"
for %%V in (%VERSIONS%) do if /i "%%V"=="%VERSION%" set "FOUND=1"
if "%FOUND%"=="0" call :die "Invalid version: %VERSION%. Use --help or run interactively for the list." 3
goto :eof

:validate_name
set "PS_NAME=NAME"
set "PS_PATTERN=^[A-Za-z0-9._-]+$"
call :ps_match
if errorlevel 1 call :die "Invalid name: %NAME%. Use only letters, digits, '.', '_' and '-'." 2
if "%NAME%"=="." call :die "Invalid name: %NAME%." 2
if "%NAME%"==".." call :die "Invalid name: %NAME%." 2
goto :eof

:validate_provided_args
if defined SERVER_DIR_OPT for %%I in ("%SERVER_DIR_OPT%") do set "SERVER_DIR=%%~fI"
if defined NAME (
  if "%NAME_EXPLICIT%"=="1" call :validate_name
  if not defined SERVER_DIR set "SERVER_DIR=%CD%\%NAME%"
)
if defined SERVER_DIR if not defined NAME (
  for %%I in ("%SERVER_DIR%") do set "NAME=%%~nxI"
  if not defined NAME set "NAME=server"
)
if defined VERSION call :validate_version
if defined LOADER call :normalize_loader
if defined RAM_GB (
  set "PS_NAME=RAM_GB"
  set "PS_PATTERN=^[1-9][0-9]*$"
  call :ps_match
  if errorlevel 1 call :die "Invalid memory: %RAM_GB%. Use a whole number of GB (1 or more)." 2
)
if "%MODE%"=="install" if defined SERVER_DIR if exist "%SERVER_DIR%" call :die "Folder '%SERVER_DIR%' already exists." 8
goto :eof

:validate_noninteractive
if not "%NON_INTERACTIVE%"=="1" goto :eof
if not defined NAME call :die "Missing --name in non-interactive mode." 2
if not defined VERSION call :die "Missing --version in non-interactive mode." 2
if not defined LOADER call :die "Missing --modloader in non-interactive mode." 2
if not defined RAM_GB call :die "Missing --memory in non-interactive mode." 2
if not "%EULA_ACCEPTED%"=="1" call :die "EULA not accepted; add --accept-eula in non-interactive mode." 2
goto :eof

:validate_mode_requirements
if "%MODE%"=="install" (
  call :validate_noninteractive
  goto :eof
)
if "%MODE%"=="update" (
  if not defined SERVER_DIR call :die "Missing --server-dir or --name for --update." 2
  if not exist "%SERVER_DIR%" call :die "Update folder does not exist: %SERVER_DIR%" 8
  if not exist "%SERVER_DIR%\" call :die "Update target is not a folder: %SERVER_DIR%" 8
  if not defined VERSION call :die "Missing --version for --update." 2
  if not defined LOADER call :die "Missing --modloader for --update." 2
  goto :eof
)
if "%MODE%"=="check" goto :validate_resolve_requirements
if "%MODE%"=="resolve" goto :validate_resolve_requirements
goto :eof

:validate_resolve_requirements
if not defined VERSION call :die "Missing --version for --%MODE%." 2
if not defined LOADER call :die "Missing --modloader for --%MODE%." 2
goto :eof

:json_emit_file
if not "%JSON_MODE%"=="1" goto :eof
if "%JSON_FD_READY%"=="1" (
  type "%~1" >&3
) else (
  type "%~1"
)
del /f /q "%~1" >nul 2>&1
goto :eof

:json_error
if not "%JSON_MODE%"=="1" goto :eof
if "%JSON_DONE%"=="1" goto :eof
set "JSON_DONE=1"
set "JCODE=%~1"
set "JMSG=%~2"
set "JCMD=%MODE%"
if not defined JCMD set "JCMD=install"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $o=[ordered]@{ok=$false; command=$env:JCMD; error=[ordered]@{code=[int]$env:JCODE; message=$env:JMSG}; warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 8; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:json_resolved_object
set "PS_RESOLVED=$sha=$null; if ($env:JAR_SHA1) { $sha=$env:JAR_SHA1 }; $req=$null; if ($env:JAVA_REQUIRED) { $req=[int]$env:JAVA_REQUIRED }; [ordered]@{version=$env:VERSION; loader=$env:LOADER; loader_detail=$env:LOADER_DETAIL; jar=$env:JAR_NAME; jar_url=$env:JAR_URL; sha1=$sha; java_required=$req}"
goto :eof

:json_server_success
if not "%JSON_MODE%"=="1" goto :eof
if "%JSON_DONE%"=="1" goto :eof
set "JSON_DONE=1"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $sha=$null; if ($env:JAR_SHA1) { $sha=$env:JAR_SHA1 }; $mem=$null; if ($env:RAM_GB) { $mem=[int]$env:RAM_GB }; $log=$null; if ($env:LOG_FILE) { $log=$env:LOG_FILE }; $s=[ordered]@{name=$env:NAME; dir=$env:SERVER_DIR; version=$env:VERSION; loader=$env:LOADER; loader_detail=$env:LOADER_DETAIL; jar=$env:JAR_NAME; jar_url=$env:JAR_URL; sha1=$sha; java=$env:JAVA_DETAIL; memory_gb=$mem; run=(Join-Path $env:SERVER_DIR 'run.bat'); log=$log; eula=(Join-Path $env:SERVER_DIR 'eula.txt')}; $o=[ordered]@{ok=$true; command=$env:MODE; mode=$env:MODE_LABEL; server=$s; warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 8; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:json_resolve_success
if not "%JSON_MODE%"=="1" goto :eof
if "%JSON_DONE%"=="1" goto :eof
set "JSON_DONE=1"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $sha=$null; if ($env:JAR_SHA1) { $sha=$env:JAR_SHA1 }; $req=$null; if ($env:JAVA_REQUIRED) { $req=[int]$env:JAVA_REQUIRED }; $r=[ordered]@{version=$env:VERSION; loader=$env:LOADER; loader_detail=$env:LOADER_DETAIL; jar=$env:JAR_NAME; jar_url=$env:JAR_URL; sha1=$sha; java_required=$req}; $o=[ordered]@{ok=$true; command='resolve'; mode=$env:MODE_LABEL; resolved=$r; warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 8; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:json_check_success
if not "%JSON_MODE%"=="1" goto :eof
if "%JSON_DONE%"=="1" goto :eof
set "JSON_DONE=1"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $sha=$null; if ($env:JAR_SHA1) { $sha=$env:JAR_SHA1 }; $req=$null; if ($env:JAVA_REQUIRED) { $req=[int]$env:JAVA_REQUIRED }; $sys=$null; if ($env:SYS_JAVA_MAJOR) { $sys=[int]$env:SYS_JAVA_MAJOR }; $lf=$null; if ($env:JAVA_LOCAL_FEATURE) { $lf=[int]$env:JAVA_LOCAL_FEATURE }; $disk=$null; if ($env:DISK_FREE_MB) { $disk=[int]$env:DISK_FREE_MB }; $r=[ordered]@{version=$env:VERSION; loader=$env:LOADER; loader_detail=$env:LOADER_DETAIL; jar=$env:JAR_NAME; jar_url=$env:JAR_URL; sha1=$sha; java_required=$req}; $j=[ordered]@{system=$sys; required=$req; satisfied=($env:JAVA_SATISFIED -eq '1'); local_needed=($env:JAVA_LOCAL_NEEDED -eq '1'); local_feature=$lf}; $t=[ordered]@{specified=($env:TARGET_SPECIFIED -eq '1'); name=$env:NAME; dir=$env:SERVER_DIR; exists=($env:TARGET_EXISTS -eq '1'); is_dir=($env:TARGET_IS_DIR -eq '1')}; $o=[ordered]@{ok=$true; command='check'; mode=$env:MODE_LABEL; supported=$true; resolved=$r; java=$j; target=$t; disk_free_mb=$disk; warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 8; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:json_list_versions
if not "%JSON_MODE%"=="1" goto :eof
set "JSON_DONE=1"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $o=[ordered]@{ok=$true; command='list-versions'; versions=@($env:VERSIONS -split ' '); warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 6; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:json_list_loaders
if not "%JSON_MODE%"=="1" goto :eof
set "JSON_DONE=1"
set "JSON_OUT_FILE=%TEMP%\mc-json-%RANDOM%-%RANDOM%.json"
set "PS_EXPR=$w=@(); if (Test-Path -LiteralPath $env:WARN_FILE) { $w=@(Get-Content -LiteralPath $env:WARN_FILE) }; $l=@([ordered]@{id='vanilla';label='Vanilla';description='Official server'},[ordered]@{id='fabric';label='Fabric';description='Lightweight mods'},[ordered]@{id='forge';label='Forge';description='Classic mods'},[ordered]@{id='neoforge';label='NeoForge';description='Modern Forge fork'}); $o=[ordered]@{ok=$true; command='list-loaders'; loaders=$l; warnings=$w}; $json=$o | ConvertTo-Json -Compress -Depth 6; [IO.File]::WriteAllText($env:JSON_OUT_FILE, $json + [Environment]::NewLine, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))"
powershell -NoProfile -Command "Invoke-Expression $env:PS_EXPR"
call :json_emit_file "%JSON_OUT_FILE%"
goto :eof

:run_list_versions
if "%JSON_MODE%"=="1" (
  call :json_list_versions
) else (
  if not "%QUIET%"=="1" call :show_versions
)
goto :cleanup_ok

:run_list_loaders
if "%JSON_MODE%"=="1" (
  call :json_list_loaders
) else if not "%QUIET%"=="1" (
  echo   vanilla   official server
  echo   fabric    lightweight mods
  echo   forge     classic mods
  echo   neoforge  modern Forge fork
)
goto :cleanup_ok

:run_resolve
call :resolve_jar
if "%JSON_MODE%"=="1" (
  call :json_resolve_success
) else (
  call :print_resolved_human
)
goto :cleanup_ok

:run_check
call :resolve_jar
call :check_java
call :check_target
call :check_disk
if "%JSON_MODE%"=="1" (
  call :json_check_success
) else (
  call :print_check_human
)
goto :cleanup_ok

:run_update
call :detect_update_memory
call :resolve_jar
call :assess_java
call :print_summary
call :update_server
goto :eof

:print_resolved_human
if "%QUIET%"=="1" goto :eof
call :section "Resolved"
echo   Version       %VERSION%
echo   Mod loader    %LOADER%
echo   Detail        %LOADER_DETAIL%
echo   Jar file      %JAR_NAME%
echo   Java required %JAVA_REQUIRED%
echo   Source        "%JAR_URL%"
if defined JAR_SHA1 echo   SHA-1         %JAR_SHA1%
goto :eof

:print_check_human
if "%QUIET%"=="1" goto :eof
call :section "Check"
echo   Supported     yes
echo   Version       %VERSION%
echo   Mod loader    %LOADER%
echo   Detail        %LOADER_DETAIL%
echo   Jar file      %JAR_NAME%
echo   Java required %JAVA_REQUIRED%
if "%JAVA_SATISFIED%"=="1" (
  echo   Java          !JAVA_DETAIL! - OK
) else if defined JAVA_LOCAL_FEATURE (
  echo   Java          local Temurin %JAVA_LOCAL_FEATURE% needed
) else (
  echo   Java          missing or too old
)
if "%TARGET_SPECIFIED%"=="1" (
  echo   Target        %SERVER_DIR%
  if "%TARGET_EXISTS%"=="1" (
    if "%TARGET_IS_DIR%"=="1" echo   Folder        already exists
    if not "%TARGET_IS_DIR%"=="1" echo   Path          exists but is not a folder
  ) else (
    echo   Folder        available
  )
) else (
  echo   Target        not specified
)
if defined DISK_FREE_MB echo   Disk          %DISK_FREE_MB% MB free
echo   Source        "%JAR_URL%"
goto :eof

:detect_local_java
set "LOCAL_JAVA_MAJOR="
if not defined SERVER_DIR goto :eof
set "LOCAL_JAVA_HOME=%SERVER_DIR%\.jdk\home"
if not exist "%LOCAL_JAVA_HOME%\bin\java.exe" goto :eof
set "PS_EXPR=try { $q=[char]34; $v=(& (Join-Path $env:LOCAL_JAVA_HOME 'bin\java.exe') -version 2>&1 | Select-Object -First 1); $s=$v.Split($q); if ($s.Count -lt 2) { exit 1 }; $r=$s[1]; if ($r.StartsWith('1.')) { [int](($r.Substring(2) -split '\.')[0]) } else { [int](($r -split '\.')[0]) } } catch { exit 1 }"
call :ps_run
if defined PS_OUT set "LOCAL_JAVA_MAJOR=%PS_OUT%"
goto :eof

:check_java
if not defined JAVA_REQUIRED set "JAVA_REQUIRED=17"
set "JAVA_SATISFIED=0"
set "JAVA_LOCAL_NEEDED=0"
set "JAVA_LOCAL_FEATURE="
call :detect_local_java
if defined LOCAL_JAVA_MAJOR if %LOCAL_JAVA_MAJOR% GEQ %JAVA_REQUIRED% (
  set "JAVA_SATISFIED=1"
  set "JAVA_DETAIL=Java %LOCAL_JAVA_MAJOR% (local)"
  goto :eof
)
call :detect_system_java
if defined SYS_JAVA_MAJOR if %SYS_JAVA_MAJOR% GEQ %JAVA_REQUIRED% (
  set "JAVA_SATISFIED=1"
  set "JAVA_DETAIL=Java %SYS_JAVA_MAJOR% (system)"
  goto :eof
)
set "JAVA_LOCAL_NEEDED=1"
call :next_jdk_feature
if defined JDK_FEATURE set "JAVA_LOCAL_FEATURE=%JDK_FEATURE%"
if not defined JDK_FEATURE call :warn "No local JDK is available for Java %JAVA_REQUIRED%+."
goto :eof

:check_target
set "TARGET_SPECIFIED=0"
set "TARGET_EXISTS=0"
set "TARGET_IS_DIR=0"
if not defined SERVER_DIR goto :eof
set "TARGET_SPECIFIED=1"
if exist "%SERVER_DIR%" set "TARGET_EXISTS=1"
if exist "%SERVER_DIR%\" set "TARGET_IS_DIR=1"
if "%TARGET_EXISTS%"=="1" call :warn "Target path already exists: %SERVER_DIR%"
goto :eof

:check_disk
set "DISK_FREE_MB="
set "DISK_PATH=%SERVER_DIR%"
if not defined DISK_PATH set "DISK_PATH=%CD%"
set "PS_EXPR=$p=$env:DISK_PATH; while (-not (Test-Path -LiteralPath $p)) { $q=Split-Path -Parent $p; if (-not $q) { break }; $p=$q }; $d=Get-PSDrive -PSProvider FileSystem | Where-Object { $p.StartsWith($_.Root,[StringComparison]::OrdinalIgnoreCase) } | Sort-Object { $_.Root.Length } -Descending | Select-Object -First 1; if ($d) { [int]($d.Free/1MB) }"
call :ps_run
if defined PS_OUT set "DISK_FREE_MB=%PS_OUT%"
goto :eof

:detect_update_memory
if defined RAM_GB goto :eof
set "RAM_GB="
set "MEM_FILE=%SERVER_DIR%\run.bat"
if exist "%MEM_FILE%" (
  set "PS_EXPR=$p=$env:MEM_FILE; $t=Get-Content -Raw -LiteralPath $p; $m=[regex]::Match($t,'-Xmx([0-9]+)[Gg]'); if ($m.Success) { $m.Groups[1].Value }"
  call :ps_run
  if defined PS_OUT set "RAM_GB=!PS_OUT!"
)
set "MEM_FILE=%SERVER_DIR%\user_jvm_args.txt"
if not defined RAM_GB if exist "%MEM_FILE%" (
  set "PS_EXPR=$p=$env:MEM_FILE; $t=Get-Content -Raw -LiteralPath $p; $m=[regex]::Match($t,'(?m)^\s*-Xmx([0-9]+)[Gg]'); if ($m.Success) { $m.Groups[1].Value }"
  call :ps_run
  if defined PS_OUT set "RAM_GB=!PS_OUT!"
)
set "PS_OUT="
if not defined RAM_GB (
  set "RAM_GB=2"
  call :warn "Could not detect the current memory setting; using 2 GB."
)
call :ok "Maximum memory: %RAM_GB% GB"
goto :eof

:download_server_jar
set "TARGET=%~1"
call :section "Downloading server"
if not "%QUIET%"=="1" echo File: %JAR_NAME%
call :log "File: %JAR_NAME%"
call :require_https "%JAR_URL%"
call :log "Downloading server: %JAR_URL%"
curl.exe --proto "=https" --proto-redir "=https" -fL --retry 3 --progress-bar -o "%TARGET%" "%JAR_URL%"
if errorlevel 1 call :die "Download failed." 4
if not exist "%TARGET%" call :die "The downloaded file is empty." 4
for %%A in ("%TARGET%") do set "JAR_SIZE=%%~zA"
if %JAR_SIZE% LEQ 0 call :die "The downloaded file is empty." 4
if not defined JAR_SHA1 goto :eof
for %%I in ("%TARGET%") do set "FILE=%%~fI"
set "PS_EXPR=(Get-FileHash -Algorithm SHA1 -LiteralPath $env:FILE).Hash.ToLower()"
call :ps_run
if not defined PS_OUT (
  call :warn "Could not compute SHA-1; skipping verification."
  goto :eof
)
if /i not "%PS_OUT%"=="%JAR_SHA1%" (
  del /f /q "%TARGET%" >nul 2>&1
  call :die "Invalid SHA-1 checksum for the downloaded file." 5
)
call :ok "SHA-1 checksum verified."
goto :eof

:remove_old_jars
set "KEEP=%~1"
for %%I in ("%~1") do set "KEEP=%%~fI"
for %%F in ("%SERVER_DIR%\server.jar" "%SERVER_DIR%\fabric-server-*.jar" "%SERVER_DIR%\forge-*-installer.jar" "%SERVER_DIR%\neoforge-*-installer.jar") do (
  if exist "%%~fF" if /i not "%%~fF"=="%KEEP%" del /f /q "%%~fF" >nul 2>&1
)
goto :eof

:update_server
cd /d "%SERVER_DIR%"
if errorlevel 1 call :die "Could not enter the server folder." 7
call :start_logging append
if errorlevel 1 call :warn "Could not append to the log file in %SERVER_DIR%."
call :log "Updating server in: %SERVER_DIR%"
call :log "Update target: %VERSION% (%LOADER%), jar=%JAR_NAME%, memory=%RAM_GB%GB"
if "%JAVA_MODE%"=="local" if defined JDK_FEATURE call :download_local_jdk
set "UPDATE_JAR=%TMP_DIR%\%JAR_NAME%"
call :download_server_jar "%UPDATE_JAR%"
if exist "%JAR_NAME%" attrib -r "%JAR_NAME%" >nul 2>&1
move /y "%UPDATE_JAR%" "%JAR_NAME%" >nul
if errorlevel 1 call :die "Could not replace the server JAR." 7
if "%LOADER%"=="forge" goto :update_forge
if "%LOADER%"=="neoforge" goto :update_forge
call :write_run_bat
if not exist "run.bat" call :die "Could not create run.bat." 7
goto :update_after
:update_forge
call :section "Installing server (%LOADER%)"
call :log "Running %LOADER% installer: %JAR_NAME%"
"%JAVA_BIN%" -jar "%JAR_NAME%" --installServer
if errorlevel 1 call :die "Server installation failed." 7
call :apply_forge_memory
call :wrap_forge_run_script
if exist "run.bat" attrib -r "run.bat" >nul 2>&1
:update_after
call :remove_old_jars "%SERVER_DIR%\%JAR_NAME%"
call :log "Server updated: %SERVER_DIR%"
if not "%QUIET%"=="1" (
  echo.
  echo Server updated in "%SERVER_DIR%"
  echo   Start: cd /d "%SERVER_DIR%" ^&^& run.bat
  echo   World, configs, mods, and eula.txt were preserved.
  if defined LOG_FILE echo   Log: !LOG_FILE!
)
call :json_server_success
goto :cleanup_ok
