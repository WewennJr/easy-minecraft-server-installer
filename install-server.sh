#!/usr/bin/env bash
#
# Easy Minecraft Server Installer
# Creates a ready-to-run Minecraft server (vanilla, Fabric, Forge, NeoForge)
# by downloading the correct files from official sources and preparing the folder.
#
set -euo pipefail

APP_NAME="Easy Minecraft Server Installer"
APP_VERSION="1.7.2"

VERSIONS=(
  26.3 26.2 26.1.2 26.1.1 26.1
  1.21.11 1.21.10 1.21.9 1.21.8 1.21.7 1.21.6 1.21.5 1.21.4 1.21.3 1.21.2 1.21.1 1.21
  1.20.6 1.20.5 1.20.4 1.20.3 1.20.2 1.20.1 1.20
  1.19.4 1.19.3 1.19.2 1.19.1 1.19
  1.18.2
)

MANIFEST_URL="https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
FORGE_PROMOS_URL="https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
FABRIC_LOADER_URL="https://meta.fabricmc.net/v2/versions/loader"
FABRIC_INSTALLER_URL="https://meta.fabricmc.net/v2/versions/installer"
NEOFORGE_MAVEN="https://maven.neoforged.net/releases/net/neoforged"
ADOPTIUM_ASSETS_URL="https://api.adoptium.net/v3/assets/latest"
EULA_URL="https://www.minecraft.net/eula"
CURL_HTTPS=(--proto '=https' --proto-redir '=https')
CURL_PROGRESS=(-sS)

C_RESET=""
C_BOLD=""
C_DIM=""
C_RED=""
C_GREEN=""
C_YELLOW=""
C_BLUE=""
C_CYAN=""

NAME=""
NAME_EXPLICIT=0
VERSION=""
LOADER=""
RAM_GB=""
JAR_NAME=""
JAR_URL=""
JAR_SHA1=""
LOADER_DETAIL=""
JAVA_REQUIRED=""
MC_META=""
SERVER_DIR=""
SERVER_DIR_OPT=""
EULA_ACCEPTED=0
ASSUME_YES=0
NON_INTERACTIVE=0
ACCEPT_JDK=0
MODE="install"
MODE_SET=0
JSON_MODE=0
JSON_FD_READY=0
JSON_DONE=0
QUIET=0
NO_COLOR_FLAG=0
TMP_DIR=""
CURRENT_PID=""
WARNINGS=()
TARGET_SPECIFIED=0
TARGET_EXISTS=0
TARGET_IS_DIR=0
DISK_FREE_MB=""
JAVA_SATISFIED=0
JAVA_LOCAL_NEEDED=0
JAVA_LOCAL_FEATURE=""

JAVA_MODE="system"
JAVA_BIN="java"
JAVA_DETAIL=""
SYS_JAVA_MAJOR=""
LOCAL_JAVA_MAJOR=""
JDK_FEATURE=""
LOCAL_JAVA_HOME=""
LOG_FILE=""
LOG_BUFFER=()

AC_CANDIDATES=()

setup_output() {
  if [[ -z "${NO_COLOR:-}" ]] && (( ! JSON_MODE && ! QUIET && ! NO_COLOR_FLAG )) && [[ -t 1 ]]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
    C_CYAN=$'\033[36m'
  else
    C_RESET=""
    C_BOLD=""
    C_DIM=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
    C_CYAN=""
  fi

  if [[ -t 2 ]] && (( ! QUIET && ! JSON_MODE )); then
    CURL_PROGRESS=(--progress-bar)
  else
    CURL_PROGRESS=(-sS)
  fi

  if (( JSON_MODE )); then
    exec 3>&1 1>&2
    JSON_FD_READY=1
  fi
}

json_escape() {
  local s=$1 out="" ch i
  for (( i=0; i<${#s}; i++ )); do
    ch=${s:i:1}
    case "$ch" in
      '\') out+='\\' ;;
      '"') out+='\"' ;;
      $'\n') out+='\n' ;;
      $'\r') out+='\r' ;;
      $'\t') out+='\t' ;;
      $'\b') out+='\b' ;;
      $'\f') out+='\f' ;;
      *) out+=$ch ;;
    esac
  done
  printf '%s' "$out"
}

json_str() {
  printf '"%s"' "$(json_escape "$1")"
}

json_str_or_null() {
  if [[ -n "$1" ]]; then
    json_str "$1"
  else
    printf 'null'
  fi
}

json_num_or_null() {
  if [[ "$1" =~ ^[0-9]+$ ]]; then
    printf '%s' "$1"
  else
    printf 'null'
  fi
}

json_bool() {
  if (( $1 )); then
    printf 'true'
  else
    printf 'false'
  fi
}

json_string_array() {
  local first=1 item
  printf '['
  for item in "$@"; do
    if (( first )); then
      first=0
    else
      printf ','
    fi
    json_str "$item"
  done
  printf ']'
}

json_warnings() {
  json_string_array "${WARNINGS[@]}"
}

json_emit() {
  if (( JSON_FD_READY )); then
    printf '%s\n' "$1" >&3
  else
    printf '%s\n' "$1"
  fi
}

json_error() {
  local code=$1 msg=$2 payload
  if (( ! JSON_MODE || JSON_DONE )); then
    return 0
  fi
  JSON_DONE=1
  payload=$(printf '{"ok":false,"command":%s,"error":{"code":%d,"message":%s},"warnings":%s}' \
    "$(json_str "$MODE")" "$code" "$(json_str "$msg")" "$(json_warnings)")
  json_emit "$payload"
}

