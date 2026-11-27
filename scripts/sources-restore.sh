#!/usr/bin/env bash
# sources-restore — inverse of scripts/sources-backup.sh (keep
# SOURCES_DIR/BASE in sync).  Additive restore of the nixos-recording
# sources/ dir from wasabi:sideffectstudios/nixos-recording-sources.
# Intended for a fresh machine: after restoring, `make switch` picks the
# blobs up again (the flake reads sources/ via builtins.getEnv "HOME").
#
#   sources-restore [-n] [-f] ls    list backup contents + sizes/mtimes
#   sources-restore [-n] [-f] all   restore the whole sources dir
#   sources-restore [-n] [-f] u-he-licenses   just the license stash
#   -n / --dry-run    show what would be copied, change nothing
#   -f / --force      overwrite differing local files instead of skipping
#
# Nix wiring: ../packages/sources-restore.nix.

set -u

SOURCES_DIR="$HOME/nix/nix-flakes/nixos-recording/sources"
BASE="wasabi:sideffectstudios/nixos-recording-sources"
export AWS_PROFILE=wasabi

usage() {
  cat <<'EOF'
usage: sources-restore [-n|--dry-run] [-f|--force] COMMAND

  ls              list the backup (top level + largest files)
  all             restore the entire sources/ dir
  u-he-licenses   restore only the u-he license stash
                  (sources-backup may not have run since they were added)

Restore is additive: local files are never deleted.  Existing local
files are skipped unless -f/--force is given.  -n/--dry-run changes
nothing.  Afterwards: cd ~/nix/nixos-config && make switch.
EOF
}

dry_run=0
force=0
command=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -n|--dry-run) dry_run=1 ;;
    -f|--force) force=1 ;;
    -h|--help) usage; exit 0 ;;
    ls|all|u-he-licenses) command="$1" ;;
    *) echo "unknown argument: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

if [ -z "$command" ]; then
  echo "no command given" >&2
  usage
  exit 1
fi

opts=()
if [ "$force" -eq 0 ]; then
  opts+=(--ignore-existing)
fi
if [ "$dry_run" -eq 1 ]; then
  opts+=(--dry-run)
fi

restore() {
  local remote="$1" local_dir="$2"
  mkdir -p "$local_dir"
  echo "==> restoring $remote -> $local_dir (${opts[*]:-})"
  rclone copy "$remote" "$local_dir" ${opts[@]+"${opts[@]}"} -v
}

case "$command" in
  ls)
    echo "== $BASE (sub-folders) =="
    rclone lsf "$BASE/" --dirs-only || { echo "  (prefix empty or not found)"; exit 1; }
    echo "  -- largest files (size, mtime) --"
    rclone lsl "$BASE" 2>/dev/null | sort -nr | head -20 || true
    ;;
  all)
    restore "$BASE" "$SOURCES_DIR"
    ;;
  u-he-licenses)
    if ! rclone lsf "$BASE/u-he-licenses/" >/dev/null 2>&1; then
      echo "not found in backup: u-he-licenses/" >&2
      echo "available:" >&2
      rclone lsf "$BASE/" --dirs-only >&2 || true
      exit 1
    fi
    restore "$BASE/u-he-licenses" "$SOURCES_DIR/u-he-licenses"
    ;;
esac

echo "done.  if new blobs landed, re-run: make switch"
