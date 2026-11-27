# Bitwig Studio version bumps

The Bitwig package lives in **this flake's `home-module.nix`**
(`bitwig-studio6-overridden` + `bitwig-studio-wrapped`).  nixpkgs ships
`bitwig-studio6` at an older point version; we override `version` + `src`
to pin whatever we actually run (currently 6.1.7).

## Procedure

1. **Fetch + hash the new .deb** (uses the immutable archive URL — do NOT
   point `src` at the `bitwig.com/dl/.../installer_linux` redirector; it
   serves whatever the newest build is, so a pinned `version` with an
   unstable URL can drift apart from its hash mid-cache):

   ```bash
   make bitwig-hash VERSION=6.1.8
   ```

2. **Update `home-module.nix`** — in `bitwig-studio6-overridden`:
   - `version = "6.1.8";`
   - `hash = "<from step 1>";`
   - keep `src`'s `name = "bitwig-studio-${version}.deb";`

3. **Rebuild & verify** (from `~/nix/nixos-config`):

   ```bash
   make switch
   recording-doctor        # in the recording flake: `make doctor`
   ```

   Then launch Bitwig once and rescan plugins; confirm your bridged
   Windows plugins (Valhalla/u-he via yabridge) and native VST3s
   (sosci, Pianoteq) still load.

4. Commit the flake, then bump the `recording` input lock in nixos-config
   (`nix flake lock --update-input recording`) if you track it by rev.

## History / why the wrapper exists

- 2026-xx: original 6.1.1 override (when this config lived in
  nixos-config/modules/desktop/recording.nix, since moved here).
- `bitwig-studio-wrapped` (symlinkJoin + wrapProgram) exports
  `RACK_SYSTEM_DIR` + `LD_LIBRARY_PATH` so VCV Rack's CLAP/VST3 and the
  yabridge chainloaders resolve inside Bitwig's process.
- yabridge/Wine is whatever nixpkgs' `pkgs.yabridge` bakes into
  `yabridge-host.exe` (`wineWow64Packages.yabridge`); the same build is on
  PATH for installers. Nothing Bitwig-related to change here when bumping
  the DAW version. (Historical: until 2026-11 this went through a
  `WINELOADER` → wineloader.sh → Bottles-runner shim; retired per
  docs/host-wine-migration.md.)

## If a version bump breaks plugins

Run `recording-doctor` first — it separates the usual culprits:
dangling `~/.local/share/yabridge` links (activation), missing
`/lib/ld-linux.so.2` (system activation), a PATH wine that is *not* the
build baked into `yabridge-host.exe` (nixpkgs drift), stale `WINEPREFIX`/
`WINELOADER` exports, and unregistered prefix dirs (`yabridgectl status`).
