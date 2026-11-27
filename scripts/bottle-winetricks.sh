#!/usr/bin/env bash
# bottle-winetricks.sh — run winetricks against the VST bottle using the
# SAME Bottles runner that wineloader.sh/yabridge use.
#
# Why this exists: winetricks derives `wineserver`/`wineboot` from the path
# of the `wine` binary it is given.  Pointing WINE at wineloader.sh (a
# wrapper) breaks that derivation — winetricks then reports
# "wineserver not found!"  (this is the documented wrapper case in
# winetricks itself: set WINE_BIN/WINESERVER_BIN explicitly).  This script
# locates the real runner binaries and exports those variables, then execs
# winetricks.
#
# Usage: bottle-winetricks.sh <winetricks args...>
#   e.g. bottle-winetricks.sh --unattended dotnet48
#
# Nix wiring: ../packages/bottle-winetricks.nix (read verbatim via
# builtins.readFile; no Nix escaping rules apply in this file).

set -euo pipefail

BOTTLES_ROOT="${BOTTLES_ROOT:-$HOME/.local/share/bottles}"
WINEPREFIX="${WINEPREFIX:-$HOME/.local/share/bottles/bottles/VST-Plugins-Default}"

# 1. Which runner does the bottle use?
if [ ! -e "$WINEPREFIX/bottle.yml" ]; then
  echo "error: no bottle.yml under $WINEPREFIX" >&2
  exit 1
fi
RUNNER=$(sed -n "s/^[[:space:]]*Runner:[[:space:]]*//p" "$WINEPREFIX/bottle.yml" | tr -d "'\"\r" | head -1)
[ -n "$RUNNER" ] || { echo "error: empty Runner in bottle.yml" >&2; exit 1; }

# 2. Find the runner's real wine64 + wineserver (same candidate layouts as
#    wineloader.sh's find_wine64, plus wineserver in the matching bin dir).
RUNNER_DIR="$BOTTLES_ROOT/runners/$RUNNER"
[ -d "$RUNNER_DIR" ] || { echo "error: runner dir not found: $RUNNER_DIR" >&2; exit 1; }

wine_bin=""
for c in \
  "$RUNNER_DIR/bin/wine64" \
  "$RUNNER_DIR/lib/wine/x86_64-unix/wine64" \
  "$RUNNER_DIR/files/bin/wine64" \
  "$RUNNER_DIR/dist/bin/wine64"; do
  [ -x "$c" ] && { wine_bin="$c"; break; }
done
[ -n "$wine_bin" ] || { echo "error: could not locate wine64 under $RUNNER_DIR" >&2; exit 1; }

wineserver_bin=""
for c in \
  "$RUNNER_DIR/bin/wineserver" \
  "$RUNNER_DIR/lib/wine/x86_64-unix/wineserver" \
  "$RUNNER_DIR/files/bin/wineserver"; do
  [ -x "$c" ] && { wineserver_bin="$c"; break; }
done
# Fall back to whatever sits next to the wine binary we found.
if [ -z "$wineserver_bin" ] && [ -x "$(dirname "$wine_bin")/wineserver" ]; then
  wineserver_bin="$(dirname "$wine_bin")/wineserver"
fi
[ -n "$wineserver_bin" ] || echo "warning: wineserver not located; winetricks may still find it via WINE" >&2

# 3. Runner libs on the loader path (mirrors wineloader.sh exec_runner_wine64).
export LD_LIBRARY_PATH="$RUNNER_DIR/lib/wine/x86_64-unix:$RUNNER_DIR/lib64:$RUNNER_DIR/lib:${LD_LIBRARY_PATH:-}"

# 4. Hand winetricks the real binaries + the wrapper as the generic `wine`.
export WINESERVER="${wineserver_bin}"
export WINE="${wine_bin}"
export WINE_BIN="${wine_bin}"
export WINESERVER_BIN="${wineserver_bin}"
export WINEPREFIX

echo "runner:   $RUNNER"
echo "wine:     $WINE_BIN"
echo "winesrvr: $WINESERVER_BIN"
echo "prefix:   $WINEPREFIX"
echo

exec winetricks "$@"
