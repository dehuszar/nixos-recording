# sources-restore — additive rclone restore of the flake's sources/ dir
# from wasabi:sideffectstudios/nixos-recording-sources (inverse of
# packages/sources-backup.nix; keep the paths in sync).  For fresh-machine
# setup: restore blobs, then `make switch`.
# See scripts/sources-restore.sh and docs/host-wine-migration.md.
{
  lib,
  writeShellApplication,
  rclone,
}:
writeShellApplication {
  name = "sources-restore";
  runtimeInputs = [ rclone ];
  text = builtins.readFile ../scripts/sources-restore.sh;
  meta = {
    description = "Restore nixos-recording sources/ (installers, u-he licenses) from the wasabi S3 bucket";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
