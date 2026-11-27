#!/usr/bin/env bash
# install-to-bottles.sh — run a Windows installer inside the VST bottle,
# then sync yabridge and smoke-test the stack.  Ties together the manual
# steps: wineloader sanity check → installer via the bottle's runner →
# yabridgectl sync → recording-doctor.
#
#   install-to-bottles.sh [-y] [--no-doctor] <installer.exe> [extra installer args...]
#
# Anything after the exe path is forwarded to the installer (e.g. InnoSetup
# /SILENT flags).  Nix wiring: ../packages/install-to-bottles.nix — read
# verbatim via builtins.readFile, so no Nix escaping rules apply here.

set -u

usage() {
  cat <<'EOF'
usage: install-to-bottles.sh [-y] [--no-doctor] <installer.exe> [installer args...]

  -y, --yes        skip the confirmation prompt
  --no-doctor      don't run recording-doctor at the end
  --no-sync        don't run yabridgectl sync at the end

Runs the installer inside the Bottles VST prefix ($WINEPREFIX, default:
~/.local/share/bottles/bottles/VST-Plugins-Default) using the same
wineloader/wine64 chain that yabridge uses for the plugins themselves.
EOF
}

assume_yes=0
do_sync=1
do_doctor=1
exe=""
installer_args=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -y|--yes) assume_yes=1 ;;
    --no-sync) do_sync=0 ;;
    --no-doctor) do_doctor=0 ;;
    -*) echo "unknown option: $1" >&2; usage; exit 1 ;;
    *)
      if [ -z "$exe" ]; then exe="$1"; else installer_args+=("$1"); fi
      ;;
  esac
  shift
done

if [ -z "$exe" ]; then
  echo "error: no installer path given" >&2
  usage
  exit 1
fi
if [ ! -f "$exe" ]; then
  echo "error: not a file: $exe" >&2
  exit 1
fi
case "$exe" in
  *.exe|*.msi) : ;;
  *) echo "warning: $exe doesn't look like a Windows installer (.exe/.msi)" >&2 ;;
esac

# --- prefix / loader sanity -------------------------------------------------
WINEPREFIX_DEFAULT="$HOME/.local/share/bottles/bottles/VST-Plugins-Default"
WINEPREFIX="${WINEPREFIX:-$WINEPREFIX_DEFAULT}"
if [[ "$WINEPREFIX" == *$'\n'* ]]; then
  echo "NOTE: WINEPREFIX contains a newline (corrupted shell export); using default" >&2
  WINEPREFIX="$WINEPREFIX_DEFAULT"
fi
if [ ! -e "$WINEPREFIX/bottle.yml" ] && [ -e "$WINEPREFIX_DEFAULT/bottle.yml" ]; then
  if [ "$WINEPREFIX" != "$WINEPREFIX_DEFAULT" ]; then
    echo "NOTE: WINEPREFIX=$WINEPREFIX has no bottle.yml; using default" >&2
  fi
  WINEPREFIX="$WINEPREFIX_DEFAULT"
fi
export WINEPREFIX

if [ ! -e "$WINEPREFIX/bottle.yml" ]; then
  echo "error: no bottle.yml under $WINEPREFIX — is the VST bottle created in Bottles?" >&2
  exit 1
fi

WINLOADER_BIN=$(command -v wineloader.sh || true)
if [ -z "$WINLOADER_BIN" ]; then
  echo "error: wineloader.sh not on PATH (nixos-recording home-module not activated?)" >&2
  exit 1
fi

WINE_VER=$("$WINLOADER_BIN" --version 2>&1 | tail -1 || true)
case "$WINE_VER" in
  wine-*) echo "wine chain OK: $WINE_VER" ;;
  *)
    echo "error: wineloader did not resolve a working wine ('$WINE_VER')" >&2
    echo "       check the runner referenced by $WINEPREFIX/bottle.yml, or run recording-doctor" >&2
    exit 1
    ;;
esac

echo
echo "bottle:    $WINEPREFIX"
echo "installer: $exe"
if [ "${#installer_args[@]}" -gt 0 ]; then
  echo "args:      ${installer_args[*]}"
fi

if [ "$assume_yes" -eq 0 ]; then
  printf 'Run this installer in the bottle now? [y/N] '
  read -r reply || reply=""
  case "$reply" in
    y|Y|yes|YES) : ;;
    *) echo "aborted."; exit 1 ;;
  esac
fi

# --- run --------------------------------------------------------------------
echo "==> launching installer (finish its GUI wizard as usual)..."
if ! "$WINLOADER_BIN" "$exe" ${installer_args[@]+"${installer_args[@]}"}; then
  # Many installers exit non-zero even on success; don't treat as fatal.
  echo "note: installer exited non-zero — if its wizard completed, that is usually harmless." >&2
fi

if [ "$do_sync" -eq 1 ]; then
  if command -v yabridgectl >/dev/null; then
    echo "==> yabridgectl sync"
    yabridgectl sync || echo "warning: yabridgectl sync exited non-zero" >&2
    echo
    echo "current yabridge-bridged plugins:"
    yabridgectl status
  else
    echo "warning: yabridgectl not on PATH — run 'yabridgectl sync' manually once Bitwig/you reinstall it" >&2
  fi
fi

if [ "$do_doctor" -eq 1 ] && command -v recording-doctor >/dev/null; then
  echo "==> recording-doctor"
  recording-doctor || echo "(doctor reported failures — see above)"
fi

echo
echo "done. Load Bitwig and rescan plugins if the new one doesn't appear."
