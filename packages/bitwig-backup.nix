# bitwig-backup — push ~/Bitwig Studio and ~/.BitwigStudio to the wasabi S3
# bucket (inverse counterpart of packages/bitwig-restore.nix; keep the
# BASE/paths in sync between the two).
#
#   bitwig-backup                back up everything (~/Bitwig Studio + meta)
#   bitwig-backup data           entire ~/Bitwig Studio folder
#   bitwig-backup library        ~/Bitwig Studio/Library (Presets, .settings,
#                                Impulses, Samples, Templates)
#   bitwig-backup presets        ~/Bitwig Studio/Library/Presets
#   bitwig-backup extensions     ~/Bitwig Studio/Extensions
#   bitwig-backup meta           ~/.BitwigStudio
#   -n | --dry-run               show what would be copied, change nothing
#
# Uploads use `rclone copy --update` (the original bkupBitwig semantics):
# additive, never deletes remote files, and never overwrites a remote file
# that is newer than its local counterpart.
{
  lib,
  writeShellApplication,
  rclone,
}:
writeShellApplication {
  name = "bitwig-backup";
  runtimeInputs = [ rclone ];
  text = ''
    # (writeShellApplication sets errexit/nounset/pipefail)
    BASE="wasabi:sideffectstudios/Bitwig Studio"
    REMOTE_META="wasabi:sideffectstudios/.BitwigStudio"
    LOCAL_DATA="$HOME/Bitwig Studio"
    LOCAL_META="$HOME/.BitwigStudio"
    export AWS_PROFILE=wasabi

    usage() {
      cat <<'EOF'
    usage: bitwig-backup [-n|--dry-run] [all|data|library|presets|extensions|meta]

      all (default)  back up ~/Bitwig Studio and ~/.BitwigStudio
      data           back up ~/Bitwig Studio only
      library        back up ~/Bitwig Studio/Library only
                     (Presets, .settings, Impulses, Samples, Templates)
      presets        back up ~/Bitwig Studio/Library/Presets only
      extensions     back up ~/Bitwig Studio/Extensions only
      meta           back up ~/.BitwigStudio only
      -n, --dry-run  show what would be copied; change nothing
    EOF
    }

    dry_run=0
    target="all"
    while [ "$#" -gt 0 ]; do
      case "$1" in
        -n|--dry-run) dry_run=1 ;;
        -h|--help) usage; exit 0 ;;
        all|data|library|presets|extensions|meta) target="$1" ;;
        *) echo "unknown argument: $1" >&2; usage; exit 1 ;;
      esac
      shift
    done

    opts=()
    if [ "$dry_run" -eq 1 ]; then
      opts+=(--dry-run)
    fi

    backup_dir() {
      local local_path="$1" remote="$2"
      if [ ! -d "$local_path" ]; then
        echo "SKIP: $local_path does not exist"
        return 0
      fi
      echo "==> backing up $local_path -> $remote (''${opts[*]:-})"
      rclone copy "$local_path" "$remote" --update ''${opts[@]+"''${opts[@]}"} -v
    }

    case "$target" in
      all)
        backup_dir "$LOCAL_DATA" "$BASE"
        backup_dir "$LOCAL_META" "$REMOTE_META"
        ;;
      data)       backup_dir "$LOCAL_DATA" "$BASE" ;;
      library)    backup_dir "$LOCAL_DATA/Library" "$BASE/Library" ;;
      presets)    backup_dir "$LOCAL_DATA/Library/Presets" "$BASE/Library/Presets" ;;
      extensions) backup_dir "$LOCAL_DATA/Extensions" "$BASE/Extensions" ;;
      meta)       backup_dir "$LOCAL_META" "$REMOTE_META" ;;
    esac

    echo "done."
  '';
}
