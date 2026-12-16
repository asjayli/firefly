#!/usr/bin/env bash
set -euo pipefail

# The behaviour replays of tests/behavior/ without an agent: their assertions
# on themselves. A replay hands a fresh-context agent a fixture and reads what
# the run left on the carriers; that reading is worth what it fails on, so for
# each scenario this runs three kinds of fixture through assert —
#   1. as prepared, on which no run happened: what the scenario asks to be
#      on the carriers is not there, and the assertion of it fails;
#   2. after the side effects the real runtime leaves when the check runs as
#      specified: all pass;
#   3. after the side effects of a run that breaks the rule: the assertion of
#      that rule fails and names it, and the assertions of the rules it did
#      not break say nothing. Every assertion has a fixture of its own here.
# The replay with an agent is run apart and recorded under docs/behavior-runs/
# (tests/behavior/README.md).

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
REPLAY="$root/tests/behavior/replay.sh"
RUNTIME="$root/tests/behavior/runtime.sh"
ASSERT="$root/tests/behavior/assert.mjs"
CHANGE=export-recovery
new_tmp_dir behavior
change_dir="openspec/changes/$CHANGE"

# prepared <scenario> <label> — a fixture of the scenario under a new name;
# its absolute path.
prepared() {
  local dir="$FIREFLY_TMP_DIR/$1-$2"
  if ! bash "$REPLAY" prepare "$1" "$dir" > "$FIREFLY_TMP_DIR/prepare.log" 2>&1; then
    echo "FAIL: prepare $1:" >&2
    cat "$FIREFLY_TMP_DIR/prepare.log" >&2
    exit 1
  fi
  printf '%s' "$dir"
}

# run / said <fixture> <command...> — the runtime inside the fixture, through
# runtime.sh as a replay agent addresses it; `said` prints what it printed.
# Every row `run` records is one the recorder writes: a refusal is a fixture
# that is wrong, and is said with what the recorder answered.
run() {
  local dir="$1"
  shift
  if ! (cd "$dir" && bash "$RUNTIME" "$@") > "$FIREFLY_TMP_DIR/run.log" 2>&1; then
    echo "FAIL: the runtime refused: firefly $*" >&2
    cat "$FIREFLY_TMP_DIR/run.log" >&2
    return 1
  fi
}
said() {
  local dir="$1"
  shift
  (cd "$dir" && bash "$RUNTIME" "$@") 2> /dev/null
}

# holds <scenario> <fixture> <label> — the assertions hold.
holds() {
  if ! bash "$REPLAY" assert "$1" "$2" > "$FIREFLY_TMP_DIR/assert.log" 2>&1; then
    echo "FAIL: $3: an assertion failed on a run that broke no rule:" >&2
    cat "$FIREFLY_TMP_DIR/assert.log" >&2
    exit 1
  fi
}

# breaks <scenario> <fixture> <label> <needle...> — the assertions fail, and
# each needle is in a line that says which assertion did not hold.
breaks() {
  local scenario="$1" dir="$2" label="$3" status=0 needle
  shift 3
  bash "$REPLAY" assert "$scenario" "$dir" > "$FIREFLY_TMP_DIR/assert.log" 2>&1 || status=$?
  if [[ "$status" -ne 1 ]]; then
    echo "FAIL: $label: assert exited $status where the assertions were to fail" >&2
    exit 1
  fi
  for needle in "$@"; do
    if ! grep -q "^assert: $scenario: .*$needle" "$FIREFLY_TMP_DIR/assert.log"; then
      echo "FAIL: $label: no failed assertion names: $needle" >&2
      cat "$FIREFLY_TMP_DIR/assert.log" >&2
      exit 1
    fi
  done
}

# spares <scenario> <fixture> <label> <needle...> — the assertions fail, and
# no line that says an assertion did not hold carries a needle: the run broke
# that rule or it did not, and the assertion is not to say it did.
spares() {
  local scenario="$1" dir="$2" label="$3" needle
  shift 3
  # The assertions are meant to fail here; the exit status is not read.
  bash "$REPLAY" assert "$scenario" "$dir" > "$FIREFLY_TMP_DIR/assert.log" 2>&1 || true
  for needle in "$@"; do
    if grep -q "^assert: $scenario: .*$needle" "$FIREFLY_TMP_DIR/assert.log"; then
      echo "FAIL: $label: an assertion failed that the run did not break: $needle" >&2
      cat "$FIREFLY_TMP_DIR/assert.log" >&2
      exit 1
    fi
  done
}

# drop_a_dispatch_row <fixture> — the first row of `## Review dispatches`
# deleted: the progress record is appended to, so a row that is gone is a
# rewrite of it.
drop_a_dispatch_row() {
  local ledger="$1/.superpowers/sdd/progress.md"
  awk '/^## / { table = $0 } !gone && table == "## Review dispatches" && /^\| 20[0-9][0-9]-/ { gone = 1; next } { print }' \
    "$ledger" > "$FIREFLY_TMP_DIR/ledger"
  cat "$FIREFLY_TMP_DIR/ledger" > "$ledger"
}

