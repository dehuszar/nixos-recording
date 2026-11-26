# bitwig-restore — inverse of packages/bitwig-backup.nix (keep the
# BASE/paths in sync between the two).  Additive restore from
# wasabi:sideffectstudios/Bitwig Studio: it never deletes local files.  By
# default anything that already exists locally is SKIPPED (rclone
# --ignore-existing); --force overwrites local files that differ from the
# backup (rclone's normal size/mtime comparison still skips identical ones).
#
#   bitwig-restore [-n] [-f] ls [subdir]      list backup contents + mtimes
#   bitwig-restore [-n] [-f] project <folder> one folder under Projects/
#   bitwig-restore [-n] [-f] projects         all of Projects/
#   bitwig-restore [-n] [-f] library          all of Library/ (Presets,
#                                             .settings, Impulses, Samples,
#                                             Templates)
#   bitwig-restore [-n] [-f] presets          Library/Presets only
#   bitwig-restore [-n] [-f] extensions       Extensions/ only
#   bitwig-restore [-n] [-f] all              entire "Bitwig Studio" folder,
#                                             recursively
#   bitwig-restore [-n] [-f] meta             ~/.BitwigStudio app metadata
#   -n / --dry-run    show what would be copied, change nothing
#   -f / --force      overwrite differing local files instead of skipping
{
  lib,
  writeShellApplication,
  rclone,
}:
writeShellApplication {
  name = "bitwig-restore";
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
    usage: bitwig-restore [-n|--dry-run] [-f|--force] COMMAND [arg]

      ls [subdir]        list backup contents (mtimes); no subdir = both roots,
                         e.g. "ls Projects" to find project folder names
      project <folder>   restore one folder from Projects/ (exact name as
                         shown by: bitwig-restore ls Projects)
      projects           restore all of Projects/
      library            restore all of Library/ (Presets, .settings,
                         Impulses, Samples, Templates)
      presets            restore Library/Presets only
      extensions         restore Extensions/ only
      all                restore the entire "Bitwig Studio" folder, recursively
      meta               restore ~/.BitwigStudio (app metadata/settings)

    Restore is additive: local files are never deleted.  Existing local
    files are skipped unless -f/--force is given (with -f, files identical
    to the backup are still skipped).  -n/--dry-run changes nothing.
    EOF
    }

    dry_run=0
    force=0
    command=""
    proj_name=""
    sub_path=""

    while [ "$#" -gt 0 ]; do
      case "$1" in
        -n|--dry-run) dry_run=1 ;;
        -f|--force) force=1 ;;
        -h|--help) usage; exit 0 ;;
        ls)
          command="ls"
          if [ "$#" -ge 2 ]; then
            case "$2" in
              -*) ;;
              *) sub_path="$2"; shift ;;
            esac
          fi
          ;;
        project)
          command="project"
          if [ "$#" -lt 2 ]; then
            echo "project: missing folder name" >&2; usage; exit 1
          fi
          proj_name="$2"; shift
          ;;
        projects|library|presets|extensions|all|meta) command="$1" ;;
        *) echo "unknown argument: $1" >&2; usage; exit 1 ;;
      esac
      shift
    done

    if [ -z "$command" ]; then
      echo "no command given" >&2; usage; exit 1
    fi

    # Build transfer options: default is additive-and-skip-existing;
    # --force drops the skip so differing local files get overwritten.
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
      echo "==> restoring $remote -> $local_dir (''${opts[*]:-})"
      rclone copy "$remote" "$local_dir" ''${opts[@]+"''${opts[@]}"} -v
    }

    list_root() {
      local path="$1"
      local dirs files
      # lsl only lists FILES, and a Bitwig backup root contains nothing but
      # folders (Projects/, Presets/, ...), so show dirs first, then files.
      echo "== $path/ (sub-folders) =="
      dirs=$(rclone lsf "$path/" --dirs-only)
      if [ -z "$dirs" ]; then
        echo "  (none — prefix empty or not found)"
      else
        printf '%s\n' "$dirs" | sed 's/^/  /'
      fi
      # lsl has no --files-only in this rclone version, but it never lists
      # directories anyway; --max-depth 1 keeps it to this level only.
      files=$(rclone lsl "$path" --max-depth 1 | sort -k2 | tail -20)
      if [ -n "$files" ]; then
        echo "  -- files at this level, most recent 20 (size, mtime) --"
        printf '%s\n' "$files" | sed 's/^/  /'
      fi
      echo
    }

    case "$command" in
      ls)
        if [ -n "$sub_path" ]; then
          list_root "$BASE/$sub_path"
        else
          list_root "$BASE"
          list_root "$REMOTE_META"
          echo "hint: drill down with e.g. 'bitwig-restore ls Projects';"
          echo "      if the prefixes look empty, verify the top-level layout with:"
          echo "      AWS_PROFILE=wasabi rclone lsf wasabi:sideffectstudios/ --dirs-only"
        fi
        ;;
      project)
        src="$BASE/Projects/$proj_name/"
        if ! rclone lsf "$src" >/dev/null 2>&1; then
          echo "not found in backup: Projects/$proj_name" >&2
          echo "available projects:" >&2
          rclone lsf "$BASE/Projects" >&2 || true
          exit 1
        fi
        restore "$src" "$LOCAL_DATA/Projects/$proj_name"
        ;;
      projects)   restore "$BASE/Projects" "$LOCAL_DATA/Projects" ;;
      library)    restore "$BASE/Library" "$LOCAL_DATA/Library" ;;
      presets)    restore "$BASE/Library/Presets" "$LOCAL_DATA/Library/Presets" ;;
      extensions) restore "$BASE/Extensions" "$LOCAL_DATA/Extensions" ;;
      all)      restore "$BASE" "$LOCAL_DATA" ;;
      meta)     restore "$REMOTE_META" "$LOCAL_META" ;;
    esac

    echo "done."
  '';
}