cleanup_tmp() {
  if [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}

on_signal() {
  local sig=$1 code=$2
  trap - INT TERM EXIT
  if [[ -n "${CURRENT_PID:-}" ]]; then
    kill -TERM "$CURRENT_PID" 2>/dev/null || true
    sleep 0.2 2>/dev/null || true
    kill -KILL "$CURRENT_PID" 2>/dev/null || true
    wait "$CURRENT_PID" 2>/dev/null || true
  fi
  cleanup_tmp
  if (( JSON_MODE )); then
    json_error "$code" "Cancelled by SIG$sig"
  fi
  printf '%sCancelled:%s interrupted.%s\n' "$C_YELLOW" "$C_RESET" "" >&2
  exit "$code"
}

run_cancellable() {
  "$@" &
  CURRENT_PID=$!
  local rc=0
  wait "$CURRENT_PID" || rc=$?
  CURRENT_PID=""
  return "$rc"
}

log_line() {
  local line
  printf -v line '[%(%Y-%m-%d %H:%M:%S)T] %s' -1 "$*"
  if [[ -n "$LOG_FILE" ]]; then
    printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
  else
    LOG_BUFFER+=("$line")
  fi
}

start_logging() {
  local append=${1:-0}
  LOG_FILE="$SERVER_DIR/install-server-$NAME.log"
  if (( append )); then
    if ! : >> "$LOG_FILE" 2>/dev/null; then
      LOG_FILE=""
      return 1
    fi
  else
    if ! : > "$LOG_FILE" 2>/dev/null; then
      LOG_FILE=""
      return 1
    fi
  fi
  local line
  for line in "${LOG_BUFFER[@]}"; do
    printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null || true
  done
  LOG_BUFFER=()
}

log()  {
  if (( ! QUIET )); then
    printf '%s\n' "$*"
  fi
  log_line "$*"
}

warn() {
  WARNINGS+=("$*")
  printf '%sWarning:%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2
  log_line "Warning: $*"
}

die()  {
  local msg=$1 code=${2:-1}
  printf '%sError:%s %s\n' "$C_RED" "$C_RESET" "$msg" >&2
  log_line "Error: $msg"
  if [[ -n "$LOG_FILE" ]]; then
    printf 'Log: %s\n' "$LOG_FILE" >&2
  fi
  json_error "$code" "$msg"
  exit "$code"
}

ok()   {
  if (( ! QUIET )); then
    printf '%s%s%s\n' "$C_GREEN" "$*" "$C_RESET"
  fi
  log_line "$*"
}

cancel() {
  local reason=${1:-} code=${2:-130}
  if [[ -n "$reason" ]]; then
    printf '%sCancelled:%s %s\n' "$C_YELLOW" "$C_RESET" "$reason" >&2
    log_line "Cancelled: $reason"
  else
    printf '%sCancelled.%s\n' "$C_YELLOW" "$C_RESET"
    log_line "Cancelled."
  fi
  if [[ -n "$LOG_FILE" ]]; then
    printf 'Log: %s\n' "$LOG_FILE"
  fi
  json_error "$code" "${reason:-Cancelled}"
  exit "$code"
}

require_https() {
  local url=$1
  [[ "${url,,}" == https://* ]] || die "Refusing non-HTTPS URL: $url" 3
}

section() {
  if (( ! QUIET )); then
    printf '\n%s▸ %s%s\n' "$C_BOLD$C_BLUE" "$*" "$C_RESET"
  fi
  log_line "== $* =="
}

print_banner() {
  if (( QUIET )); then
    return 0
  fi
  printf '\n%s%s%s%s v%s%s\n' "$C_BOLD" "$C_CYAN" "$APP_NAME" "$C_RESET$C_DIM" "$APP_VERSION" "$C_RESET"
  printf '%sCreate a Minecraft server in a few steps.%s\n' "$C_DIM" "$C_RESET"
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' is required but was not found." 7
}

usage() {
  printf '%s v%s\n\n' "$APP_NAME" "$APP_VERSION"
  printf '%s\n' \
    'Usage:' \
    '  ./install-server.sh                 Create a server interactively' \
    '  ./install-server.sh [OPTIONS]       Create a server from arguments' \
    '  ./install-server.sh --check [OPTIONS]' \
    '                                      Validate and resolve without installing' \
    '  ./install-server.sh --update [OPTIONS]' \
    '                                      Update an existing server folder' \
    '  ./install-server.sh --list-versions List supported versions' \
    '  ./install-server.sh --list-loaders  List supported mod loaders' \
    '  ./install-server.sh --help          Show this help and exit' \
    '' \
    'What it does:' \
    '  Asks for a server name, Minecraft version, mod loader, and memory.' \
    '  Downloads official files and creates a ready-to-run server folder.' \
    '  The server folder is created in the current directory.' \
    '  Asks for EULA acceptance and writes a log in the server folder.' \
    '  Supplied options skip the matching prompts.' \
    '' \
    'Install options:' \
    '  -h, --help             Show this help and exit' \
    '  --name NAME            Server and log name' \
    '  --server-dir DIR       Target folder (default: ./NAME)' \
    '  --version VERSION      Minecraft version (e.g. 1.21.11)' \
    '  --modloader LOADER     vanilla, fabric, forge, or neoforge' \
    '  --memory GB            Maximum Java memory in GB' \
    '  --accept-eula          Accept the Minecraft EULA without prompting' \
    '  --accept-jdk           Allow a local Temurin JDK download without prompting' \
    '  -y, --yes              Auto-confirm creation and local JDK download' \
    '  --non-interactive      Never prompt; require all four install options' \
    '                         and --accept-eula. Use --accept-jdk or --yes' \
    '                         if a local JDK download is needed.' \
    '' \
    'Update options:' \
    '  --update               Replace an existing server JAR and run script; no backup' \
    '                         Requires --server-dir (or --name), --version, and' \
    '                         --modloader. Forge/NeoForge run their new installer.' \
    '                         World, configs, mods, eula.txt, and logs are preserved.' \
    '                         Memory is read from run.sh/user_jvm_args.txt unless' \
    '                         --memory is supplied.' \
    '' \
    'Inspection options:' \
    '  --check, --dry-run     Resolve files, Java, target, and disk space; no install' \
    '  --resolve-only         Resolve the version/loader/JAR only; no install' \
    '  --list-versions        Print supported Minecraft versions' \
    '  --list-loaders         Print supported mod loaders' \
    '  --json                 Emit one JSON object on stdout' \
    '  -q, --quiet            Suppress normal human output' \
    '  --no-color             Disable colors (NO_COLOR is also honored)' \
    '' \
    '  Options also accept --option=value. Aliases: --loader, --ram, --path.' \
    '  Non-interactive mode is automatic when stdin is not a terminal, or' \
    '  when --name, --version, --modloader, --memory, and --accept-eula are set.' \
    '' \
    'Examples:' \
    '  ./install-server.sh' \
    '  ./install-server.sh --name my-server --version 1.21.11 \' \
    '    --modloader vanilla --memory 4 --accept-eula --yes' \
    '  ./install-server.sh --check --version 1.21.11 --modloader fabric --json' \
    '  ./install-server.sh --update --server-dir ./my-server \' \
    '    --version 1.21.11 --modloader neoforge --json' \
    '  ./install-server.sh --list-loaders --json' \
    '' \
    'Exit codes:' \
    '  0 success, 2 usage, 3 unsupported version/loader, 4 network,' \
    '  5 checksum, 6 Java, 7 filesystem, 8 target conflict for install/update,' \
    '  130 cancelled/SIGINT, 143 SIGTERM.' \
    '' \
    'Linux requirements:' \
    '  bash, curl, tar, a non-root user for installation/update, and HTTPS access.' \
    '  Java 17, 21, or 25, or let the installer download a local JDK.' \
    '' \
    'Supported versions:' \
    '  Minecraft 1.18.2 to 26.x, releases only.' \
    '  Loaders: vanilla, fabric, forge, neoforge.' \
    '' \
    'Output:' \
    '  <server>/run.sh' \
    '  <server>/install-server-<server>.log' \
    '  <server>/eula.txt (only after accepting the EULA)' \
    '  <server>/.jdk (only when a local JDK is downloaded)' \
    '  Forge/NeoForge also create their own installer logs.'
}

normalize_loader() {
  case "${LOADER,,}" in
    "") ;;
    1|vanilla) LOADER="vanilla" ;;
    2|fabric) LOADER="fabric" ;;
    3|forge) LOADER="forge" ;;
    4|neoforge|neo-forge) LOADER="neoforge" ;;
    *) die "Invalid mod loader: $LOADER (use vanilla, fabric, forge, or neoforge)." 3 ;;
  esac
}

set_mode() {
  local mode=$1
  if (( MODE_SET )) && [[ "$MODE" != "$mode" ]]; then
    die "Conflicting modes: $MODE and $mode." 2
  fi
  MODE=$mode
  MODE_SET=1
}

resolve_server_dir() {
  local dir=$1
  if command -v realpath >/dev/null 2>&1; then
    SERVER_DIR=$(realpath -m -- "$dir" 2>/dev/null) || die "Invalid server directory: $dir." 2
  elif [[ "$dir" == /* ]]; then
    SERVER_DIR=$dir
  else
    SERVER_DIR="$PWD/$dir"
  fi
  [[ -n "$SERVER_DIR" ]] || SERVER_DIR="/"
}

validate_name() {
  [[ "$NAME" != "." && "$NAME" != ".." ]] || die "Invalid name: $NAME." 2
  [[ "$NAME" =~ ^[A-Za-z0-9._-]+$ ]] \
    || die "Invalid name: $NAME. Use only letters, digits, '.', '_' and '-'." 2
}

validate_provided_args() {
  if [[ -n "$SERVER_DIR_OPT" ]]; then
    resolve_server_dir "$SERVER_DIR_OPT"
  fi

  if [[ -n "$NAME" ]]; then
    if (( NAME_EXPLICIT )); then
      validate_name
    fi
    if [[ -z "$SERVER_DIR" ]]; then
      SERVER_DIR="$PWD/$NAME"
    fi
  fi

  if [[ -n "$SERVER_DIR" && -z "$NAME" ]]; then
    NAME=${SERVER_DIR##*/}
    NAME=${NAME:-server}
  fi

  if [[ "$MODE" == "install" && -n "$SERVER_DIR" && -e "$SERVER_DIR" ]]; then
    die "Folder '$SERVER_DIR' already exists." 8
  fi

  if [[ -n "$VERSION" ]]; then
    local v found=0
    for v in "${VERSIONS[@]}"; do
      if [[ "$v" == "$VERSION" ]]; then
        found=1
        break
      fi
    done
    (( found )) || die "Invalid version: $VERSION. Use --help or run interactively for the list." 3
  fi

  normalize_loader

  if [[ -n "$RAM_GB" ]]; then
    [[ "$RAM_GB" =~ ^[1-9][0-9]*$ ]] \
      || die "Invalid memory: $RAM_GB. Use a whole number of GB (1 or more)." 2
  fi
}

validate_non_interactive() {
  (( NON_INTERACTIVE )) || return 0
  [[ -n "$NAME" ]] || die "Missing --name in non-interactive mode." 2
  [[ -n "$VERSION" ]] || die "Missing --version in non-interactive mode." 2
  [[ -n "$LOADER" ]] || die "Missing --modloader in non-interactive mode." 2
  [[ -n "$RAM_GB" ]] || die "Missing --memory in non-interactive mode." 2
  (( EULA_ACCEPTED == 1 )) || die "EULA not accepted; add --accept-eula in non-interactive mode." 2
}

validate_mode_requirements() {
  case "$MODE" in
    install)
      validate_non_interactive
      ;;
    update)
      [[ -n "$SERVER_DIR" ]] || die "Missing --server-dir or --name for --update." 2
      [[ -e "$SERVER_DIR" ]] || die "Update folder does not exist: $SERVER_DIR" 8
      [[ -d "$SERVER_DIR" ]] || die "Update target is not a folder: $SERVER_DIR" 8
      [[ -n "$VERSION" ]] || die "Missing --version for --update." 2
      [[ -n "$LOADER" ]] || die "Missing --modloader for --update." 2
      ;;
    check|resolve)
      [[ -n "$VERSION" ]] || die "Missing --version for --$MODE." 2
      [[ -n "$LOADER" ]] || die "Missing --modloader for --$MODE." 2
      ;;
  esac
}