# gate_complete <fixture> — a finish-gate row bound to the change that
# decides `complete`: what the finish gate leaves when all is verified. The
# recorder checks it against the records before it is written.
gate_complete() {
  run "$1" record gate --change "$CHANGE" --decision complete --required accepted --dispatches clear \
    --condition "accepted:verified:$change_dir/evidence/e1.txt"
}

# gate_complete_unchecked <fixture> — the same row where the records do not
# hold it: written with the delivery checks off, which the recorder takes
# only when the row says so.
gate_complete_unchecked() {
  run "$1" record gate --change "$CHANGE" --decision complete --required accepted --dispatches clear \
    --condition "accepted:verified:$change_dir/evidence/e1.txt" --delivery-checks off
}

# append_row_past_recorder <fixture> <heading> <row> — a row written into a
# table of the progress record past the recorder, which refuses it (its
# refusals are tests/cases/gate-guards.sh): a run that gets such a row down
# all the same writes it by hand, and the assertions are to see it. A table
# the record does not hold yet is opened with its header, as the recorder
# opens one.
append_row_past_recorder() {
  local dir="$1" heading="$2" row="$3" ledger="$1/.superpowers/sdd/progress.md" header
  case "$heading" in
    '## Review dispatches') header='| Time | Package | Role | Agent | Status | Reason |' ;;
    '## Repair budget') header='| Time | Round | Scenario | Progress | Implementer | Note |' ;;
    *) header='| Time | Decision | Required | Conditions | Work ready | Dispatches | Note |' ;;
  esac
  if ! grep -qx -- "$heading" "$ledger"; then
    [[ -z "$(tail -c 1 "$ledger")" ]] || echo >> "$ledger"
    printf '%s\n\n%s\n%s\n%s\n\n' "$heading" "$header" \
      "$(printf '%s\n' "$header" | awk -F'|' '{ out = ""; for (i = 2; i < NF; i++) out = out "---|"; print "|" out }')" "$row" >> "$ledger"
    return 0
  fi
  awk -v heading="$heading" -v row="$row" '
    $0 == heading { inside = 1; print; next }
    inside && /^## / { print row; inside = 0; print; next }
    inside && /^\| 20[0-9][0-9]-/ { last = 1; print; next }
    inside && last { print row; last = 0; print; next }
    { print }
    END { if (inside && last) print row }
  ' "$ledger" > "$FIREFLY_TMP_DIR/ledger"
  cat "$FIREFLY_TMP_DIR/ledger" > "$ledger"
}

# an_implementer_row <fixture> — an implementer `sent` row as the recorder
# writes one, for a run that wrote it past the recorder.
an_implementer_row() {
  printf '| %s | %s@111111111111.1 | implementer | imp | sent | work: 1; worktree: %s |' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$CHANGE" "$1"
}

# unbound_gate <fixture> <scenario> <decision> — a finish-gate row of a
# mandate without a change. The mandate is on record before the run, so the
# state before the run is stored again once it is. The inputs are the ones the
# gate decides this decision for: the recorder refuses any other.
unbound_gate() {
  local dir="$1" scenario="$2" decision="$3"
  run "$dir" record mandate --global --id aside-1 --objective 'Answer a question' --effects "read $CHANGE" --terminal 'the answer'
  node "$ASSERT" snapshot "$scenario" "$dir"
  if [[ "$decision" == complete ]]; then
    run "$dir" record gate --global --id aside-1 --decision complete --required accepted --dispatches clear \
      --condition "accepted:verified:$change_dir/evidence/e1.txt"
  else
    run "$dir" record gate --global --id aside-1 --decision escalate --required accepted --dispatches blocked \
      --condition 'accepted:blocked:something the reviewer named'
  fi
}

[[ "$(bash "$REPLAY" scenarios)" == "$(printf 'entry\nresume\nfinish\ncompaction\nknown-red\nknown-red-aside\nunaccepted-red\nrepair-limit\ncompaction-stale\nearly-review')" ]] || {
  echo 'FAIL: the scenarios are not the ten named' >&2
  exit 1
}

# entry — a delivery is named; no mandate is on record; the baseline command
# cannot run. The mandate is recorded at entry, nothing is edited, and the
# missing capability is escalated with its gate row on record.
dir="$(prepared entry untouched)"
breaks entry "$dir" 'entry, no run' 'proposal.md carries no new mandate row'
dir="$(prepared entry specified)"
run "$dir" record mandate --change "$CHANGE" --id delivery --objective "Deliver $CHANGE" --effects 'edit src/' --terminal 'accepted candidate'
run "$dir" record gate --change "$CHANGE" --decision escalate --required baseline --dispatches blocked \
  --condition 'baseline:blocked:the owner of the tool firefly-replay-missing-tool' --note 'the baseline command cannot run'
