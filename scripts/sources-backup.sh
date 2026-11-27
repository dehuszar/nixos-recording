#!/usr/bin/env bash
# sources-backup — push the nixos-recording flake's sources/ dir (proprietary
# installer blobs + u-he license stashes; gitignored, so this bucket copy is
# the ONLY off-machine backup of them) to wasabi S3.  Counterpart of
# scripts/sources-restore.sh; keep SOURCES_DIR/BASE in sync between them.
#
#   sources-backup                 back up everything
#   sources-backup -n | --dry-run  show what would be copied, change nothing
#
# Uploads use `rclone copy --update` (same semantics as bitwig-backup):
# additive, never deletes remote files.  Nix wiring:
# ../packages/sources-backup.nix.

set -u

SOURCES_DIR="$HOME/nix/nix-flakes/nixos-recording/sources"
BASE="wasabi:sideffectstudios/nixos-recording-sources"
export AWS_PROFILE=wasabi

usage() {
  cat <<'EOF'
usage: sources-backup [-n|--dry-run]

  Backs up ~/nix/nix-flakes/nixos-recording/sources (installers, license
  files, everything gitignored in there) to
  wasabi:sideffectstudios/nixos-recording-sources.  Additive; the remote
  keeps older versions of updated installers.
EOF
}

dry_run=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    -n|--dry-run) dry_run=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

if [ ! -d "$SOURCES_DIR" ]; then
  echo "error: $SOURCES_DIR not found" >&2
  exit 1
fi

opts=()
if [ "$dry_run" -eq 1 ]; then
  opts+=(--dry-run)
fi

echo "==> backing up $SOURCES_DIR -> $BASE (${opts[*]:-})"
rclone copy "$SOURCES_DIR" "$BASE" --update ${opts[@]+"${opts[@]}"} -v

echo "done.  restore on a fresh machine with: sources-restore all"
