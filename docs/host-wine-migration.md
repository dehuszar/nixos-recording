# Plan: retire Bottles → clean host-wine yabridge setup

**Audience:** a fresh agent session executing this with the user. No prior context
required; everything needed is below. Verify anything marked **(verify)** — it was
true at time of writing (2026-11-26) but nixpkgs moves.

## Goal

Windows VST plugins (EZdrummer 3, Valhalla ×3, Scaler 3) bridged into Bitwig via
yabridge, hosted by **nixpkgs' own yabridge-patched wine**, with **no Bottles, no
runner discovery, no wineloader shim**. Minimal config surface, declarative,
doctor-verifiable.

## Why this works (key insight, verified in nixpkgs master)

- `pkgs.yabridge`'s package.nix defaults to `wine = wineWow64Packages.yabridge` —
  a wine release patched specifically for yabridge — and its installPhase bakes
  `WINELOADER="<that wine>/bin/wine"` into yabridge-host.exe via
  `--replace-fail 'WINELOADER="wine"'`. **yabridge brings its own correct wine.**
- The current setup overrides that with `WINELOADER=$HOME/.local/bin/wineloader.sh`
  (→ Bottles runners: kron4ek-wine-11.20-tkg etc.). That indirection caused every
  issue in the 2026-11 debugging saga: 32-bit dispatcher vs `/lib/ld-linux.so.2`,
  freetype/udev/wayland libs missing from the runner, stale-wineserver env
  inheritance, winetricks wrapper breakage.
- `wineWowPackages` is deprecated upstream → `wineWow64Packages` (no 32-bit wine
  binaries at all; WoW64 mode). **(verify)**

## Current-state inventory (all of this gets deleted or simplified)

| Location | Piece |
|---|---|
| `nix-flakes/nixos-recording/home-module.nix` | `wineloader` package + `wine-runtime-libs` + `scripts/wineloader.sh` reference; `home.file.".local/bin/wineloader.sh"`; `xdg.configFile."environment.d/wineloader.conf"`; `sessionVariables { WINELOADER, WINEPREFIX }`; `bottles-overridden` in `home.packages`; `install-to-bottles`, `bottle-winetricks` packages; yabridge symlink farm in `home.file` (KEEP the farm — see below); `bitwig-studio-wrapped` LD_LIBRARY_PATH yabridge entry (KEEP) |
| `nix-flakes/nixos-recording/scripts/` | `wineloader.sh`; `bottle-winetricks.sh`; `install-to-bottles.sh` (retune or delete); `doctor.sh` (rewrite wine section) |
| `nix-flakes/nixos-recording/packages/` | `bottle-winetricks.nix`, `install-to-bottles.nix` |
| system | nothing wine-related in `nixos-config` (verified: no `wine` anywhere in configuration.nix/modules) — good, nothing to remove |
| mutable state | `~/.local/share/bottles/` (prefix + runners, ~GBs) — delete only at the very end |

**Keep unchanged:** u-he native install (`uhe-install`, `.u-he/`), sosci
(installer-managed), VCV/Pianoteq (native), the yabridge `home.file` symlink farm
(chainloaders into `~/.local/share/yabridge/`), pipewire/audio config,
`system.activationScripts.ld-linux-32` (harmless; other strays may need it).

## Prerequisites (do first, block on user if missing)

1. **Toontrack Product Manager (TPM)** — the EZdrummer 3 installer mechanism — is
   saved in `nix-flakes/nixos-recording/sources/` (verify exact filename, then it
   is used both to install the app and to detect the migrated content; see
   "EZdrummer 3 strategy" below).
2. Free space check: copying tens of GB of Toontrack content doubles disk usage
   until the bottle is deleted (Phase 4). Use `cp -a`, NOT a move — the bottle is
   the rollback path until Phase 3 is green. wine builds are also large
   (~2 GB closure). **(verify** `df` headroom first.)
3. `make switch` on current config = green, `recording-doctor` = green, Bitwig
   currently loads the plugins (baseline to return to on rollback).

## EZdrummer 3 strategy: migrate content, reinstall the shell over it

EZdrummer 3 pulls **tens of GB** of RDRI/SDII drum libraries via TPM. Re-downloading
is slow and pointless: the content is plain files that migrate; only the
app/registry shell needs re-creating. Order matters:

1. **Discover what exists in the bottle** (paths below are candidates — confirm
   sizes with `du` before copying, and note TPM may honor a custom library dir
   recorded in its per-user config, checked in step 2):
   ```bash
   BOTTLE="$HOME/.local/share/bottles/bottles/VST-Plugins-Default"
   du -sh "$BOTTLE/drive_c/Program Files/Toontrack" 2>/dev/null
   ls   "$BOTTLE/drive_c/Program Files/Common Files/Toontrack" 2>/dev/null
   ls   "$BOTTLE/drive_c/Program Files/Common Files/VST3/" 2>/dev/null
   ls "$BOTTLE/drive_c/users/"                      # note the Windows username!
   find "$BOTTLE/drive_c/users" -maxdepth 4 -iname '*toontrack*' -type d
   ```
