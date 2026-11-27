#!/usr/bin/env bash
# recording-doctor — smoke tests for the nixos-recording audio stack.
#
# Runs the checks we ended up performing by hand during the sosci/yabridge
# debugging sessions (see ../../../YABRIDGE-EZDRUMMER-SESSION.md).  Exit code
# is non-zero if anything FAILs.  With --cloud it also checks the rclone
# backup bucket reachability (slower, requires network).
#
# Nix wiring: ../packages/recording-doctor.nix — read verbatim via
# builtins.readFile, so no Nix-string escaping rules apply in this file.

set -uo pipefail
# NOTE: intentionally NO `set -e` — every check must run and report.

FAILURES=0
pass() { printf '  \033[32mPASS\033[0m  %s\n' "$*"; }
fail() { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAILURES=$((FAILURES + 1)); }
skip() { printf '  \033[33mSKIP\033[0m  %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

CLOUD=0
# WINEPREFIX handling: fall back to the standard VST bottle prefix when this
# shell hasn't loaded the home-manager session variables, and refuse an
# obviously mangled value (a pasted export once embedded a literal newline
# inside "VST-Plugins-Default", which silently defeats every path check).
WINEPREFIX_DEFAULT="$HOME/.local/share/bottles/bottles/VST-Plugins-Default"
if [[ "${WINEPREFIX:-}" == *$'\n'* ]]; then
  fail "WINEPREFIX contains a newline (corrupted paste?) — using default instead"
  WINEPREFIX="$WINEPREFIX_DEFAULT"
elif [ ! -e "${WINEPREFIX:-/nonexistent}/bottle.yml" ] && [ -e "$WINEPREFIX_DEFAULT/bottle.yml" ]; then
  printf '  \033[33mNOTE\033[0m  WINEPREFIX=%q has no bottle.yml; using default\n' "${WINEPREFIX:-}"
  WINEPREFIX="$WINEPREFIX_DEFAULT"
fi
export WINEPREFIX
for arg in "$@"; do
  case "$arg" in
    --cloud) CLOUD=1 ;;
    -h|--help)
      sed -n '3,10p' "$0"
      exit 0
      ;;
  esac
done

section "System activation (nixos-module)"
# 32-bit ELF linker for Wine WoW64 (system.activationScripts.ld-linux-32).
if [ -e /lib/ld-linux.so.2 ]; then
  pass "/lib/ld-linux.so.2 present"
else
  fail "/lib/ld-linux.so.2 missing/dangling — rerun make switch (half-activated system?)"
fi

section "Bitwig"
if command -v bitwig-studio >/dev/null; then
  pass "bitwig-studio on PATH: $(command -v bitwig-studio)"
else
  fail "bitwig-studio not on PATH (home-manager not activated?)"
fi

section "Wineloader / Bottles runners"
if command -v wineloader.sh >/dev/null; then
  pass "wineloader.sh installed"
else
  fail "wineloader.sh not on PATH (home.activation not re-run after switch?)"
fi

if [ -n "${WINELOADER:-}" ]; then
  pass "WINELOADER=$WINELOADER"
else
  fail "WINELOADER unset in this shell — log out/in, or launch Bitwig from the session"
fi

if [ -z "${WINEPREFIX:-}" ]; then
  skip "WINEPREFIX unset and no default prefix found"
elif [ ! -e "$WINEPREFIX/bottle.yml" ]; then
  fail "bottle.yml not found under WINEPREFIX=$WINEPREFIX"
else
  RUNNER=$(awk -F': *' 'tolower($1)=="runner"{print $2}' "$WINEPREFIX/bottle.yml" | tr -d "\r'\"")
  if [ -n "$RUNNER" ]; then
    pass "bottle.yml Runner: $RUNNER"
    FOUND=""
    for cand in \
      "$HOME/.local/share/bottles/runners/$RUNNER/files/bin/wine64" \
      "$HOME/.local/share/bottles/runners/$RUNNER/dist/bin/wine64" \
      "$HOME/.local/share/bottles/runners/$RUNNER/bin/wine64" \
      "$HOME/.local/share/bottles/runners/$RUNNER/lib/wine/x86_64-unix/wine64"; do
      [ -x "$cand" ] && { FOUND="$cand"; break; }
    done
    if [ -n "$FOUND" ]; then
      ver=$("$FOUND" --version 2>&1 | head -1)
      if [ -n "$ver" ]; then
        pass "runner wine64 executes: $ver"
      else
        fail "runner wine64 found but --version produced no output"
      fi
    else
      fail "runner '$RUNNER' wine64 not found in any known layout — Bottles update moved/removed it?"
    fi
  else
    fail "no Runner key in $WINEPREFIX/bottle.yml"
  fi
