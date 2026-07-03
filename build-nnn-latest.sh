#!/usr/bin/env bash

set -Eeuo pipefail

REPO="jarun/nnn"
OUTDIR="${OUTDIR:-$PWD/out}"
WORKDIR="${WORKDIR:-}"
PREFER_STATIC="${PREFER_STATIC:-1}"
KEEP_WORKDIR="${KEEP_WORKDIR:-0}"
LOG_FILE="${LOG_FILE:-$PWD/build-nnn-$(date +%Y%m%d-%H%M%S).log}"

usage() {
  cat <<'USAGE'
Usage: build-nnn-latest.sh [options]

Builds the latest nnn release from source.
It tries a static build first by default, then falls back to dynamic if static fails.

Options:
  --outdir <dir>        Output directory (default: ./out)
  --workdir <dir>       Build directory (default: temporary dir)
  --log-file <file>     Log file path (default: ./build-nnn-YYYYmmdd-HHMMSS.log)
  --prefer-static       Try static build first, fallback to dynamic (default)
  --dynamic-only        Build dynamic binary only
  --keep-workdir        Do not delete build directory
  --target-arch <arch>  Cross-compile for target architecture (e.g., arm64)
  -h, --help            Show this help

Environment overrides:
  OUTDIR, WORKDIR, LOG_FILE, PREFER_STATIC, KEEP_WORKDIR

Ubuntu packages (recommended):
  Required: sudo apt install build-essential curl tar make file pkg-config libncurses-dev
  Optional for readline support: sudo apt install libreadline-dev
  Optional for static build attempts: sudo apt install libgpm-dev
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --outdir)
      OUTDIR="$2"
      shift 2
      ;;
    --workdir)
      WORKDIR="$2"
      shift 2
      ;;
    --log-file)
      LOG_FILE="$2"
      shift 2
      ;;
    --prefer-static)
      PREFER_STATIC=1
      shift
      ;;
    --dynamic-only)
      PREFER_STATIC=0
      shift
      ;;
    --keep-workdir)
      KEEP_WORKDIR=1
      shift
      ;;
    --target-arch)
      TARGET_ARCH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

to_abs_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s/%s\n' "$PWD" "$1" ;;
  esac
}

OUTDIR="$(to_abs_path "$OUTDIR")"
LOG_FILE="$(to_abs_path "$LOG_FILE")"
if [[ -n "$WORKDIR" ]]; then
  WORKDIR="$(to_abs_path "$WORKDIR")"
fi

mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE") 2>&1

