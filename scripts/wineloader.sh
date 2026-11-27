#!/usr/bin/env bash
# wineloader.sh — yabridge WINELOADER shim for Bottles-managed prefixes.
#
# yabridge honours a `WINELOADER` environment variable as the wine binary it
# uses to spawn yabridge-host.exe.  Setting it to this script lets a Bottles
# *runner* (kron4ek / soda / sys-*-*) back the prefix instead of a system
# wine — which NixOS does not otherwise provide for these binaries.
#
# Nix wiring: pkgs.writeShellApplication { name = "wineloader.sh"; text =
# builtins.readFile ./scripts/wineloader.sh; runtimeInputs = [ yq ];
# runtimeEnv = { WINERUNTIME_LD_LIBRARY_PATH = ...; }; }  see ../home-module.nix.  writeShellApplication supplies PATH for `yq`,
# coreutils, and bash, and re-execs this script with its own arguments.
#
# WINERUNTIME_LD_LIBRARY_PATH: kron4ek/soda runners expect *host* GUI libs
# (libfreetype, libX11 & co.) on the loader path — without them wine
# prints "Wine cannot find the FreeType font library" and
# nodrv_CreateWindow, and any installer/GUI process dies before it can
# draw a window.  Nix injects the store paths of those libraries here.
#
# NOTE FOR EDITORS: keep Nix interpolation OUT of this file.  Because it is
# read with builtins.readFile, the shell text below is exactly what runs —
# no `''${...}` escaping rules apply here.  (That escaping trap is what
# produced the silent WINEDEBUG corruption in the first place.)

set -euo pipefail

YQ=$(command -v yq)
if [ -z "$YQ" ]; then
  echo "Error: yq is not installed." >&2
  exit 1
fi

# kron4ek runners ship a 32-bit `wine` dispatcher that needs
# /lib/ld-linux.so.2, which NixOS lacks; use wine64 only.
SYSTEM_WINE=$(command -v wine64 || true)

call_system_wine() {
  if [ -n "$SYSTEM_WINE" ]; then
    exec "$SYSTEM_WINE" "$@"
  else
    echo "Error: system wine64 is not installed." >&2
    exit 1
  fi
}

# Executes a wine64 binary from a Bottles runner, ensuring LD_LIBRARY_PATH so
# it can find its own .so files.
exec_runner_wine64() {
  local wine64_bin="$1"
  shift
  local runner_root
  # Walk up from wine64's parent dir until we find the runner root (the
  # directory that contains bin/wineserver).
  runner_root="$(cd "$(dirname "$(dirname "$wine64_bin")")" && pwd)"
  while [[ ! -f "$runner_root/bin/wineserver" && "$runner_root" != "/" ]]; do
    runner_root="$(dirname "$runner_root")"
  done

  export LD_LIBRARY_PATH="\
$runner_root/lib/wine/x86_64-unix:\
$runner_root/lib64:\
$runner_root/lib:\
${WINERUNTIME_LD_LIBRARY_PATH:-}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

  # Wine debug logging — +seh catches structured exceptions (crashes),
  # +timestamp correlates with DAW timeouts.  Overridable from the caller.
  export WINEDEBUG="${WINEDEBUG:-+seh,+timestamp}"

  exec "$wine64_bin" "$@"
}

resolve_custom_bottles_root() {
  yq -r '.custom_bottles_path // ""' "$1" 2>/dev/null || echo ""
}

bottle_path_exists() {
  [[ -n "$1" && -d "$1/$2" ]]
}

# Looks for wine64 across common runner layouts. Prints the path if found;
# returns 1 otherwise. <runners-dir> <runner-name>
find_wine64() {
  local runners_dir="$1" runner="$2" candidate
  for candidate in \
    "$runners_dir/$runner/files/bin/wine64" \
    "$runners_dir/$runner/dist/bin/wine64" \
    "$runners_dir/$runner/bin/wine64" \
    "$runners_dir/$runner/lib/wine/x86_64-unix/wine64"; do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

# WINEPREFIX normalization: session variables don't reach every context
# (systemd services, manual runs from shells that never sourced them, and
# GUI launchers predating environment.d).  If the variable is missing or
# points somewhere without a bottle.yml, fall back to this config's VST
# bottle — the same fallback recording-doctor and install-to-bottles.sh
# use.  A corrupted (newline-containing) pasted value is discarded too.
WINEPREFIX_DEFAULT="$HOME/.local/share/bottles/bottles/VST-Plugins-Default"
if [[ "${WINEPREFIX:-}" == *$'\n'* ]]; then
  echo "wineloader: WINEPREFIX contains a newline; ignoring it" >&2
  WINEPREFIX=""
fi
if [ ! -e "${WINEPREFIX:-/nonexistent}/bottle.yml" ] && [ -e "$WINEPREFIX_DEFAULT/bottle.yml" ]; then
  WINEPREFIX="$WINEPREFIX_DEFAULT"
  echo "wineloader: using default bottle prefix $WINEPREFIX" >&2
fi
export WINEPREFIX

if [[ -e "${WINEPREFIX:-}/bottle.yml" ]]; then
  RUNNER=$(yq -r ".Runner" "${WINEPREFIX}/bottle.yml")
  BOTTLE_PATH=$(yq -r ".Path" "${WINEPREFIX}/bottle.yml")
  BOTTLE_PATH=$(basename "$BOTTLE_PATH")

  if [[ -e "$HOME/.var/app/com.usebottles.bottles/data/bottles/data.yml" ]]; then
    IS_FLATPAK=true
    CUSTOM_BOTTLES_PATH=$(resolve_custom_bottles_root \
      "$HOME/.var/app/com.usebottles.bottles/data/bottles/data.yml")
  elif [[ -e "$HOME/.local/share/bottles/data.yml" ]]; then
    IS_FLATPAK=false
    CUSTOM_BOTTLES_PATH=$(resolve_custom_bottles_root \
      "$HOME/.local/share/bottles/data.yml")
  else
    CUSTOM_BOTTLES_PATH=""
    IS_FLATPAK=false
  fi

  if [[ "$IS_FLATPAK" == true ]] && bottle_path_exists "$CUSTOM_BOTTLES_PATH" "$BOTTLE_PATH"; then
    BOTTLES_ROOT="$HOME/.var/app/com.usebottles.bottles/data/bottles/"
  elif [[ "$IS_FLATPAK" == false ]] && bottle_path_exists "$CUSTOM_BOTTLES_PATH" "$BOTTLE_PATH"; then
    BOTTLES_ROOT="$HOME/.local/share/bottles"
  elif bottle_path_exists "$HOME/.var/app/com.usebottles.bottles/data/bottles/bottles" "$BOTTLE_PATH"; then
    BOTTLES_ROOT="$HOME/.var/app/com.usebottles.bottles/data/bottles/"
  elif bottle_path_exists "$HOME/.local/share/bottles/bottles" "$BOTTLE_PATH"; then
    BOTTLES_ROOT="$HOME/.local/share/bottles"
  else
    echo "Error: BOTTLES_ROOT not found." >&2
    exit 1
  fi

  if [[ -z "$RUNNER" || "$RUNNER" == sys-* ]]; then
    call_system_wine "$@"
  else
    WINE64_BIN=$(find_wine64 "$BOTTLES_ROOT/runners" "$RUNNER") || {
      echo "Error: wine64 not found for runner '$RUNNER' in $BOTTLES_ROOT/runners/" >&2
      exit 1
    }
    exec_runner_wine64 "$WINE64_BIN" "$@"
  fi
else
  call_system_wine "$@"
fi
