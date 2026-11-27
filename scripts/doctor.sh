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
# The host-wine stack uses the DEFAULT prefix (~/.wine) and no WINELOADER /
# WINEPREFIX session variables anymore — nixpkgs' yabridge bakes its own
# WINELOADER into yabridge-host.exe.  If WINEPREFIX is set in this shell it
# is probably a stale export from the old Bottles session; warn but don't
# normalize (docs/host-wine-migration.md).
if [[ "${WINEPREFIX:-}" == *$'\n'* ]]; then
  fail "WINEPREFIX contains a newline (corrupted paste?) — unset it"
elif [ -n "${WINEPREFIX:-}" ]; then
  printf '  \033[33mNOTE\033[0m  WINEPREFIX=%q is set — expected unset (default ~/.wine). Log out/in or unset it.\n' "$WINEPREFIX"
fi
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

section "Host wine (nixpkgs yabridge-patched)"
if command -v wine >/dev/null; then
  WINE_PATH=$(readlink -f "$(command -v wine)")
  OUT=$(wine --version 2>&1 | tail -1 || true)
  if printf '%s' "$OUT" | grep -q '^wine-'; then
    pass "wine on PATH: $OUT"
    printf '        %s\n' "$WINE_PATH"
  else
    fail "wine --version -> '$OUT' (expected wine-*)"
  fi
  # The bridge host and the CLI must be the SAME wine build, or installers
  # and yabridge spawn against different prefixes/hives.  The WINELOADER
  # path is baked by the nixpkgs build into yabridge-host.exe (the winegcc
  # loader) — NOT the .exe.so PE binary — as a null-terminated string.
  HOST_EXE="$HOME/.local/share/yabridge/yabridge-host.exe"
  BAKED=$( [ -e "$HOST_EXE" ] && tr '\0' '\n' < "$HOST_EXE" \
           | grep -m1 -o '/nix/store/[^/]*wine[^/]*/bin/wine' || true )
  if [ -z "$BAKED" ]; then
    fail "no baked WINELOADER found in $HOST_EXE (farm not from nixpkgs yabridge?)"
  elif [ "$BAKED" = "$WINE_PATH" ]; then
    pass "yabridge-host.exe bakes the same wine as PATH"
  else
    fail "wine drift: PATH=$WINE_PATH baked=$BAKED — pkgs differ between pins?"
  fi
else
  fail "wine not on PATH (pkgs.wineWow64Packages.yabridge missing from home.packages?)"
fi

if [ -d "$HOME/.wine/drive_c" ]; then
  pass "default prefix ~/.wine/drive_c exists"
else
  skip "$HOME/.wine not created yet — run: wineboot -i (expected right after the switch)"
fi

# Scaler 3 composites its modal/registration UI through a DXGI swapchain and
# blocks on vblank; wined3d stubs WaitForVBlank, so without DXVK in the prefix
# the panel is unresponsive to mouse AND keyboard (docs/host-wine-migration.md,
# "Scaler 3 — Phase 3 finding"). winetricks dxvk2030 (verb name = DXVK 2.3.0,
# not a fork) installs it as native DLL overrides; a rebuilt prefix forgets it.
if [ -d "$HOME/.wine/drive_c/Program Files/Scaler Music" ]; then
  DLO=$(wine reg query 'HKCU\Software\Wine\DllOverrides' 2>/dev/null || true)
  MISSING=""
  # NB: winetricks writes native-only overrides with a leading '*' (e.g.
  # "*dxgi    REG_SZ    native"); allow '*' and accept native or
  # native,builtin as enabled.
  for dll in dxgi d3d9 d3d10core d3d11; do
    printf '%s' "$DLO" | grep -qiE "^[[:space:]]*\*?${dll}[[:space:]]+REG_SZ[[:space:]]+native" || MISSING="$MISSING $dll"
  done
  if [ -z "$MISSING" ]; then
    pass "DXVK overrides present in ~/.wine (dxgi/d3d9/d3d10core/d3d11 = native)"
  elif printf '%s' "$DLO" | grep -q .; then
    fail "DXVK overrides missing in ~/.wine:$MISSING — run: winetricks dxvk2030"
  else
    fail "HKCU\\Software\\Wine\\DllOverrides unreadable — run: winetricks dxvk2030 (Scaler 3 UI is dead without DXVK)"
  fi
else
  skip "Scaler 3 not installed in ~/.wine — DXVK override check not applicable"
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
  ST=$(yabridgectl status 2>&1 || true)
  if printf '%s' "$ST" | grep -q 'bottles'; then
    fail "yabridgectl still scans bottle paths — yabridgectl remove <dir>, then sync"
  elif printf '%s' "$ST" | grep -Eq '✓|✗|enabled'; then
    pass "yabridgectl status parses; enabled dirs: $(printf '%s' "$ST" | grep -c '✓')"
    if [ -d "$HOME/.wine/drive_c" ] && ! printf '%s' "$ST" | grep -q "$HOME/.wine/drive_c"; then
      fail "host-wine prefix not among yabridgectl's scanned dirs — run: yabridgectl add ~/.wine/drive_c && yabridgectl sync"
    fi
  else
    skip "yabridgectl reports no scan dirs yet (run: wine-install or yabridgectl sync)"
  fi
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
