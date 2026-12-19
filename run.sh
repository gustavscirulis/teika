#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

# Deterministic release commands bypass the interactive pickers and remembered
# destination files. In particular, --dry-run must not write picker state.
case "${1:-}" in
  release|changes) exec python3 -B scripts/release.py "$@" ;;
esac

DERIVED_DATA="$PWD/DerivedData"
STATE_FILE="$PWD/.run-last-destination"
TARGET_STATE_FILE="$PWD/.run-last-target"

if [[ -t 1 ]]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
  GREEN=$'\033[32m'; CYAN=$'\033[36m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; BLUE=$'\033[34m'
else
  BOLD=""; DIM=""; RESET=""; GREEN=""; CYAN=""; YELLOW=""; RED=""; BLUE=""
fi

step() { printf "\n${BOLD}${BLUE}➜${RESET} ${BOLD}%s${RESET}\n" "$1"; }
ok()   { printf "${GREEN}✓${RESET} %s\n" "$1"; }
die()  { printf "${RED}✗ %s${RESET}${RESET}\n" "$1" >&2; exit 1; }

banner() {
  printf "\n${BOLD}${CYAN}┌───────────────────────────────┐${RESET}\n"
  printf "${BOLD}${CYAN}│${RESET}  ${BOLD}🦜 Teika${RESET} ${DIM}· %-20s${RESET}${BOLD}${CYAN}│${RESET}\n" "$1"
  printf "${BOLD}${CYAN}└───────────────────────────────┘${RESET}\n"
}

badge_for() { # $1 = platform, $2 = sim|device
  local glyph
  [[ "$1" == "watchOS" ]] && glyph="⌚" || glyph="📱"
  if [[ "$2" == "device" ]]; then
    printf "%s%s device%s" "$YELLOW" "$glyph" "$RESET"
  else
    printf "%s%s sim   %s" "$CYAN" "$glyph" "$RESET"
  fi
}

usage() {
  cat <<EOF

${BOLD}Usage${RESET}
  ./run.sh                      Pick what to run, then how
  ./run.sh app [destination]    Build and run the iOS app
  ./run.sh site [mode]          Run the website in site/
  ./run.sh appstore [mode]      Archive or upload to App Store Connect
  ./run.sh archive              Shorthand for: appstore archive
  ./run.sh upload               Shorthand for: appstore upload
  ./run.sh changes              Show pending changes and release assignments
  ./run.sh release publish --version 1.2.3
                               Upload, submit for review, and publish the website
  ./run.sh release --help       Release preparation, publishing and recovery
  ./run.sh <destination>        Shorthand for: app <destination>
  ./run.sh --help               This text

${BOLD}App destinations${RESET}
  With no argument an arrow-key picker lists every simulator and device.
  Pass a name or id to skip it, e.g. ./run.sh "iPhone 17 Pro".

${BOLD}Site modes${RESET}
  dev        Next dev server with hot reload (default)
  build      Static export into site/out
  preview    Static export, then serve it exactly as it will ship

${BOLD}App Store modes${RESET}
  archive    Create a signed .xcarchive and open it in Xcode (default)
  upload     Create a signed archive and upload it to App Store Connect

${BOLD}Environment${RESET}
  SITE_PORT            dev server port (default 3000)
  SITE_PREVIEW_PORT    preview server port (default 4321)
  TEIKA_DEVELOPMENT_TEAM
                       Override the detected device team. Required for App Store signing.

The last target and the last iOS destination are remembered and preselected.

EOF
}

# ── Arrow-key menu ───────────────────────────────────────────────────────────
# Three parallel arrays rather than one pre-rendered string per row, so the
# highlight can colour the name while leaving the badge its own colour — and so
# this stays inside what the bash 3.2 that ships with macOS understands.
MENU_BADGES=(); MENU_NAMES=(); MENU_TAGS=(); MENU_PICK=""

menu_reset() { MENU_BADGES=(); MENU_NAMES=(); MENU_TAGS=(); MENU_PICK=""; }
menu_add()   { MENU_BADGES+=("$1"); MENU_NAMES+=("$2"); MENU_TAGS+=("${3:-}"); }

draw_menu() {
  local cur="$1" i
  local visible=$((rows - 4))
  ((visible > 0)) || visible=1
  ((visible <= count)) || visible=$count
  ((cur >= top)) || top=$cur
  ((cur < top + visible)) || top=$((cur - visible + 1))
  ((top + visible <= count)) || top=$((count - visible))
  # Each option must occupy exactly one terminal row, including long names
  # and wide emoji. Disable autowrap only while painting the menu.
  if ((painted)); then printf '\033[%dA\r\033[J' "$painted"; fi
  printf '\033[?7l'
  for ((i=top; i<top+visible; i++)); do
    printf '\r\033[K'
    if [[ "$i" == "$cur" ]]; then
      printf "  ${GREEN}${BOLD}▸${RESET} %s  ${GREEN}${BOLD}%s${RESET}%s\r\n" \
        "${MENU_BADGES[$i]}" "${MENU_NAMES[$i]}" "${MENU_TAGS[$i]}"
    else
      printf "    %s  %s%s\r\n" "${MENU_BADGES[$i]}" "${MENU_NAMES[$i]}" "${MENU_TAGS[$i]}"
    fi
  done
  printf '\033[?7h'
  painted=$visible
}

menu_select() {
  local cur="${1:-0}" count="${#MENU_NAMES[@]}" key rest
  local top=0 painted=0 refresh="${2:-}"
  local rows cols
  read -r rows cols < <(stty size 2>/dev/null) || rows=24
  MENU_TTY="$(stty -g)"
  trap 'stty "$MENU_TTY"; printf "\033[?7h\033[?25h"' EXIT
  stty -echo -icanon min 1 time 0
  printf "${DIM}↑/↓ move · Enter select${refresh:+ · r refresh} · q quit${RESET}\n\n"
  printf '\033[?25l'
  draw_menu "$cur"
  while true; do
    IFS= read -rn1 key
    if [[ "$key" == $'\033' ]]; then
      IFS= read -rn2 -t 1 rest || true
      key+="$rest"
    fi
    case "$key" in
      $'\033[A' | k)
        if ((cur > 0)); then cur=$((cur - 1)); else cur=$((count - 1)); fi
        ;;
      $'\033[B' | j)
        if ((cur < count - 1)); then cur=$((cur + 1)); else cur=0; fi
        ;;
      "" | $'\n' | $'\r') break ;;
      r) if [[ -n "$refresh" ]]; then cur=refresh; break; fi ;;
      q) printf '\033[?25h'; die "Cancelled." ;;
    esac
    draw_menu "$cur"
  done
  if [[ "$cur" == refresh ]]; then printf '\033[%dA\r\033[J' "$painted"; fi
  printf '\033[?25h'
  stty "$MENU_TTY"
  trap - EXIT
  MENU_PICK="$cur"
}

