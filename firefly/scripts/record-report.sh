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

# limit_report — after a verdict row is appended: whether the repair limit is
# reached now (gate-checks.mjs limit). A return that does not stand is
# recorded as a `failed` dispatch row after its verdict, so the reading is
# provisional until that row is on record. A limit that cannot be read is said
# as not checked.
limit_report() {
  local kind value
  command -v node >/dev/null 2>&1 || return 0
  while IFS=$'\t' read -r kind value; do
    case "$kind" in
      limit) echo "$value: a further repair round is recorded only with --release; provisional until a failed dispatch row of a return that does not stand is on record" >&2 ;;
      unchecked) echo "not checked: $value" >&2 ;;
    esac
  done < <(node "$SELF_DIR/gate-checks.mjs" limit "$repo_root" "$change" 2>/dev/null || true)
}

# evidence_report — after an observation row is appended: the evidence
# directory of the change where Git does not ignore it, so raw run output can
# be committed with the change. `firefly new` writes the ignore file; a change
# that predates it is named and left to its project.
evidence_report() {
  local files bytes
  git -C "$repo_root" check-ignore -q -- "$CHANGE_DIR/evidence/.probe" && return 0
  [[ -d "$CHANGE_DIR/evidence" ]] || return 0
  files="$(find "$CHANGE_DIR/evidence" -type f | wc -l | tr -d ' ')"
  bytes="$(du -sh "$CHANGE_DIR/evidence" 2>/dev/null | cut -f1)"
  echo "evidence/ is not ignored by Git: $files files, $bytes; raw run output can be committed with the change" >&2
}

# observe_report — after the observation rows of a call are appended, at most
# two lines on standard error: a verifier with no `sent` verifier dispatch row
# of its name in this ledger — observed in a sub-worktree, the row is in the
# ledger of the target baseline — and an evidence directory Git does not
# ignore. The rows of a file given with --from share one observer, so the
# ledger is read once.
observe_report() {
  if [[ "${observer:-}" == verifier:* ]]; then
    set_ledger_if_any
    ledger_has_dispatch '' verifier "${observer#verifier:}" sent ||
      echo "no sent dispatch for verifier ${observer#verifier:} in this ledger: an observation follows its dispatch; observed in a sub-worktree, the dispatch row is in the ledger of the target baseline" >&2
  fi
  evidence_report
}