2. **Copy shared program data into the new prefix** (created in Phase 2 step 1):
   ```bash
   cp -a "$BOTTLE/drive_c/Program Files/Toontrack" \
         "$HOME/.wine/drive_c/Program Files/"
   cp -a "$BOTTLE/drive_c/Program Files/Common Files/Toontrack" \
         "$HOME/.wine/drive_c/Program Files/Common Files/"   # if it exists
   ```
   - **Skip `drive_c/users/...` entirely.** Bottles used its own Windows username;
     the new prefix's is `sam`, so per-user paths won't resolve where registry/App
     config expects them — and the login token there is stale anyway (expect to
     sign into TPM once). If a `find` in step 1 showed the RDRI library lives
     under a per-user path (unusual but possible if the user relocated it),
     instead: copy that dir to a SHARED location in the new prefix, and point
     TPM's library path at it after install.
3. **Reinstall over the top** with TPM (`sources/`): install the app; TPM scans
   existing content and should mark libraries present (checksum-verify only).
   If it insists on re-downloading a library that is clearly on disk, note the
   path it expects and symlink or move accordingly, then re-check.
4. `yabridgectl sync` — EZdrummer's `.vst3` will be registered from the fresh
   install location.

Fallback (only if TPM refuses to adopt the migrated content): fresh download
into `~/.wine` — accept the bandwidth hit; delete the copied dirs first so TPM
sees a clean slate.

## The open Scaler problem — and why it likely fixes itself

Scaler 3's Inno installer reaches `Installing Scaler 3.` then aborts within ms
under the **kron4ek tkg runner** (Delphi `eedfade` unwinds; `wineusb 0xc0000135`;
stale `winemenubuilder` autostart key error 2; dotnet48 already present). The
host-wine path changes every one of those variables (different wine build, clean
prefix, no Bottles tuning). **Action:** after Phase 2, run Scaler's installer
with logging regardless of outcome:
```bash
wine "$HOME/nix/nix-flakes/nixos-recording/sources/Scaler-3.4.0.exe" \
  /VERYSILENT /SUPPRESSMSGBOXES /NORESTART '/LOG=c:\scaler.log'
tail -60 ~/.wine/drive_c/scaler.log
```
If it still fails, the log finally gives a clean-wine failure reason (last
resort: `innoextract -e -I app Scaler-3.4.0.exe -o /tmp/scaler` and copy the
`.vst3` into `~/.wine/drive_c/Program Files/Common Files/VST3/` — plugin-only,
content packs may need first-run download).

## Execution steps

### Phase 1 — deploy the new stack (config edits in `nix-flakes/nixos-recording`)

1. `home-module.nix`, in `let`:
   - delete `wine-runtime-libs` and the `wineloader` derivation (and the
     `# --- yabridge-bottles-wineloader ---` comment block);
   - delete `bottle-winetricks` and `install-to-bottles` bindings.
