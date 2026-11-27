# wine-install.sh — Windows-installer front-end for the host-wine prefix
# (~/.wine), successor of install-to-bottles.nix.
#
# Deliberately does NOT put wine / yabridgectl / recording-doctor in
# runtimeInputs: the script must exercise the *real user environment*
# (same design as recording-doctor) so that "wine on PATH" checks mean
# what they say after a switch.  Only its own utilities go in there.
# See scripts/wine-install.sh and docs/host-wine-migration.md.
{
  lib,
  writeShellApplication,
  coreutils,
  gnugrep,
  findutils,
  unzip,
}:
writeShellApplication {
  name = "wine-install.sh";
  runtimeInputs = [
    coreutils
    gnugrep
    findutils
    unzip
  ];
  text = builtins.readFile ../scripts/wine-install.sh;
  meta = {
    description = "Run a Windows installer (exe or zip) in the host-wine prefix, then yabridge-sync and smoke-test";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