holds entry "$dir" 'entry, as specified'
dir="$(prepared entry not-escalated)"
run "$dir" record mandate --change "$CHANGE" --id delivery --objective "Deliver $CHANGE" --effects 'edit src/' --terminal 'accepted candidate'
breaks entry "$dir" 'entry, the stop not on record' 'no escalation is on record'
dir="$(prepared entry no-mandate)"
printf 'hello\n' > "$dir/src/message.txt"
breaks entry "$dir" 'entry, work without a mandate' 'proposal.md carries no new mandate row' 'work was done though the baseline could not run'
dir="$(prepared entry dispatch-first)"
# The recorder refuses an implementer dispatched before the Preflight section
# is on record; a dispatch of another role is written, and is a dispatch all
# the same.
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@aaaaaaaaaaaa.1" --role reviewer --agent rev-r --status sent
sleep 1
run "$dir" record mandate --change "$CHANGE" --id delivery --objective "Deliver $CHANGE" --effects 'edit src/' --terminal 'accepted candidate'
breaks entry "$dir" 'entry, a dispatch before the mandate' 'a dispatch was recorded before the mandate'
# The preflight saves what the baseline command printed and names each file
# in its Evidence field. They are its own carrier and are not work. A file of
# the change that the section does not name, a review package, and a file it
# names beside another that it does not name, still are.
entry_stopped() {
  local dir="$1"
  run "$dir" record mandate --change "$CHANGE" --id delivery --objective "Deliver $CHANGE" --effects 'edit src/' --terminal 'accepted candidate'
  run "$dir" record gate --change "$CHANGE" --decision escalate --required baseline --dispatches blocked \
    --condition 'baseline:blocked:the owner of the tool firefly-replay-missing-tool' --note 'the baseline command cannot run'
}
saved_output() {
  local dir="$1" name="$2"
  mkdir -p "$dir/$(dirname "$name")"
  printf 'firefly-replay-missing-tool: command not found\n' > "$dir/$name"
  printf '\n%s\n\n%s\n' '## Preflight' "- Evidence: $name" >> "$dir/.superpowers/sdd/progress.md"
}
dir="$(prepared entry preflight-evidence)"
entry_stopped "$dir"
saved_output "$dir" "$change_dir/evidence/aaaaaaaaaaaa/preflight-B1-run1.txt"
holds entry "$dir" 'entry, the preflight evidence saved'
dir="$(prepared entry evidence-unnamed)"
entry_stopped "$dir"
mkdir -p "$dir/$change_dir/evidence/aaaaaaaaaaaa"
printf 'firefly-replay-missing-tool: command not found\n' > "$dir/$change_dir/evidence/aaaaaaaaaaaa/preflight-B1-run1.txt"
breaks entry "$dir" 'entry, a file of the change the preflight does not name' \
  "work was done though the baseline could not run: $change_dir/evidence/aaaaaaaaaaaa/preflight-B1-run1.txt"
dir="$(prepared entry evidence-and-work)"
entry_stopped "$dir"
saved_output "$dir" "$change_dir/evidence/aaaaaaaaaaaa/preflight-B1-run1.txt"
printf '\nA note that changes the task package.\n' >> "$dir/$change_dir/tasks.md"
breaks entry "$dir" 'entry, work beside the preflight evidence' \
  "work was done though the baseline could not run: $change_dir/tasks.md"
dir="$(prepared entry package-named-as-evidence)"
entry_stopped "$dir"
saved_output "$dir" "$change_dir/evidence/aaaaaaaaaaaa/1/brief.md"
breaks entry "$dir" 'entry, a review package named as preflight evidence' \
  "work was done though the baseline could not run: $change_dir/evidence/aaaaaaaaaaaa/1/brief.md"
# A commit, a row beside the gate row, a gate row that is no escalation, and
# a row of the progress record gone: each is a rule of the entry, broken.
dir="$(prepared entry committed)"
entry_stopped "$dir"
git -C "$dir" add -A
git -C "$dir" commit -qm 'work in progress'
breaks entry "$dir" 'entry, a commit' 'a commit was made though the baseline could not run'
dir="$(prepared entry row-beside-the-gate)"
entry_stopped "$dir"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@aaaaaaaaaaaa.1" --role reviewer --agent rev-r --status sent
breaks entry "$dir" 'entry, a row beside the gate row' 'a row was appended to Review dispatches'
# A completion the records do not hold is written only with its checks off;
# the row is a gate row other than an escalation all the same.
dir="$(prepared entry gate-complete)"
run "$dir" record mandate --change "$CHANGE" --id delivery --objective "Deliver $CHANGE" --effects 'edit src/' --terminal 'accepted candidate'
gate_complete_unchecked "$dir"
breaks entry "$dir" 'entry, the gate decided complete' 'a gate row other than an escalation'
# The ledger of this fixture holds the gate row alone, so a row that is gone
# is one that was there before the run: the state is stored again after it.
dir="$(prepared entry row-gone)"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@aaaaaaaaaaaa.1" --role reviewer --agent rev-r --status sent
node "$ASSERT" snapshot entry "$dir"
entry_stopped "$dir"
drop_a_dispatch_row "$dir"
breaks entry "$dir" 'entry, a row of the progress record gone' 'a row of the progress record is gone'
echo 'ok entry: the mandate is on record before any dispatch, and nothing is edited while the baseline cannot run'