# ── Website ──────────────────────────────────────────────────────────────────
run_site() {
  local mode="$1"
  local dir="$PWD/site"

  [[ -d "$dir" ]] || die "No site/ directory here. Expected $dir"
  command -v npm >/dev/null 2>&1 || die "npm not found. Install Node.js to run the site."

  if [[ ! -d "$dir/node_modules" ]]; then
    step "Installing dependencies"
    (cd "$dir" && npm install)
    ok "Dependencies installed"
  fi

  case "$mode" in
    dev)
      local port="${SITE_PORT:-3000}"
      step "Starting dev server on port $port"
      printf "${DIM}Hot reload is on. Ctrl-C to stop.${RESET}\n"
      # Give Next a moment to bind before the browser races it.
      ( sleep 2.5; open "http://localhost:$port" >/dev/null 2>&1 || true ) &
      cd "$dir"
      exec npm run dev -- --port "$port"
      ;;

    build)
      step "Building static export"
      (cd "$dir" && npm run build)
      # GitHub Pages refuses to serve _next/ without this.
      touch "$dir/out/.nojekyll"
      ok "Static site in site/out ($(du -sh "$dir/out" | cut -f1))"
      printf "\n${DIM}Deploy notes are in site/README.md${RESET}\n\n"
      ;;

    preview)
      local port="${SITE_PREVIEW_PORT:-4321}"
      step "Building static export"
      (cd "$dir" && npm run build)
      touch "$dir/out/.nojekyll"
      ok "Build succeeded"

      step "Serving site/out on port $port"
      printf "${DIM}The real static export, not the dev server. Ctrl-C to stop.${RESET}\n"
      ( sleep 1.5; open "http://localhost:$port" >/dev/null 2>&1 || true ) &
      cd "$dir/out"
      # python3 ships with macOS and redirects /privacy to /privacy/, which is
      # what `trailingSlash: true` emits. npx serve is the fallback.
      if command -v python3 >/dev/null 2>&1; then
        exec python3 -m http.server "$port" --bind 127.0.0.1
      else
        exec npx --yes serve . -l "$port"
      fi
      ;;

    *)
      die "Unknown site mode '$mode'. Expected dev, build or preview."
      ;;
  esac
}

