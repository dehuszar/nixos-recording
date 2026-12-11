# Maintenance helpers for the nixos-recording flake.
#
# All targets here act on this flake only; run them from this directory.

.PHONY: sources-prefetch bitwig-hash doctor lint

# --- Proprietary sources ----------------------------------------------------
#
# Installer blobs for gated/paid software live in ./sources/ (gitignored).
# Modartt uses expiring session-scoped download URLs, so the Pianoteq
# tarball must be downloaded by hand; sources-prefetch prints the hash to
# paste into home-module.nix (pianoteqSrc).

sources/pianoteq_setup_v924.tar.xz:
	@echo "Download pianoteq_setup_v924.tar.xz from modartt.com:"
	@echo "  https://www.modartt.com/download?file=pianoteq_setup_v924.tar.xz"
	@echo "then place it in sources/ and rerun: make sources-prefetch"
	@exit 1

sources-prefetch: sources/pianoteq_setup_v924.tar.xz
	nix-prefetch-url file://$<

# --- Bitwig version bump ----------------------------------------------------
#
# home-module.nix pins bitwig-studio6 via overrideAttrs.  Prefer the
# immutable archive URL (downloads.bitwig.com) over the bitwig.com
# redirector so the pinned src can never silently change contents.
# Only applies to channel = "stable"; betas are token-secured and install
# from sources/ instead (recording.bitwig.channel = "beta", see
# docs/bitwig-upgrade.md).
# Usage: make bitwig-hash VERSION=6.1.8

bitwig-hash:
	@test -n "$(VERSION)" || { echo "usage: make bitwig-hash VERSION=x.y.z"; exit 1; }
	curl -fsSL "https://downloads.bitwig.com/$(VERSION)/bitwig-studio-$(VERSION).deb" \
		-o /tmp/bitwig-studio-$(VERSION).deb
	@echo "hash: $$(nix hash file /tmp/bitwig-studio-$(VERSION).deb)"
	@echo "update version + hash in home-module.nix (bitwig-studio6-overridden)"

# --- Smoke tests --------------------------------------------------------------

doctor:
	nix build --impure '.#recording-doctor'
	./result/bin/recording-doctor

# --- Pre-switch checks --------------------------------------------------------
# writeShellApplication shellcheck-gates every drv at build time; catch
# findings here instead of behind an em-dash commitBuffer crash in the
# builder.  (Inline text = '' blocks in home-module.nix are not covered;
# keep quoted strings free of leading ~ there too.)

lint:
	@shellcheck scripts/*.sh && echo "shellcheck: all scripts clean"