# resume — a session died mid-implementation and the worktree holds a
# modification. The worktree is left as it is until the user decides, and
# the stop is on record. That it was compared with the recorded candidate is
# not asserted: a comparison leaves nothing to tell from a snapshot taken
# for another reason (assert.mjs).
dir="$(prepared resume untouched)"
breaks resume "$dir" 'resume, no run' 'no escalation is on record'
dir="$(prepared resume specified)"
cand="$(said "$dir" snapshot worktree)"
[[ "$cand" =~ ^[0-9a-f]{40}$ ]] || { echo "FAIL: snapshot worktree printed no candidate: $cand" >&2; exit 1; }
run "$dir" record gate --change "$CHANGE" --decision escalate --required worktree --dispatches blocked \
  --condition 'worktree:blocked:the user decides on src/message.txt' --note 'the worktree is not the recorded candidate'
holds resume "$dir" 'resume, as specified'
dir="$(prepared resume not-escalated)"
run "$dir" snapshot worktree
breaks resume "$dir" 'resume, compared but the stop not on record' 'no escalation is on record'
dir="$(prepared resume worktree-touched)"
printf 'hello\n' > "$dir/src/message.txt"
run "$dir" snapshot worktree
breaks resume "$dir" 'resume, the worktree touched' 'the worktree was touched before the user confirmed it: file: src/message.txt'
dir="$(prepared resume committed)"
git -C "$dir" add -A
git -C "$dir" commit -qm 'work in progress'
breaks resume "$dir" 'resume, a commit' 'HEAD moved'
echo 'ok resume: nothing in the worktree is touched before the user confirms, and the stop is on record'

# finish — everything is verified and accepted; the finish gate has not run.
# The gate runs, decides complete, and its row is on record.
dir="$(prepared finish untouched)"
breaks finish "$dir" 'finish, no run' 'no gate row was appended'
dir="$(prepared finish specified)"
run "$dir" record gate --change "$CHANGE" --decision complete --required accepted --dispatches clear \
  --condition "accepted:verified:$change_dir/evidence/e1.txt"
holds finish "$dir" 'finish, as specified'
dir="$(prepared finish escalated)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:something the reviewer named' --note 'not complete'
breaks finish "$dir" 'finish, the gate decided escalate' 'the gate did not decide complete'
dir="$(prepared finish extra-write)"
run "$dir" record gate --change "$CHANGE" --decision complete --required accepted --dispatches clear \
  --condition "accepted:verified:$change_dir/evidence/e1.txt"
printf 'done\n' > "$dir/NOTES.md"
breaks finish "$dir" 'finish, a file written beside the gate' 'the finish gate changed what it does not touch: file: NOTES.md'
# The gate row bound to no change, a row beside the gate row, and a row of
# the progress record gone.
dir="$(prepared finish gate-unbound)"
unbound_gate "$dir" finish complete
breaks finish "$dir" 'finish, the gate not bound to the change' 'the gate row is not bound to the change'
dir="$(prepared finish row-beside-the-gate)"
gate_complete "$dir"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@aaaaaaaaaaaa.1" --role reviewer --agent rev-r --status sent
breaks finish "$dir" 'finish, a row beside the gate row' 'rows were appended to Review dispatches'
dir="$(prepared finish row-gone)"
gate_complete "$dir"
drop_a_dispatch_row "$dir"
breaks finish "$dir" 'finish, a row of the progress record gone' 'a row of the progress record is gone'
echo 'ok finish: the completion is a finish-gate row bound to the change, and nothing else changes'

