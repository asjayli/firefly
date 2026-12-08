#!/usr/bin/env bash
# shellcheck disable=SC2154
# What the commands every entry goes through reconcile beside their own work,
# printed on standard error by open.mjs --hook: the check happens because the
# command ran, not because someone remembered it. Sourced by firefly-record.sh.

# report <function> — one reconciliation, in a subshell of its own: a report
# is there to be read, never to fail the command that made it.
report() {
  ( "$@" ) || true
}

# report_open <options...> — open.mjs --hook on standard error. A report that
# cannot be made says so in its one line. A value goes as one `--name=value`
# word: given apart, a value that opens with a dash would be read as an option.
report_open() {
  if command -v node >/dev/null 2>&1; then
    node "$SELF_DIR/open.mjs" "--root=$repo_root" "$@" >&2 || true
  else
    echo "open: unavailable: node is not on PATH" >&2
  fi
}

# entry_report — before a mandate row or a ready decision is appended: what
# else is open (a mandate: the change or the mandate being recorded is left
# out of what else), or whether the packages are still the ones the joint
# review judged and the task package holds together (a ready decision).
entry_report() {
  case "$subcommand" in
    mandate)
      if [[ -n "${change:-}" ]]; then report_open --hook mandate "--change=$change"
      else report_open --hook mandate "--mandate=$id"; fi
      ;;
    ready) report_open --hook ready "--change=$change" "--spec=$spec" "--tasks=$tasks" ;;
  esac
}

# exit_report — after a finish-gate row is appended: the task items of the
# change still unticked, and a rework that came back more than once.
exit_report() {
  local scope
  if [[ "$BINDING" == mandate:* ]]; then scope=("--mandate=$BINDING_ID"); else scope=("--change=$BINDING_ID"); fi
  report_open --hook gate "--decision=$decision" "${scope[@]}"
}
