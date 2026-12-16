#!/usr/bin/env bash
# shellcheck disable=SC2154  # tmp_dir, RECORD and the helpers come from the caller
# The recorder's behaviour, sourced by tests/test-runtime-scripts.sh in the
# place where it was written: it reuses that file's RECORD, SNAPSHOT,
# REVIEW_PACKAGE, tmp_dir, tree_digest, rows, output_has and the lib.sh
# assertions. Every refusal has its own case in recorder-guards.sh; this file
# is what a valid call writes, and where.

test_record() {
  local repo="$tmp_dir/record" change=openspec/changes/c1 ledger=.superpowers/sdd/progress.md
  local first snapshot spec_version dirty_spec before out status
  mkdir -p "$repo/$change/specs/x" "$repo/$change/evidence"
  printf '## Why\n\nW\n' > "$repo/$change/proposal.md"
  printf '## 1. Group\n\n- [ ] 1.1 do\n' > "$repo/$change/tasks.md"
  printf '#### Scenario: owner recovers (S-1)\n' > "$repo/$change/specs/x/spec.md"
  printf 'evidence line\n' > "$repo/$change/evidence/e1.txt"
  git -C "$repo" init -q
  git -C "$repo" config user.email "test@example.com"
  git -C "$repo" config user.name "firefly Test"
  git -C "$repo" add -A
  git -C "$repo" commit -qm base
  cd "$repo" || exit 1

  # --help works before and after the subcommand's options (a "--*" branch
  # placed before it would swallow the flag).
  output_has "$("$RECORD" observe --help)" 'Usage: firefly record <subcommand>'
  output_has "$("$RECORD" observe --change c1 --help)" 'Rejected with exit 3:'
  echo "ok record --help is honored after the subcommand and after options"

  # row_has <file> <n> <text> — the n-th data row of <file> contains <text>.
  row_has() {
    local row
    row="$(rows "$1" | sed -n "${2}p")"
    if [[ -z "$row" || "$row" != *"$3"* ]]; then
      echo "FAIL: row $2 of $1 lacks: $3" >&2
      echo "       got: $row" >&2
      exit 1
    fi
  }

  # rejected <exit> <group> <message> <args...> — the call exits with <exit>,
  # prints the message, and leaves every file below the repository as it was.
  rejected() {
    local want="$1" group="$2" message="$3" after
    shift 3
    before="$(tree_digest .)"
    status=0
    out="$("$RECORD" "$@" 2>&1)" || status=$?
    after="$(tree_digest .)"
    if [[ "$status" -ne "$want" || "$out" != *"firefly record: $message"* || "$before" != "$after" ]]; then
      echo "FAIL: $group case: exit $status, $([[ "$before" == "$after" ]] && echo 'nothing written' || echo 'FILES CHANGED'): $out" >&2
      exit 1
    fi
    echo "negative: rejected ($group: $message)"
  }

  # Every subcommand writes its carrier.
  "$RECORD" mandate --change c1 --id M-1 --objective "Recover the export" --effects "edit src/" --terminal "verified candidate" > /dev/null
  assert_contains "$change/proposal.md" '## Mandate'
  row_has "$change/proposal.md" 1 '| M-1 | Recover the export | edit src/ | verified candidate |'
  echo "ok record mandate --change appends under ## Mandate of proposal.md"

  "$RECORD" mandate --global --id M-g --objective "Investigate" --effects "none" --terminal "findings" > /dev/null
  assert_contains "$ledger" '## Mandates'
  row_has "$ledger" 1 '| M-g | Investigate | none | findings |'
  echo "ok record mandate --global appends under ## Mandates of the progress record"

  spec_version="$("$SNAPSHOT" --spec c1)"
  assert_eq "$(git rev-parse "HEAD:$change/specs" | cut -c1-12)" "$spec_version"
  snapshot="$("$SNAPSHOT" worktree)"
  "$RECORD" observe --change c1 --scenario S-1 --check file-content --result fail --observer verifier:amy \
    --candidate "$snapshot" --spec "$spec_version" --evidence "$change/evidence/e1.txt" --note "chrome 120, 1280x720" > /dev/null
  first="$(rows "$change/verification.md")"
  output_has "$first" " | $snapshot | spec:$spec_version | verifier:amy | no | chrome 120, 1280x720 | fail | $change/evidence/e1.txt |"
  assert_eq 1 "$(rows "$change/verification.md" | wc -l)"
  echo "ok record observe: fail with evidence; candidate equals the snapshot taken before the write; spec is the spec package version (the tree of specs/) while the specs are clean"

  assert_eq "$snapshot" "$("$SNAPSHOT" worktree)"
  echo "ok record observe: the snapshot taken after the write still equals the recorded candidate"

  "$RECORD" observe --change c1 --scenario S-1 --check retry --result unverified --observer implementer:dan --implemented-by-observer \
    --candidate "$snapshot" --spec "$spec_version" --note "implementer's own run" > /dev/null
  assert_eq 2 "$(rows "$change/verification.md" | wc -l)"
  assert_eq "$first" "$(rows "$change/verification.md" | sed -n 1p)"
  row_has "$change/verification.md" 2 "| implementer:dan | yes | implementer's own run | unverified |  |  |"
  echo "ok record observe: a second call appends a row and leaves the first row unchanged"

  printf '#### Scenario: owner recovers (S-1)\n\n- edited\n' > "$change/specs/x/spec.md"
  old_snapshot="$snapshot"
  touch later-implementation.txt
  snapshot="$("$SNAPSHOT" worktree)"
  dirty_spec="$("$SNAPSHOT" --spec c1)"
  [[ "$dirty_spec" =~ ^wt:[0-9a-f]{12}$ && "$dirty_spec" != "wt:$spec_version" ]] || { echo "FAIL: dirty spec version is $dirty_spec" >&2; exit 1; }
  "$RECORD" observe --change c1 --scenario S-1 --check ui --result not-applicable --observer reviewer:bo --rule "no UI change" \
    --candidate "$snapshot" --spec "$dirty_spec" --note "no UI in this change" > /dev/null
  row_has "$change/verification.md" 3 " | $snapshot | spec:$dirty_spec | reviewer:bo | no | no UI in this change | not-applicable |  | no UI change |"
  echo "ok record observe: spec is the spec package version with its wt: prefix while the specs have uncommitted changes; not-applicable carries its rule"
  "$RECORD" observe --change c1 --scenario S-1 --check delayed --result pass --observer verifier:amy \
    --candidate "$old_snapshot" --spec "$spec_version" --evidence "$change/evidence/e1.txt" --note "rerun after the commit" > /dev/null
  row_has "$change/verification.md" 4 " | $old_snapshot | spec:$spec_version | verifier:amy | no | rerun after the commit | pass |"

  "$RECORD" ready --change c1 --spec 111111111111 --tasks 222222222222 --reviewer rev --verdict ACCEPT --note "both packages pass" > /dev/null
  assert_contains "$change/tasks.md" '## Ready decision'
  assert_contains "$change/tasks.md" '| Time | Spec version | Tasks version | Reviewer | Verdict | Note |'
  first="$(rows "$change/tasks.md")"
  output_has "$first" '| 111111111111 | 222222222222 | rev | ACCEPT | both packages pass |'
  "$RECORD" ready --change c1 --spec 111111111111 --tasks 333333333333 --reviewer rev --verdict REVISE > /dev/null
  assert_eq 2 "$(rows "$change/tasks.md" | wc -l)"
  assert_eq "$first" "$(rows "$change/tasks.md" | sed -n 1p)"
  row_has "$change/tasks.md" 2 '| 333333333333 | rev | REVISE |'
  # A decision on versions firefly snapshot cannot have printed is no decision.
  rejected 2 ready "invalid spec version: 1111111 (expected what firefly snapshot prints" ready --change c1 --spec 1111111 --tasks 222222222222 --reviewer rev --verdict ACCEPT
  rejected 2 ready "invalid tasks version: t (expected what firefly snapshot prints" ready --change c1 --spec 111111111111 --tasks t --reviewer rev --verdict ACCEPT
  echo "ok record ready appends under ## Ready decision of tasks.md; a second call appends, never rewrites; a version firefly snapshot cannot print is refused"

  # A verdict follows the sent dispatch of the same package, role and name.
  "$RECORD" dispatch --change c1 --package pkg-a --role reviewer --agent rev1 --status sent --reason "review of pkg-a" > /dev/null
  # A verifier and an implementer too. An implementer names its task group,
  # and is dispatched once the Preflight section of the progress record states
  # the classification of the baseline.
  printf '\n## Preflight\n\n- **Classification**: clean\n' >> "$ledger"
  "$RECORD" dispatch --change c1 --package pkg-b --role verifier --agent rev2 --status sent > /dev/null
  "$RECORD" dispatch --change c1 --package pkg-c --role implementer --agent rev3 --status sent --work 1 --worktree "$PWD" > /dev/null
  "$RECORD" verdict --change c1 --package pkg-a --reviewer rev1 --role reviewer --scenarios "S-1,S-2" --verdict REVISE \
    --reservation "unverified-item:file content not checked:touches-required=yes" \
    --reservation "non-blocking-finding:two status maps:touches-required=no" > /dev/null
  row_has "$ledger" 5 '| pkg-a | rev1 | reviewer | S-1,S-2 | REVISE | unverified-item: file content not checked (touches-required: yes); non-blocking-finding: two status maps (touches-required: no) |'
  "$RECORD" verdict --change c1 --package pkg-b --reviewer rev2 --role verifier --scenarios S-1 --verdict ACCEPT \
    --reservation "uncovered-input:very large file:touches-required=no" > /dev/null
  row_has "$ledger" 6 '| pkg-b | rev2 | verifier | S-1 | ACCEPT | uncovered-input: very large file (touches-required: no) |'
  "$RECORD" verdict --change c1 --package pkg-c --reviewer rev3 --role implementer --scenarios S-1 --verdict INSUFFICIENT_EVIDENCE > /dev/null
  # Only an acceptance owes the list, so it is the one verdict recorded as
  # "none" when there is no reservation.
  row_has "$ledger" 7 '| implementer | S-1 | INSUFFICIENT_EVIDENCE |  |'
  echo "ok record verdict: REVISE with two reservations; ACCEPT with a non-touching one; an empty list is recorded as none"

  for status in sent returned failed; do
    "$RECORD" dispatch --change c1 --package pkg-a --role reviewer --agent rev1 --status "$status" --reason "round $status" > /dev/null
  done
  row_has "$ledger" 5 '| pkg-a | reviewer | rev1 | sent | round sent |'
  row_has "$ledger" 6 '| pkg-a | reviewer | rev1 | returned | round returned |'
  row_has "$ledger" 7 '| pkg-a | reviewer | rev1 | failed | round failed |'
  echo "ok record dispatch sent / returned / failed"

  "$RECORD" budget --change c1 --round 1 --scenario S-1 --progress no --implementer dan --note "symptom unchanged" > /dev/null
  "$RECORD" budget --change c1 --round 2 --scenario S-1 --progress yes --note "failure now reproducible" > /dev/null
  # The note of a budget row opens with the change the row is bound to.
  row_has "$ledger" 11 '| 1 | S-1 | no | dan | change: c1; symptom unchanged |'
  row_has "$ledger" 12 '| 2 | S-1 | yes |  | change: c1; failure now reproducible |'
  echo "ok record budget progress no / yes"

  "$RECORD" gate --change c1 --decision wait --required "local-tests" --dispatches waiting --condition "local-tests:waiting:run-7" --note "suite still running" > /dev/null
  row_has "$ledger" 13 '| wait | local-tests | local-tests=waiting (evidence: run-7) | no | waiting | change: c1; suite still running |'
  "$RECORD" gate --global --id M-g --decision complete --required "cause" --dispatches clear --condition "cause:verified:notes.md" > /dev/null
  row_has "$ledger" 14 '| complete | cause | cause=verified (evidence: notes.md) | no | clear | mandate: M-g |'
  echo "ok record gate: bound to its change in the note, or with --global --id to a mandate the ledger holds"

  for section in '## Mandates' '## Review verdicts' '## Review dispatches' '## Repair budget' '## Finish gates'; do
    assert_contains "$ledger" "$section"
  done
  assert_eq "" "$(git status --porcelain -- .superpowers)"
  echo "ok record: the progress record holds its four sections and stays out of git status"

  # A hand-written note below a table (the minutes pointer) stays below it:
  # the next row goes right after the table, inside it.
  printf '\nMinutes: openspec/think/2026-11-24-export.md\n' >> "$change/proposal.md"
  "$RECORD" mandate --change c1 --id M-2 --objective "Second" --effects "none" --terminal "report" > /dev/null
  mandate_rows="$(sed -n '/^## Mandate/,/^Minutes:/p' "$change/proposal.md" | rows /dev/stdin)"
  output_has "$(printf '%s\n' "$mandate_rows" | sed -n 1p)" '| M-1 |'
  output_has "$(printf '%s\n' "$mandate_rows" | sed -n 2p)" '| M-2 | Second | none | report |'
  assert_eq "Minutes: openspec/think/2026-11-24-export.md" "$(sed -n '/^Minutes:/,$p' "$change/proposal.md")"
  echo "ok record: a note below the table stays below it; new rows land inside the table"

  # Rejections: exit 3, then exit 2, each one writing nothing.
  rejected 3 verdict "ACCEPT cannot carry a reservation that touches required behavior" \
    verdict --change c1 --package pkg-d --reviewer rev1 --role reviewer --scenarios S-1 --verdict ACCEPT --reservation "unverified-item:x:touches-required=yes"
  rejected 2 observe "invalid result: maybe" observe --change c1 --scenario S-1 --check k --result maybe --observer verifier:a
  rejected 2 observe "evidence is required for observe when result is pass" observe --change c1 --scenario S-1 --check k --result pass --observer verifier:a
  rejected 2 observe "evidence is required for observe when result is fail" observe --change c1 --scenario S-1 --check k --result fail --observer verifier:a
  rejected 2 observe "invalid evidence:" observe --change c1 --scenario S-1 --check k --result pass --observer verifier:a --evidence "$change/evidence/missing.txt"
  rejected 2 observe "rule is required for observe when result is not-applicable" observe --change c1 --scenario S-1 --check k --result not-applicable --observer verifier:a
  rejected 2 observe "invalid observer role: owner" observe --change c1 --scenario S-1 --check k --result unverified --observer owner:a
  rejected 2 observe "invalid observer: amy" observe --change c1 --scenario S-1 --check k --result unverified --observer amy
  rejected 2 observe "scenario is required for observe" observe --change c1 --check k --result unverified --observer verifier:a
  rejected 2 observe "invalid change: nope" observe --change nope --scenario S-1 --check k --result unverified --observer verifier:a
  rejected 2 observe "candidate is required for observe" observe --change c1 --scenario S-1 --check k --result unverified --observer verifier:a
  rejected 2 observe "spec is required for observe" observe --change c1 --scenario S-1 --check k --result unverified --observer verifier:a --candidate "$snapshot"
  rejected 2 verdict "invalid verdict: MAYBE" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict MAYBE
  rejected 2 verdict "invalid role: owner" verdict --change c1 --package p --reviewer r --role owner --scenarios S-1 --verdict REVISE
  rejected 2 verdict "invalid reservation: bogus-kind:x:touches-required=no" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict REVISE --reservation "bogus-kind:x:touches-required=no"
  rejected 2 verdict "invalid reservation: unverified-item:x:touches-required=maybe" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict REVISE --reservation "unverified-item:x:touches-required=maybe"
  rejected 2 verdict "invalid reservation: unverified-item::touches-required=no" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict REVISE --reservation "unverified-item::touches-required=no"
  rejected 2 verdict "invalid reservation: unverified-item:x" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict REVISE --reservation "unverified-item:x"
  rejected 2 verdict "package is required for verdict" verdict --change c1 --reviewer r --role reviewer --scenarios S-1 --verdict REVISE
  rejected 2 verdict "invalid option for verdict: --note" verdict --change c1 --package p --reviewer r --role reviewer --scenarios S-1 --verdict REVISE --note n
  rejected 2 ready "invalid verdict: MAYBE" ready --change c1 --spec a --tasks b --reviewer r --verdict MAYBE
  rejected 2 ready "verdict is required for ready" ready --change c1 --spec a --tasks b --reviewer r
  rejected 2 dispatch "invalid status: pending" dispatch --change c1 --package p --role reviewer --agent a --status pending
  rejected 2 dispatch "invalid role: owner" dispatch --change c1 --package p --role owner --agent a --status sent
  rejected 2 dispatch "invalid option for dispatch: --round" dispatch --change c1 --package p --role reviewer --agent a --status sent --round 1
  rejected 2 budget "invalid round: 0" budget --change c1 --round 0 --scenario S-1 --progress no --note n
  rejected 2 budget "invalid progress: maybe" budget --change c1 --round 1 --scenario S-1 --progress maybe --note n
  rejected 2 budget "note is required for budget" budget --change c1 --round 1 --scenario S-1 --progress no
  rejected 2 mandate "invalid usage: --change and --global are mutually exclusive" mandate --change c1 --global --id a --objective o --effects e --terminal t
  rejected 2 mandate "change is required for mandate" mandate --id a --objective o --effects e --terminal t
  rejected 2 usage "unknown subcommand: bogus" bogus
  rejected 2 usage "invalid usage: --scenario given more than once" observe --change c1 --scenario S-1 --scenario S-2 --check k --result unverified --observer verifier:a
}

test_record
