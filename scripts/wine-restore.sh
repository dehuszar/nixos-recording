#!/usr/bin/env bash
# wine-restore — inverse of scripts/wine-backup.sh (keep the BASE in sync).
# Additive restore of ~/.wine from wasabi:sideffectstudios/.wine: it never
# deletes local files.  By default anything that already exists locally is
# SKIPPED (rclone --ignore-existing); --force overwrites local files that
# differ from the backup (identical ones are still skipped).
#
#   wine-restore [-n] [-f] ls            list backup root + sizes/mtimes
#   wine-restore [-n] [-f] all           restore the entire prefix
#   -n / --dry-run    show what would be copied, change nothing
#   -f / --force      overwrite differing local files instead of skipping
#
# Like wine-backup, wineserver is killed first: restoring under a live
# prefix guarantees a corrupted registry mix.  Nix wiring:
# ../packages/wine-restore.nix.

set -u

BASE="wasabi:sideffectstudios/.wine"
LOCAL="$HOME/.wine"
export AWS_PROFILE=wasabi

usage() {
  cat <<'EOF'
usage: wine-restore [-n|--dry-run] [-f|--force] COMMAND

  ls           list the backup (sizes, mtimes)
  all          restore the entire ~/.wine prefix backup

Restore is additive: local files are never deleted.  Existing local
files are skipped unless -f/--force is given (with -f, files identical
to the backup are still skipped).  -n/--dry-run changes nothing.
Kills any running wineserver before touching the prefix.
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
    ls|all) command="$1" ;;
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

case "$command" in
  ls)
    echo "== $BASE (sub-folders) =="
    rclone lsf "$BASE/" --dirs-only || { echo "  (prefix empty or not found)"; exit 1; }
    echo "  -- largest files (size, mtime) --"
    rclone lsl "$BASE" 2>/dev/null | sort -nr | head -20 || true
    ;;
  all)
    if command -v wineserver >/dev/null; then
      if wineserver -v >/dev/null 2>&1 || pgrep -x wineserver >/dev/null 2>&1; then
        echo "==> quiescing prefix: wineserver -k"
        wineserver -k 2>/dev/null || true
        sleep 1
      fi
    fi
    mkdir -p "$LOCAL"
    echo "==> restoring $BASE -> $LOCAL (${opts[*]:-})"
    rclone copy "$BASE" "$LOCAL" ${opts[@]+"${opts[@]}"} -v
    echo
    echo "next: wine --version (restarts wineserver), then yabridgectl sync"
    echo "      if Bitwig stops finding plugins."
    ;;
esac

echo "done."
