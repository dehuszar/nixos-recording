# wine-restore — additive rclone restore of ~/.wine from
# wasabi:sideffectstudios/.wine (inverse of packages/wine-backup.nix;
# keep the BASE in sync).  Kills wineserver before touching the prefix.
# See scripts/wine-restore.sh and docs/host-wine-migration.md.
{
  lib,
  writeShellApplication,
  rclone,
  procps,
}:
writeShellApplication {
  name = "wine-restore";
  runtimeInputs = [
    rclone
    procps # pgrep (wineserver liveness check)
  ];
  text = builtins.readFile ../scripts/wine-restore.sh;
  meta = {
    description = "Restore the host-wine prefix (~/.wine) from the wasabi S3 bucket";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