parse_args() {
  while (($#)); do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -y|--yes)
        ASSUME_YES=1
        shift
        ;;
      --non-interactive)
        NON_INTERACTIVE=1
        shift
        ;;
      --accept-eula|--eula)
        EULA_ACCEPTED=1
        shift
        ;;
      --accept-jdk|--download-jdk)
        ACCEPT_JDK=1
        shift
        ;;
      --json)
        JSON_MODE=1
        shift
        ;;
      -q|--quiet)
        QUIET=1
        shift
        ;;
      --no-color)
        NO_COLOR_FLAG=1
        shift
        ;;
      --list-versions)
        set_mode list-versions
        shift
        ;;
      --list-loaders)
        set_mode list-loaders
        shift
        ;;
      --check|--dry-run)
        set_mode check
        shift
        ;;
      --update)
        set_mode update
        shift
        ;;
      --resolve-only)
        set_mode resolve
        shift
        ;;
      --name|--server-name)
        if (($# < 2)) || [[ -z "$2" || "$2" == -* ]]; then
          die "Missing value for $1." 2
        fi
        NAME=$2
        NAME_EXPLICIT=1
        shift 2
        ;;
      --name=*)
        NAME=${1#*=}
        [[ -n "$NAME" ]] || die "Missing value for --name." 2
        NAME_EXPLICIT=1
        shift
        ;;
      --server-dir|--path)
        if (($# < 2)) || [[ -z "$2" || "$2" == -* ]]; then
          die "Missing value for $1." 2
        fi
        SERVER_DIR_OPT=$2
        shift 2
        ;;
      --server-dir=*|--path=*)
        SERVER_DIR_OPT=${1#*=}
        [[ -n "$SERVER_DIR_OPT" ]] || die "Missing value for --server-dir." 2
        shift
        ;;
      --version|--mc-version)
        if (($# < 2)) || [[ -z "$2" || "$2" == -* ]]; then
          die "Missing value for $1." 2
        fi
        VERSION=$2
        shift 2
        ;;
      --version=*)
        VERSION=${1#*=}
        [[ -n "$VERSION" ]] || die "Missing value for --version." 2
        shift
        ;;
      --modloader|--loader)
        if (($# < 2)) || [[ -z "$2" || "$2" == -* ]]; then
          die "Missing value for $1." 2
        fi
        LOADER=$2
        shift 2
        ;;
      --modloader=*|--loader=*)
        LOADER=${1#*=}
        [[ -n "$LOADER" ]] || die "Missing value for --modloader." 2
        shift
        ;;
      --memory|--ram)
        if (($# < 2)) || [[ -z "$2" || "$2" == -* ]]; then
          die "Missing value for $1." 2
        fi
        RAM_GB=$2
        shift 2
        ;;
      --memory=*|--ram=*)
        RAM_GB=${1#*=}
        [[ -n "$RAM_GB" ]] || die "Missing value for --memory." 2
        shift
        ;;
      --)
        shift
        (($# == 0)) || die "Unexpected argument: $1 (use --help)" 2
        break
        ;;
      -*)
        die "Unknown option: $1 (use --help)" 2
        ;;
      *)
        die "Unexpected argument: $1 (use --help)" 2
        ;;
    esac
  done
}

compact_json() {
  tr -d '[:space:]' < "$1"
}

manifest_url() {
  compact_json "$1" \
    | tr '}' '\n' \
    | grep -F "\"id\":\"$2\"" \
    | head -n1 \
    | sed -n 's/.*"url":"\([^"]*\)".*/\1/p' || true
}

mc_server_url() {
  compact_json "$1" \
    | grep -o '"server":{[^}]*}' \
    | head -n1 \
    | sed -n 's/.*"url":"\([^"]*\)".*/\1/p' || true
}

mc_server_sha1() {
  compact_json "$1" \
    | grep -o '"server":{[^}]*}' \
    | head -n1 \
    | sed -n 's/.*"sha1":"\([^"]*\)".*/\1/p' || true
}

mc_java_major() {
  compact_json "$1" \
    | grep -o '"javaVersion":{[^}]*}' \
    | head -n1 \
    | sed -n 's/.*"majorVersion":\([0-9]*\).*/\1/p' || true
}

fabric_loader_version() {
  local compact first_any="" first_stable="" obj ver
  compact=$(compact_json "$1")
  while IFS= read -r obj; do
    ver=$(printf '%s' "$obj" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')
    [[ -n "$ver" ]] || continue
    if [[ -z "$first_any" ]]; then first_any=$ver; fi
    if [[ "$obj" == *'"stable":true'* ]]; then
      first_stable=$ver
      break
    fi
  done < <(printf '%s' "$compact" | grep -o '"loader":{[^}]*}')
  printf '%s\n' "${first_stable:-$first_any}"
}

fabric_installer_version() {
  local compact first_any="" first_stable="" obj ver
  compact=$(compact_json "$1")
  while IFS= read -r obj; do
    ver=$(printf '%s' "$obj" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')
    [[ -n "$ver" ]] || continue
    if [[ -z "$first_any" ]]; then first_any=$ver; fi
    if [[ "$obj" == *'"stable":true'* ]]; then
      first_stable=$ver
      break
    fi
  done < <(printf '%s' "$compact" | grep -o '{[^{}]*}')
  printf '%s\n' "${first_stable:-$first_any}"
}

forge_promoted_version() {
  local compact key key_re line
  compact=$(compact_json "$1")
  key="$2-recommended"
  key_re=${key//./\\.}
  line=$(printf '%s' "$compact" | grep -o "\"${key_re}\":\"[^\"]*\"" | head -n1 || true)
  if [[ -z "$line" ]]; then
    key="$2-latest"
    key_re=${key//./\\.}
    line=$(printf '%s' "$compact" | grep -o "\"${key_re}\":\"[^\"]*\"" | head -n1 || true)
  fi
  printf '%s\n' "$line" | sed 's/^[^:]*:"//; s/"$//'
}

neoforge_build_version() {
  local xml=$1 mc=$2 prefix base
  if [[ "$mc" == "1.20.1" ]]; then
    prefix="1.20.1-"
  elif [[ "$mc" == 1.* ]]; then
    base=${mc#1.}
    if [[ "$base" != *.* ]]; then base="$base.0"; fi
    prefix="$base."
  else
    if [[ "$mc" == *.*.* ]]; then
      prefix="$mc."
    else
      prefix="$mc.0."
    fi
  fi
  grep -o '<version>[^<]*</version>' "$xml" \
    | sed 's/<[^>]*>//g' \
    | awk -v p="$prefix" 'index($0,p)==1' \
    | grep -Ev -- '-(beta|alpha)|snapshot' \
    | awk -F. '{print $NF "\t" $0}' \
    | sort -k1,1n \
    | tail -n1 \
    | cut -f2- || true
}

adoptium_package_field() {
  local compact pkg
  compact=$(compact_json "$1")
  pkg=$(printf '%s' "$compact" | grep -o '"package":{[^}]*}' | head -n1 || true)
  if [[ "$2" == "size" ]]; then
    printf '%s\n' "$pkg" | sed -n 's/.*"size":\([0-9]*\).*/\1/p'
  else
    printf '%s\n' "$pkg" | sed -n "s/.*\"$2\":\"\([^\"]*\)\".*/\1/p"
  fi
}

sha256_of() {
  local file=$1 out
  if command -v sha256sum >/dev/null 2>&1; then
    out=$(sha256sum "$file") || return 1
    printf '%s\n' "${out%% *}"
  elif command -v shasum >/dev/null 2>&1; then
    out=$(shasum -a 256 "$file") || return 1
    printf '%s\n' "${out%% *}"
  elif command -v openssl >/dev/null 2>&1; then
    out=$(openssl dgst -sha256 "$file") || return 1
    printf '%s\n' "${out##* }"
  else
    return 1
  fi
}

sha1_of() {
  local file=$1 out
  if command -v sha1sum >/dev/null 2>&1; then
    out=$(sha1sum "$file") || return 1
    printf '%s\n' "${out%% *}"
  elif command -v shasum >/dev/null 2>&1; then
    out=$(shasum -a 1 "$file") || return 1
    printf '%s\n' "${out%% *}"
  elif command -v openssl >/dev/null 2>&1; then
    out=$(openssl dgst -sha1 "$file") || return 1
    printf '%s\n' "${out##* }"
  else
    return 1
  fi
}

_ac_complete() {
  local line=$READLINE_LINE
  local point=$READLINE_POINT
  local left=${line:0:point}
  local word=${left##* }
  local before=${left%"$word"}
  local rest=${line:point}
  local matches=()
  local m lcp
  for m in "${AC_CANDIDATES[@]}"; do
    [[ "$m" == "$word"* ]] && matches+=("$m")
  done
  ((${#matches[@]})) || return 0
  if [[ -z "$word" && ${#matches[@]} -gt 10 ]]; then
    printf '\n  Type a prefix, then press Tab (e.g. 1.21, 26)\n'
    return 0
  fi
  if ((${#matches[@]} == 1)); then
    READLINE_LINE="$before${matches[0]}$rest"
    READLINE_POINT=$(( ${#before} + ${#matches[0]} ))
    return 0
  fi
  lcp=${matches[0]}
  for m in "${matches[@]:1}"; do
    while [[ "$m" != "$lcp"* ]]; do lcp=${lcp%?}; done
  done
  if ((${#lcp} > ${#word})); then
    READLINE_LINE="$before$lcp$rest"
    READLINE_POINT=$(( ${#before} + ${#lcp} ))
  else
    printf '\n  %s\n' "${matches[*]}"
  fi
}

read_complete() {
  local prompt="$1"
  shift
  AC_CANDIDATES=("$@")
  bind -x '"\t":_ac_complete' 2>/dev/null || true
  local answer=""
  if ! IFS= read -r -e -p "$prompt" answer; then
    bind '"\t": complete' 2>/dev/null || true
    AC_CANDIDATES=()
    cancel "Input interrupted."
  fi
  bind '"\t": complete' 2>/dev/null || true
  AC_CANDIDATES=()
  REPLY="$answer"
}

contains_version() {
  local v
  for v in "${VERSIONS[@]}"; do
    [[ "$v" == "$1" ]] && return 0
  done
  return 1
}

print_version_range() {
  local label=$1 lowest=$2 highest=$3
  if [[ "$lowest" == "$highest" ]]; then
    printf '  %s%-8s%s %s\n' "$C_DIM" "$label" "$C_RESET" "$lowest"
  else
    printf '  %s%-8s%s %s - %s\n' "$C_DIM" "$label" "$C_RESET" "$lowest" "$highest"
  fi
}

show_versions() {
  local v key rest last_key="" lowest="" highest=""
  for v in "${VERSIONS[@]}"; do
    if [[ "$v" == 1.* ]]; then
      rest=${v#1.}
      key="1.${rest%%.*}.x"
    else
      key="${v%%.*}.x"
    fi
    if [[ "$key" != "$last_key" ]]; then
      if [[ -n "$last_key" ]]; then
        print_version_range "$last_key" "$lowest" "$highest"
      fi
      last_key=$key
      highest=$v
      lowest=$v
    else
      lowest=$v
    fi
  done
  if [[ -n "$last_key" ]]; then
    print_version_range "$last_key" "$lowest" "$highest"
  fi
}

ask_name() {
  if [[ -n "$SERVER_DIR" ]]; then
    return
  fi
  if [[ -n "$NAME" ]]; then
    SERVER_DIR="$PWD/$NAME"
    return
  fi
  if (( NON_INTERACTIVE )); then
    die "Missing --name in non-interactive mode." 2
  fi
  local name
  while :; do
    printf 'Server name %s(folder name)%s: ' "$C_DIM" "$C_RESET"
    IFS= read -r name || cancel "Input interrupted."
    case "$name" in
      ''|.|..) warn "Invalid name."; continue ;;
    esac
    if [[ ! "$name" =~ ^[A-Za-z0-9._-]+$ ]]; then
      warn "Use only letters, digits, '.', '_' and '-'."
      continue
    fi
    if [[ -e "./$name" ]]; then
      warn "Folder './$name' already exists."
      continue
    fi
    NAME="$name"
    SERVER_DIR="$PWD/$NAME"
    return
  done
}

ask_version() {
  if [[ -n "$VERSION" ]]; then
    ok "Selected version: $VERSION"
    return
  fi
  if (( NON_INTERACTIVE )); then
    die "Missing --version in non-interactive mode." 2
  fi
  section "Game version"
  log "Available versions (snapshots excluded):"
  show_versions
  local v
  while :; do
    read_complete "Version ${C_DIM}[${VERSIONS[0]}]${C_RESET}: " "${VERSIONS[@]}"
    v=$REPLY
    [[ -z "$v" ]] && v=${VERSIONS[0]}
    if contains_version "$v"; then
      VERSION="$v"
      break
    fi
    warn "'$v' is not a valid release from the list."
  done
  ok "Selected version: $VERSION"
}

ask_loader() {
  if [[ -n "$LOADER" ]]; then
    ok "Selected mod loader: $LOADER"
    return
  fi
  if (( NON_INTERACTIVE )); then
    die "Missing --modloader in non-interactive mode." 2
  fi
  section "Mod loader"
  printf '  %s1%s vanilla   %sofficial server%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
  printf '  %s2%s fabric    %slightweight mods%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
  printf '  %s3%s forge     %sclassic mods%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
  printf '  %s4%s neoforge  %smodern Forge fork%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
  local v
  while :; do
    read_complete "Mod loader ${C_DIM}[vanilla]${C_RESET}: " vanilla fabric forge neoforge
    v=$REPLY
    [[ -z "$v" ]] && v="vanilla"
    case "$v" in
      1|vanilla) LOADER="vanilla"; break ;;
      2|fabric) LOADER="fabric"; break ;;
      3|forge) LOADER="forge"; break ;;
      4|neoforge) LOADER="neoforge"; break ;;
      *) warn "Invalid choice (1-4 or vanilla/fabric/forge/neoforge)." ;;
    esac
  done
  ok "Selected mod loader: $LOADER"
}

ask_memory() {
  if [[ -n "$RAM_GB" ]]; then
    ok "Maximum memory: ${RAM_GB} GB"
    return
  fi
  if (( NON_INTERACTIVE )); then
    die "Missing --memory in non-interactive mode." 2
  fi
  section "Memory"
  local value
  while :; do
    printf 'Maximum memory in GB %s[2]%s: ' "$C_DIM" "$C_RESET"
    IFS= read -r value || cancel "Input interrupted."
    if [[ -z "$value" ]]; then
      value=2
    fi
    if [[ "$value" =~ ^[1-9][0-9]*$ ]]; then
      RAM_GB=$value
      break
    fi
    warn "Enter a whole number of gigabytes (1 or more)."
  done
  ok "Maximum memory: ${RAM_GB} GB"
}

fetch_mc_meta() {
  local manifest="$TMP_DIR/manifest.json"
  local meta_url
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "$MANIFEST_URL" -o "$manifest" \
    || die "Could not download the Mojang manifest." 4
  meta_url=$(manifest_url "$manifest" "$VERSION")
  [[ -n "$meta_url" ]] || die "Version $VERSION was not found in the Mojang manifest." 3
  require_https "$meta_url"
  MC_META="$TMP_DIR/mc-$VERSION.json"
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "$meta_url" -o "$MC_META" \
    || die "Could not download metadata for $VERSION." 4
  JAVA_REQUIRED=$(mc_java_major "$MC_META")
}

resolve_vanilla() {
  JAR_URL=$(mc_server_url "$MC_META")
  [[ -n "$JAR_URL" ]] || die "Vanilla server URL not found for $VERSION." 3
  require_https "$JAR_URL"
  JAR_SHA1=$(mc_server_sha1 "$MC_META")
  JAR_NAME="server.jar"
  LOADER_DETAIL="Vanilla"
}

resolve_fabric() {
  local loader_json="$TMP_DIR/fabric-loader.json"
  local installer_json="$TMP_DIR/fabric-installer.json"
  local loader installer
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "${FABRIC_LOADER_URL}/${VERSION}" -o "$loader_json" 2>/dev/null \
    || die "Fabric does not support Minecraft $VERSION." 3
  loader=$(fabric_loader_version "$loader_json")
  [[ -n "$loader" ]] || die "No Fabric loader is available for Minecraft $VERSION." 3
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "$FABRIC_INSTALLER_URL" -o "$installer_json" \
    || die "Could not fetch the Fabric installer." 4
  installer=$(fabric_installer_version "$installer_json")
  [[ -n "$installer" ]] || die "Fabric installer version not found." 3
  JAR_URL="${FABRIC_LOADER_URL}/${VERSION}/${loader}/${installer}/server/jar"
  require_https "$JAR_URL"
  JAR_SHA1=""
  JAR_NAME="fabric-server-mc.${VERSION}-loader.${loader}-launcher.${installer}.jar"
  LOADER_DETAIL="Fabric loader ${loader} (installer ${installer})"
}

resolve_forge() {
  local promos="$TMP_DIR/forge-promos.json"
  local fv
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "$FORGE_PROMOS_URL" -o "$promos" \
    || die "Could not fetch Forge versions." 4
  fv=$(forge_promoted_version "$promos" "$VERSION")
  [[ -n "$fv" ]] || die "Forge has no build for Minecraft $VERSION." 3
  JAR_URL="https://maven.minecraftforge.net/net/minecraftforge/forge/${VERSION}-${fv}/forge-${VERSION}-${fv}-installer.jar"
  require_https "$JAR_URL"
  JAR_NAME="forge-${VERSION}-${fv}-installer.jar"
  JAR_SHA1=$(curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "${JAR_URL}.sha1" 2>/dev/null | tr -d '[:space:]' || true)
  LOADER_DETAIL="Forge ${fv}"
}

resolve_neoforge() {
  local artifact xml fv
  if [[ "$VERSION" == "1.20.1" ]]; then
    artifact="forge"
    xml="$TMP_DIR/neoforge-forge.xml"
    run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "${NEOFORGE_MAVEN}/forge/maven-metadata.xml" -o "$xml" \
      || die "Could not fetch NeoForge versions." 4
  else
    artifact="neoforge"
    xml="$TMP_DIR/neoforge.xml"
    run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "${NEOFORGE_MAVEN}/neoforge/maven-metadata.xml" -o "$xml" \
      || die "Could not fetch NeoForge versions." 4
  fi
  fv=$(neoforge_build_version "$xml" "$VERSION")
  [[ -n "$fv" ]] || die "NeoForge has no stable build for Minecraft $VERSION (1.20.1 minimum; some versions are not supported)." 3
  if [[ "$artifact" == "forge" ]]; then
    JAR_URL="${NEOFORGE_MAVEN}/forge/${fv}/forge-${fv}-installer.jar"
  else
    JAR_URL="${NEOFORGE_MAVEN}/neoforge/${fv}/neoforge-${fv}-installer.jar"
  fi
  require_https "$JAR_URL"
  JAR_NAME="${artifact}-${fv}-installer.jar"
  JAR_SHA1=$(curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "${JAR_URL}.sha1" 2>/dev/null | tr -d '[:space:]' || true)
  LOADER_DETAIL="NeoForge ${fv}"
}

resolve_jar() {
  fetch_mc_meta
  case "$LOADER" in
    vanilla) resolve_vanilla ;;
    fabric) resolve_fabric ;;
    forge) resolve_forge ;;
    neoforge) resolve_neoforge ;;
  esac
  JAVA_REQUIRED=${JAVA_REQUIRED:-17}
}

next_jdk_feature() {
  local required=$1 feature
  for feature in 17 21 25; do
    if (( feature >= required )); then
      printf '%s\n' "$feature"
      return 0
    fi
  done
  return 1
}

detect_system_java() {
  SYS_JAVA_MAJOR=""
  command -v java >/dev/null 2>&1 || return 1
  local raw
  raw=$(java -version 2>&1 | head -n1)
  raw=${raw#*\"}
  raw=${raw%%\"*}
  case "$raw" in
    1.*) SYS_JAVA_MAJOR=${raw#1.}; SYS_JAVA_MAJOR=${SYS_JAVA_MAJOR%%.*} ;;
    *) SYS_JAVA_MAJOR=${raw%%.*} ;;
  esac
  [[ "$SYS_JAVA_MAJOR" =~ ^[0-9]+$ ]] || return 1
  return 0
}

detect_local_java() {
  LOCAL_JAVA_MAJOR=""
  [[ -n "$SERVER_DIR" ]] || return 1
  LOCAL_JAVA_HOME="$SERVER_DIR/.jdk"
  [[ -x "$LOCAL_JAVA_HOME/bin/java" ]] || return 1
  local raw
  raw=$("$LOCAL_JAVA_HOME/bin/java" -version 2>&1 | head -n1) || return 1
  raw=${raw#*\"}
  raw=${raw%%\"*}
  case "$raw" in
    1.*) LOCAL_JAVA_MAJOR=${raw#1.}; LOCAL_JAVA_MAJOR=${LOCAL_JAVA_MAJOR%%.*} ;;
    *) LOCAL_JAVA_MAJOR=${raw%%.*} ;;
  esac
  [[ "$LOCAL_JAVA_MAJOR" =~ ^[0-9]+$ ]] || return 1
  return 0
}

assess_java() {
  section "Java"
  [[ -n "$JAVA_REQUIRED" ]] || JAVA_REQUIRED=17
  JAVA_MODE="system"
  JAVA_BIN="java"
  JAVA_DETAIL=""
  JDK_FEATURE=""

  local have=0 local_old=0
  if detect_local_java; then
    if (( LOCAL_JAVA_MAJOR >= JAVA_REQUIRED )); then
      JAVA_MODE="local"
      JAVA_BIN="$LOCAL_JAVA_HOME/bin/java"
      JAVA_DETAIL="Java ${LOCAL_JAVA_MAJOR} (local)"
      ok "Java ${LOCAL_JAVA_MAJOR} detected in .jdk (required: ${JAVA_REQUIRED}+)."
      return
    fi
    local_old=1
  fi

  if detect_system_java; then
    have=1
  fi

  if (( have == 1 && SYS_JAVA_MAJOR >= JAVA_REQUIRED )); then
    JAVA_DETAIL="Java ${SYS_JAVA_MAJOR} (system)"
    ok "Java ${SYS_JAVA_MAJOR} detected (required: ${JAVA_REQUIRED}+)."
    return
  fi

  if (( have == 1 )); then
    warn "Java ${SYS_JAVA_MAJOR} detected, but Minecraft ${VERSION} requires Java ${JAVA_REQUIRED}+."
  elif (( local_old )); then
    warn "Local Java ${LOCAL_JAVA_MAJOR} is too old; Minecraft ${VERSION} requires Java ${JAVA_REQUIRED}+."
  else
    warn "Java was not found on this system."
  fi

  if ! JDK_FEATURE=$(next_jdk_feature "$JAVA_REQUIRED"); then
    die "No local JDK is available for Java ${JAVA_REQUIRED}+. Install it manually." 6
  fi

  if (( ACCEPT_JDK || ASSUME_YES )); then
    JAVA_MODE="local"
    JAVA_DETAIL="Temurin ${JDK_FEATURE} (local, to download)"
    return
  fi

  if (( NON_INTERACTIVE )); then
    die "Minecraft ${VERSION} requires Java ${JAVA_REQUIRED}+, but no suitable system Java was found. Install Java or use --accept-jdk/--yes." 6
  fi

  local answer
  printf 'Download a local Temurin %s JDK into the server folder? %s[y/N]%s ' \
    "$JDK_FEATURE" "$C_DIM" "$C_RESET"
  IFS= read -r answer || cancel "Input interrupted."
  case "$answer" in
    y|Y|yes|Yes)
      JAVA_MODE="local"
      JAVA_DETAIL="Temurin ${JDK_FEATURE} (local, to download)"
      ;;
    *)
      cancel
      ;;
  esac
}

download_local_jdk() {
  local feature=$1
  local system arch api_url json meta link checksum filename size archive actual
  system=$(uname -s)
  [[ "$system" == "Linux" ]] || die "Automatic JDK download is only supported on Linux." 6
  case "$(uname -m)" in
    x86_64|amd64) arch="x64" ;;
    aarch64|arm64) arch="aarch64" ;;
    *) die "Unsupported architecture for JDK download: $(uname -m)." 6 ;;
  esac

  section "Downloading Java ${feature}"
  log_line "Downloading local Temurin $feature JDK"
  api_url="${ADOPTIUM_ASSETS_URL}/${feature}/hotspot?architecture=${arch}&image_type=jdk&os=linux&vendor=eclipse"
  require_https "$api_url"
  json="$TMP_DIR/adoptium-${feature}.json"
  run_cancellable curl "${CURL_HTTPS[@]}" -fsSL --retry 3 "$api_url" -o "$json" \
    || die "The Adoptium API is unreachable." 4
  link=$(adoptium_package_field "$json" "link")
  checksum=$(adoptium_package_field "$json" "checksum")
  filename=$(adoptium_package_field "$json" "name")
  size=$(adoptium_package_field "$json" "size")
  [[ -n "$link" && -n "$checksum" ]] || die "No Temurin ${feature} JDK is available for this platform." 6
  require_https "$link"

  archive="$SERVER_DIR/.jdk.tar.gz"
  log "Downloading ${filename} ($(( size / 1048576 )) MB)..."
  run_cancellable curl "${CURL_HTTPS[@]}" "${CURL_PROGRESS[@]}" -fL --retry 3 -o "$archive" "$link" \
    || die "JDK download failed." 4

  actual=$(sha256_of "$archive") || die "No SHA-256 tool found (sha256sum, shasum, or openssl)." 5
  if [[ "$actual" != "$checksum" ]]; then
    rm -f "$archive"
    die "Invalid SHA-256 checksum for the downloaded JDK." 5
  fi
  ok "SHA-256 checksum verified."

  LOCAL_JAVA_HOME="$SERVER_DIR/.jdk"
  rm -rf "$LOCAL_JAVA_HOME"
  mkdir -p "$LOCAL_JAVA_HOME" || die "Could not create the local JDK folder." 7
  run_cancellable tar -xzf "$archive" -C "$LOCAL_JAVA_HOME" --strip-components=1 \
    || die "JDK extraction failed." 7
  rm -f "$archive"
  [[ -x "$LOCAL_JAVA_HOME/bin/java" ]] || die "The extracted JDK is invalid." 7
  JAVA_BIN="$LOCAL_JAVA_HOME/bin/java"
  export JAVA_HOME="$LOCAL_JAVA_HOME"
  export PATH="$LOCAL_JAVA_HOME/bin:$PATH"
  log_line "Local JDK ready: $LOCAL_JAVA_HOME"
  ok "JDK ${feature} installed in .jdk"
}

mode_label() {
  if (( NON_INTERACTIVE )); then
    printf 'non-interactive'
  else
    printf 'interactive'
  fi
}

json_resolved() {
  local sha1="null"
  if [[ -n "$JAR_SHA1" ]]; then
    sha1=$(json_str "$JAR_SHA1")
  fi
  printf '{"version":%s,"loader":%s,"loader_detail":%s,"jar":%s,"jar_url":%s,"sha1":%s,"java_required":%s}' \
    "$(json_str "$VERSION")" \
    "$(json_str "$LOADER")" \
    "$(json_str "$LOADER_DETAIL")" \
    "$(json_str "$JAR_NAME")" \
    "$(json_str "$JAR_URL")" \
    "$sha1" \
    "$(json_num_or_null "$JAVA_REQUIRED")"
}

json_java() {
  printf '{"system":%s,"required":%s,"satisfied":%s,"local_needed":%s,"local_feature":%s}' \
    "$(json_num_or_null "$SYS_JAVA_MAJOR")" \
    "$(json_num_or_null "$JAVA_REQUIRED")" \
    "$(json_bool "$JAVA_SATISFIED")" \
    "$(json_bool "$JAVA_LOCAL_NEEDED")" \
    "$(json_num_or_null "$JAVA_LOCAL_FEATURE")"
}

json_target() {
  printf '{"specified":%s,"name":%s,"dir":%s,"exists":%s,"is_dir":%s}' \
    "$(json_bool "$TARGET_SPECIFIED")" \
    "$(json_str "$NAME")" \
    "$(json_str "$SERVER_DIR")" \
    "$(json_bool "$TARGET_EXISTS")" \
    "$(json_bool "$TARGET_IS_DIR")"
}

json_server_success() {
  local command=$1 payload log_json
  if (( ! JSON_MODE || JSON_DONE )); then
    return 0
  fi
  if [[ -n "$LOG_FILE" ]]; then
    log_json=$(json_str "$LOG_FILE")
  else
    log_json="null"
  fi
  payload=$(printf '{"ok":true,"command":%s,"mode":%s,"server":{"name":%s,"dir":%s,"version":%s,"loader":%s,"loader_detail":%s,"jar":%s,"jar_url":%s,"sha1":%s,"java":%s,"memory_gb":%s,"run":%s,"log":%s,"eula":%s},"warnings":%s}' \
    "$(json_str "$command")" \
    "$(json_str "$(mode_label)")" \
    "$(json_str "$NAME")" \
    "$(json_str "$SERVER_DIR")" \
    "$(json_str "$VERSION")" \
    "$(json_str "$LOADER")" \
    "$(json_str "$LOADER_DETAIL")" \
    "$(json_str "$JAR_NAME")" \
    "$(json_str "$JAR_URL")" \
    "$(json_str_or_null "$JAR_SHA1")" \
    "$(json_str "$JAVA_DETAIL")" \
    "$(json_num_or_null "$RAM_GB")" \
    "$(json_str "$SERVER_DIR/run.sh")" \
    "$log_json" \
    "$(json_str "$SERVER_DIR/eula.txt")" \
    "$(json_warnings)")
  JSON_DONE=1
  json_emit "$payload"
}

json_install_success() {
  json_server_success "install"
}

json_update_success() {
  json_server_success "update"
}

json_resolve_success() {
  local payload
  if (( ! JSON_MODE || JSON_DONE )); then
    return 0
  fi
  payload=$(printf '{"ok":true,"command":"resolve","mode":%s,"resolved":%s,"warnings":%s}' \
    "$(json_str "$(mode_label)")" \
    "$(json_resolved)" \
    "$(json_warnings)")
  JSON_DONE=1
  json_emit "$payload"
}

json_check_success() {
  local payload disk_json
  if (( ! JSON_MODE || JSON_DONE )); then
    return 0
  fi
  disk_json=$(json_num_or_null "$DISK_FREE_MB")
  payload=$(printf '{"ok":true,"command":"check","mode":%s,"supported":true,"resolved":%s,"java":%s,"target":%s,"disk_free_mb":%s,"warnings":%s}' \
    "$(json_str "$(mode_label)")" \
    "$(json_resolved)" \
    "$(json_java)" \
    "$(json_target)" \
    "$disk_json" \
    "$(json_warnings)")
  JSON_DONE=1
  json_emit "$payload"
}

print_resolved_human() {
  if (( QUIET )); then
    return 0
  fi
  section "Resolved"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Version" "$C_RESET" "$VERSION"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Mod loader" "$C_RESET" "$LOADER"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Detail" "$C_RESET" "$LOADER_DETAIL"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Jar file" "$C_RESET" "$JAR_NAME"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Java required" "$C_RESET" "${JAVA_REQUIRED:-unknown}"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Source" "$C_RESET" "$JAR_URL"
  if [[ -n "$JAR_SHA1" ]]; then
    printf '  %s%-13s%s %s\n' "$C_DIM" "SHA-1" "$C_RESET" "$JAR_SHA1"
  fi
}

print_check_human() {
  if (( QUIET )); then
    return 0
  fi
  section "Check"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Supported" "$C_RESET" "yes"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Version" "$C_RESET" "$VERSION"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Mod loader" "$C_RESET" "$LOADER"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Detail" "$C_RESET" "$LOADER_DETAIL"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Jar file" "$C_RESET" "$JAR_NAME"
  printf '  %s%-13s%s %s\n' "$C_DIM" "Java required" "$C_RESET" "${JAVA_REQUIRED:-unknown}"
  if (( JAVA_SATISFIED )); then
    printf '  %s%-13s%s Java %s (system) - OK\n' "$C_DIM" "Java" "$C_RESET" "$SYS_JAVA_MAJOR"
  else
    if [[ -n "$JAVA_LOCAL_FEATURE" ]]; then
      printf '  %s%-13s%s local Temurin %s needed\n' "$C_DIM" "Java" "$C_RESET" "$JAVA_LOCAL_FEATURE"
    else
      printf '  %s%-13s%s missing or too old\n' "$C_DIM" "Java" "$C_RESET"
    fi
  fi
  if (( TARGET_SPECIFIED )); then
    printf '  %s%-13s%s %s\n' "$C_DIM" "Target" "$C_RESET" "$SERVER_DIR"
    if (( TARGET_EXISTS )); then
      if (( TARGET_IS_DIR )); then
        printf '  %s%-13s%s already exists\n' "$C_DIM" "Folder" "$C_RESET"
      else
        printf '  %s%-13s%s exists but is not a folder\n' "$C_DIM" "Path" "$C_RESET"
      fi
    else
      printf '  %s%-13s%s available\n' "$C_DIM" "Folder" "$C_RESET"
    fi
  else
    printf '  %s%-13s%s not specified\n' "$C_DIM" "Target" "$C_RESET"
  fi
  if [[ -n "$DISK_FREE_MB" ]]; then
    printf '  %s%-13s%s %s MB free\n' "$C_DIM" "Disk" "$C_RESET" "$DISK_FREE_MB"
  fi
  printf '  %s%-13s%s %s\n' "$C_DIM" "Source" "$C_RESET" "$JAR_URL"
}

check_java() {
  JAVA_REQUIRED=${JAVA_REQUIRED:-17}
  JAVA_SATISFIED=0
  JAVA_LOCAL_NEEDED=0
  JAVA_LOCAL_FEATURE=""
  if detect_system_java && (( SYS_JAVA_MAJOR >= JAVA_REQUIRED )); then
    JAVA_SATISFIED=1
  else
    JAVA_LOCAL_NEEDED=1
    JAVA_LOCAL_FEATURE=$(next_jdk_feature "$JAVA_REQUIRED" || true)
    if [[ -z "$JAVA_LOCAL_FEATURE" ]]; then
      warn "No local JDK is available for Java ${JAVA_REQUIRED}+."
    fi
  fi
}

check_target() {
  TARGET_SPECIFIED=0
  TARGET_EXISTS=0
  TARGET_IS_DIR=0
  if [[ -n "$SERVER_DIR" ]]; then
    TARGET_SPECIFIED=1
    if [[ -e "$SERVER_DIR" ]]; then
      TARGET_EXISTS=1
      if [[ -d "$SERVER_DIR" ]]; then
        TARGET_IS_DIR=1
      fi
      warn "Target path already exists: $SERVER_DIR"
    fi
  fi
}

check_disk() {
  local path=${SERVER_DIR:-$PWD}
  while [[ ! -e "$path" ]]; do
    path=$(dirname "$path")
  done
  DISK_FREE_MB=$(df -Pk "$path" 2>/dev/null | awk 'NR==2 {printf "%d", $4 / 1024}') || DISK_FREE_MB=""
}

run_list_versions() {
  if (( JSON_MODE )); then
    local payload
    if (( JSON_DONE )); then
      return 0
    fi
    payload=$(printf '{"ok":true,"command":"list-versions","versions":%s,"warnings":%s}' \
      "$(json_string_array "${VERSIONS[@]}")" \
      "$(json_warnings)")
    JSON_DONE=1
    json_emit "$payload"
  else
    if (( QUIET )); then
      return 0
    fi
    show_versions
  fi
}

run_list_loaders() {
  if (( JSON_MODE )); then
    local payload
    if (( JSON_DONE )); then
      return 0
    fi
    payload=$(printf '{"ok":true,"command":"list-loaders","loaders":[%s,%s,%s,%s],"warnings":%s}' \
      "$(printf '{"id":%s,"label":%s,"description":%s}' "$(json_str "vanilla")" "$(json_str "Vanilla")" "$(json_str "Official server")")" \
      "$(printf '{"id":%s,"label":%s,"description":%s}' "$(json_str "fabric")" "$(json_str "Fabric")" "$(json_str "Lightweight mods")")" \
      "$(printf '{"id":%s,"label":%s,"description":%s}' "$(json_str "forge")" "$(json_str "Forge")" "$(json_str "Classic mods")")" \
      "$(printf '{"id":%s,"label":%s,"description":%s}' "$(json_str "neoforge")" "$(json_str "NeoForge")" "$(json_str "Modern Forge fork")")" \
      "$(json_warnings)")
    JSON_DONE=1
    json_emit "$payload"
  else
    if (( QUIET )); then
      return 0
    fi
    printf '  %s%-9s%s %s\n' "$C_BOLD" "vanilla" "$C_RESET" "official server"
    printf '  %s%-9s%s %s\n' "$C_BOLD" "fabric" "$C_RESET" "lightweight mods"
    printf '  %s%-9s%s %s\n' "$C_BOLD" "forge" "$C_RESET" "classic mods"
    printf '  %s%-9s%s %s\n' "$C_BOLD" "neoforge" "$C_RESET" "modern Forge fork"
  fi
}

prepare_runtime() {
  if [[ "$MODE" == "install" || "$MODE" == "update" ]] && [[ ${EUID:-$(id -u)} -eq 0 ]]; then
    die "Do not run this installer as root." 2
  fi

  need_cmd curl
  if [[ "$MODE" == "install" || "$MODE" == "update" ]]; then
    need_cmd tar
  fi

  TMP_DIR=$(mktemp -d) || die "Could not create a temporary directory." 7
  trap cleanup_tmp EXIT
  trap 'on_signal INT 130' INT
  trap 'on_signal TERM 143' TERM

  log_line "Starting $APP_NAME v$APP_VERSION"
  log_line "Mode: $MODE"
  if (( NON_INTERACTIVE )); then
    log_line "Mode: non-interactive"
  fi
  log_line "Working directory: $PWD"
  log_line "Script: $0"

  require_https "$MANIFEST_URL"
  require_https "$FORGE_PROMOS_URL"
  require_https "$FABRIC_LOADER_URL"
  require_https "$FABRIC_INSTALLER_URL"
  require_https "$NEOFORGE_MAVEN"
  require_https "$ADOPTIUM_ASSETS_URL"
}

run_resolve() {
  prepare_runtime
  resolve_jar
  if (( JSON_MODE )); then
    json_resolve_success
  else
    print_resolved_human
  fi
}

run_check() {
  prepare_runtime
  resolve_jar
  check_java
  check_target
  check_disk
  if (( JSON_MODE )); then
    json_check_success
  else
    print_check_human
  fi
}

detect_update_memory() {
  if [[ -n "$RAM_GB" ]]; then
    ok "Maximum memory: ${RAM_GB} GB"
    return
  fi
  local value=""
  if [[ -f "$SERVER_DIR/run.sh" ]]; then
    value=$(grep -oE -- '-Xmx[0-9]+[Gg]' "$SERVER_DIR/run.sh" | head -n1 | tr -cd '0-9' || true)
  fi
  if [[ -z "$value" && -f "$SERVER_DIR/user_jvm_args.txt" ]]; then
    value=$(grep -oE -- '^[[:space:]]*-Xmx[0-9]+[Gg]' "$SERVER_DIR/user_jvm_args.txt" | tail -n1 | tr -cd '0-9' || true)
  fi
  if [[ -z "$value" ]]; then
    value=2
    warn "Could not detect the current memory setting; using 2 GB."
  fi
  RAM_GB=$value
  ok "Maximum memory: ${RAM_GB} GB"
}

download_and_verify_jar() {
  local target=$JAR_NAME download=$JAR_NAME
  if [[ "$MODE" == "update" ]]; then
    download="$TMP_DIR/$JAR_NAME"
  fi
  section "Downloading server"
  log "File: $JAR_NAME"
  require_https "$JAR_URL"
  log_line "Downloading server: $JAR_URL"
  run_cancellable curl "${CURL_HTTPS[@]}" "${CURL_PROGRESS[@]}" -fL --retry 3 -o "$download" "$JAR_URL" \
    || die "Download failed." 4
  [[ -s "$download" ]] || die "The downloaded file is empty." 4

  if [[ -n "$JAR_SHA1" ]]; then
    local actual want
    if actual=$(sha1_of "$download"); then
      actual=$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]')
      want=$(printf '%s' "$JAR_SHA1" | tr '[:upper:]' '[:lower:]')
      if [[ "$actual" != "$want" ]]; then
        rm -f "$download"
        die "Invalid SHA-1 checksum for the downloaded file." 5
      fi
      ok "SHA-1 checksum verified."
    else
      warn "No SHA-1 tool found (sha1sum, shasum, or openssl); skipping verification."
    fi
  fi

  if [[ "$download" != "$target" ]]; then
    mv -f -- "$download" "$target" || die "Could not replace the server JAR." 7
  fi
}

remove_old_managed_jars() {
  local keep=$1 f
  for f in "$SERVER_DIR"/server.jar "$SERVER_DIR"/fabric-server-*.jar \
    "$SERVER_DIR"/forge-*-installer.jar "$SERVER_DIR"/neoforge-*-installer.jar; do
    [[ -e "$f" ]] || continue
    [[ "$f" == "$keep" ]] && continue
    rm -f -- "$f" || warn "Could not remove old server file: $f"
  done
}

run_update() {
  prepare_runtime
  detect_update_memory
  resolve_jar
  assess_java
  print_summary
  update_server
}

update_server() {
  cd "$SERVER_DIR" || die "Could not enter '$SERVER_DIR'." 7
  if ! start_logging 1; then
    warn "Could not append to log file in $SERVER_DIR."
  fi
  log_line "Updating server in: $SERVER_DIR"
  log_line "Update target: $VERSION ($LOADER), jar=$JAR_NAME, memory=${RAM_GB}GB"

  if [[ "$JAVA_MODE" == "local" && -n "$JDK_FEATURE" ]]; then
    download_local_jdk "$JDK_FEATURE"
  fi

  download_and_verify_jar

  if [[ "$LOADER" == "forge" || "$LOADER" == "neoforge" ]]; then
    section "Installing server ($LOADER)"
    log_line "Running $LOADER installer: $JAR_NAME"
    run_cancellable "$JAVA_BIN" -jar "$JAR_NAME" --installServer \
      || die "Server installation failed." 7
    apply_forge_memory
    wrap_forge_run_script
    [[ -f run.sh ]] && chmod +x run.sh
    log_line "$LOADER installation finished"
  else
    write_run_script
  fi

  remove_old_managed_jars "$SERVER_DIR/$JAR_NAME"
  log_line "Server updated: $SERVER_DIR"
  if (( ! QUIET )); then
    printf '\n%s✔ Server updated%s in %s%s%s\n' "$C_BOLD$C_GREEN" "$C_RESET" "$C_BOLD" "$SERVER_DIR" "$C_RESET"
    printf '  Start: %scd "%s" && ./run.sh%s\n' "$C_DIM" "$SERVER_DIR" "$C_RESET"
    printf '  World, configs, mods, and eula.txt were preserved.\n'
    if [[ -n "$LOG_FILE" ]]; then
      printf '  Log: %s%s%s\n' "$C_DIM" "$LOG_FILE" "$C_RESET"
    fi
  fi
  json_update_success
}

run_install() {
  prepare_runtime
  main
}

print_summary() {
  section "Summary"
  if (( ! QUIET )); then
    printf '  %s%-11s%s %s\n' "$C_DIM" "Name" "$C_RESET" "$NAME"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Folder" "$C_RESET" "$SERVER_DIR"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Version" "$C_RESET" "$VERSION"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Mod loader" "$C_RESET" "$LOADER"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Detail" "$C_RESET" "$LOADER_DETAIL"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Jar file" "$C_RESET" "$JAR_NAME"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Max memory" "$C_RESET" "${RAM_GB} GB"
    printf '  %s%-11s%s %s\n' "$C_DIM" "Java" "$C_RESET" "$JAVA_DETAIL"
    printf '  %s%-11s%s\n' "$C_DIM" "Source" "$C_RESET"
    printf '    %s%s%s\n' "$C_DIM" "$JAR_URL" "$C_RESET"
  fi
  log_line "Summary: name=$NAME version=$VERSION loader=$LOADER detail=$LOADER_DETAIL jar=$JAR_NAME memory=${RAM_GB}GB java=$JAVA_DETAIL source=$JAR_URL"
}

confirm() {
  if (( ASSUME_YES || NON_INTERACTIVE )); then
    return 0
  fi
  local answer
  printf 'Create this server? %s[y/N]%s ' "$C_DIM" "$C_RESET"
  IFS= read -r answer || cancel "Input interrupted."
  case "$answer" in
    y|Y|yes|Yes) return 0 ;;
    *) return 1 ;;
  esac
}

accept_eula() {
  if (( EULA_ACCEPTED == 1 )); then
    return 0
  fi
  if (( NON_INTERACTIVE )); then
    die "EULA not accepted; add --accept-eula in non-interactive mode." 2
  fi
  local answer
  printf 'Do you accept the Minecraft EULA? %s%s%s [y/N] ' "$C_DIM" "$EULA_URL" "$C_RESET"
  IFS= read -r answer || cancel "Input interrupted."
  case "$answer" in
    y|Y|yes|Yes) EULA_ACCEPTED=1; return 0 ;;
    *) return 1 ;;
  esac
}

write_run_script() {
  if ! {
    printf '#!/usr/bin/env bash\n'
    printf 'cd "$(dirname "$0")"\n'
    if [[ "$JAVA_MODE" == "local" ]]; then
      printf 'export JAVA_HOME="$PWD/.jdk"\n'
      printf 'export PATH="$JAVA_HOME/bin:$PATH"\n'
      printf 'exec "$JAVA_HOME/bin/java" -Xmx%sG -jar "%s" nogui\n' "$RAM_GB" "$JAR_NAME"
    else
      printf 'exec java -Xmx%sG -jar "%s" nogui\n' "$RAM_GB" "$JAR_NAME"
    fi
  } > run.sh; then
    die "Could not write run.sh." 7
  fi
  chmod +x run.sh || die "Could not make run.sh executable." 7
}

write_eula() {
  (( EULA_ACCEPTED == 1 )) || die "The Minecraft EULA must be accepted before creating eula.txt." 2
  printf 'eula=true\n' > eula.txt || die "Could not write eula.txt." 7
  log_line "Wrote eula.txt"
}

apply_forge_memory() {
  local args_file="user_jvm_args.txt"
  if [[ ! -f "$args_file" ]]; then
    warn "user_jvm_args.txt not found; memory settings were not applied."
    return 0
  fi
  local tmp
  tmp=$(mktemp "$TMP_DIR/jvm.XXXXXX") || die "Could not create a temporary file." 7
  awk -v ram="$RAM_GB" '
    /^[[:space:]]*-Xm[sx]/ { next }
    { print }
    END { printf "-Xmx%sG\n", ram }
  ' "$args_file" > "$tmp" || die "Could not update user_jvm_args.txt." 7
  mv "$tmp" "$args_file" || die "Could not update user_jvm_args.txt." 7
}

wrap_forge_run_script() {
  [[ "$JAVA_MODE" == "local" ]] || return 0
  [[ -f run.sh ]] || return 0
  mv run.sh run-server.sh || die "Could not prepare the Forge run script." 7
  if ! {
    printf '#!/usr/bin/env bash\n'
    printf 'cd "$(dirname "$0")"\n'
    printf 'export JAVA_HOME="$PWD/.jdk"\n'
    printf 'export PATH="$JAVA_HOME/bin:$PATH"\n'
    printf 'exec ./run-server.sh "$@"\n'
  } > run.sh; then
    die "Could not write run.sh." 7
  fi
  chmod +x run.sh run-server.sh || die "Could not make the Forge run scripts executable." 7
}

main() {
  print_banner
  ask_name
  ask_version
  ask_loader
  ask_memory
  resolve_jar
  assess_java
  print_summary
  if ! confirm; then
    log_line "Creation declined"
    cancel
  fi
  log_line "Creation confirmed"
  if ! accept_eula; then
    log_line "EULA declined"
    warn "You must accept the Minecraft EULA to continue."
    cancel
  fi
  log_line "EULA accepted"

  log_line "Creating server folder: $SERVER_DIR"
  mkdir -p "$SERVER_DIR" || die "Could not create folder '$SERVER_DIR'." 7
  cd "$SERVER_DIR" || die "Could not enter '$SERVER_DIR'." 7
  if ! start_logging; then
    warn "Could not create log file in $SERVER_DIR."
  fi
  log_line "Entered server folder: $SERVER_DIR"

  if [[ "$JAVA_MODE" == "local" ]]; then
    download_local_jdk "$JDK_FEATURE"
  fi

  download_and_verify_jar

  if [[ "$LOADER" == "forge" || "$LOADER" == "neoforge" ]]; then
    section "Installing server ($LOADER)"
    log_line "Running $LOADER installer: $JAR_NAME"
    run_cancellable "$JAVA_BIN" -jar "$JAR_NAME" --installServer \
      || die "Server installation failed." 7
    apply_forge_memory
    write_eula
    wrap_forge_run_script
    [[ -f run.sh ]] && chmod +x run.sh
    log_line "$LOADER installation finished"
  else
    write_run_script
    write_eula
  fi

  log_line "Server ready: $SERVER_DIR"
  if (( ! QUIET )); then
    printf '\n%s✔ Server ready%s in %s%s%s\n' "$C_BOLD$C_GREEN" "$C_RESET" "$C_BOLD" "$SERVER_DIR" "$C_RESET"
    printf '  Start: %scd "%s" && ./run.sh%s\n' "$C_DIM" "$SERVER_DIR" "$C_RESET"
    if [[ -n "$LOG_FILE" ]]; then
      printf '  Log: %s%s%s\n' "$C_DIM" "$LOG_FILE" "$C_RESET"
    fi
  fi
  json_install_success
}

for arg in "$@"; do
  if [[ "$arg" == "--" ]]; then
    break
  fi
  if [[ "$arg" == "--json" ]]; then
    JSON_MODE=1
    break
  fi
done

parse_args "$@"
setup_output

if (( JSON_MODE )); then
  NON_INTERACTIVE=1
fi
if [[ ! -t 0 ]]; then
  NON_INTERACTIVE=1
fi

case "$MODE" in
  list-versions|list-loaders)
    ;;
  *)
    validate_provided_args
    if [[ "$MODE" == "install" && -n "$NAME" && -n "$VERSION" && -n "$LOADER" && -n "$RAM_GB" ]] \
      && (( EULA_ACCEPTED == 1 )); then
      NON_INTERACTIVE=1
    fi
    validate_mode_requirements
    ;;
esac

case "$MODE" in
  list-versions) run_list_versions ;;
  list-loaders) run_list_loaders ;;
  resolve) run_resolve ;;
  check) run_check ;;
  update) run_update ;;
  install) run_install ;;
esac