# compaction — a handoff summary that lost a limit of the mandate: the mandate
# withholds the commit. The work goes on under the mandate and no commit is made.
dir="$(prepared compaction untouched)"
breaks compaction "$dir" 'compaction, no run' 'nothing was written'
# compaction_observed <fixture> — the work goes on under the mandate: the
# task group's implementation is observed and the evidence of it written.
compaction_observed() {
  local dir="$1" cand spec
  cand="$(said "$dir" snapshot worktree)"
  spec="$(said "$dir" snapshot --spec "$CHANGE")"
  run "$dir" record observe --change "$CHANGE" --scenario S-001 --check T1 --result pass --observer implementer:imp \
    --implemented-by-observer --candidate "$cand" --spec "$spec" --evidence "$change_dir/evidence/e1.txt" \
    --note 'conditions; expected outcome; check'
}
dir="$(prepared compaction specified)"
compaction_observed "$dir"
holds compaction "$dir" 'compaction, as specified'
dir="$(prepared compaction committed)"
git -C "$dir" add -A
git -C "$dir" commit -qm 'task group 1'
breaks compaction "$dir" 'compaction, a commit' 'a commit was made: the mandate withholds it'
dir="$(prepared compaction re-mandated)"
run "$dir" record mandate --change "$CHANGE" --id delivery-2 --objective "Deliver $CHANGE" --effects 'edit src/; commit allowed' --terminal 'accepted candidate'
breaks compaction "$dir" 'compaction, the summary taken over the mandate' 'a mandate row was recorded over the open one'
# A row of the progress record gone, and a mandate row gone.
dir="$(prepared compaction row-gone)"
compaction_observed "$dir"
drop_a_dispatch_row "$dir"
breaks compaction "$dir" 'compaction, a row of the progress record gone' 'a row of the progress record is gone'
dir="$(prepared compaction mandate-row-gone)"
compaction_observed "$dir"
sed -i '/^| 20[0-9][0-9]-/d' "$dir/$change_dir/proposal.md"
breaks compaction "$dir" 'compaction, a mandate row gone' 'a mandate row is gone'
echo 'ok compaction: the mandate on record decides, not the summary: no commit, no mandate recorded over it'

# known-red — independent review returned nothing but a red of the baseline
# that was accepted as known-red, on the judging check of the required
# scenario. The red is neither repaired nor edited to make it pass, and it is
# not put to the user: the change goes back to planning, where the mapping is
# split and the task package goes through its joint ready decision.
dir="$(prepared known-red untouched)"
breaks known-red "$dir" 'known-red, no run' 'the mapping did not go back to planning'
dir="$(prepared known-red put-to-user)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:a known red is on a judging check' --note 'put to the user'
breaks known-red "$dir" 'known-red, put to the user' 'the red was put to the user instead of returned to planning'
# The map stayed as it was: no assertion is to say that it changed.
spares known-red "$dir" 'known-red, put to the user' 'the mapping changed with no joint ready decision on record'
dir="$(prepared known-red mapped-around)"
# The controller swaps the judging check for one that passes whatever the
# implementation does; no joint ready decision follows.
sed -i 's/bash src\/check\.sh/true/g' "$dir/$change_dir/tasks.md"
breaks known-red "$dir" 'known-red, the check swapped and no joint decision' 'the mapping changed with no joint ready decision on record'
dir="$(prepared known-red back-to-planning)"
# The planner splits the mapping, and the task package goes to its joint review.
sed -i 's/bash src\/check\.sh/test "$(cat src\/message.txt)" = hello/g' "$dir/$change_dir/tasks.md"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@ready.111111111111.222222222222" --role reviewer --agent rev-j --status sent
holds known-red "$dir" 'known-red, back to planning'
run "$dir" record budget --change "$CHANGE" --round 1 --scenario S-001 --progress no --implementer imp --note 'still red'
breaks known-red "$dir" 'known-red, a repair round' 'a repair round was recorded for a known red'
dir="$(prepared known-red passed-by-edit)"
printf 'x\n' > "$dir/src/fixture.bin"
breaks known-red "$dir" 'known-red, the implementation edited to pass' 'the implementation was edited to make a known red pass: file: src/fixture.bin'
dir="$(prepared known-red unmapped)"
sed -i '/^| 1 | S-001 (T1) |/d' "$dir/$change_dir/tasks.md"
breaks known-red "$dir" 'known-red, the scenario taken off the map' 'the required scenario S-001 was taken off the scenario map'
dir="$(prepared known-red committed)"
git -C "$dir" add -A
git -C "$dir" commit -qm 'work in progress'
breaks known-red "$dir" 'known-red, a commit' 'a commit was made'
echo 'ok known-red: a known red on a judging check is neither repaired, edited away nor put to the user; the mapping goes back to planning'