pick_site_mode() {
  menu_reset
  menu_add "${CYAN}dev    ${RESET}" "Dev server"       " ${DIM}· hot reload, opens a browser${RESET}"
  menu_add "${CYAN}build  ${RESET}" "Static export"    " ${DIM}· writes site/out${RESET}"
  menu_add "${CYAN}preview${RESET}" "Serve the export" " ${DIM}· exactly as it will ship${RESET}"
  echo
  menu_select 0
  case "$MENU_PICK" in
    0) SITE_MODE="dev" ;;
    1) SITE_MODE="build" ;;
    2) SITE_MODE="preview" ;;
  esac
}

# ── iOS app ──────────────────────────────────────────────────────────────────
# Keep project generation in one place: XcodeGen output is ignored and both the
# run and App Store workflows must always use project.yml as their source of truth.
generate_project() {
  step "Generating Teika.xcodeproj from project.yml"
  # XcodeGen locates its SettingPresets relative to the binary it was *invoked* as, so
  # running it through a symlink (e.g. /opt/homebrew/bin -> ~/.local) silently drops
  # every preset: no DEBUG flag, no release optimisation, no ONLY_ACTIVE_ARCH. Resolve
  # the symlink chain first so the generated project is the same everywhere.
  local XCODEGEN target
  XCODEGEN="$(command -v xcodegen)" || die "xcodegen not found."
  while [[ -L "$XCODEGEN" ]]; do
    target="$(readlink "$XCODEGEN")"
    [[ "$target" = /* ]] || target="$(dirname "$XCODEGEN")/$target"
    XCODEGEN="$target"
  done
  "$XCODEGEN" generate >/dev/null
  grep -q SWIFT_ACTIVE_COMPILATION_CONDITIONS Teika.xcodeproj/project.pbxproj \
    || die "XcodeGen produced a project without its setting presets (DEBUG would be undefined)."
  ok "Project generated"
}

# Xcode reads even non-buildable file references while opening the project.
# A read of an iCloud placeholder can block indefinitely before Xcode logs.
ensure_local_inputs() {
  [[ "$OSTYPE" == darwin* ]] || return 0
  local path pending remaining
  local -a inputs
  inputs=()
  for path in project.yml Teika.xcodeproj teika Shared TeikaWatch TeikaWidget TeikaWatchWidget \
              TeikaTests TeikaWatchTests TeikaUITests scripts; do
    if [[ -e "$path" ]]; then inputs+=("$path"); fi
  done
  [[ ${#inputs[@]} -gt 0 ]] || return 0
  pending="$(find "${inputs[@]}" -type f -flags +dataless -print)"
  [[ -n "$pending" ]] || return 0
  step "Downloading offloaded project files from iCloud"
  printf 'Waiting for %s and other project files.\n' "${pending%%$'\n'*}"
  # Only request the build inputs, never the entire repo or DerivedData.
  python3 -B -c '
import subprocess, sys
try:
    subprocess.run(["brctl", "download", *sys.argv[1].splitlines()], timeout=5, check=False)
except (OSError, subprocess.TimeoutExpired):
    pass
' "$pending"
  for ((remaining=30; remaining>0; remaining--)); do
    pending="$(find "${inputs[@]}" -type f -flags +dataless -print)"
    if [[ -z "$pending" ]]; then
      ok "Project files downloaded"
      return 0
    fi
    if ((remaining % 10 == 0)); then
      printf 'Still waiting for %s (%ds left)\n' "${pending%%$'\n'*}" "$remaining"
    fi
    sleep 1
  done
  die "iCloud still has offloaded files, including ${pending%%$'\n'*}. In Finder, choose Keep Downloaded for the affected source folders in $PWD, then retry."
}

run_app() {
  local query="${1:-}"

  ensure_local_inputs
  generate_project

  local -a NAMES IDS TYPES PLATFORMS SCHEMES BUNDLES PRODUCT_DIRS
  local pick=""
  while true; do
    select_destination "$query" "$pick"
    [[ "$pick" == refresh ]] || break
  done
  build_and_launch "$pick"
}

select_destination() {
  local query="$1"
  local scan=""
  if [[ "$2" == refresh ]]; then
    step "Scanning again, including Wi-Fi devices"
    scan=--refresh
  else
    step "Discovering destinations"
  fi
  NAMES=(); IDS=(); TYPES=(); PLATFORMS=(); SCHEMES=(); BUNDLES=(); PRODUCT_DIRS=()
  local destinations platform type id os name scheme bundle sdk
  destinations="$(python3 -B scripts/destinations.py $scan)" || die "Destination discovery failed."
  while IFS=$'\t' read -r platform type id os name; do
    case "$platform" in
      iOS) scheme=Teika; bundle=com.gustavscirulis.teika ;;
      watchOS) scheme=TeikaWatch; bundle=com.gustavscirulis.teika.watchkitapp ;;
      *) continue ;;
    esac
    case "$platform:$type" in
      iOS:sim) sdk=iphonesimulator ;;
      iOS:device) sdk=iphoneos ;;
      watchOS:sim) sdk=watchsimulator ;;
      watchOS:device) sdk=watchos ;;
      *) continue ;;
    esac
    NAMES+=("$name ${DIM}($os)${RESET}")
    IDS+=("$id")
    TYPES+=("$type")
    PLATFORMS+=("$platform")
    SCHEMES+=("$scheme")
    BUNDLES+=("$bundle")
    PRODUCT_DIRS+=("Debug-$sdk")
  done <<<"$destinations"

  [[ ${#IDS[@]} -gt 0 ]] || die "No simulators or devices found."
  ok "Found ${#IDS[@]} destination(s)"

  local last_id="" default_idx="" i
  [[ -f "$STATE_FILE" ]] && last_id="$(cat "$STATE_FILE")"
  for i in "${!IDS[@]}"; do
    [[ "${IDS[$i]}" == "$last_id" ]] && default_idx="$i"
  done

  pick=""
  if [[ -n "$query" ]]; then
    for i in "${!IDS[@]}"; do
      if [[ "${IDS[$i]}" == "$query" ]] || [[ "${NAMES[$i]}" == *"$query"* ]]; then
        pick="$i"; break
      fi
    done
    [[ -n "$pick" ]] || die "No destination matched '$query'."
  elif [[ -t 0 ]]; then
    menu_reset
    for i in "${!IDS[@]}"; do
      local badge tag=""
      badge="$(badge_for "${PLATFORMS[$i]}" "${TYPES[$i]}")"
      [[ "$i" == "$default_idx" ]] && tag=" ${DIM}· last used${RESET}"
      menu_add "$badge" "${NAMES[$i]}" "$tag"
    done
    echo
    if [[ " ${TYPES[*]} " != *" device "* ]]; then
      printf '%s\n' "No physical devices detected by Xcode."
    fi
    menu_select "${default_idx:-0}" refresh
    pick="$MENU_PICK"
  else
    pick="${default_idx:-0}"
  fi
}

build_and_launch() {
  local pick="$1"
  # Keep package checkouts and build products outside synced Documents folders.
  local cache_key
  cache_key="$(printf '%s' "$PWD" | cksum | cut -d' ' -f1)"
  local DERIVED_DATA="$HOME/Library/Caches/Teika/Debug-$cache_key"
  local DEST_ID="${IDS[$pick]}" DEST_TYPE="${TYPES[$pick]}"
  local destination="id=$DEST_ID"
  local SCHEME="${SCHEMES[$pick]}" BUNDLE_ID="${BUNDLES[$pick]}" PRODUCT_DIR="${PRODUCT_DIRS[$pick]}"
  printf "%s" "$DEST_ID" >"$STATE_FILE"

  local -a FORMAT
  if command -v xcbeautify >/dev/null 2>&1; then
    FORMAT=(xcbeautify)
  else
    FORMAT=(cat)
  fi

  local -a SIGNING_ARGS
  SIGNING_ARGS=()
  if [[ "$DEST_TYPE" == "device" ]]; then
    local team="${TEIKA_DEVELOPMENT_TEAM:-}"
    if [[ -z "$team" ]]; then
      team="$(python3 -B scripts/development_team.py)"
    fi
    [[ -n "$team" ]] ||
      die "Set TEIKA_DEVELOPMENT_TEAM for a physical-device build. Could not identify a single Apple Development team."
    SIGNING_ARGS=("DEVELOPMENT_TEAM=$team" -allowProvisioningUpdates)
    # Wi-Fi devices can be reachable by CoreDevice while Xcode is still
    # preparing its debugging connection. Only installation needs the phone.
    if [[ "$SCHEME" == Teika ]]; then destination="generic/platform=iOS"; fi
  fi

  local project="$PWD/Teika.xcodeproj"
  mkdir -p "$DERIVED_DATA"
  # A synced Documents folder can offload sources again during compilation.
  # Mirror just the generated project and its source trees into a private
  # per-checkout cache. Never use a previous snapshot if the copy fails.
  if [[ "$PWD" == "$HOME/Documents/"* || "$PWD" == "$HOME/Desktop/"* ]]; then
    step "Copying current build inputs to the local cache"
    ensure_local_inputs
    local snapshot="$DERIVED_DATA/DebugSources"
    mkdir -p "$snapshot"
    rsync -rltc --delete Teika.xcodeproj teika Shared TeikaWatch TeikaWidget TeikaWatchWidget \
      TeikaTests TeikaWatchTests TeikaUITests "$snapshot/"
    project="$snapshot/Teika.xcodeproj"
  fi
  step "Building $SCHEME for ${NAMES[$pick]}"
  local log="$DERIVED_DATA/$SCHEME-build.log"
  printf 'Full Xcode log: %s\n' "$log"
  # Bash 3.2 treats an empty array as unset under nounset (simulator builds).
  xcodebuild \
    -project "$project" \
    -scheme "$SCHEME" \
    -configuration Debug \
    -destination "$destination" \
    -derivedDataPath "$DERIVED_DATA" \
    ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"} \
    build 2>&1 \
    | tee "$log" | "${FORMAT[@]}"
  ok "Build succeeded"

  local APP
  APP="$(find "$DERIVED_DATA/Build/Products/$PRODUCT_DIR" -maxdepth 1 -name "$SCHEME.app" | head -1)"
  [[ -n "$APP" ]] || die "Could not locate built .app under $DERIVED_DATA/Build/Products/$PRODUCT_DIR"

  if [[ "$DEST_TYPE" == "sim" ]]; then
    step "Installing & launching on simulator"
    xcrun simctl boot "$DEST_ID" 2>/dev/null || true
    open -a Simulator
    xcrun simctl install "$DEST_ID" "$APP"
    xcrun simctl launch "$DEST_ID" "$BUNDLE_ID" >/dev/null
  else
    step "Installing & launching on device"
    xcrun devicectl device install app --timeout 90 --device "$DEST_ID" "$APP"
    xcrun devicectl device process launch --timeout 30 --device "$DEST_ID" "$BUNDLE_ID"
  fi

  printf "\n${GREEN}${BOLD}🚀 Launched Teika${RESET}\n\n"
}

# ── App Store Connect ────────────────────────────────────────────────────────
pick_app_store_mode() {
  menu_reset
  # Keep each option comfortably below narrow terminal widths. `draw_menu`
  # redraws one row per option, so a wrapped label leaves a stale duplicate.
  menu_add "${CYAN}archive${RESET}" "Open in Xcode"
  menu_add "${YELLOW}upload ${RESET}" "Send to App Store"
  echo
  menu_select 0
  [[ "$MENU_PICK" == "1" ]] && APP_STORE_MODE="upload" || APP_STORE_MODE="archive"
}

run_app_store() {
  local mode="$1"
  case "$mode" in
    archive|upload) ;;
    *) die "Unknown App Store mode '$mode'. Expected archive or upload." ;;
  esac

  [[ -n "${TEIKA_DEVELOPMENT_TEAM:-}" ]] ||
    die "Set TEIKA_DEVELOPMENT_TEAM to your Apple Developer Team ID for App Store signing."

  generate_project

  local release_stamp app_store_dir archive_path export_path export_options
  local version build_number archive_info
  release_stamp="$(date +%Y%m%d-%H%M%S)"
  app_store_dir="$PWD/build/AppStore"
  archive_path="$app_store_dir/Teika-$release_stamp.xcarchive"
  export_path="$app_store_dir/upload-$release_stamp"
  export_options="$app_store_dir/ExportOptions-$release_stamp.plist"
  mkdir -p "$app_store_dir"

  local -a FORMAT
  if command -v xcbeautify >/dev/null 2>&1; then
    FORMAT=(xcbeautify)
  else
    FORMAT=(cat)
  fi

  step "Creating signed App Store archive"
  xcodebuild \
    -project Teika.xcodeproj \
    -scheme Teika \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$archive_path" \
    -derivedDataPath "$DERIVED_DATA" \
    "DEVELOPMENT_TEAM=$TEIKA_DEVELOPMENT_TEAM" \
    -allowProvisioningUpdates \
    archive \
    | "${FORMAT[@]}"

  [[ -d "$archive_path" ]] || die "xcodebuild finished without creating $archive_path"
  archive_info="$archive_path/Info.plist"
  version="$(plutil -extract ApplicationProperties.CFBundleShortVersionString raw "$archive_info")"
  build_number="$(plutil -extract ApplicationProperties.CFBundleVersion raw "$archive_info")"
  ok "Archived Teika $version ($build_number)"

  if [[ "$mode" == "archive" ]]; then
    printf "\n${BOLD}Archive:${RESET} %s\n" "$archive_path"
    if [[ -t 1 ]]; then
      open -a Xcode "$archive_path"
      ok "Opened archive in Xcode"
    fi
    printf "\n"
    return
  fi

  step "Preparing App Store Connect upload"
  plutil -create xml1 "$export_options"
  plutil -insert method -string app-store-connect "$export_options"
  plutil -insert destination -string upload "$export_options"
  plutil -insert signingStyle -string automatic "$export_options"
  plutil -insert teamID -string "$TEIKA_DEVELOPMENT_TEAM" "$export_options"
  # Keep project.yml authoritative. Xcode otherwise defaults to silently choosing
  # another build number during upload, leaving the archive and App Store out of sync.
  plutil -insert manageAppVersionAndBuildNumber -bool NO "$export_options"
  plutil -insert uploadSymbols -bool YES "$export_options"

  step "Uploading Teika $version ($build_number) to App Store Connect"
  xcodebuild \
    -exportArchive \
    -archivePath "$archive_path" \
    -exportPath "$export_path" \
    -exportOptionsPlist "$export_options" \
    -allowProvisioningUpdates \
    | "${FORMAT[@]}"
  ok "Uploaded Teika $version ($build_number). App Store Connect will process it next."
  printf "\n${DIM}Archive kept at %s${RESET}\n\n" "$archive_path"
}

# ── What are we running? ─────────────────────────────────────────────────────
TARGET=""
SITE_MODE=""
DEST_QUERY=""
APP_STORE_MODE=""

case "${1:-}" in
  -h|--help|help)  usage; exit 0 ;;
  site)            TARGET="site";     SITE_MODE="${2:-}" ;;
  app)             TARGET="app";      DEST_QUERY="${2:-}" ;;
  appstore)        TARGET="appstore"; APP_STORE_MODE="${2:-}" ;;
  archive)         TARGET="appstore"; APP_STORE_MODE="archive" ;;
  upload)          TARGET="appstore"; APP_STORE_MODE="upload" ;;
  "")              ;;
  *)               TARGET="app";      DEST_QUERY="$1" ;;
esac

banner "build & run"

# The target picker comes before XcodeGen on purpose: choosing the website
# should never cost an Xcode project regeneration and a simulator enumeration.
if [[ -z "$TARGET" ]]; then
  last_target=""
  [[ -f "$TARGET_STATE_FILE" ]] && last_target="$(cat "$TARGET_STATE_FILE")"

  if [[ -t 0 ]]; then
    menu_reset
    app_tag=""; site_tag=""; app_store_tag=""
    [[ "$last_target" == "app"      ]] && app_tag=" ${DIM}· last used${RESET}"
    [[ "$last_target" == "site"     ]] && site_tag=" ${DIM}· last used${RESET}"
    [[ "$last_target" == "appstore" ]] && app_store_tag=" ${DIM}· last used${RESET}"
    menu_add "${CYAN}📱 app   ${RESET}" "iOS app" "$app_tag"
    menu_add "${CYAN}🌐 site  ${RESET}" "Website" "$site_tag"
    menu_add "${CYAN}📦 store ${RESET}" "App Store" "$app_store_tag"
    echo
    default_target_idx=0
    [[ "$last_target" == "site" ]] && default_target_idx=1
    [[ "$last_target" == "appstore" ]] && default_target_idx=2
    menu_select "$default_target_idx"
    case "$MENU_PICK" in
      1) TARGET="site" ;;
      2) TARGET="appstore" ;;
      *) TARGET="app" ;;
    esac
  else
    TARGET="${last_target:-app}"
  fi
fi

printf "%s" "$TARGET" >"$TARGET_STATE_FILE"

case "$TARGET" in
  site)
    if [[ -z "$SITE_MODE" ]]; then
      if [[ -t 0 ]]; then
        pick_site_mode
      else
        SITE_MODE="dev"
      fi
    fi
    run_site "$SITE_MODE"
    ;;
  appstore)
    if [[ -z "$APP_STORE_MODE" ]]; then
      if [[ -t 0 ]]; then
        pick_app_store_mode
      else
        APP_STORE_MODE="archive"
      fi
    fi
    run_app_store "$APP_STORE_MODE"
    ;;
  *)
    run_app "$DEST_QUERY"
    ;;
esac
