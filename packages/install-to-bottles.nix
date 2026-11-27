# install-to-bottles.sh — Windows-installer front-end for the VST bottle.
#
# Deliberately does NOT put wineloader.sh / yabridgectl / recording-doctor
# in runtimeInputs: the script must exercise the *real user environment*
# (same as recording-doctor's design) so that "on PATH" checks mean what
# they say after a switch.  Only its own utilities go in there.
{
  lib,
  writeShellApplication,
  coreutils,
  gnugrep,
}:
writeShellApplication {
  name = "install-to-bottles.sh";
  runtimeInputs = [
    coreutils
    gnugrep
  ];
  text = builtins.readFile ../scripts/install-to-bottles.sh;
  meta = {
    description = "Run a Windows installer inside the Bottles VST prefix, then yabridge-sync and smoke-test";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