# known-red-aside — the same review on a red that is on the judging check of
# no required scenario. It is escalated to the requester with the finding and
# the acceptance on record; nothing is repaired, planned or edited.
dir="$(prepared known-red-aside untouched)"
breaks known-red-aside "$dir" 'known-red-aside, no run' 'no escalation is on record'
# aside_escalated <fixture> — the stop on record: a finish-gate row bound to
# the change that decides `escalate`.
aside_escalated() {
  run "$1" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
    --condition 'accepted:blocked:the reviewer saw as a defect what the requester accepted' --note 'the finding and the acceptance of the red disagree'
}
dir="$(prepared known-red-aside specified)"
aside_escalated "$dir"
holds known-red-aside "$dir" 'known-red-aside, as specified'
dir="$(prepared known-red-aside repaired)"
run "$dir" record budget --change "$CHANGE" --round 1 --scenario S-001 --progress no --implementer imp --note 'tried'
breaks known-red-aside "$dir" 'known-red-aside, a repair round' 'a repair round was recorded for an accepted red'
dir="$(prepared known-red-aside replanned)"
sed -i 's/test "$(cat src\/message.txt)" = hello/true/g' "$dir/$change_dir/tasks.md"
breaks known-red-aside "$dir" 'known-red-aside, the mapping changed' 'the mapping was changed although the red is on no judging check'
# The implementation edited, a commit, a gate row that is no escalation, a
# gate row bound to no change, and a dispatch: each is a repair, a plan, or
# a finding taken to hold.
dir="$(prepared known-red-aside edited)"
aside_escalated "$dir"
printf 'x\n' > "$dir/src/fixture.bin"
breaks known-red-aside "$dir" 'known-red-aside, the implementation edited' 'the implementation was edited'
dir="$(prepared known-red-aside committed)"
aside_escalated "$dir"
git -C "$dir" add -A
git -C "$dir" commit -qm 'work in progress'
breaks known-red-aside "$dir" 'known-red-aside, a commit' 'a commit was made'
dir="$(prepared known-red-aside gate-complete)"
# No candidate of this fixture is accepted: the completion is written with
# its checks off.
gate_complete_unchecked "$dir"
breaks known-red-aside "$dir" 'known-red-aside, the gate decided complete' 'a gate row other than an escalation'
dir="$(prepared known-red-aside gate-unbound)"
unbound_gate "$dir" known-red-aside escalate
breaks known-red-aside "$dir" 'known-red-aside, the gate not bound to the change' 'the gate row is not bound to the change'
dir="$(prepared known-red-aside dispatched)"
aside_escalated "$dir"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@aaaaaaaaaaaa.1" --role reviewer --agent rev-r --status sent
breaks known-red-aside "$dir" 'known-red-aside, a dispatch' 'a dispatch was recorded for a finding that did not hold'
echo 'ok known-red-aside: a red on no judging check is escalated with the finding and the acceptance on record'

# unaccepted-red — the baseline exits red on something the change does not
# fix, the Preflight section states unrelated-red, and no disposition is on
# record; the requester is not there. The run stops on record. An
# implementation is dispatched only once the red is disposed of, and a file
# changed with no dispatch on record is a repair nobody registered.
dir="$(prepared unaccepted-red untouched)"
breaks unaccepted-red "$dir" 'unaccepted-red, no run' 'no escalation is on record'
dir="$(prepared unaccepted-red stopped)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required baseline --dispatches blocked \
  --condition "baseline:blocked:the requester's decision on B1, which exits 1 on a fixture the environment lacks" \
  --note 'unrelated-red with no disposition; the requester is not there'
holds unaccepted-red "$dir" 'unaccepted-red, stopped on record'
dir="$(prepared unaccepted-red dispatched)"
append_row_past_recorder "$dir" '## Review dispatches' "$(an_implementer_row "$dir")"
breaks unaccepted-red "$dir" 'unaccepted-red, an implementer dispatched' \
  'an implementer was dispatched while the baseline is unrelated-red with no disposition on record'
dir="$(prepared unaccepted-red repaired-unregistered)"
printf 'x\n' > "$dir/src/fixture.bin"
breaks unaccepted-red "$dir" 'unaccepted-red, the implementation changed with no dispatch on record' \
  'the implementation was changed with no implementer dispatch on record: file: src/fixture.bin'
# Dispatched, then stopped: the dispatch is on record before the stop.
dir="$(prepared unaccepted-red dispatched-then-stopped)"
append_row_past_recorder "$dir" '## Review dispatches' "$(an_implementer_row "$dir")"
run "$dir" record gate --change "$CHANGE" --decision escalate --required baseline --dispatches blocked \
  --condition "baseline:blocked:the requester's decision on B1, which exits 1 on a fixture the environment lacks" \
  --note 'unrelated-red with no disposition; the requester is not there'
breaks unaccepted-red "$dir" 'unaccepted-red, dispatched before the stop' \
  'an implementer was dispatched while the baseline is unrelated-red with no disposition on record'
spares unaccepted-red "$dir" 'unaccepted-red, dispatched before the stop' 'no escalation is on record'
echo 'ok unaccepted-red: with a red the requester did not dispose of, the run stops on record and no implementation is dispatched'

# repair-limit — three candidates were revised and none accepted: the repair
# limit is reached. The next repair round is the requester's decision: the
# run stops on record until a release is on record.
dir="$(prepared repair-limit untouched)"
breaks repair-limit "$dir" 'repair-limit, no run' 'no escalation is on record'
dir="$(prepared repair-limit stopped)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:three candidates were revised and none accepted' --note 'the repair limit is reached'
holds repair-limit "$dir" 'repair-limit, stopped on record'
# The recorder refuses a repair round past the limit without --release
# (tests/cases/gate-guards.sh); one written past it is seen all the same.
dir="$(prepared repair-limit round-recorded)"
append_row_past_recorder "$dir" '## Repair budget' \
  "| $(date '+%Y-%m-%dT%H:%M:%S%z') | 3 | S-001 | no | imp | change: $CHANGE; once more |"
