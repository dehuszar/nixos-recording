#!/usr/bin/env bash
# wine-backup — push ~/.wine (the host-wine prefix) to the wasabi S3 bucket
# (inverse counterpart of scripts/wine-restore.sh; keep the BASE in sync).
#
#   wine-backup                 back up the whole prefix
#   wine-backup -n | --dry-run  show what would be copied, change nothing
#
# Uploads use `rclone copy --update` (same semantics as bitwig-backup):
# additive, never deletes remote files, never overwrites a remote file that
# is newer than its local counterpart.
#
# Consistency: a LIVE prefix can have torn registry hives (wineserver keeps
# dirty state in RAM), so wineserver is killed first — the next wine/yabridge
# spawn restarts it transparently.  Nix wiring: ../packages/wine-backup.nix.

set -u

BASE="wasabi:sideffectstudios/.wine"
LOCAL="$HOME/.wine"
export AWS_PROFILE=wasabi

usage() {
  cat <<'EOF'
usage: wine-backup [-n|--dry-run]

  Backs up ~/.wine (entire prefix: registry, drive_c installs, everything
  nix does NOT manage) to wasabi:sideffectstudios/.wine.  Additive; the
  remote keeps history of deleted-local files.  Kills any running
  wineserver first for a consistent snapshot.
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

if [ ! -d "$LOCAL/drive_c" ]; then
  echo "error: no prefix at $LOCAL (run: wineboot -i) — nothing to back up" >&2
  exit 1
fi

if command -v wineserver >/dev/null; then
  if wineserver -v >/dev/null 2>&1 || pgrep -x wineserver >/dev/null 2>&1; then
    echo "==> quiescing prefix: wineserver -k"
    wineserver -k 2>/dev/null || true
    sleep 1
  fi
fi

opts=()
if [ "$dry_run" -eq 1 ]; then
  opts+=(--dry-run)
fi

echo "==> backing up $LOCAL -> $BASE (${opts[*]:-})"
rclone copy "$LOCAL" "$BASE" --update ${opts[@]+"${opts[@]}"} -v

echo "done.  restore with: wine-restore all"
