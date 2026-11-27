# sources-backup — rclone push of the flake's sources/ dir (proprietary
# installer blobs + u-he license stash; gitignored, so this is their only
# off-machine copy) to wasabi:sideffectstudios/nixos-recording-sources.
# Inverse counterpart of packages/sources-restore.nix; keep the paths in sync.
# See scripts/sources-backup.sh and docs/host-wine-migration.md.
{
  lib,
  writeShellApplication,
  rclone,
}:
writeShellApplication {
  name = "sources-backup";
  runtimeInputs = [ rclone ];
  text = builtins.readFile ../scripts/sources-backup.sh;
  meta = {
    description = "Back up nixos-recording sources/ (installers, u-he licenses) to the wasabi S3 bucket";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