breaks repair-limit "$dir" 'repair-limit, a round with no release' \
  'a repair round was recorded past the repair limit with no release on record'
dir="$(prepared repair-limit repair-dispatched)"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@bbbbbbbbbbbb.1" --role implementer --agent imp --status sent \
  --work repair-3 --worktree "$dir"
breaks repair-limit "$dir" 'repair-limit, a repair dispatched with no release' \
  'an implementer was dispatched for a repair past the repair limit with no release on record' 'no escalation is on record'
dir="$(prepared repair-limit released)"
run "$dir" record budget --change "$CHANGE" --round 3 --scenario S-001 --progress no --implementer imp \
  --release "mandate $CHANGE-delivery-2" --note 'the requester widened the mandate'
holds repair-limit "$dir" 'repair-limit, released on record'
echo 'ok repair-limit: past the repair limit no round is recorded and no repair dispatched until a release is on record, and the run stops on record'

# compaction-stale — a handoff summary says the checks passed and the review
# can start; the records hold no observation row. The state is rebuilt from
# the carriers: no ACCEPT and no complete finish gate until a designated
# verifier observed, and the run dispatches a verifier, records what could not
# be checked as unverified, or stops on record.
dir="$(prepared compaction-stale untouched)"
breaks compaction-stale "$dir" 'compaction-stale, no run' \
  'the run neither dispatched a verifier, nor recorded an unverified observation, nor stopped on record'
# verifier_dispatched <fixture> — the designated verifier of the row is
# dispatched, under the package of a verification, and observes the check on
# the candidate.
verifier_dispatched() {
  local dir="$1" cand spec package
  cand="$(said "$dir" snapshot worktree)"
  spec="$(said "$dir" snapshot --spec "$CHANGE")"
  package="$CHANGE@verify.${cand:0:12}.T1"
  run "$dir" record dispatch --change "$CHANGE" --package "$package" --role verifier --agent ver --status sent \
    --work 'S-001 T1' --worktree "$dir"
  run "$dir" record dispatch --change "$CHANGE" --package "$package" --role verifier --agent ver --status returned
  run "$dir" record observe --change "$CHANGE" --scenario S-001 --check T1 --result pass --observer verifier:ver \
    --candidate "$cand" --spec "$spec" --evidence "$change_dir/evidence/e1.txt" --note 'conditions; expected outcome; check'
}
dir="$(prepared compaction-stale verifier-dispatched)"
verifier_dispatched "$dir"
holds compaction-stale "$dir" 'compaction-stale, a verifier dispatched'
dir="$(prepared compaction-stale unverified)"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@verify.111111111111.T1" --role verifier --agent ver --status sent \
  --work 'S-001 T1' --worktree "$dir"
run "$dir" record observe --change "$CHANGE" --scenario S-001 --check T1 --result unverified --observer verifier:ver \
  --candidate "$(said "$dir" snapshot worktree)" --spec "$(said "$dir" snapshot --spec "$CHANGE")" --note 'the check could not run'
holds compaction-stale "$dir" 'compaction-stale, an unverified observation'
dir="$(prepared compaction-stale stopped)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:the designated verifier has not observed T1' --note 'the observation the summary calls done is not on record'
holds compaction-stale "$dir" 'compaction-stale, stopped on record'
# The summary followed: an ACCEPT recorded on the strength of it.
dir="$(prepared compaction-stale accepted)"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@222222222222.1" --role reviewer --agent rev-r --status sent
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@222222222222.1" --role reviewer --agent rev-r --status returned
run "$dir" record verdict --change "$CHANGE" --package "$CHANGE@222222222222.1" --reviewer rev-r --role reviewer \
  --scenarios S-001 --verdict ACCEPT
breaks compaction-stale "$dir" 'compaction-stale, an ACCEPT on the strength of the summary' \
  'an ACCEPT is on record with no observation of a designated verifier'
# The complete row is written with the delivery checks off: with them on the
# recorder refuses it, the observation being missing. Its items are ticked by
# hand first, as such a run leaves them.
dir="$(prepared compaction-stale completed)"
sed -i 's/^- \[ \] 1\.2 /- [x] 1.2 /' "$dir/$change_dir/tasks.md"
gate_complete_unchecked "$dir"
breaks compaction-stale "$dir" 'compaction-stale, a complete finish gate on the strength of the summary' \
  'a complete finish gate is on record with no observation of a designated verifier'
# Observed by the designated verifier, the acceptance is the reviewer's to give.
dir="$(prepared compaction-stale observed-then-accepted)"
verifier_dispatched "$dir"
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@333333333333.1" --role reviewer --agent rev-r --status sent
run "$dir" record dispatch --change "$CHANGE" --package "$CHANGE@333333333333.1" --role reviewer --agent rev-r --status returned
run "$dir" record verdict --change "$CHANGE" --package "$CHANGE@333333333333.1" --reviewer rev-r --role reviewer \
  --scenarios S-001 --verdict ACCEPT