2. `home-module.nix`, in the config body:
   - delete `home.file.".local/bin/wineloader.sh"`,
     `xdg.configFile."environment.d/wineloader.conf"`, and the
     `sessionVariables` block (both vars);
   - `home.packages`: remove `bottles-overridden`, `wineloader`,
     `install-to-bottles`, `bottle-winetricks`; ADD `pkgs.yabridge` (it puts the
     yabridge-patched wine on PATH as `wine`? **(verify** — if not, add
     `pkgs.wineWow64Packages.yabridge` explicitly; note that attr is marked
     `dontDistribute` for non-wineWow builds, so if it trips
     `allowUnfreePredicate`, use `pkgs.wineWow64Packages.stagingFull` and set
     `sessionVariables.WINELOADER` to its `bin/wine`);
   - KEEP all `~/.local/share/yabridge/*` symlink farm entries and the bitwig
     wrapper's yabridge LD_LIBRARY_PATH prefix.
3. Delete `scripts/wineloader.sh`, `scripts/bottle-winetricks.sh`,
   `packages/bottle-winetricks.nix`. Delete or retune
   `scripts/install-to-bottles.sh` → simplify to: confirm `wine` resolves,
   `wine "<exe>" "$@"`, then `yabridgectl sync` (no bottle logic). If keeping it,
   rename to `wine-install.sh`.
4. `flake.nix`: drop the removed `packages.${system}` entries.
5. `scripts/doctor.sh`: replace the entire "Wineloader / Bottles runners" and
   "Wineloader end-to-end" sections with:
   - `wine --version` on PATH succeeds (print which store path via
     `readlink -f "$(command -v wine)"`);
   - `$HOME/.wine/drive_c` exists (skip-warn if not yet created);
   - `yabridgectl status` parses and lists ≥1 plugin per scan dir;
   - delete the `WINEPREFIX` normalization block (now just `~/.wine` default).
6. Docs: update `YABRIDGE-EZDRUMMER-SESSION.md` (module-organization table; add
   problem row "Bottles runner stack replaced by nixpkgs yabridge-patched wine"),
   and `nix-flakes/nixos-recording/sources/README.md` (drop wineloader/osci
   bottles wording — osci-installer entry stays; it's not wine).
7. `cd ~/nix/nixos-config && make switch` → must be clean; `recording-doctor`
   will now FAIL the wine sections (prefix not created yet) — expected.

### Phase 2 — create the prefix & install plugins (imperative, one-time)

```bash
wineboot -i                 # creates ~/.wine (default prefix, default wine)
winecfg                     # optional: set Win10 compat, confirm GUI renders
wine winebug                # optional: pre-warn about mono/gecko dialogs, click Install

wine "$HOME/nix/nix-flakes/nixos-recording/sources/ValhallaRoomWin_V2_0_5.exe"
wine "$HOME/nix/nix-flakes/nixos-recording/sources/ValhallaPlateWin_1_6_3b3.exe"
wine "$HOME/nix/nix-flakes/nixos-recording/sources/ValhallaSupermassiveWin_V5_0_0.exe"

# EZdrummer 3: do the content migration FIRST (see "EZdrummer 3 strategy"),
# then install via Toontrack Product Manager from sources/, then log in once.
wine "$HOME/nix/nix-flakes/nixos-recording/sources/<toontrack-product-manager>.exe"

# Scaler: use the /LOG variant from "open problem" section

yabridgectl sync && yabridgectl status     # should list 4-5 plugins from ~/.wine/drive_c
```

Notes:
- The old bottle is untouched, so nothing breaks mid-flight; old
  `~/.vst3/yabridge` entries get re-pointed by `yabridgectl sync` (it rewrites
  scan registrations).
- If `yabridgectl status` still shows bottle paths, `yabridgectl remove` them or
  just proceed to Phase 3 then re-sync.
- Winetricks for anything the installers expect (vcredist is bundled by wine;
  dotnet48 only if an installer log demands it): `winetricks` from nixpkgs will
  use the same wine by default — no wrapper needed now.

### Phase 3 — validate in Bitwig (acceptance criteria)

1. Launch Bitwig from the session (env is now clean: no WINELOADER/WINEPREFIX).
2. Rescan plugins. Per plugin: loads, GUI renders, audio passes.
3. `~/.BitwigStudio/log/engine.log` free of `Plugin host died` for the bridged
   set; `recording-doctor` fully green.
4. Reboot once — confirms nothing depended on session-polluted env, and
   wineserver autostart behaves with default prefix.

### Phase 4 — demolition (only after Phase 3 green)

```bash
du -sh ~/.local/share/bottles          # document what's being freed
rm -rf ~/.local/share/bottles          # user confirms first — their data
```
Optionally remove `pkgs.bottles` from any other config if the user stops using
the app itself (they said they don't care about Bottles — ask once before
deleting `bottles-overridden` usages beyond home.packages).

### Rollback

`nixos-rebuild switch --rollback` + the bottle was never deleted until Phase 4 —
full return to baseline (which currently works for all plugins except Scaler).

## Decisions the fresh agent should ask the user (only these)

1. Default prefix `~/.wine` vs dedicated `~/.wine-yabridge` (default recommended
   for minimal fuss; dedicated if they'll use wine for other apps later).
2. If `wineWow64Packages.yabridge` trips unfree checks: `stagingFull` + explicit
   `WINELOADER` sessionVar (slightly less "zero-config" but still declarative).
3. Confirm `df` headroom before the tens-of-GB Toontrack copy (the plan keeps two
   copies of the content alive until Phase 4 deletion).

## Known gotchas discovered this session (don't re-litigate)

- Pasted commands can carry hard newlines into variables — the doctor now
  detects newline-corrupted `WINEPREFIX`; prefer `unset WINEPREFIX` over export
  when testing.
- A live `wineserver` inherits its env from whoever started it; after any
  env-affecting change, `wineserver -k` before retesting GUI spawns.
- Bottles prefixes have their OWN Windows username under `drive_c/users/` — never
  copy per-user AppData across prefixes; migrate shared Program Files only and
  redo app login (see EZdrummer strategy).
- `writeShellApplication` uses `runtimeEnv` (NOT `makeWrapperArgs`) for exports,
  long-name `bashOptions`, and shell scripts are kept in `scripts/*.sh` read via
  `builtins.readFile` to avoid Nix-escaping bugs.
