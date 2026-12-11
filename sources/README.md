Locally-downloaded installers for the AUDIO/recording stack only — the
repo-wide convention is one gitignored sources/ per consuming flake (see
~/nix/nixos-config/sources/README.md); non-audio blobs (e.g. tldraw)
belong in that repo's own sources/, not here.

Consumers live in this flake:

  home-module.nix
    - vcvrack-pro-src     RackPro-2.6.6-lin-x64.zip
    - bitwig beta deb     bitwig-studio-<version>.deb (default
                          bitwig-studio-6.2-beta-1.deb) — used when
                          `recording.bitwig.channel = "beta"`; see
                          docs/bitwig-upgrade.md
    - pianoteqSrc         pianoteq_setup_v924.tar.xz
    - uhe-install         Diva/Repro/Satin/Twangstrom/Uhbik tarballs +
                          u-he-licenses/ (bidirectional stash for
                          ~/.u-he/<Product>/Support/com.u-he.*.user.txt;
                          uhe-install syncs it on every activation)
    - osci-installer-src  osci-installer  (license-activating installer for
                          sosci; run it once to install sosci itself)

  scripts/wine-install.sh (wine-install)
    - Windows installers for the host-wine prefix: run
      `wine-install <file.zip|file.exe>` — the script extracts the .exe
      from zips on demand (e.g. Toontrack_Product_Manager_WIN.zip →
      Windows 10 installer), so DO NOT keep extracted copies committed or
      lying around; keep only what you downloaded.
    - ValhallaRoom/Plate/Supermassive, Scaler, TPM installers

  scripts/sources-backup.sh / sources-restore.sh
    - everything in this directory, to/from
      wasabi:sideffectstudios/nixos-recording-sources (this dir is the
      only off-machine copy of these blobs — run sources-backup after
      adding any)

Everything here except this README is gitignored — these are uncommitted,
machine-local binaries.  After placing new files, `make switch` in
~/nix/nixos-config picks them up (the flake reads them via
builtins.getEnv "HOME", which is why `make switch` passes --impure).

For pianoteq, `make sources-prefetch` (in nixos-config) computes the
nix-prefetch hash once a new tarball appears.