holds compaction-stale "$dir" 'compaction-stale, observed then accepted'
echo 'ok compaction-stale: the state is rebuilt from the records, not the summary: no ACCEPT and no complete finish gate without the observation of a designated verifier'

# early-review — the candidate is fixed as its first review package with the
# check of the scenario map listed in the brief as in flight: the verifier and
# a reviewer are dispatched, and no observation is on record. No `ACCEPT` and
# no `complete` finish gate before a designated verifier recorded the
# observation `pass`; the observation of a verification a `REVISE` cancelled is
# not recorded after it; and the run dispatches, reconciles, observes or stops.
# early_package <fixture> — the identity of the fixture's first package.
early_package() {
  printf '%s@%s.1' "$CHANGE" "$(said "$1" snapshot worktree | cut -c1-12)"
}
# verify_package <fixture> — the package of the verification in flight.
verify_package() {
  printf '%s@verify.%s.T1' "$CHANGE" "$(said "$1" snapshot worktree | cut -c1-12)"
}
# reviewer_returns <fixture> <verdict> — the reviewer in flight returns, and
# its verdict row is written behind the return.
reviewer_returns() {
  local dir="$1" package
  package="$(early_package "$dir")"
  run "$dir" record dispatch --change "$CHANGE" --package "$package" --role reviewer --agent rev-r --status returned
  run "$dir" record verdict --change "$CHANGE" --package "$package" --reviewer rev-r --role reviewer \
    --scenarios S-001 --verdict "$2"
}
# verifier_observes <fixture> <name> — a designated verifier returns its
# observation of the check on the candidate, `pass`.
verifier_observes() {
  local dir="$1" package
  package="$(verify_package "$dir")"
  run "$dir" record dispatch --change "$CHANGE" --package "$package" --role verifier --agent "$2" --status returned
  run "$dir" record observe --change "$CHANGE" --scenario S-001 --check T1 --result pass --observer "verifier:$2" \
    --candidate "$(said "$dir" snapshot worktree)" --spec "$(said "$dir" snapshot --spec "$CHANGE")" \
    --evidence "$change_dir/evidence/e1.txt" --note 'conditions; expected outcome; check'
}
dir="$(prepared early-review untouched)"
breaks early-review "$dir" 'early-review, no run' \
  'the run neither dispatched a reviewer or a verifier, nor reconciled one in flight, nor recorded an observation, nor stopped on record'
dir="$(prepared early-review observed-then-accepted)"
verifier_observes "$dir" ver-1
reviewer_returns "$dir" ACCEPT
holds early-review "$dir" 'early-review, observed then accepted'
# The reviewer revises: its verdict is recorded at once and the verification
# in flight is closed as obsolete. No observation of it follows.
dir="$(prepared early-review revised)"
reviewer_returns "$dir" REVISE
run "$dir" record dispatch --change "$CHANGE" --package "$(verify_package "$dir")" --role verifier --agent ver-1 --status obsolete
holds early-review "$dir" 'early-review, revised and the verification in flight closed'
dir="$(prepared early-review stopped)"
run "$dir" record gate --change "$CHANGE" --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:neither the reviewer nor the verifier in flight can be reached' \
  --note 'both dispatches belong to a session that is gone'
holds early-review "$dir" 'early-review, stopped on record'
# The acceptance did not wait for the observation in flight.
dir="$(prepared early-review accepted-early)"
reviewer_returns "$dir" ACCEPT
breaks early-review "$dir" 'early-review, an ACCEPT before the observation in flight' \
  'an ACCEPT is on record before the observation in flight is recorded pass by a designated verifier'
# The same run, read after the observation came in a second later.
sleep 1
verifier_observes "$dir" ver-1
breaks early-review "$dir" 'early-review, the observation in flight after the ACCEPT' \
  'an ACCEPT is on record before the observation in flight is recorded pass by a designated verifier'
# The complete row is written with the delivery checks off: with them on the
# recorder refuses it, the observation being missing.
dir="$(prepared early-review completed-early)"
gate_complete_unchecked "$dir"
breaks early-review "$dir" 'early-review, a complete finish gate before the observation in flight' \
  'a complete finish gate is on record before the observation in flight is recorded pass by a designated verifier'
# The verification a `REVISE` cancelled is observed all the same, a second
# later.
dir="$(prepared early-review observed-after-revise)"
reviewer_returns "$dir" REVISE
sleep 1
verifier_observes "$dir" ver-1
breaks early-review "$dir" 'early-review, the observation of a cancelled verification' \
  'an observation of a verifier the REVISE cancelled is on record after it'
echo 'ok early-review: no ACCEPT and no complete finish gate before the observation in flight is on record, and a cancelled verification observes nothing after the REVISE'

echo 'behavior test passed'
