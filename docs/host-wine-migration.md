# Plan: retire Bottles → clean host-wine yabridge setup

**Audience:** a fresh agent session executing this with the user. No prior context
required; everything needed is below.

**Revision 2 (2026-11-27):** all `(verify)` items checked against the nixpkgs
revision the system actually evaluates (`b758f1622588…`, 2026-11-19, pinned in
`nixos-config/flake.lock` — the `recording` path-input *follows* that input, so
this flake's own lock is not what home-module sees). Two corrections and four
user-requested additions folded in (see "Revisions" at the bottom).

**Status:**
- ✅ **MIGRATION COMPLETE (2026-11-27):** Phases 1–4 all done. New stack
  switched clean; `~/.wine` prefix created; EZdrummer 3 shell + 21 GB content
  migrated and adopted by TPM; Valhalla ×3 installed + vkeys loaded; Scaler 3
  installed, activated (required DXVK — see "Scaler 3 — Phase 3 finding");
  yabridgectl re-pointed to the new prefix; `wine-backup` + `sources-backup`
  pushed off-site; reboot → Phase 3 Bitwig acceptance green (all plugins
  load, GUIs render, audio passes, no `Plugin host died`,
  recording-doctor all-PASS incl. the exact baked-WINELOADER match and the
  new DXVK-overrides check); Phase 4 executed — `~/.local/share/bottles`
  (33 GB) deleted. Bottles is gone.
- **YOU ARE HERE:** steady state. This doc is now the maintenance reference
  for the host-wine stack. Gotchas worth knowing before touching anything:
  the "Scaler 3 — Phase 3 finding" section (DXVK in the prefix is mandatory
  for Scaler 3's UI — any rebuilt/`wine-restore`d prefix needs
  `winetricks dxvk2030` rerun; recording-doctor now FAILs without it), and
  the clipboard finding under "Scaler — RESOLVED".
- ✅ Prerequisites done (2026-11-27): `make update && make switch` clean,
  `recording-doctor` fully green (old Bottles stack, baseline for rollback),
  `df` shows ~237 GiB free on `/`, `~/.local/share/bottles` = **33 GB**
  (comfortable headroom for the double copy; ~100 GB would be tight).
- ✅ Phase 1 config edits **implemented** (this revision): see "Phase 1 — what
  changed" for the exact diffs-by-file; the host still needs `make switch`.
- ⏳ Phases 2–4 are imperative host steps for the user; the agent drives, the
  user runs anything touching `~/.wine`, the bottle, or Bitwig.

## Goal

Windows VST plugins (EZdrummer 3, Valhalla ×3, Scaler 3) bridged into Bitwig via
yabridge, hosted by **nixpkgs' own yabridge-patched wine**, with **no Bottles, no
runner discovery, no wineloader shim**. Minimal config surface, declarative,
doctor-verifiable. All wine-adjacent tooling (wine, winetricks) comes from nix;
nothing is installed imperatively into the environment.

## Why this works (verified against the live pin, not just master)

- `pkgs/by-name/ya/yabridge/package.nix` (pinned rev): `wine =
  wineWow64Packages.yabridge` (line 16), and `postFixup` bakes
  `WINELOADER="<that wine>/bin/wine"` into every `$out/bin/*.exe` via
  `substituteInPlace --replace-fail 'WINELOADER="wine"'`. **yabridge brings its
  own correct wine** — no env var, no wrapper. (It is `postFixup`, not
  `installPhase` as originally written; cosmetic.)
- The current setup overrides that with `WINELOADER=$HOME/.local/bin/wineloader.sh`
  (→ Bottles runners: kron4ek-wine-11.20-tkg etc.). That indirection caused every
  issue in the 2026-11 debugging saga: 32-bit dispatcher vs `/lib/ld-linux.so.2`,
  freetype/udev/wayland libs missing from the runner, stale-wineserver env
  inheritance, winetricks wrapper breakage.
- `wineWowPackages` **no longer exists** in the pinned tree
  (`pkgs/top-level/all-packages.nix` defines only `winePackages`,
  `wine64Packages`, `wineWow64Packages`). Use `wineWow64Packages.*`.
- **Correction:** `pkgs.yabridge` does **not** put wine on PATH — its
  `installPhase` only copies `yabridge-host.exe{,.so}`. The package to install
  is **`pkgs.wineWow64Packages.yabridge`** (provides `bin/wine`,
  `wineboot`, `winecfg`, `wineserver`). Since the *running* `yabridge-host.exe.so`
  already hard-references that exact wine store path, it's already in the local
  store → activation is instant, no wine rebuild.
- `wineWow64Packages.yabridge` is `lib.dontDistribute` for non-`wineWow`
  scopes (`wine-packages.nix:79-83`), but that is a binary-cache flag, **not**
  an unfree gate — and `nixos-config/configuration.nix` already sets
  `nixpkgs.config.allowUnfree = true` anyway. The stagingFull +
  `sessionVariables.WINELOADER` fallback is dead weight; kept below only as an
  emergency note.

## Current-state inventory

| Location | Piece | Fate |
|---|---|---|
| `home-module.nix` | `bottles-overridden` let-binding (l.12) + `home.packages` entry | delete |
| `home-module.nix` | `wine-runtime-libs` + `wineloader` derivation (l.382–435) | delete |
| `home-module.nix` | `install-to-bottles` + `bottle-winetricks` bindings (l.682–689) | replaced by `wine-install` + backup pkgs |
| `home-module.nix` | `home.file.".local/bin/wineloader.sh"` (l.770) | delete (hm removes the symlink) |
| `home-module.nix` | `xdg.configFile."environment.d/wineloader.conf"` + `sessionVariables { WINELOADER, WINEPREFIX }` (l.808–828) | delete |
| `home-module.nix` | yabridge symlink farm (`~/.local/share/yabridge/*`) | **KEEP** |
| `home-module.nix` | `bitwig-studio-wrapped` LD_LIBRARY_PATH `${pkgs.yabridge}/lib` | **KEEP** |
| `home-module.nix` | `uhe-install` | extended: u-he **license sync** (see below) |
| `scripts/` | `wineloader.sh`, `bottle-winetricks.sh` | delete |
| `scripts/` | `install-to-bottles.sh` | replaced by `wine-install.sh` |
| `scripts/` | `doctor.sh` | wine sections rewritten (host-wine checks) |
| `packages/` | `bottle-winetricks.nix`, `install-to-bottles.nix` | delete |
| `packages/` | NEW `wine-install.nix`, `wine-backup.nix`, `wine-restore.nix`, `sources-backup.nix`, `sources-restore.nix` | add |
| `flake.nix` | `packages.${system}.install-to-bottles` / `bottle-winetricks` | replaced by the five new exports |
| system | nothing wine-related in `nixos-config` (re-verified: zero hits) | — |
| `nixos-module.nix` | `system.activationScripts.ld-linux-32` (l.127) | KEEP (harmless; other strays may need it) |
| mutable | `~/.local/share/bottles/` (33 GB) | delete only in Phase 4 |
| mutable | `~/.u-he/*/Support/com.u-he.*.user.txt` | stash into `sources/u-he-licenses/` (automatic, see below) |
| sources | leftover extraction `sources/Diva-16519/` | **kept** — `UserPresets/` is unreadable from the agent sandbox and may hold user work; check on host before deleting (dir tree otherwise matches the tarball) |

**Keep unchanged:** u-he native install otherwise, sosci (installer-managed),
VCV/Pianoteq (native), the yabridge symlink farm, pipewire/audio config,
`pkgs.innoextract` (still the last-resort Scaler escape hatch).

## Prerequisites — DONE (2026-11-27)

1. TPM installer saved as `sources/Toontrack_Product_Manager_WIN.zip`
   (**zip, not exe** — it contains
   `Toontrack_Product_Manager_WIN/{Windows 7,8,10,11}/Toontrack Product Manager
   Installer.exe`; `wine-install.sh` extracts and prefers the **Windows 10**
   build, matching wine's default `win10` version).
2. Disk: ~237 GiB free vs 33 GB of bottles → double-copy fits.
3. Baseline green: `make switch` + `recording-doctor` all-PASS on the old stack.

## EZdrummer 3 strategy: migrate content, reinstall the shell over it

EZdrummer 3 pulls **tens of GB** of RDRI/SDII drum libraries via TPM. Re-downloading
is slow and pointless: the content is plain files that migrate; only the
app/registry shell needs re-creating. Order matters:

1. **Discover what exists in the bottle** (confirm sizes with `du` before
   copying; TPM may honor a custom library dir recorded in its per-user config):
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
   - **Skip `drive_c/users/...` entirely.** Bottles used its own Windows
     username; the new prefix's is `sam`, so per-user paths won't resolve where
     registry/App config expects them — and the login token there is stale
     anyway (expect to sign into TPM once). If the `find` in step 1 showed the
     RDRI library lives under a per-user path (unusual), instead: copy that dir
     to a SHARED location in the new prefix and point TPM's library path at it
     after install.
3. **Reinstall over the top** with TPM:
   ```bash
   wine-install sources/Toontrack_Product_Manager_WIN.zip
   ```
   (extracts → runs the Windows 10 installer → `yabridgectl sync` → doctor).
   Install the app; TPM scans existing content and should mark libraries
   present (checksum-verify only). If it insists on re-downloading a library
   that is clearly on disk, note the path it expects and symlink or move
   accordingly, then re-check.
4. EZdrummer's `.vst3` gets registered from the fresh install location by the
   sync inside `wine-install.sh` (or rerun `yabridgectl sync` after).

Fallback (only if TPM refuses to adopt the migrated content): fresh download
into `~/.wine` — accept the bandwidth hit; delete the copied dirs first so TPM
sees a clean slate.

## Scaler — RESOLVED (2026-11-27)

The Scaler 3 Inno installer completed under the host-wine stack with the
plain `wine-install -y ... /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
'/LOG=c:\scaler.log'` invocation; the kron4ek-tkg-specific abort never
recurred — different wine build + clean prefix was sufficient, exactly as
predicted in v1. The `innoextract` fallback was not needed. (Historical
problem description retained in YABRIDGE-EZDRUMMER-SESSION.md.)

**Clipboard finding from Scaler serial entry:** host→wine paste can fail in
a long-lived Mango/wlroots session until XWayland's clipboard path is
"warm" — XWayland misses offers made while it lacks focus, and `wl-paste`
still works throughout (so it looks like a wine bug; `WINEDEBUG=+clipboard`
shows nothing wrong). Not a stack defect: a focus click into the wine
window before pasting, or any X-side clipboard round-trip (`printf x |
nix-shell -p xclip --command 'DISPLAY=:0 xclip -selection clipboard -i'`),
makes subsequent pastes work into wine and yabridge plugin GUIs alike.

## Scaler 3 — Phase 3 finding: the UI needs DXVK in the prefix (2026-11-27)

After the Phase-3 reboot (clean host-wine env), Scaler 3 re-prompted for its
license and the About→Registration panel was **completely unresponsive** —
no caret, no keystrokes, buttons dead — both as the Bitwig plugin GUI and as
the standalone, under wine-staging-9.21-yabridge, 11.0 stable, and 11.21
unstable, under XWayland *and* under Xephyr.

It was NOT a focus/compositor/clipboard issue, verified by elimination:
`xdotool windowactivate/windowfocus` genuinely focused the window
(`getwindowfocus` returned "Scaler 3", not the usual XWayland PointerRoot);
hover produced the app's own I-beam over the edit field; and
`WINEDEBUG=+keyboard` proved wine delivered the keys — Scaler was calling
`ToUnicodeEx`/`VkKeyScanEx` on them. The real defect: Scaler 3.4 composites
its modal/overlay layers via a DXGI swapchain and blocks on vblank; wined3d
stubs that (`fixme:dxgi:dxgi_output_WaitForVBlank ... stub!` in every run's
log), so the layer presents stale/ghost copies — the "twin" Scaler windows,
the 12px strip popups floating over the UI, hit maps detached from rendered
widgets. The whole session's symptom zoo.

**Fix — matches the Scaler forum thread "Is Scaler 3 working in Linux?":**

    winetricks dxvk2030

(the verb name means DXVK **2.3.0** — it is upstream doitsujin/dxvk, not a
fork; plain `dxvk`/2.4 was reported NOT to work for this). It installs
`dxgi/d3d9/d3d10core/d3d11.dll` into the prefix as `native` overrides —
verify with `wine reg query 'HKCU\Software\Wine\DllOverrides'`. The modal
then takes clicks and keyboard; the serial entry and activation work,
standalone and in Bitwig (same `~/.wine` state).

Notes:
- This is prefix-mutable state: survive `wine-backup`/`wine-restore`; a fresh
  prefix must rerun the verb. Add to the Phase 2 install list.
- The Valhalla re-prompts were unrelated to DXVK — load the `.vkey` files via
  each plugin GUI's file dialog (mouse-only, works fine).
- Session debris: `/lib/ld-linux.so.2` was missing after the reboot (the
  `ld-linux-32` activation script had to rerun via `make switch`); the kron4ek
  runner was never the problem (tested against `~/.wine` directly — same dead
  modal); `pkgs.xdotool`/`pkgs.xwininfo`/`pkgs.xprop` added to `home.packages`
  for exactly this kind of window-stack forensics.

## Execution steps

### Phase 1 — deploy the new stack — **config edits IMPLEMENTED 2026-11-27**

What changed, per file (review with `git diff`; sources/ is gitignored so the
Diva-16519 deletion does not show there):

- `home-module.nix`:
  - deleted: `bottles-overridden` let-binding + package entry;
    `wine-runtime-libs`; `wineloader` derivation; `install-to-bottles` and
    `bottle-winetricks` bindings + entries;
    `home.file.".local/bin/wineloader.sh"`;
    `xdg.configFile."environment.d/wineloader.conf"`; the whole
    `sessionVariables` block;
  - added to `home.packages`: `pkgs.wineWow64Packages.yabridge` (the *same*
    wine build pkgs.yabridge bakes in — installers and bridge agree),
    `pkgs.winetricks` (works unmodified now: it derives wine/wineserver from
    the wine on PATH — the old wrapper was the only reason
    `bottle-winetricks` existed), `wine-install`,
    `wine-backup`, `wine-restore`, `sources-backup`, `sources-restore`;
  - kept: yabridge symlink farm, bitwig wrapper, `pkgs.innoextract`;
  - `uhe-install` extended with **bidirectional u-he license sync** (below).
- `scripts/`: deleted `wineloader.sh`, `bottle-winetricks.sh`,
  `install-to-bottles.sh`; added `wine-install.sh` (zip-aware replacement),
  `wine-backup.sh`, `wine-restore.sh`, `sources-backup.sh`, `sources-restore.sh`;
  `doctor.sh` wine sections rewritten (see below).
- `packages/`: deleted `bottle-winetricks.nix`, `install-to-bottles.nix`;
  added the five matching `.nix` wrappers (same `readFile ../scripts/*.sh`
  convention; `wine-install.nix` keeps the "don't inject the tools we exercise"
  design so PATH checks stay honest — only `coreutils`/`gnugrep`/`unzip` are
  runtime inputs).
- `flake.nix`: `packages.${system}` exports swapped accordingly.
- `scripts/doctor.sh`: "Wineloader / Bottles runners" + "Wineloader
  end-to-end" sections replaced by "Host wine" (wine on PATH + store path,
  `yabridge-host.exe.so` must reference the *same* store path — catches
  nixpkgs drift between pins), default-prefix check (`~/.wine/drive_c`,
  skip-warn when absent), and a `yabridgectl status` check that FAILs if
  bottle paths are still registered. WINEPREFIX normalization block deleted.
- Docs: this file; `YABRIDGE-EZDRUMMER-SESSION.md` (org table + problem row);
  `docs/bitwig-upgrade.md` (wineloader/bottle.yml references — the stale
  wording is there, *not* in `sources/README.md` as originally planned);
  `sources/README.md` (new consumers list).
- `sources/Diva-16519/` (leftover manual extraction): intentionally NOT
  deleted by the agent — `UserPresets/` and `install.sh` are unreadable from
  the sandbox and `UserPresets` may contain user work. Host-side check
  before deleting: `diff -rq <(tar tf Diva_148_16519_Linux.tar.xz | sort)
  <(find Diva-16519 | sort)` and inspect `Diva-16519/Diva/UserPresets`.

**Remaining Phase 1 host steps:**

```bash
# 1. finish the "no extracted artifacts" cleanup: the three loose
#    Valhalla .exe files are root-owned leftovers (same bytes inside the
#    adjacent .zips; wine-install.sh extracts on demand):
sudo rm ~/nix/nix-flakes/nixos-recording/sources/Valhalla*Win_*.exe

# 2. check the Diva-16519 leftover before deleting (UserPresets may hold
#    real work — the sandbox couldn't read it):
ls ~/nix/nix-flakes/nixos-recording/sources/Diva-16519/Diva/UserPresets/
#    (if empty/only-bundled: rm -rf sources/Diva-16519)

cd ~/nix/nixos-config && make switch   # must be clean
recording-doctor                        # wine sections will FAIL/SKIP until ~/.wine exists — expected
ls ~/nix/nix-flakes/nixos-recording/sources/u-he-licenses/*/   # license stash appeared
```

### Phase 2 — create the prefix & install plugins (imperative, one-time)

```bash
wineboot -i                 # creates ~/.wine (default prefix, default wine)
winecfg                     # optional: confirm Win10, GUI renders
                            # (mono/gecko dialogs: click Install)

wine-install sources/ValhallaRoomWin_V2_0_5.zip      # .zip input → extracts the .exe
wine-install sources/ValhallaPlateWin_1_6_3b3.zip
wine-install sources/ValhallaSupermassiveWin_V5_0_0.zip

# EZdrummer 3: do the content migration FIRST (see "EZdrummer 3 strategy"),
# then: wine-install sources/Toontrack_Product_Manager_WIN.zip — then log in once.

# Scaler: DONE — installed clean; see "Scaler — RESOLVED" above

yabridgectl sync && yabridgectl status     # should list 4-5 plugins from ~/.wine/drive_c
```

Notes:
- The old bottle is untouched, so nothing breaks mid-flight; `wine-install.sh`
  ends with `yabridgectl sync`, which rewrites scan registrations.
- **Add `winetricks dxvk2030` to this list for Scaler 3** — without DXVK in
  the prefix its 3.4 UI layers are unresponsive (see "Scaler 3 — Phase 3
  finding" above). Run it once per fresh prefix, before activating.
- If `yabridgectl status` still shows bottle paths, `yabridgectl remove` them
  (recording-doctor fails on that now) or proceed to Phase 3 then re-sync.
- Winetricks: plain `winetricks <verb>` now (nixpkgs winetricks uses the same
  wine by default). vcredist is bundled by wine; dotnet48 only if an installer
  log demands it.
- Licenses: Valhalla `.vkeyfile`s live in `sources/` (activate via the plugin
  GUI as before); u-he `com.u-he.*.user.txt` sync is automatic in the
  activation — see below.

### Phase 2.5 — u-he license preservation (automatic, verify once)

`uhe-install` (runs on every activation) now syncs license files both ways,
never overwriting either side, and **locates them by `find` (case-insensitive,
anywhere within the product dir up to depth 3, plus loose keys directly in
`~/.u-he/`)** rather than assuming the exact `Support/` path:
- installed `com.u-he*.user.txt` → `sources/u-he-licenses/<Product>/<relpath>`
  (first copy wins — this stashes the current licenses);
- stash → same relative location under `~/.u-he/<Product>/` (restores after a
  fresh extraction; recreates `Support/` if the installer didn't).

Verify after the first switch: `ls -R sources/u-he-licenses/` shows the
`com.u-he.*.user.txt` files for every registered product (several may exist
per product for name variations). If it prints the NOTE line instead, the
keys aren't under `~/.u-he` where expected — `find ~/.u-he -iname '*.user.txt'`
to locate them. `sources/` is gitignored wholesale, so the keys can't leak
into git; `sources-backup` carries them off-machine.

### Phase 2.7 — backups (rclone → wasabi:sideffectstudios)

Four new tools, same semantics as `bitwig-backup`/`bitwig-restore`
(additive `rclone copy --update` pushes; `--ignore-existing` pulls unless
`-f`; `-n` dry-run everywhere; `AWS_PROFILE=wasabi` set in-script):

| Tool | Local | Remote root |
|---|---|---|
| `sources-backup` / `sources-restore` | `~/nix/nix-flakes/nixos-recording/sources` | `wasabi:sideffectstudios/nixos-recording-sources` |
| `wine-backup` / `wine-restore` | `~/.wine` | `wasabi:sideffectstudios/.wine` |

Prefix-consistency handling: `wine-backup` runs `wineserver -k` first (copying
a live prefix can capture torn registry hives); `wine-restore` does the same
before pulling and prints a `wineboot`/`yabridgectl sync` reminder after.
`sources-restore` only ever runs on a fresh machine — that's its purpose.

Run `sources-backup` and (after Phase 3) `wine-backup` from the host;
`-n` first if paranoid.

### Phase 3 — validate in Bitwig (acceptance criteria)

1. Log out/in or reboot (old session still exports WINELOADER/WINEPREFIX;
   home-manager `sessionVariables` removal does not unset live shells).
2. Launch Bitwig from the session (env is clean).
3. Rescan plugins. Per plugin: loads, GUI renders, audio passes.
4. `~/.BitwigStudio/log/engine.log` free of `Plugin host died` for the bridged
   set; `recording-doctor` fully green.
5. Reboot confirms wineserver autostart behaves with the default prefix.

### Phase 4 — demolition (only after Phase 3 green)

```bash
wine-backup                                # off-site copy of the new prefix FIRST
du -sh ~/.local/share/bottles              # 33 GB expected
rm -rf ~/.local/share/bottles              # user confirms first — their data
```
The user said they don't care about Bottles the app; `bottles-overridden` is
already gone from `home.packages` (Phase 1). If they want the GUI app back
later, re-add a plain `pkgs.bottles` — it is NOT needed for this stack.

### Rollback

`nixos-rebuild switch --rollback` (or `git checkout` the flake revert — the
recording flake is a live path input) + the bottle is untouched until Phase 4 —
full return to baseline (which currently works for all plugins except Scaler).

## Decisions (updated)

1. **Prefix:** default `~/.wine` — chosen (plan's recommendation; doctor +
   scripts hardcode it). If they later want a dedicated prefix, that's a
   `WINEPREFIX` sessionVar reintroduction; avoid.
2. **stagingFull fallback:** moot (allowUnfree already true; wine already in
   store). Keep in mind only if eval complains.
3. **Disk:** verified — 237 GiB free vs 33 GB total bottle.

## Known gotchas discovered this session (don't re-litigate)

- Pasted commands can carry hard newlines into variables — prefer `unset WINEPREFIX`
  over export when testing (the old doctor newline check is gone with the env vars).
- A live `wineserver` inherits its env from whoever started it; after any
  env-affecting change, `wineserver -k` before retesting GUI spawns
  (`wine-backup`/`wine-restore` do this for you).
- Bottles prefixes have their OWN Windows username under `drive_c/users/` —
  never copy per-user AppData across prefixes; migrate shared Program Files
  only and redo app login (see EZdrummer strategy).
- `writeShellApplication` shellcheck-gates every script at BUILD time
  (`failOnWarning = true`, style level): e.g. SC2088 (a word starting with
  `~` inside double quotes) fails the drv. Worse: when the builder locale
  can't encode an em dash (`\8212`) in the flagged source line, shellcheck
  itself dies with a cryptic `commitBuffer: invalid argument` and hides the
  real finding. Rule: use `$HOME`, not `~`, inside quoted strings, and run
  `shellcheck scripts/*.sh` before `make switch` (for inline `text = ''`
  blocks, pipe shebang + body through shellcheck).
- `writeShellApplication` uses `runtimeEnv` (NOT `makeWrapperArgs`) for
  exports, long-name `bashOptions`, and shell scripts are kept in
  `scripts/*.sh` read via `builtins.readFile` to avoid Nix-escaping bugs.

## Revisions

- **2026-11-26 (v1):** original plan.
- **2026-11-27 (v2):** verified all `(verify)` items against the live pin
  (`b758f162…`); corrected the `pkgs.yabridge`-puts-wine-on-PATH assumption
  (it doesn't → install `wineWow64Packages.yabridge`); TPM is a zip (Win10
  exe inside); stale docs target was `docs/bitwig-upgrade.md`, not
  `sources/README.md`. Added per user: `pkgs.winetricks` from nix;
  zip-aware `wine-install.sh` (no pre-extracted artifacts kept in `sources/`);
  u-he license stash/restore via `sources/u-he-licenses/`; sources + wine
  prefix rclone backup/restore (wasabi `sideffectstudios/`); baseline
  prereqs recorded green (33 GB bottles, ~237 GiB free). Phase 1 implemented.
  Diva-16519 leftover flagged for a host-side check instead of deleted.
- **2026-11-27 (v2b):** u-he license scan made location-agnostic (`find`,
  case-insensitive, depth ≤3 under each product + loose `~/.u-he` keys,
  relative-path mirroring, loud stashed/restored/WARN/NOTE output) after the
  strict-glob version silently matched nothing; fixed the unescaped
  `${STASH_COUNT:-0}` Nix-lambda eval crash (trap #3 again); fixed SC2088
  tilde-in-quotes in doctor.sh that failed the recording-doctor build
  behind a shellcheck em-dash `commitBuffer` crash. All scripts verified:
  nix-eval of inline strings, `bash -n`, `shellcheck` clean, functional
  stash/restore/idempotency run on the rendered script.
- **2026-11-27 (v3):** Phases 3–4 executed; migration COMPLETE. Added
  "Scaler 3 — Phase 3 finding: the UI needs DXVK in the prefix" — a full
  day of elimination debugging (XEmbed focus theory, XWayland PointerRoot,
  wine 9.21→11.x version bisect, WebView2, DPI, Xephyr, kron4ek-runner
  cross-test, window-stack forensics via new pkgs.xdotool/xwininfo/xprop)
  ending at: Scaler 3.4 composites modal UIs via DXGI swapchain; wined3d's
  stubbed `WaitForVBlank` leaves the layer unresponsive to mouse AND
  keyboard; `winetricks dxvk2030` (DXVK 2.3.0) fixes it. recording-doctor
  gained a FAIL-when-missing DXVK-overrides check. Phase 4 done: bottles
  deleted. Note: `/lib/ld-linux.so.2` was absent after the Phase-3 reboot
  until the next `make switch` re-ran the activation script.
