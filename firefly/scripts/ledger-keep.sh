#!/usr/bin/env bash
# ledger-keep — keep the progress ledger recoverable from this repository.
#
# The ledger (.superpowers/sdd/progress.md) is ignored by Git on purpose, so a
# lost or overwritten copy has no history to come back from. Every write to
# it is stored as a blob in the object store, and one ref per working tree is
# moved to that blob with a reflog entry: the reflog keeps the earlier blobs
# reachable, for as long as Git keeps reflog entries. Nothing is added to the
# index, the worktree or any commit, and the ledger stays ignored. The
# recorder calls this after each row it appends to the ledger.
#
# Exit 0 kept, listed or restored; 1 when the ledger cannot be kept; 2 on
# misuse.
#
# Usage: ledger-keep [<progress.md>] [<message>]
#          Keep one copy of the ledger and print its blob. The path defaults
#          to the ledger of the working tree the command runs in.
#        ledger-keep --list [<progress.md>]
#          The kept copies, newest first, each as "<n> <blob> <message>".
#        ledger-keep --restore <n> [<progress.md>]
#          Write copy <n> back over the ledger, as a whole and as it was kept.

set -uo pipefail

ref=''
ledger=''

refuse() {
  echo "ledger-keep: $1" >&2
  exit 2
}

usage() {
  sed -n 's/^# \{0,1\}//p' "${BASH_SOURCE[0]}" | sed -n '15,24p'
}

# resolve [<progress.md>] — the ref is one per working tree: the ledger is one
# per working tree, and a linked worktree has its own Git directory. The key
# is that directory's name, hashed, so it holds no slash and names no host.
resolve() {
  local root git_dir
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || refuse 'not inside a Git repository'
  git_dir="$(git rev-parse --absolute-git-dir 2>/dev/null)" || refuse 'cannot find the Git directory'
  ref="refs/firefly/ledger/$(printf '%s\n' "$git_dir" | git hash-object --stdin | cut -c1-12)"
  ledger="${1:-$root/.superpowers/sdd/progress.md}"
}

# kept — the kept copies, newest first, one "<n> <blob> <message>" per line.
# The reflog file is read as it is: `git reflog show` walks commits, and this
# ref points at blobs. A line is "<old> <new> <who> <when>\t<message>".
kept() {
  local log
  log="$(git rev-parse --git-path "logs/$ref")"
  [[ -f "$log" ]] || return 0
  awk '{
    line[NR] = $2 " " substr($0, index($0, "\t") + 1)
  } END {
    for (i = NR; i > 0; i--) print NR - i, line[i]
  }' "$log"
}

case "${1:-}" in
  ''|--help|-h)
    [[ $# -eq 0 || ( $# -eq 1 && "$1" == @(--help|-h) ) ]] || refuse 'usage: ledger-keep [--list | --restore <n>] [<progress.md>] [<message>]'
    [[ $# -eq 0 ]] || { usage; exit 0; }
    ;;
  --list)
    [[ $# -le 2 ]] || refuse 'usage: ledger-keep --list [<progress.md>]'
    resolve "${2:-}"
    if [[ -z "$(kept)" ]]; then
      echo "ledger-keep: no kept copy of $ledger yet"
      exit 0
    fi
    echo "kept copies of $ledger, newest first:"
    kept | while read -r copy blob message; do
      printf '  %s %s %s\n     read: git show %s\n     restore: ledger-keep --restore %s %s\n' \
        "$copy" "$blob" "$message" "$blob" "$copy" "$ledger"
    done
    exit 0
    ;;
  --restore)
    [[ $# -ge 2 && $# -le 3 ]] || refuse 'usage: ledger-keep --restore <n> [<progress.md>]'
    resolve "${3:-}"
    # A lost ledger is the case this is for: the file need not exist, only
    # its directory.
    [[ -d "$(dirname "$ledger")" ]] || mkdir -p "$(dirname "$ledger")" || refuse "cannot create $(dirname "$ledger")"
    blob="$(kept | awk -v copy="$2" '$1 == copy { print $2; exit }')"
    [[ -n "$blob" ]] || refuse "no kept copy $2 of $ledger"
    tmp="$(mktemp "$(dirname "$ledger")/.ledger-restore.XXXXXX")" || exit 1
    if ! git cat-file blob "$blob" > "$tmp"; then rm -f "$tmp"; exit 1; fi
    # The ledger keeps its mode when there is one; a new one gets a redirect's.
    if [[ -f "$ledger" ]]; then
      chmod "$(stat -c '%a' "$ledger" 2>/dev/null || stat -f '%Lp' "$ledger")" "$tmp"
    else
      chmod "$(printf '%o' "$(( 0666 & ~(8#$(umask)) ))")" "$tmp"
    fi
    mv -f "$tmp" "$ledger"
    echo "restored $ledger from copy $2 ($blob)"
    exit 0
    ;;
esac

[[ $# -le 2 ]] || refuse 'usage: ledger-keep [<progress.md>] [<message>]'
resolve "${1:-}"
[[ -f "$ledger" ]] || { echo "ledger-keep: no ledger at $ledger" >&2; exit 1; }
blob="$(git hash-object -w -- "$ledger")" || { echo "ledger-keep: cannot store $ledger" >&2; exit 1; }
# core.logAllRefUpdates is turned on for this one update: Git logs only
# branches, remotes, notes and HEAD by default, and a custom ref keeps a
# reflog file but no entries without it. The reflog is what keeps the
# earlier copies reachable.
git -c core.logAllRefUpdates=true update-ref --create-reflog "$ref" "$blob" -m "${2:-ledger write}" ||
  { echo "ledger-keep: cannot keep $ledger under $ref" >&2; exit 1; }
printf '%s\n' "$blob"