fi

section "Wineloader end-to-end"
if command -v wineloader.sh >/dev/null && [ -n "${WINEPREFIX:-}" ]; then
  OUT=$(wineloader.sh --version 2>&1 | tail -1)
  if printf '%s' "$OUT" | grep -q '^wine-'; then
    pass "wineloader.sh --version -> $OUT"
  else
    fail "wineloader.sh --version -> '$OUT' (expected wine-*)"
  fi
else
  skip "cannot run end-to-end wineloader check here"
fi

section "yabridge"
YB_DIR="$HOME/.local/share/yabridge"
for f in \
  libyabridge-chainloader-vst3.so libyabridge-chainloader-vst2.so \
  libyabridge-chainloader-clap.so libyabridge-vst3.so libyabridge-vst2.so \
  libyabridge-clap.so yabridge-host.exe yabridge-host.exe.so; do
  if [ -e "$YB_DIR/$f" ]; then
    pass "$f"
  else
    fail "$YB_DIR/$f missing or dangling"
  fi
done
for dir in "$HOME/.vst3/yabridge" "$HOME/.vst/yabridge" "$HOME/.clap/yabridge"; do
  [ -d "$dir" ] && skip "yabridgectl-managed dir exists: $dir"
done
if command -v yabridgectl >/dev/null; then
  pass "yabridgectl on PATH"
else
  fail "yabridgectl not on PATH"
fi

section "sosci / osci (installer-managed, mutable)"
SOSCI_SO="$HOME/.vst3/sosci.vst3/Contents/x86_64-linux/sosci.so"
if [ -f "$SOSCI_SO" ]; then
  RP=$(patchelf --print-rpath "$SOSCI_SO" 2>/dev/null || true)
  case ":$RP:" in
    *"/nix/store"*) pass "sosci.so runpath contains store paths" ;;
    *)             fail "sosci.so has no /nix/store runpath — sosci-install-fixup activation did not run?" ;;
  esac
else
  skip "sosci.so not installed (run osci-installer)"
fi
if command -v sosci >/dev/null; then
  pass "sosci on PATH"
else
  skip "sosci not on PATH (installer places it in \$HOME/.local/bin)"
fi
if command -v osci-installer >/dev/null; then
  pass "osci-installer on PATH"
else
  fail "osci-installer not on PATH"
fi

section "u-he (store-managed libs)"
UHEDIR="$HOME/.u-he"
if [ -d "$UHEDIR" ]; then
  MISS=0
  for so in "$UHEDIR"/*/*.64.so; do
    [ -e "$so" ] || continue
    RP=$(patchelf --print-rpath "$so" 2>/dev/null || true)
    case ":$RP:" in
      *"/nix/store"*) : ;;
      *) fail "$(basename "$so") has no /nix/store rpath (run uhe-install)"; MISS=1 ;;
    esac
  done
  [ "$MISS" -eq 0 ] && pass "installed u-he plugins have patched rpaths"
else
  skip "\$HOME/.u-he not present yet (run uhe-install after placing tarballs)"
fi

section "Clipboard stack (was a stale-clipboard red herring once)"
if command -v wl-copy >/dev/null && command -v wl-paste >/dev/null; then
  pass "wl-clipboard present"
else
  fail "wl-clipboard missing from PATH"
fi

if [ "$CLOUD" -eq 1 ]; then
  head "Cloud backup reachability"
  if rclone lsf "wasabi:sideffectstudios/Bitwig Studio/" --max-depth 1 --fast-list >/dev/null 2>&1; then
    pass "wasabi:sideffectstudios/Bitwig Studio reachable"
  else
    fail "cannot reach wasabi:sideffectstudios/Bitwig Studio (network/credentials?)"
  fi
fi

echo
if [ "$FAILURES" -eq 0 ]; then
  if [ "$CLOUD" -eq 1 ]; then
    echo "All checks passed (cloud check included)."
  else
    echo "All checks passed."
  fi
else
  echo "$FAILURES check(s) FAILED."
fi
exit "$FAILURES"
