# wine-backup — rclone push of ~/.wine to wasabi:sideffectstudios/.wine
# (inverse counterpart of packages/wine-restore.nix; keep the BASE in sync).
# Quiesces wineserver before copying so the registry hives are consistent.
# See scripts/wine-backup.sh and docs/host-wine-migration.md.
{
  lib,
  writeShellApplication,
  rclone,
  procps,
}:
writeShellApplication {
  name = "wine-backup";
  runtimeInputs = [
    rclone
    procps # pgrep (wineserver liveness check)
  ];
  text = builtins.readFile ../scripts/wine-backup.sh;
  meta = {
    description = "Back up the host-wine prefix (~/.wine) to the wasabi S3 bucket";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
