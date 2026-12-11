# home-module.nix
#
# Bitwig Studio, stem separation (StemDeck), VST bridging, Pianoteq, and
# related audio-recording tooling.
{
  pkgs,
  config,
  lib,
  ...
}:
let
  # --- Bitwig channel selection (options declared at the bottom of the
  # config block; see options.recording.bitwig) ---
  #
  # "stable"  = the classic method: fetchurl of the .deb from Bitwig's
  #             download redirector, pinned by version + hash.
  # "beta"    = install the manually downloaded beta .deb sitting in
  #             sources/.  Since the 6.2 betas Bitwig serves downloads
  #             behind expiring session tokens, so no fetchurl URL works;
  #             same pattern as vcvrack-pro-src below.
  bitwigCfg = config.recording.bitwig;

  # The flake's own sources/ dir (gitignored, so not in the store copy of
  # the flake — hence the HOME dance, same as vcvrack-pro-src).
  bitwig-sources-dir = "${builtins.getEnv "HOME"}/nix/nix-flakes/nixos-recording/sources";

  # "bitwig-studio-6.2-beta-1.deb" -> "6.2-beta-1"
  bitwig-beta-version = lib.removeSuffix ".deb" (lib.removePrefix "bitwig-studio-" bitwigCfg.betaDeb);

  bitwig-beta-deb-path = "${bitwig-sources-dir}/${bitwigCfg.betaDeb}";

  bitwig-studio6-overridden = pkgs.bitwig-studio6.overrideAttrs (
    oldAttrs:
    (
      if bitwigCfg.channel == "stable" then
        rec {
          version = bitwigCfg.version;
          src = pkgs.fetchurl {
            name = "bitwig-studio-${version}.deb";
            url = "https://www.bitwig.com/dl/Bitwig%20Studio/${version}/installer_linux";
            hash = bitwigCfg.hash;
          };
        }
      else
        {
          version = bitwig-beta-version;
          src =
            if builtins.pathExists bitwig-beta-deb-path then
              builtins.path {
                path = bitwig-beta-deb-path;
                # keep the .deb suffix so stdenv picks the dpkg unpacker
                name = "bitwig-studio-${bitwig-beta-version}.deb";
              }
            else
              builtins.abort ''
                recording.bitwig.channel = "beta" but ${bitwig-beta-deb-path}
                does not exist. Download the beta .deb from your Bitwig account
                (token-secured link), save it under sources/ (expected file
                name: ${bitwigCfg.betaDeb}), or point recording.bitwig.betaDeb
                at the file you downloaded instead.
              '';
        }
    )
    // {
      # 6.2 betas bundle GTK4 splash/file-dialog binaries
      # (show-splash-gtk / show-file-dialog-gtk); nixpkgs' bitwig-studio6
      # only lists gtk3, so autoPatchelf fails without this.
      buildInputs = oldAttrs.buildInputs or [ ] ++ [
        pkgs.gtk4
        pkgs.graphene
      ];
    }
  );

  # --- VCV Rack Pro (proprietary) ---
  # Downloaded manually from vcvrack.com (requires Pro license).
  # Place the zip in sources/ and run `make switch`.
  vcvrack-pro-src = builtins.path {
    path = "${builtins.getEnv "HOME"}/nix/nix-flakes/nixos-recording/sources/RackPro-2.6.6-lin-x64.zip";
    name = "RackPro-2.6.6-lin-x64.zip";
  };

  vcvrack-pro = pkgs.stdenv.mkDerivation rec {
    pname = "vcvrack-pro";
    version = "2.6.6";

    src = vcvrack-pro-src;

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.makeWrapper
      pkgs.unzip
    ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.alsa-lib
      pkgs.libjack2
      pkgs.pulseaudio
      pkgs.freetype
      pkgs.libGL
      pkgs.fontconfig
      pkgs.curl
      pkgs.zlib
      pkgs.libpng
      pkgs.libx11
      pkgs.libxrandr
      pkgs.libxinerama
      pkgs.libxcursor
      pkgs.libxrender
      pkgs.libxext
      pkgs.libxcb
      pkgs.glib
      pkgs.gtk3
      pkgs.cairo
      pkgs.pango
      pkgs.libpng
      pkgs.libxkbcommon
    ];

    sourceRoot = ".";

    unpackPhase = ''
      runHook preUnpack
      unzip -q $src
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall

      # The archive extracts to ./Rack2Pro
      ARCHIVE_DIR="./Rack2Pro"

      mkdir -p $out/opt/vcvrack-pro
      cp -r "$ARCHIVE_DIR"/* $out/opt/vcvrack-pro/

      # Install the Rack binary
      mkdir -p $out/bin
      cp $out/opt/vcvrack-pro/Rack $out/bin/RackPro
      chmod +x $out/bin/RackPro

      # --- VST3, CLAP, and FX plugin bundles (at zip root, outside Rack2Pro/) ---
      mkdir -p $out/share/{clap,vst3}

      # CLAP — can be either a directory bundle or a single .so file
      if [ -d "VCV Rack 2.clap" ]; then
        cp -r "VCV Rack 2.clap" $out/share/clap/
        CLAP_SO=$(find "$out/share/clap/VCV Rack 2.clap" -name '*.so' -type f | head -1)
        if [ -n "$CLAP_SO" ]; then
          patchelf --add-rpath "$out/opt/vcvrack-pro" "$CLAP_SO"
        fi
      elif [ -f "VCV Rack 2.clap" ]; then
        cp "VCV Rack 2.clap" $out/share/clap/
        patchelf --add-rpath "$out/opt/vcvrack-pro" "$out/share/clap/VCV Rack 2.clap"
      fi

      # VST3 (directory bundle)
      if [ -d "VCV Rack 2.vst3" ]; then
        cp -r "VCV Rack 2.vst3" $out/share/vst3/
      fi

      # FX standalone .so
      if [ -f "VCV Rack 2 FX.so" ]; then
        mkdir -p $out/share/vcvrack-pro
        cp "VCV Rack 2 FX.so" $out/share/vcvrack-pro/
      fi

      # Wrap so Nix-provided libs are on the search path alongside bundled ones.
      wrapProgram $out/bin/RackPro --chdir "$out/opt/vcvrack-pro" --prefix LD_LIBRARY_PATH : "${pkgs.lib.makeLibraryPath buildInputs}" --set FONTCONFIG_FILE "${pkgs.fontconfig.out}/etc/fonts/fonts.conf"

      # Desktop entry + icon
      mkdir -p $out/share/{applications,icons/hicolor/scalable/apps}

      cat > $out/share/applications/vcvrack-pro.desktop <<'EOF'
      [Desktop Entry]
      Name=VCV Rack Pro
      GenericName=Virtual Modular Synthesizer
      Comment=Professional virtual modular synthesizer by VCV
      Exec=RackPro
      Icon=vcvrack-pro
      Terminal=false
      Type=Application
      Categories=AudioVideo;Audio;Music;
      EOF

      # Copy or link the SVG icon if it exists
      if [ -f "$out/opt/vcvrack-pro/Rack.svg" ]; then
        cp "$out/opt/vcvrack-pro/Rack.svg" $out/share/icons/hicolor/scalable/apps/vcvrack-pro.svg
      fi

      runHook postInstall
    '';

    meta = with lib; {
      description = "VCV Rack Pro — professional virtual modular synthesizer";
      homepage = "https://vcvrack.com/";
      license = licenses.unfree;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = sourceModels.binary;
      maintainers = [ ];
    };
  };

  # --- Pianoteq (proprietary) ---
  # Downloaded manually (Modartt uses expiring session-scoped URLs).
  # Run `make sources-prefetch` after placing the tarball in sources/.
  # __impure flag (passed via `make switch`) allows getEnv to read from
  # the filesystem rather than the flake's git-tracked store copy.
  pianoteqSrc = builtins.path {
    path = "${builtins.getEnv "HOME"}/nix/nix-flakes/nixos-recording/sources/pianoteq_setup_v924.tar.xz";
    name = "pianoteq-setup-v924";
  };

  pianoteq = pkgs.stdenv.mkDerivation rec {
    pname = "pianoteq";
    version = "9.2.4";

    src = pianoteqSrc;

    # autoPatchelfHook rewrites the ELF interpreter and RPATH so the
    # proprietary binary can find Nix-provided shared libraries.
    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.makeWrapper
    ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.alsa-lib
      pkgs.libjack2
      pkgs.freetype
      pkgs.libGL
      pkgs.libxcb
      pkgs.glib
      pkgs.gtk3
      pkgs.cairo
      pkgs.pango
      pkgs.libpng
      pkgs.udev
      pkgs.zlib
      pkgs.fontconfig
    ];

    unpackPhase = ''
      tar xf $src
    '';

    installPhase = ''
      runHook preInstall

      mkdir -p $out/bin $out/share/{doc/pianoteq,applications}

      BASE="Pianoteq 9"

      # Standalone binary — the file itself contains a space in its name.
      cp "$BASE/x86-64bit/Pianoteq 9" $out/bin/Pianoteq
      chmod +x $out/bin/Pianoteq

      # Documentation
      cp -r "$BASE/README_LINUX.txt" "$BASE/Licence.rtf" $out/share/doc/pianoteq/
      cp -r "$BASE/Documentation" $out/share/doc/pianoteq/

      # Desktop entry
      cat > $out/share/applications/pianoteq.desktop <<'EOF'
      [Desktop Entry]
      Name=Pianoteq
      GenericName=Virtual Piano
      Comment=Physical modelling piano by Modartt
      Exec=Pianoteq
      Icon=audio-x-generic
      Terminal=false
      Type=Application
      Categories=AudioVideo;Audio;Music;
      EOF

      # --- VST3 plugin ---
      mkdir -p $out/share/vst3
      cp -r "$BASE/x86-64bit/Pianoteq 9.vst3" $out/share/vst3/

      # Patch the VST3 .so so autoPatchelfHook can fix its RPATH
      mkdir -p $out/lib
      chmod +w $out/share/vst3/Pianoteq\ 9.vst3/Contents/x86_64-linux/Pianoteq\ 9.so
      ln -s $out/share/vst3/Pianoteq\ 9.vst3/Contents/x86_64-linux/Pianoteq\ 9.so $out/lib/

      runHook postInstall
    '';

    meta = with lib; {
      description = "Pianoteq — physical modelling piano (standalone)";
      homepage = "https://www.modartt.com/pianoteq";
      license = licenses.unfree;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = sourceModels.binary;
      maintainers = [ ];
    };
  };

  # --- StemDeck helpers ---
  # Mirrors the upstream "one-shot" workflow (run.sh setup/start/stop/status)
  # but uses Nix-provided ffmpeg, uv, and git.  The repo is cloned once into
  # $HOME/.local/share/stemdeck; subsequent runs reuse it.

  stemdeckDir = "${config.home.homeDirectory}/.local/share/stemdeck";

  stemdeck = pkgs.writeShellApplication {
    name = "stemdeck";
    runtimeInputs = [
      pkgs.uv
      pkgs.ffmpeg
      pkgs.git
      pkgs.python312
      pkgs.chromium
      pkgs.curl
    ];
    text = ''
      STEMDECK_DIR="${stemdeckDir}"
      REPO="https://github.com/stemdeckapp/stemdeck"
      NIX_PYTHON="${pkgs.python312}/bin/python3.12"
      export UV_PYTHON="$NIX_PYTHON"
      PORT="''${PORT:-8000}"
      HOST="''${HOST:-0.0.0.0}"
      # Needed so PyPI wheels (numpy, torch, etc.) can find the C++ runtime.
      export LD_LIBRARY_PATH="${pkgs.stdenv.cc.cc.lib}/lib:$LD_LIBRARY_PATH"

      ensure_repo() {
        if [[ ! -d "$STEMDECK_DIR/.git" ]]; then
          echo "==> Cloning StemDeck into $STEMDECK_DIR"
          mkdir -p "$STEMDECK_DIR"
          git clone "$REPO" "$STEMDECK_DIR"
        fi
      }

      ensure_venv() {
        ensure_repo
        if [[ ! -x "$STEMDECK_DIR/.venv/bin/uvicorn" ]]; then
          echo "==> Running uv sync in $STEMDECK_DIR"
          cd "$STEMDECK_DIR"
          uv sync
        fi
      }

      case "''${1:-}" in
        setup)
          ensure_repo
          cd "$STEMDECK_DIR"
          echo "==> uv sync (using Nix Python $NIX_PYTHON)"
          uv sync
          echo ""
          echo "StemDeck ready.  Start with:  stemdeck start"
          ;;
        start)
          ensure_venv
          cd "$STEMDECK_DIR"
          mkdir -p "$STEMDECK_DIR/.run"
          # If already running, just open the browser.
          if curl -sf "http://127.0.0.1:$PORT/" >/dev/null 2>&1; then
            echo "server already running, opening browser"
            chromium --ozone-platform-hint=auto --app="http://127.0.0.1:$PORT/" &>/dev/null &
            disown
            exit 0
          fi
          export STEMDECK_PERSIST_LIBRARY="''${STEMDECK_PERSIST_LIBRARY:-1}"
          "$STEMDECK_DIR/.venv/bin/uvicorn" app.main:app \
              --host "$HOST" \
              --port "$PORT" \
              --timeout-graceful-shutdown 2 \
              >>"$STEMDECK_DIR/.run/uvicorn.log" 2>&1 &
          _PID=$!
          echo "waiting for server (pid $_PID)..."
          for _ in $(seq 1 30); do
            if curl -sf "http://127.0.0.1:$PORT/" >/dev/null 2>&1; then
              break
            fi
            sleep 1
          done
          if ! curl -sf "http://127.0.0.1:$PORT/" >/dev/null 2>&1; then
            echo "server failed to start — see $STEMDECK_DIR/.run/uvicorn.log"
            exit 1
          fi
          echo "opening http://127.0.0.1:$PORT/"
          chromium --ozone-platform-hint=auto --app="http://127.0.0.1:$PORT/" &>/dev/null &
          _CHROMIUM_PID=$!
          # When the browser window closes, stop the server.
          (
            while kill -0 "$_CHROMIUM_PID" 2>/dev/null; do
              sleep 2
            done
            sleep 1
            "$0" stop
          ) &>/dev/null &
          disown
          exit 0
          ;;
        stop)
          cd "$STEMDECK_DIR" 2>/dev/null || true
          pkill -f "uvicorn app.main:app" 2>/dev/null && echo "stopped" || echo "not running"
          rm -f "$STEMDECK_DIR/.run/uvicorn.pid" 2>/dev/null
          ;;
        status)
          if pgrep -f "uvicorn app.main:app" >/dev/null 2>&1; then
            echo "running"
          else
            echo "not running"
          fi
          ;;
        *)
          echo "usage: stemdeck {setup|start|stop|status}"
          echo ""
          echo "  setup   Clone the repo (if needed) and run uv sync."
          echo "  start   Start the StemDeck web UI on http://localhost:8000"
          echo "  stop    Stop a running instance."
          echo "  status  Check if StemDeck is running."
          exit 1
          ;;
      esac
    '';
  };

  # Wrap Bitwig so VCV Rack's CLAP/VST3 plugins can find libRack.so.
  bitwig-studio-wrapped = pkgs.symlinkJoin {
    name = "bitwig-studio";
    paths = [ bitwig-studio6-overridden ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/bitwig-studio \
        --set RACK_SYSTEM_DIR "${vcvrack-pro}/opt/vcvrack-pro" \
        --prefix LD_LIBRARY_PATH : "${vcvrack-pro}/opt/vcvrack-pro" \
        --prefix LD_LIBRARY_PATH : "${pkgs.yabridge}/lib"
    '';
  };

  # --- host-wine (nixpkgs' yabridge-patched wine; no Bottles, no shim) ---
  # pkgs.yabridge builds against wineWow64Packages.yabridge and bakes
  # WINELOADER="<that wine>/bin/wine" into yabridge-host.exe (postFixup
  # substituteInPlace), so the bridge needs no wrapper scripts and no env
  # vars.  We put the SAME wine build on PATH (home.packages) for
  # installers, winetricks, and recording-doctor.  The old wineloader /
  # wine-runtime-libs stack (Bottles-runner discovery + LD_LIBRARY_PATH
  # injection) is gone; see docs/host-wine-migration.md.

  # --- u-he plugins (proprietary, downloaded manually) ---
  # u-he blocks automated downloads.  Place each .tar.xz in sources/ and
  # run `make switch`.  The plugin installer extracts each tarball to
  # ~/.u-he/<Product>/ so the .so and Data/ live side-by-side (matching
  # the upstream install.sh behaviour).  VST3/CLAP bundles in ~/.vst3/
  # and ~/.clap/ symlink back to the .so in ~/.u-he/.
  #
  # Nix manages the shared-library dependencies via the uhe-dependencies
  # package (a GC root), and the uhe-install script patchelfs each .so
  # with the correct rpath so it finds those libraries at runtime.

  # All shared libraries that u-he plugins need at runtime.  Kept as a
  # separate derivation so adding it to home.packages prevents Nix from
  # garbage-collecting any of them.
  uhe-libs = [
    pkgs.stdenv.cc.cc.lib
    pkgs.alsa-lib
    pkgs.freetype
    pkgs.libGL
    pkgs.libX11
    pkgs.fontconfig
    pkgs.zlib
    pkgs.libxcb
    pkgs.libxcb-keysyms
    pkgs.libXrandr
    pkgs.libXcursor
    pkgs.libXcomposite
    pkgs.libXdamage
    pkgs.libXfixes
    pkgs.libXi
    pkgs.libxkbcommon
    pkgs.xcbutil
    pkgs.glib
    pkgs.gtk3
    pkgs.cairo
    pkgs.pango
    pkgs.libpng
  ];

  uhe-lib-path = pkgs.lib.makeLibraryPath uhe-libs;

  uhe-dependencies =
    pkgs.runCommand "uhe-dependencies"
      {
        # Each library becomes a runtime dependency of this derivation
        # (GC root when the package is in home.packages).
        buildInputs = uhe-libs;
      }
      ''
        mkdir -p $out
        # Emit the rpath string so the installer can pass it to patchelf.
        echo -n "${uhe-lib-path}" > $out/rpath
      '';

  # Shell script that installs u-he plugins to ~/.u-he/, patchelfs the
  # .so files, and creates VST3/CLAP symlinks.  Idempotent: skips
  # extraction if the .so already exists (but always re-patchelfs and
  # re-creates symlinks so rpath updates propagate on rebuild).
  #
  # For each plugin, you will need to create a license key text file as the
  # serial number input form that loads inside the plugin window does not work.
  # The pattern for the file name is com.u-he.<PluginName>.user.txt
  # Line 1 of this file should only contain the licenced basename
  # Line 2 of this file should only contain the serial number
  # If this file is properly constructed, the plugin should load with the
  # registration in place

  # Extra shared libraries that installer-managed binaries (sosci) link
  # against but cannot find through Bitwig's loader or nix-ld (which a
  # self-contained DAW binary bypasses).  Patched into DT_RUNPATH by
  # sosci-fixup below.
  sosci-libs = [
    pkgs.alsa-lib
    pkgs.stdenv.cc.cc.lib
    pkgs.curl
    pkgs.fontconfig
    pkgs.freetype
    pkgs.libglvnd
    pkgs.libx11
    pkgs.libxext
    pkgs.libxrender
  ];

  # patchRpath <file> — append the store-library runpath without clobbering
  # whatever the vendor set (Bitwig's own bundle dirs, u-he, etc.).  The
  # activation is idempotent and re-runs after every installer update.
  patchRpath = ''
    patchRpath() {
      local f="$1" existing newpath
      [ -f "$f" ] || return 0
      chmod u+w "$f" 2>/dev/null || true
      existing=$(patchelf --print-rpath "$f" 2>/dev/null || true)
      case ":$existing:" in
        *:"$SOSCI_HEAD":*) return 0 ;;  # our runpath already applied
      esac
      if [ -n "$existing" ]; then
        newpath="$existing:$SOSCI_RPATH"
      else
        newpath="$SOSCI_RPATH"
      fi
      patchelf --set-rpath "$newpath" "$f"
    }
  '';

  uhe-install = pkgs.writeShellApplication {
    name = "uhe-install";
    runtimeInputs = [
      pkgs.patchelf
      pkgs.gnutar
      pkgs.xz
    ];
    text = ''
      set -euo pipefail

      SOURCES_DIR="$HOME/nix/nix-flakes/nixos-recording/sources"
      LICENSE_DIR="$SOURCES_DIR/u-he-licenses"
      UHE_DIR="$HOME/.u-he"
      VST3_DIR="$HOME/.vst3"
      CLAP_DIR="$HOME/.clap"
      RPATH=$(cat ${uhe-dependencies}/rpath)

      install_plugin() {
        local tarball="$1"
        local tarball_prefix="$2"
        local product_dir="$3"
        local has_clap="$4"

        local tarball_path="$SOURCES_DIR/$tarball"
        local target_dir="$UHE_DIR/$product_dir"
        local so_file="$target_dir/$product_dir.64.so"

        if [ ! -f "$tarball_path" ]; then
          echo "  SKIP $product_dir: tarball not found at $tarball_path"
          # Still create symlinks if .so already exists from a prior install
          if [ -f "$so_file" ]; then
            echo "    (re-patchelfing and re-linking existing install)"
            patchelf --set-rpath "$RPATH" "$so_file"
            create_symlinks "$product_dir" "$has_clap"
          fi
          return
        fi

        # Extract only if the .so isn't already present.
        if [ -f "$so_file" ]; then
          echo "  $product_dir: already installed, re-patchelfing"
          patchelf --set-rpath "$RPATH" "$so_file"
        else
          echo "  Installing $product_dir from $tarball..."
          mkdir -p "$target_dir"
          # Extract to a temp dir, then copy the product subdirectory.
          tmpdir=$(mktemp -d)
          tar xf "$tarball_path" -C "$tmpdir"
          cp -r "$tmpdir/$tarball_prefix/$product_dir/"* "$target_dir/"
          rm -rf "$tmpdir"
          chmod +w "$so_file"
          patchelf --set-rpath "$RPATH" "$so_file"
        fi

        create_symlinks "$product_dir" "$has_clap"
      }

      create_symlinks() {
        local product_dir="$1"
        local has_clap="$2"
        local so_file="$UHE_DIR/$product_dir/$product_dir.64.so"

        # Remove any old home-manager symlinks that point into the Nix store
        # (followed by mkdir they would land in the read-only store).
        rm -rf "$VST3_DIR/$product_dir.vst3"
        rm -f  "$CLAP_DIR/$product_dir.clap"

        # VST3 bundle — the .vst3 directory contains Contents/x86_64-linux/<name>.so
        local vst3_bundle="$VST3_DIR/$product_dir.vst3/Contents/x86_64-linux"
        mkdir -p "$vst3_bundle"
        ln -sf "$so_file" "$vst3_bundle/$product_dir.so"

        # CLAP single-file bundle
        if [ "$has_clap" = "1" ]; then
          mkdir -p "$CLAP_DIR"
          ln -sf "$so_file" "$CLAP_DIR/$product_dir.clap"
        fi
      }

      # --- u-he license files (com.u-he.<variation>.user.txt) ---
      # The registration lives under ~/.u-he/<Product>/ — typically in
      # Support/, but location/casing varies by product and vintage
      # (plugin root, name variations, ...).  Keep authoritative copies
      # under sources/u-he-licenses/<Product>/ — mirroring the relative
      # path — so they survive any wipe/reinstall (sources/ is gitignored
      # AND off-loaded by sources-backup).  Runs BOTH ways on every
      # activation, never overwrites either side:
      #   install -> stash   (backs up hand-made keys on first run)
      #   stash   -> install (restores them after a fresh extraction)
      STASH_COUNT=0
      RESTORE_COUNT=0
      sync_uhe_licenses() {
        local product="$1"
        local root="$UHE_DIR/$product"
        local stash="$LICENSE_DIR/$product"
        local f rel dest_dir
        # Stash: every license key anywhere in the installed product tree.
        if [ -d "$root" ]; then
          while IFS= read -r f; do
            rel="''${f#"$root"/}"
            if [ ! -f "$stash/$rel" ]; then
              mkdir -p "$stash/$(dirname "$rel")"
              cp -p "$f" "$stash/$rel" \
                && { echo "    license stashed:  $product/$rel"; STASH_COUNT=$((STASH_COUNT + 1)); } \
                || echo "    WARN: could not stash $product/$rel (permissions? run as the user, not sudo)" >&2
            fi
          done < <(find "$root" -maxdepth 3 -type f -iname 'com.u-he*.user.txt' 2>/dev/null)
        fi
        # Restore: mirror the stash back to the same relative location.
        if [ -d "$stash" ] && [ -d "$root" ]; then
          while IFS= read -r f; do
            rel="''${f#"$stash"/}"
            dest_dir="$root/$(dirname "$rel")"
            if [ ! -f "$root/$rel" ]; then
              mkdir -p "$dest_dir"
              cp -p "$f" "$root/$rel" \
                && { echo "    license restored: $product/$rel"; RESTORE_COUNT=$((RESTORE_COUNT + 1)); } \
                || echo "    WARN: could not restore $product/$rel (root-owned plugin dir from the old sudo installs?)" >&2
            fi
          done < <(find "$stash" -maxdepth 3 -type f -iname 'com.u-he*.user.txt' 2>/dev/null)
        fi
      }

      # Catch keys dropped directly in ~/.u-he/ (no product dir).
      sync_uhe_root_licenses() {
        local f
        while IFS= read -r f; do
          if [ ! -f "$LICENSE_DIR/''${f##*/}" ]; then
            mkdir -p "$LICENSE_DIR"
            cp -p "$f" "$LICENSE_DIR/" \
              && { echo "    license stashed:  ''${f##*/} (loose in ~/.u-he)"; STASH_COUNT=$((STASH_COUNT + 1)); }
          fi
        done < <(find "$UHE_DIR" -maxdepth 1 -type f -iname 'com.u-he*.user.txt' 2>/dev/null)
      }

      echo "== u-he plugin installer =="
      mkdir -p "$UHE_DIR" "$VST3_DIR" "$CLAP_DIR"

      install_plugin "Diva_148_16519_Linux.tar.xz"       "Diva-16519"     "Diva"        "1"
      install_plugin "Repro_113_16797_Linux.tar.xz"      "Repro-1-16797"  "Repro-1"     "1"
      install_plugin "Satin_133_15721_Linux.tar.xz"      "Satin-15721"    "Satin"       "1"
      install_plugin "Twangstrom_102_16742_Linux.tar.xz" "Twangstrom-16742" "Twangstrom"  "1"
      install_plugin "Uhbik_200_19684_Linux.tar.xz"      "Uhbik-19684"    "Uhbik"       "0"

      # Licenses for every installed product dir (plus anything already
      # stashed, so a wiped ~/.u-he gets restored on the next activation).
      for p in "$UHE_DIR"/*/ "$LICENSE_DIR"/*/; do
        [ -d "$p" ] || continue
        sync_uhe_licenses "$(basename "$p")"
      done
      sync_uhe_root_licenses

      if [ "''${STASH_COUNT:-0}" -eq 0 ] && [ "''${RESTORE_COUNT:-0}" -eq 0 ] && [ ! -d "$LICENSE_DIR" ]; then
        echo "  NOTE: no com.u-he.*.user.txt license keys found under $UHE_DIR —"
        echo "        if your keys live elsewhere, check: find ~/.u-he -iname '*user.txt'"
        echo "        (per-plugin registration may instead live in ~/.config/U-He or"
        echo "        be baked into Support/ with a different name; see docs)"
      fi

      echo "== Done. Plugin dirs: $UHE_DIR =="
      ls -1 "$UHE_DIR" 2>/dev/null || true
    '';
  };

  # --- osci-render / sosci installer fixups (see packages/osci-installer.nix) ---
  # The installer writes mutable artifacts outside the store:
  #   ~/.local/bin/osci-render, ~/.local/bin/sosci        (standalone apps)
  #   ~/.vst3/sosci.vst3/…/sosci.so                      (Bitwig plugin)
  # These need DT_RUNPATH pointing at nixpkgs libraries — Bitwig loads
  # plugins through its own loader and does not inherit nix-ld, and
  # nix-ld only covers binaries using /lib/ld-linux explicitly.  This
  # runs after every activation, so installer self-updates are re-fixed
  # automatically.  No-op when the artifacts are absent.
  sosci-install-fixup = pkgs.writeShellApplication {
    name = "sosci-install-fixup";
    runtimeInputs = [ pkgs.patchelf ];
    text = ''
      SOSCI_RPATH="${lib.makeLibraryPath sosci-libs}"
      SOSCI_HEAD="$(echo "$SOSCI_RPATH" | cut -d: -f1)"
      ${patchRpath}

      for f in \
        "$HOME"/.vst3/sosci.vst3/Contents/x86_64-linux/*.so \
        "$HOME"/.vst3/osci-render.vst3/Contents/x86_64-linux/*.so \
        "$HOME"/.vst3/osci-render-instrument.vst3/Contents/x86_64-linux/*.so \
        "$HOME"/.local/bin/sosci \
        "$HOME"/.local/bin/osci-render
      do
        [ -e "$f" ] && [ ! -d "$f" ] || continue
        patchRpath "$f"
      done
    '';
  };

  # --- osci-installer / sosci (paid license) ---
  # sosci's premium binaries cannot be fetched reproducibly by Nix: the
  # release CDN requires an activation token issued after license-key entry.
  # So Nix ships the official installer (the binary sits in
  # nixos-recording/sources/, same convention as pianoteq/vcvrack).  Run
  # osci-installer once to activate your license and install sosci (its
  # binary and sosci.vst3 land in the directories the installer prompts
  # for); rerunning it later refreshes/updates the install.
  osci-installer-src = builtins.path {
    path = "${builtins.getEnv "HOME"}/nix/nix-flakes/nixos-recording/sources/osci-installer";
    name = "osci-installer";
  };

  osci-installer = pkgs.callPackage ./packages/osci-installer.nix {
    src = osci-installer-src;
  };

  # --- Bitwig backup/restore (rclone → wasabi S3) ---
  # Paired scripts sharing the bucket layout under
  # wasabi:sideffectstudios/Bitwig Studio (+/.BitwigStudio); see
  # packages/bitwig-{backup,restore}.nix.
  bitwig-backup = pkgs.callPackage ./packages/bitwig-backup.nix { };

  bitwig-restore = pkgs.callPackage ./packages/bitwig-restore.nix { };

  # Smoke-test script for this stack; run after every switch and whenever a
  # wine or yabridge update lands.  See scripts/doctor.sh.
  recording-doctor = pkgs.callPackage ./packages/recording-doctor.nix { };

  # Windows-installer front-end for the host-wine prefix: extracts zips, runs
  # the installer with the yabridge-patched wine, then yabridgectl sync +
  # doctor in one go.  Successor of install-to-bottles.  See scripts/wine-install.sh.
  wine-install = pkgs.callPackage ./packages/wine-install.nix { };

  # rclone wasabi backup/restore for the two mutable-state roots this stack
  # owns: ~/.wine and the flake's sources/.  Same additive semantics as
  # bitwig-backup/bitwig-restore (which they are modeled on).
  wine-backup = pkgs.callPackage ./packages/wine-backup.nix { };
  wine-restore = pkgs.callPackage ./packages/wine-restore.nix { };
  sources-backup = pkgs.callPackage ./packages/sources-backup.nix { };
  sources-restore = pkgs.callPackage ./packages/sources-restore.nix { };
in
{
  options.recording.bitwig = {
    channel = lib.mkOption {
      type = lib.types.enum [
        "stable"
        "beta"
      ];
      default = "stable";
      description = ''
        Which Bitwig Studio build to install.
        "stable": fetch the .deb from bitwig.com with version + hash
        (the classic method, works for released versions).
        "beta": install the locally downloaded beta .deb from the
        flake's sources/ dir — required since 6.2 betas moved to
        token-secured download URLs that fetchurl cannot follow.
      '';
    };

    version = lib.mkOption {
      type = lib.types.str;
      default = "6.1.10";
      example = "6.1.8";
      description = ''
        Stable Bitwig version. Only used when channel = "stable".
        Bump together with hash: make bitwig-hash VERSION=x.y.z
      '';
    };

    hash = lib.mkOption {
      type = lib.types.str;
      default = "sha256-wuqS79fO4w73tslFrNhVB5fYHlEzKpdhzAlFPg8R16s=";
      description = ''
        nix hash of the stable .deb. Only used when channel = "stable".
      '';
    };

    betaDeb = lib.mkOption {
      type = lib.types.str;
      default = "bitwig-studio-6.2-beta-1.deb";
      description = ''
        File name (relative to the flake's sources/ dir) of the manually
        downloaded beta .deb. Only used when channel = "beta". The package
        version is derived from the file name by stripping the
        bitwig-studio- prefix and .deb suffix.
      '';
    };
  };

  config = {
    home.packages = [
      pianoteq
      bitwig-studio-wrapped
      pkgs.neural-amp-modeler-lv2
      pkgs.yabridgectl
      stemdeck
      vcvrack-pro
      # The exact wine pkgs.yabridge bakes into yabridge-host.exe — installers
      # and the bridge use one identical build (bin/wine, wineboot, winecfg,
      # wineserver on PATH).
      pkgs.wineWow64Packages.yabridge
      # Works unmodified now: plain winetricks derives wine/wineserver from the
      # wine on PATH — the wrapper indirection was the only reason
      # bottle-winetricks existed.
      pkgs.winetricks
      uhe-dependencies # GC root — keeps all u-he shared libraries alive
      uhe-install # installer script (run manually or via activation)
      osci-installer # license-activating installer/updater for sosci
      bitwig-backup # rclone push of ~/Bitwig Studio + ~/.BitwigStudio to S3
      bitwig-restore # additive restore (per-project/presets/all) from that backup
      wine-backup # rclone push of ~/.wine to S3 (quiesces wineserver first)
      wine-restore # additive restore of ~/.wine from S3
      sources-backup # rclone push of sources/ (proprietary installers +
      sources-restore # u-he licenses) — the un-gitignored-data safety net
      recording-doctor # post-switch smoke tests for all of the above
      wine-install
      # wine-install.sh <setup.exe|zip> — host-wine front-end
      # (extracts, installs, yabridgectl sync, doctor)
      pkgs.innoextract # unpack Inno Setup installers (Scaler/Valhalla-class)
      # without running them:
      #   innoextract -e -I app <setup.exe> -o /tmp/x
      # X11/Wayland window diagnostics for the host-wine + yabridge stack.
      # The Scaler 3 input saga (see docs/host-wine-migration.md) needed these
      # repeatedly via `nix-shell -p xdotool`; installing them declaratively
      # keeps them on PATH for recording-doctor-style debugging.  xwininfo/xprop
      # are the post-xorg-split top-level names in the pinned nixpkgs.
      pkgs.xdotool # getwindowfocus / windowactivate / search / type
      pkgs.xwininfo # xwininfo -root -tree : window geometry + hierarchy
      pkgs.xprop # WM_CLASS / _NET_WM_WINDOW_TYPE of a given window id
    ];

    xdg.desktopEntries.stemdeck = {
      name = "StemDeck";
      genericName = "Stem Separator";
      comment = "Local AI-powered audio stem separation";
      exec = "stemdeck start";
      icon = "audio-x-generic";
      terminal = false;
      categories = [
        "AudioVideo"
        "Audio"
        "Music"
      ];
      type = "Application";
    };

    xdg.desktopEntries.pianoteq = {
      name = "Pianoteq";
      genericName = "Virtual Piano";
      comment = "Physical modelling piano by Modartt";
      exec = "Pianoteq";
      icon = "audio-x-generic";
      terminal = false;
      categories = [
        "AudioVideo"
        "Audio"
        "Music"
      ];
      type = "Application";
    };

    xdg.desktopEntries.vcvrack-pro = {
      name = "VCV Rack Pro";
      genericName = "Virtual Modular Synthesizer";
      comment = "Professional virtual modular synthesizer by VCV";
      exec = "RackPro";
      icon = "vcvrack-pro";
      terminal = false;
      categories = [
        "AudioVideo"
        "Audio"
        "Music"
      ];
      type = "Application";
    };

    # Symlink CLAP and VST3 bundles into user plugin directories so Bitwig
    # (and other DAWs) can discover them.
    home.file = {
      ".clap/VCV Rack 2.clap".source = "${vcvrack-pro}/share/clap/VCV Rack 2.clap";
      ".vst3/VCV Rack 2.vst3".source = "${vcvrack-pro}/share/vst3/VCV Rack 2.vst3";
      ".vst3/Pianoteq 9.vst3".source = "${pianoteq}/share/vst3/Pianoteq 9.vst3";

      # yabridge wineloader entry REMOVED (was: ".local/bin/wineloader.sh"):
      # nixpkgs' yabridge bakes its own WINELOADER into yabridge-host.exe.

      # Symlink yabridge chainloaders into ~/.local/share/yabridge/ so
      # yabridgctl can find them (it scans this directory by default).
      # Note: nixpkgs puts the .so files directly in $out/lib/, not $out/lib/yabridge/.
      ".local/share/yabridge/libyabridge-chainloader-vst2.so".source =
        "${pkgs.yabridge}/lib/libyabridge-chainloader-vst2.so";
      ".local/share/yabridge/libyabridge-chainloader-vst3.so".source =
        "${pkgs.yabridge}/lib/libyabridge-chainloader-vst3.so";
      ".local/share/yabridge/libyabridge-chainloader-clap.so".source =
        "${pkgs.yabridge}/lib/libyabridge-chainloader-clap.so";

      # The actual plugin libraries that the chainloaders dlopen().
      # The chainloader searches for these next to yabridge-host.exe.
      ".local/share/yabridge/libyabridge-vst2.so".source = "${pkgs.yabridge}/lib/libyabridge-vst2.so";
      ".local/share/yabridge/libyabridge-vst3.so".source = "${pkgs.yabridge}/lib/libyabridge-vst3.so";
      ".local/share/yabridge/libyabridge-clap.so".source = "${pkgs.yabridge}/lib/libyabridge-clap.so";

      # WINE-side host executables for Windows VST bridging.
      ".local/share/yabridge/yabridge-host.exe".source = "${pkgs.yabridge}/bin/yabridge-host.exe";
      ".local/share/yabridge/yabridge-host.exe.so".source = "${pkgs.yabridge}/bin/yabridge-host.exe.so";
    };

    # Install u-he plugins to ~/.u-he/<Product>/ (mutable, writable) and
    # create VST3/CLAP symlinks pointing there.  The installer is
    # idempotent: skips extraction if the .so already exists, but always
    # re-patchelfs and re-creates symlinks so rpath updates propagate.
    home.activation.installUhePlugins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${uhe-install}/bin/uhe-install
    '';

    home.activation.sosciInstallFixup = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${sosci-install-fixup}/bin/sosci-install-fixup
    '';

    # No WINELOADER/WINEPREFIX environment here anymore, deliberately:
    #   * yabridge resolves wine via the WINELOADER path baked into
    #     yabridge-host.exe by the nixpkgs build — no env needed;
    #   * the prefix is the wine default (~/.wine), which wineboot, winetricks,
    #     wine-install.sh and recording-doctor all rely on.
    # (The old environment.d + sessionVariables blocks pointed everything at
    # the Bottles VST-Plugins-Default prefix; see docs/host-wine-migration.md.)
  };
}
