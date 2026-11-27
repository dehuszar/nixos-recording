# bottle-winetricks.sh — run winetricks against the VST bottle using the
# same Bottles runner as wineloader.sh/yabridge.  See scripts/*.sh header
# for why plain `WINE=wineloader.sh winetricks` fails.
#
# winetricks is a direct dependency of this wrapper (unlike recording-doctor,
# this script execs it rather than probing for it).
{
  lib,
  writeShellApplication,
  winetricks,
  coreutils,
  gnused,
  gnugrep,
}:
writeShellApplication {
  name = "bottle-winetricks.sh";
  runtimeInputs = [
    winetricks
    coreutils
    gnused
    gnugrep
  ];
  text = builtins.readFile ../scripts/bottle-winetricks.sh;
  meta = {
    description = "Run winetricks against the Bottles VST prefix using the yabridge runner";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
