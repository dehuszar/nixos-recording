#!/usr/bin/env bash
# wine-install.sh — run a Windows installer in the host-wine prefix
# (~/.wine, the yabridge-patched wine from nixpkgs), then sync yabridge and
# smoke-test the stack.  Successor of install-to-bottles.sh: same flow, all
# bottle/wineloader logic removed, plus on-demand archive extraction so
# sources/ keeps only what was actually downloaded.
#
#   wine-install.sh [-y] [--no-sync] [--no-doctor] <installer.exe|.msi|.zip> [installer args...]
#
# .zip inputs are unpacked to a temp dir and the installer .exe is picked
# from inside (e.g. Toontrack_Product_Manager_WIN.zip ships one exe per
# Windows version — the "Windows 10" build wins, matching wine's default
# win10 version).  Anything after the path is forwarded to the installer
# verbatim (InnoSetup /VERYSILENT /LOG=... etc.).
#
# Like recording-doctor, this deliberately does NOT get wine / yabridgectl /
# recording-doctor injected via runtimeInputs — it must exercise the *real
# user environment* so "wine on PATH" means what it says after a switch.
#
# Nix wiring: ../packages/wine-install.nix — read verbatim via
# builtins.readFile, so no Nix escaping rules apply here (see
# YABRIDGE-EZDRUMMER-SESSION.md #12 for why).

set -u

usage() {
  cat <<'EOF'
usage: wine-install.sh [-y] [--no-doctor] <installer.exe|.msi|.zip> [installer args...]

  -y, --yes        skip the confirmation prompt
  --no-doctor      don't run recording-doctor at the end
  --no-sync        don't run yabridgectl sync at the end

Runs the installer in the default host-wine prefix (~/.wine) with the same
yabridge-patched wine that bridges the plugins at runtime.  .zip archives
are unpacked first; the inner .exe is used.  Creates the prefix via
`wineboot -i` if it does not exist yet.
EOF
}

assume_yes=0
do_sync=1
do_doctor=1
src=""
installer_args=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -y|--yes) assume_yes=1 ;;
    --no-sync) do_sync=0 ;;
    --no-doctor) do_doctor=0 ;;
    -*) echo "unknown option: $1" >&2; usage; exit 1 ;;
    *)
      if [ -z "$src" ]; then src="$1"; else installer_args+=("$1"); fi
      ;;
  esac
  shift
done

if [ -z "$src" ]; then
  echo "error: no installer path given" >&2
  usage
  exit 1
fi
if [ ! -f "$src" ]; then
  echo "error: not a file: $src" >&2
  exit 1
fi
case "$src" in
  *.exe|*.msi|*.zip|*.ZIP) : ;;
  *) echo "warning: $src doesn't look like a Windows installer (.exe/.msi) or archive (.zip)" >&2 ;;
esac

# --- wine sanity ------------------------------------------------------------
WINE_BIN=$(command -v wine || true)
if [ -z "$WINE_BIN" ]; then
  echo "error: wine not on PATH (nixos-recording home-module not activated?)" >&2
  echo "       expected pkgs.wineWow64Packages.yabridge from home.packages" >&2
  exit 1
fi
WINE_VER=$("$WINE_BIN" --version 2>&1 | tail -1 || true)
case "$WINE_VER" in
  wine-*) echo "wine OK: $WINE_VER  ($(readlink -f "$WINE_BIN"))" ;;
  *)
    echo "error: wine on PATH is not working: '$WINE_VER'" >&2
    echo "       run recording-doctor for details" >&2
    exit 1
    ;;
esac

WINEPREFIX_EFFECTIVE="${WINEPREFIX:-$HOME/.wine}"
if [[ "$WINEPREFIX_EFFECTIVE" == *$'\n'* ]]; then
  echo "NOTE: WINEPREFIX contains a newline (corrupted shell export); using ~/.wine" >&2
  unset WINEPREFIX
  WINEPREFIX_EFFECTIVE="$HOME/.wine"
fi
if [ ! -d "$WINEPREFIX_EFFECTIVE/drive_c" ]; then
  echo "==> no prefix under $WINEPREFIX_EFFECTIVE — creating it with 'wineboot -i'"
  wineboot -i || { echo "error: wineboot -i failed" >&2; exit 1; }
fi

# --- resolve the .exe (extract zips on demand) ------------------------------
exe="$src"
tmpdir=""
cleanup() { [ -n "$tmpdir" ] && rm -rf "$tmpdir"; }
trap cleanup EXIT

case "$src" in
  *.zip|*.ZIP)
    if ! command -v unzip >/dev/null; then
      echo "error: unzip not available for $src" >&2
      exit 1
    fi
    tmpdir=$(mktemp -d)
    echo "==> unpacking $(basename "$src") -> temp dir"
    unzip -q -o "$src" -d "$tmpdir" || { echo "error: unzip failed" >&2; exit 1; }
    # Prefer a Windows-10 installer build, then anything named *Installer*,
    # then the largest .exe inside (data files in these zips are tiny).
    exe=$(find "$tmpdir" -iname '*.exe' | grep -i 'windows 10' | head -1 || true)
    if [ -z "$exe" ]; then
      exe=$(find "$tmpdir" -iname '*installer*.exe' | head -1 || true)
    fi
    if [ -z "$exe" ]; then
      exe=$(find "$tmpdir" -iname '*.exe' -printf '%s %p\n' | sort -nr | head -1 | cut -d' ' -f2- || true)
    fi
    if [ -z "$exe" ]; then
      echo "error: no .exe found inside $src" >&2
      echo "contents:" >&2
      find "$tmpdir" -type f | sed 's/^/  /' >&2
      exit 1
    fi
    echo "    installer chosen: ${exe#"$tmpdir"/}"
    ;;
esac

echo
echo "prefix:    $WINEPREFIX_EFFECTIVE"
echo "installer: $exe"
if [ "${#installer_args[@]}" -gt 0 ]; then
  echo "args:      ${installer_args[*]}"
fi

if [ "$assume_yes" -eq 0 ]; then
  printf 'Run this installer now? [y/N] '
  read -r reply || reply=""
  case "$reply" in
    y|Y|yes|YES) : ;;
    *) echo "aborted."; exit 1 ;;
  esac
fi

# --- run --------------------------------------------------------------------
echo "==> launching installer (finish its GUI wizard as usual)..."
if ! wine "$exe" ${installer_args[@]+"${installer_args[@]}"}; then
  # Many installers exit non-zero even on success; don't treat as fatal.
  echo "note: installer exited non-zero — if its wizard completed, that is usually harmless." >&2
fi

# --- post: register with yabridge, smoke-test -------------------------------
if [ "$do_sync" -eq 1 ]; then
  if command -v yabridgectl >/dev/null; then
    echo "==> yabridgectl sync"
    yabridgectl sync || echo "warning: yabridgectl sync exited non-zero" >&2
    echo
    echo "current yabridge-bridged plugins:"
    yabridgectl status
  else
    echo "warning: yabridgectl not on PATH — run 'yabridgectl sync' manually" >&2
  fi
fi

if [ "$do_doctor" -eq 1 ] && command -v recording-doctor >/dev/null; then
  echo "==> recording-doctor"
  recording-doctor || echo "(doctor reported failures — see above)"
fi

echo
echo "done. Load Bitwig and rescan plugins if the new one doesn't appear."
