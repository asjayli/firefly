#!/usr/bin/env bash
# Step 5 of test-open.sh: the lines the commands of an entry print beside their
# own work, through the hooks of open.mjs. The repository, the recorder, the
# snapshot command, the capture and pkg helpers and the assert_* helpers come
# from the sourcing test, which has changed into the repository.
# shellcheck disable=SC2154

# at_most_five <stderr file> — a report never runs past five lines.
at_most_five() {
  if [[ "$(wc -l < "$1" | tr -d ' ')" -gt 5 ]]; then
    echo "FAIL: a report of more than five lines: $(cat "$1")" >&2
    exit 1
  fi
}

# 5. The hooks. A mandate row reconciles what else is open, on standard error;
#    standard output and the exit code stay the command's own.
out="$("$RECORD" mandate --global --id inv-3 --objective "Third" --effects "read-only" --terminal "cause returned" 2> "$err")"
assert_eq 'recorded mandate in .superpowers/sdd/progress.md' "$out"
assert_contains "$err" 'env: backend=ok openspec=initialized config=ok keeps='
assert_contains "$err" 'change export: open — a mandate row is newer than the last finish gate'
# The mandate being recorded is not among what else is open.
assert_not_contains "$err" 'inv-3'
at_most_five "$err"
# Nor is a change whose mandate is recorded again.
out="$("$RECORD" mandate --change import --id import-delivery-2 --objective "Deliver import again" --effects "edit src/" --terminal "accepted candidate" 2> "$err")"
assert_eq 'recorded mandate in openspec/changes/import/proposal.md' "$out"
assert_not_contains "$err" 'change import:'
assert_contains "$err" 'change export: open'
at_most_five "$err"
echo "ok hook mandate: standard error carries what else is open; stdout and the exit code stay the recorder's"

# A ready decision is told whether its packages are still the current ones
# and whether the task package holds together.
tasks_now="$(pkg --tasks import)"
out="$("$RECORD" ready --change import --spec "$spec_i" --tasks "$tasks_now" --reviewer rev --verdict ACCEPT 2> "$err")"
assert_eq 'recorded ready in openspec/changes/import/tasks.md' "$out"
assert_contains "$err" "package: recorded $spec_i/$tasks_now; current $spec_i/${tasks_now#wt:} — the same"
assert_contains "$err" 'structure: errors=0 warnings=0'
at_most_five "$err"
out="$("$RECORD" ready --change import --spec "$spec_i" --tasks 000000000000 --reviewer rev --verdict REVISE 2> "$err")"
assert_contains "$err" "package: recorded $spec_i/000000000000; current $spec_i/${tasks_now#wt:} — DIFFERENT: this decision is historical the moment it is written"
# A map row for a scenario the specs do not carry: the task package no longer
# holds together, and the hook names where.
sed -i "/^| 1 | S-001 (T1) |/a | 1 | S-009 (T9) | verifier | T9 | $spec_i | integrated | integrated candidate | nothing |" openspec/changes/import/tasks.md
tasks_now="$(pkg --tasks import)"
out="$("$RECORD" ready --change import --spec "$spec_i" --tasks "$tasks_now" --reviewer rev --verdict ACCEPT 2> "$err")"
assert_eq 'recorded ready in openspec/changes/import/tasks.md' "$out"
assert_contains "$err" 'structure: errors=2 warnings=0'
assert_contains "$err" 'structure E2 map: S-009 / T9: scenario S-009 is not in the specs'
assert_contains "$err" 'structure E7 map: task 1: rows of the map name S-009 but Scenarios: does not list it'
at_most_five "$err"
echo "ok hook ready: the packages are compared with the ones recorded, and the map is inspected for structure"

# A finish gate is told what it leaves unticked, and whether the change came
# back more than once.
out="$("$RECORD" gate --change import --decision wait --required accepted --dispatches waiting --condition "accepted:waiting:run-4" 2> "$err")"
assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
assert_contains "$err" 'gate: import decision=wait unticked=0 retro-signal=yes'
assert_contains "$err" 'retro: the change came back more than once (2 package(s) revised, 0 repair round(s), 0 without progress) and no retro.md records a retro; firefly retro takes the user naming it'
at_most_five "$err"
# A gate that waits says for what.
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" 'gate=wait retro_signal=yes waiting=accepted (run-4)'
sleep 1
out="$("$RECORD" gate --global --id inv-3 --decision complete --required cause --dispatches clear --condition "cause:verified:notes.md" 2> "$err")"
assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
assert_eq 'gate: mandate inv-3 decision=complete' "$(cat "$err")"
echo "ok hook gate: the unticked items and a repeated rework are named beside the row"

# A snapshot names the changes whose latest records cite another candidate;
# it prints nothing while they all cite this one.
sha="$(pkg worktree 2> "$err")"
assert_eq "$cand" "$sha"
assert_eq 0 "$(wc -c < "$err")"
printf 'changed\n' > src/a.txt
pkg worktree > /dev/null 2> "$err"
assert_contains "$err" "drift: change export — its latest observation was made on candidate $c12, not this one"
assert_contains "$err" "drift: change import — the verdict ACCEPT stands on candidate $c12, not this one"
printf 'implementation\n' > src/a.txt
echo "ok hook snapshot: standard output stays the snapshot; a record made on another candidate is named on standard error"

# A report that cannot be made never fails its command, whichever command it
# belongs to.
out="$(PATH="$NOPATH" "$RECORD" mandate --global --id inv-4 --objective "Fourth" --effects "read-only" --terminal "cause returned" 2> "$err")"
assert_eq 'recorded mandate in .superpowers/sdd/progress.md' "$out"
assert_contains "$ledger" '| inv-4 | Fourth | read-only | cause returned |'
assert_eq 'open: unavailable: node is not on PATH' "$(cat "$err")"
out="$(PATH="$NOPATH" "$RECORD" ready --change import --spec "$spec_i" --tasks "$tasks_now" --reviewer rev --verdict ACCEPT 2> "$err")"
assert_eq 'recorded ready in openspec/changes/import/tasks.md' "$out"
assert_eq 'open: unavailable: node is not on PATH' "$(cat "$err")"
# A completion is never recorded unchecked: without node the row is refused
# and nothing is written, until the row says that its checks are off.
status=0
out="$(PATH="$NOPATH" "$RECORD" gate --change import --decision complete --required accepted --dispatches clear --condition "accepted:verified:x" 2> "$err")" || status=$?
assert_eq 2 "$status"
assert_eq '' "$out"
assert_eq 'firefly record: a complete decision is checked against the records before it is recorded, and node is not on PATH: record it where node is, or with --delivery-checks off to record it unchecked' "$(cat "$err")"
out="$(PATH="$NOPATH" "$RECORD" gate --change import --decision complete --required accepted --dispatches clear --condition "accepted:verified:x" --delivery-checks off 2> "$err")"
assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
assert_eq 'open: unavailable: node is not on PATH' "$(cat "$err")"
assert_contains "$ledger" 'accepted=verified (evidence: x) | no | clear | change: import; delivery checks off |'
sha="$(PATH="$NOPATH" pkg worktree 2> "$err")"
assert_eq "$cand" "$sha"
assert_contains "$err" 'open: unavailable: node is not on PATH'
echo "negative: without node each report is not made, says so in one line, and the row and the snapshot are written all the same"