ts() { date +"%Y-%m-%dT%H:%M:%S%z"; }
log() { printf '[%s] %s\n' "$(ts)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

on_error() {
  local exit_code="$1"
  local line_no="$2"
  log "ERROR: command failed at line ${line_no} with exit code ${exit_code}: ${BASH_COMMAND}"
}
trap 'on_error $? $LINENO' ERR

run() {
  log "RUN: $*"
  "$@"
}

cleanup() {
  if [[ -n "${WORKDIR_CREATED:-}" && "$KEEP_WORKDIR" != "1" ]]; then
    rm -rf "$WORKDIR_CREATED"
    log "Cleaned build directory: $WORKDIR_CREATED"
  elif [[ -n "${WORKDIR_CREATED:-}" ]]; then
    log "Kept build directory: $WORKDIR_CREATED"
  fi
}
trap cleanup EXIT

require_cmd() {
  local cmd="$1"
  command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
}

require_cmd curl
require_cmd tar
require_cmd make
require_cmd sha256sum
require_cmd uname
require_cmd file

TARGET_ARCH="${TARGET_ARCH:-}"
if [[ "$TARGET_ARCH" == "arm64" || "$TARGET_ARCH" == "aarch64" ]]; then
  CC_BIN="aarch64-linux-gnu-gcc"
  STRIP_BIN="aarch64-linux-gnu-strip"
  ARCH="aarch64"
  if command -v aarch64-linux-gnu-pkg-config >/dev/null 2>&1; then
    PKG_CONFIG="aarch64-linux-gnu-pkg-config"
  else
    PKG_CONFIG="pkg-config"
    export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
    export PKG_CONFIG_SYSROOT_DIR=/
  fi
else
  if command -v cc >/dev/null 2>&1; then
    CC_BIN="cc"
  elif command -v gcc >/dev/null 2>&1; then
    CC_BIN="gcc"
  else
    die "No C compiler found (need cc or gcc)"
  fi
  STRIP_BIN="strip"
  ARCH="$(uname -m)"
  PKG_CONFIG="pkg-config"
fi

mkdir -p "$OUTDIR"
log "Target architecture: $ARCH"
log "Compiler: $CC_BIN"
log "Log file: $LOG_FILE"

if ! command -v "$PKG_CONFIG" >/dev/null 2>&1; then
  log "WARN: $PKG_CONFIG not found; make will fall back to default ncurses flags."
fi

READLINE_OK=1
if ! printf '#include <readline/history.h>\nint main(void){return 0;}\n' | "$CC_BIN" -x c - -o /dev/null >/dev/null 2>&1; then
  READLINE_OK=0
  log "WARN: readline development headers not detected; building with O_NORL=1."
fi

if ! printf '#include <ncurses.h>\nint main(void){initscr(); endwin(); return 0;}\n' | "$CC_BIN" -x c - -lncurses -o /dev/null >/dev/null 2>&1; then
  die "ncurses development files not detected. On Ubuntu install: libncurses-dev"
fi

MAKE_CURSES_ARGS=()
if printf '#include <wchar.h>\n#include <ncursesw/curses.h>\nint main(void){wint_t c=0; return wget_wch(stdscr, &c);}\n' | "$CC_BIN" -x c - -lncursesw -o /dev/null >/dev/null 2>&1; then
  MAKE_CURSES_ARGS+=("LDLIBS_CURSES=-lncursesw")
fi

if [[ -n "$WORKDIR" ]]; then
  mkdir -p "$WORKDIR"
  WORKDIR_CREATED="$WORKDIR"
else
  WORKDIR_CREATED="$(mktemp -d -t nnn-build-XXXXXXXX)"
fi

API_URL="https://api.github.com/repos/${REPO}/releases/latest"
log "Fetching latest release from: $API_URL"
RELEASE_JSON="$(curl -fsSL "$API_URL")" || die "Failed to fetch latest release metadata"
TAG="$(printf '%s\n' "$RELEASE_JSON" | sed -nE 's/.*"tag_name":[[:space:]]*"([^"]+)".*/\1/p' | head -n 1)"
[[ -n "$TAG" ]] || die "Could not parse latest tag from release metadata"
log "Latest tag: $TAG"

SRC_TARBALL_URL="https://github.com/${REPO}/archive/refs/tags/${TAG}.tar.gz"
SRC_TARBALL="${WORKDIR_CREATED}/nnn-${TAG}.tar.gz"
run curl -fL --retry 3 --retry-delay 2 -o "$SRC_TARBALL" "$SRC_TARBALL_URL"
run tar -xzf "$SRC_TARBALL" -C "$WORKDIR_CREATED"

SRC_DIR="$(find "$WORKDIR_CREATED" -mindepth 1 -maxdepth 1 -type d -name 'nnn-*' | head -n 1)"
[[ -n "$SRC_DIR" ]] || die "Failed to locate extracted source directory"
log "Source directory: $SRC_DIR"

cd "$SRC_DIR"

BUILD_KIND="dynamic"
MAKE_DYNAMIC_ARGS=()
if [[ "$READLINE_OK" == "0" ]]; then
  MAKE_DYNAMIC_ARGS+=("O_NORL=1")
fi
if [[ "$PREFER_STATIC" == "1" ]]; then
  log "Attempting static build first (make O_STATIC=1 strip)"
  STATIC_SUPPORTED=1
  STATIC_BUILT=0
  if ! printf 'int main(void){return 0;}\n' | "$CC_BIN" -x c - -static -lgpm -o /dev/null >/dev/null 2>&1; then
    STATIC_SUPPORTED=0
    log "WARN: static linking prerequisites not met (typically libgpm static/dev). Skipping static attempt."
  fi

  if [[ "$STATIC_SUPPORTED" == "1" ]]; then
    STATIC_CURSES_CANDIDATES=()
    if [[ "${#MAKE_CURSES_ARGS[@]}" -gt 0 ]]; then
      STATIC_CURSES_CANDIDATES+=("${MAKE_CURSES_ARGS[0]#LDLIBS_CURSES=}")
    else
      STATIC_CURSES_CANDIDATES+=("-lncurses")
    fi
    STATIC_CURSES_CANDIDATES+=(
      "-lncursesw -ltinfow"
      "-lncursesw -ltinfo"
      "-lncurses -ltinfow"
      "-lncurses -ltinfo"
    )

    for static_curses in "${STATIC_CURSES_CANDIDATES[@]}"; do
      log "Trying static link flags: $static_curses"
      if run make clean && run make CC="$CC_BIN" PKG_CONFIG="$PKG_CONFIG" STRIP="$STRIP_BIN" "LDLIBS_CURSES=$static_curses" O_STATIC=1 strip; then
        if file ./nnn | grep -qi 'statically linked'; then
          BUILD_KIND="static"
          STATIC_BUILT=1
          log "Static build succeeded with: $static_curses"
          break
        fi
        log "Static build command succeeded but binary is not statically linked; continuing attempts"
      else
        log "Static build attempt failed with: $static_curses"
      fi
    done
  fi

  if [[ "$STATIC_BUILT" != "1" ]]; then
    log "Static build failed; falling back to dynamic build"
    run make clean
    run make CC="$CC_BIN" PKG_CONFIG="$PKG_CONFIG" STRIP="$STRIP_BIN" "${MAKE_CURSES_ARGS[@]}" "${MAKE_DYNAMIC_ARGS[@]}" strip
    BUILD_KIND="dynamic"
  fi
else
  log "Building dynamic binary only"
  run make clean
  run make CC="$CC_BIN" PKG_CONFIG="$PKG_CONFIG" STRIP="$STRIP_BIN" "${MAKE_CURSES_ARGS[@]}" "${MAKE_DYNAMIC_ARGS[@]}" strip
  BUILD_KIND="dynamic"
fi

[[ -x ./nnn ]] || die "Build did not produce an executable nnn binary"

VERSION="${TAG#v}"
OUT_BIN="${OUTDIR}/nnn-${VERSION}-${ARCH}-${BUILD_KIND}"
run cp ./nnn "$OUT_BIN"
run chmod 0755 "$OUT_BIN"

SHA_FILE="${OUT_BIN}.sha256"
log "RUN: sha256sum $OUT_BIN > $SHA_FILE"
sha256sum "$OUT_BIN" > "$SHA_FILE"

log "Build complete"
log "Binary: $OUT_BIN"
log "SHA256: $SHA_FILE"
if [[ "$BUILD_KIND" != "static" ]]; then
  log "Note: static build was unavailable in this environment; produced dynamic binary."
fi
