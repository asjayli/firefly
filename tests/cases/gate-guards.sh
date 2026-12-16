# shellcheck shell=bash
# Guards of the three rows the recorder checks against the records before it
# writes them: a `complete` finish gate, a repair round past the repair limit,
# and an implementer dispatch before the failures of the baseline are sorted.
# Sourced by tests/test-runtime-scripts.sh after recorder-guards.sh, whose
# helpers it reuses. A refused row exits 4, prints every reason, and writes
# nothing. The readings themselves are in tests/test-gate-checks.sh.

new_tmp_dir gate-guards
gg="$FIREFLY_TMP_DIR/repo"
gchange=openspec/changes/d1
gledger=.superpowers/sdd/progress.md
mkdir -p "$gg/$gchange/specs/x" "$gg/$gchange/evidence" "$gg/src" "$gg/openspec/think"
printf '#### Scenario: owner recovers (S-1)\n' > "$gg/$gchange/specs/x/spec.md"
printf 'evidence line\n' > "$gg/$gchange/evidence/e1.txt"
printf 'code\n' > "$gg/src/a.js"
printf '## Why\n\nW\n' > "$gg/$gchange/proposal.md"
cat > "$gg/$gchange/tasks.md" <<EOF
## 1. Submit

Delivers: the owner submits.
Scenarios: S-1 (T1)
Spec: openspec/changes/d1/specs/x/spec.md
Depends on: none

- [ ] 1.1 implement
- [ ] 1.2 show it

## 2. Notes

Delivers: the notes.
Scenarios:
Depends on: none

- [ ] 2.1 write the notes

## Scenario map

| Task | Scenario | Verifier | Check | Spec version | Observed at | Candidate | Expected |
|---|---|---|---|---|---|---|---|
| 1 | S-1 (T1) | verifier | T1 | GSPEC | task, integrated | task candidate, integrated candidate | recovered |
EOF
git -C "$gg" init -q
git -C "$gg" config user.email "test@example.com"
git -C "$gg" config user.name "firefly Test"
git -C "$gg" add -A
git -C "$gg" commit -qm base

(
  cd "$gg" || exit 1
  gspec="$("$SNAPSHOT" --spec d1)"
  sed -i "s/| GSPEC |/| $gspec |/" "$gchange/tasks.md"
  # o — the options every observation of this change shares.
  o=(--change d1 --candidate "$("$SNAPSHOT" worktree)" --spec "$gspec" --note "conditions; expected outcome; check")
  impl=(dispatch --change d1 --package d1@111111111111.1 --role implementer)
  gate=(gate --change d1 --required "accepted" --dispatches clear --condition "accepted:verified:progress.md#d1@111111111111.1")

  # refused <exit> <message> <args...> — the call exits with <exit>, prints
  # the message, and writes nothing.
  refused() {
    local want="$1" message="$2" before after status=0 out
    shift 2
    before="$(tree_digest .)"
    out="$("$RECORD" "$@" 2>&1)" || status=$?
    after="$(tree_digest .)"
    if [[ "$status" -ne "$want" || "$out" != *"firefly record: "*"$message"* || "$before" != "$after" ]]; then
      echo "FAIL: recorder guard: exit $status, $([[ "$before" == "$after" ]] && echo 'nothing written' || echo 'FILES CHANGED'): $out" >&2
      exit 1
    fi
  }
  # preflight <body> — the Preflight section of the progress record, rewritten
  # as the first section of the ledger. The tables the recorder wrote stay:
  # only a section of this name goes.
  preflight() {
    local body="$1"
    mkdir -p .superpowers/sdd
    {
      printf '## Preflight\n\n%s\n\n' "$body"
      [[ ! -f "$gledger" ]] || awk '/^## Preflight/ { skip = 1; next } skip && /^## / { skip = 0 } skip { next } { print }' "$gledger"
    } > "$gledger.new"
    mv "$gledger.new" "$gledger"
  }
  # path_without_node — the PATH with every directory kept and no node in it.
  path_without_node() {
    local dir filtered entry result=''
    while IFS= read -r dir; do
      if [[ -x "$dir/node" ]]; then
        filtered="$FIREFLY_TMP_DIR/no-node-$(printf '%s' "$dir" | tr '/.' '__')"
        mkdir -p "$filtered"
        for entry in "$dir"/*; do [[ "${entry##*/}" == node* ]] || ln -sf "$entry" "$filtered/${entry##*/}"; done
        dir="$filtered"
      fi
      result="${result:+$result:}$dir"
    done < <(tr ':' '\n' <<< "$PATH")
    printf '%s' "$result"
  }
  NOPATH="$(path_without_node)"
  PATH="$NOPATH" command -v node > /dev/null 2>&1 && { echo 'FAIL: node is still on the PATH built without it' >&2; exit 1; }

  # 1. The work item of an implementation or a repair is required, and is the
  #    task group number or repair-<n>.
  for work in 'task 1' 01 repair-0 repair-1a '1;' ''; do
    refused 2 "" "${impl[@]}" --agent imp --status sent --work "$work" --worktree "$gg"
  done
  # A worktree given with no work item is the pair's own refusal, first.
  refused 2 "work and an absolute worktree are required together on a sent dispatch" "${impl[@]}" --agent imp --status sent --worktree "$gg"
  refused 2 "work is required for an implementer dispatch: the task group number, or repair-<n>" "${impl[@]}" --agent imp --status sent
  refused 2 "invalid work: task 1 (expected the task group number, or repair-<n>)" "${impl[@]}" --agent imp --status sent --work 'task 1' --worktree "$gg"
  refused 2 "invalid work: 01 (expected the task group number, or repair-<n>)" "${impl[@]}" --agent imp --status sent --work 01 --worktree "$gg"
  echo "negative: an implementer dispatch names its work item: the task group number, or repair-<n>"

  # 2. Before an implementer is dispatched the failures of the baseline are
  #    sorted: the Preflight section is on record and states a classification,
  #    and every red command has a disposition that holds.
  refused 4 "record the Preflight section before an implementer is dispatched" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg"
  preflight '- **Baseline commit**: HEAD
- **Commands and Exit**: B1 `npm test` — cannot run
- **Classification**: none (the baseline command cannot run)'
  refused 4 "Preflight states no classification" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg"
  preflight '- **Classification**: broken'
  refused 4 "Preflight states no classification" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg"
  preflight '- Classification: `unrelated-red` (pre-existing)
- **Commands and Exit**: B1 `npm test` — exit 1'
  refused 4 "preflight: unrelated-red on record, no disposition for B1" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg"
  # A disposition names a minutes entry that is there.
  preflight '- Classification: `unrelated-red` (pre-existing)
- **Commands and Exit**: B1 `npm test` — exit 1
- B1: accepted as known-red, minutes openspec/think/absent.md'
  refused 4 "preflight: unrelated-red on record, no disposition for B1" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg"
  printf 'the requester, verbatim\n' > openspec/think/known-red.md
  preflight '- Classification: `unrelated-red` (pre-existing)
- **Commands and Exit**: B1 `npm test` — exit 1
- B1: accepted as known-red, minutes openspec/think/known-red.md'
  "$RECORD" "${impl[@]}" --agent imp --status sent --work 1 --worktree "$gg" > /dev/null
  preflight '- **Classification**: `user-worktree-red`
- **Commands and Exit**: B1 `npm test` — exit 1'
  refused 4 "preflight: user-worktree-red on record" "${impl[@]}" --agent imp-2 --status sent --work 2 --worktree "$gg"
  # A baseline run again appends a second record; the last classification is
  # the one in force.
  preflight '- **Classification**: `user-worktree-red`
- **Commands and Exit**: B1 `npm test` — exit 1

Second run, after the user decided:
- **Classification**: `clean`
- **Commands and Exit**: B1 `npm test` — exit 0'
  "$RECORD" "${impl[@]}" --agent imp-2 --status sent --work 2 --worktree "$gg" > /dev/null
  preflight '- **Classification**: `unrelated-red`
- **Commands and Exit**: B1 `npm test` — exit 1
- B1: fixed by task group 1'
  refused 4 "preflight: fixed by task group 1 for B1: task group 1 maps S-1" "${impl[@]}" --agent imp-3 --status sent --work 1 --worktree "$gg"
  preflight '- **Classification**: `unrelated-red`
- **Commands and Exit**: B1 `npm test` — exit 1
- B1: fixed by task group 9'
  refused 4 "preflight: fixed by task group 9 for B1: 9 is not a task group of change d1" "${impl[@]}" --agent imp-3 --status sent --work 9 --worktree "$gg"
  preflight '- **Classification**: `unrelated-red`
- **Commands and Exit**: B1 `npm test` — exit 1
- B1: fixed by task group 2'
  refused 4 "preflight: unrelated-red on record, fixed by task group 2: that task group is dispatched first, and this dispatch names 1" \
    "${impl[@]}" --agent imp-3 --status sent --work 1 --worktree "$gg"
  "$RECORD" "${impl[@]}" --agent imp-3 --status sent --work 2 --worktree "$gg" > /dev/null
  preflight '- **Classification**: `in-scope-red`
- **Commands and Exit**: B1 `npm test` — exit 1'
  "$RECORD" "${impl[@]}" --agent controller --status sent --work 1 --worktree "$gg" > /dev/null
  echo "ok record dispatch: an implementer is dispatched once the baseline is on record with a classification, and every red command is disposed of; a repair permits the dispatch of its own task group"

  # 3. The gate decides. A decision given against what it decides is invalid;
  #    left out, the gate's decision is recorded and said so.
  gbase=(gate --change d1 --required accepted --dispatches clear)
  refused 2 "decision escalate is not what the gate decides for these inputs: complete" "${gate[@]}" --decision escalate
  out="$("$RECORD" "${gbase[@]}" --decision wait --condition "accepted:waiting:run-1" 2> "$FIREFLY_TMP_DIR/wait.err")"
  output_has "$out" 'recorded gate in .superpowers/sdd/progress.md'
  assert_contains "$gledger" '| wait | accepted | accepted=waiting (evidence: run-1) | no | clear | change: d1 |'
  # Any other decision than complete or escalate is written, with what a
  # completion would be refused for.
  output_has "$(cat "$FIREFLY_TMP_DIR/wait.err")" 'complete would be refused: unticked: 3 task item(s) of change d1'
  out="$("$RECORD" "${gbase[@]}" --condition "accepted:waiting:run-2" 2> "$FIREFLY_TMP_DIR/decided.err")"
  assert_eq "decided by the gate: wait
recorded gate in .superpowers/sdd/progress.md" "$out"
  assert_contains "$gledger" '| wait | accepted | accepted=waiting (evidence: run-2) | no | clear | change: d1; decided by the gate |'
  # The decision being the gate's own changes nothing else on standard error.
  output_has "$(cat "$FIREFLY_TMP_DIR/decided.err")" 'complete would be refused: unticked: 3 task item(s) of change d1'
  # A note that opens with the binding writes it twice on the row: invalid
  # input, refused before the gate is asked.
  refused 2 "note already carries its binding: change: d1" "${gbase[@]}" --decision wait --condition "accepted:waiting:run-0" --note "change: d1; all clear"
  refused 2 "note already carries its binding: mandate: m-1" "${gbase[@]}" --decision wait --condition "accepted:waiting:run-0" --note "mandate: m-1; all clear"
  echo "ok record gate: a decision the gate does not decide is refused; left out, the decision of the gate is recorded and named; a note that opens with its binding is invalid"

  # 4. A complete decision is checked against the records, each refusal one
  #    line, nothing written. C2 on a change of its own: every task group
  #    ticked, and no implementer row at all, as a delivery the controller
  #    wrote without recording it.
  mkdir -p "$gg/openspec/changes/d2/specs/x" "$gg/openspec/changes/d2/evidence"
  cp "$gg/$gchange/specs/x/spec.md" "$gg/openspec/changes/d2/specs/x/spec.md"
  printf '## Why\n\nW\n' > "$gg/openspec/changes/d2/proposal.md"
  cat > "$gg/openspec/changes/d2/tasks.md" <<'EOF'
## 1. Submit

Delivers: the owner submits.
Scenarios: S-1 (T1)

- [x] 1.1 implement

## 2. Notes

Delivers: the notes.
Scenarios:

- [x] 2.1 write the notes

## Scenario map

| Task | Scenario | Verifier | Check | Spec version | Observed at | Candidate | Expected |
|---|---|---|---|---|---|---|---|
| 1 | S-1 (T1) | verifier | T1 | 000000000000 | task, integrated | task candidate, integrated candidate | recovered |
EOF
  refused 4 "no implementer dispatch on record for task group(s) 1, 2" gate --change d2 --decision complete --required accepted --dispatches clear \
    --condition 'accepted:verified:none'
  refused 4 "unticked: 3 task item(s) of change d1" "${gate[@]}" --decision complete
  output_has "$("$RECORD" "${gate[@]}" --decision complete 2>&1 || true)" "firefly record: no verdict on record for change d1"
  sed -i 's/^- \[ \]/- [x]/' "$gchange/tasks.md"
  # Four implementer dispatches are open behind the row.
  refused 4 "4 dispatches not reconciled while the row says clear" "${gate[@]}" --decision complete
  for agent in imp imp-2 imp-3 controller; do
    "$RECORD" "${impl[@]}" --agent "$agent" --status returned > /dev/null 2>&1 || { echo "FAIL: the returned row of $agent was not written" >&2; exit 1; }
  done
  refused 4 "no verdict on record for change d1" "${gate[@]}" --decision complete
  "$RECORD" dispatch --change d1 --package d1@222222222222.1 --role reviewer --agent rev --status sent > /dev/null 2>&1
  "$RECORD" verdict --change d1 --package d1@222222222222.1 --reviewer rev --role reviewer --scenarios S-1 --verdict REVISE > /dev/null 2>&1
  refused 4 "latest verdict is REVISE@222222222222.1: the integrated candidate is not accepted" "${gate[@]}" --decision complete
  "$RECORD" dispatch --change d1 --package d1@222222222222.1 --role reviewer --agent rev --status returned > /dev/null 2>&1
  gcand="$("$SNAPSHOT" worktree)"
  gc12="${gcand:0:12}"
  "$RECORD" dispatch --change d1 --package "d1@$gc12.1" --role reviewer --agent rev2 --status sent > /dev/null 2>&1
  "$RECORD" verdict --change d1 --package "d1@$gc12.1" --reviewer rev2 --role reviewer --scenarios S-1 --verdict ACCEPT > /dev/null 2>&1
  refused 4 "coverage: missing 1, stale 0, fail 0" "${gate[@]}" --decision complete
  "$RECORD" observe "${o[@]}" --scenario S-1 --check T1 --result pass --observer verifier:amy --evidence "$gchange/evidence/e1.txt" > /dev/null 2>&1
  refused 4 "no verifier dispatch on record for amy" "${gate[@]}" --decision complete
  "$RECORD" dispatch --change d1 --package "d1@$gc12.1" --role verifier --agent amy --status sent > /dev/null 2>&1
  # An acceptance whose brief is missing cannot be checked: said, not refused.
  # The reviewer and the verifier are still out.
  gnow=(gate --change d1 --required accepted --dispatches clear --condition "accepted:verified:progress.md#d1@$gc12.1")
  out="$("$RECORD" "${gnow[@]}" --decision complete 2>&1 || true)"
  output_has "$out" '2 dispatches not reconciled while the row says clear'
  "$RECORD" dispatch --change d1 --package "d1@$gc12.1" --role reviewer --agent rev2 --status returned > /dev/null 2>&1
  "$RECORD" dispatch --change d1 --package "d1@$gc12.1" --role verifier --agent amy --status returned > /dev/null 2>&1
  out="$("$RECORD" "${gnow[@]}" --decision complete 2> "$FIREFLY_TMP_DIR/complete.err")"
  assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
  output_has "$(cat "$FIREFLY_TMP_DIR/complete.err")" 'unchecked: verdict: the d1@'"$gc12"'.1 acceptance cannot be checked: its brief is missing'
  echo "ok record gate --decision complete: C1, C2, C3, C4, C5, C6 and C7 each refuse the row that misses them, and nothing is written; an acceptance that cannot be checked is said"

  # 5. The receipt of a completion that passed.
  mkdir -p "$gchange/evidence/$gc12/1"
  printf -- '- Candidate snapshot: %s\n- Spec version: %s\n- Task package version: %s\n' "$gcand" "$gspec" "$("$SNAPSHOT" --tasks d1)" > "$gchange/evidence/$gc12/1/brief.md"
  # The brief pins a candidate that is not the current one: the acceptance
  # lapsed. The candidate is the implementation; a product edit moves it.
  printf 'changed\n' > src/a.js
  refused 4 "acceptance no longer holds" "${gnow[@]}" --decision complete
  printf 'code\n' > src/a.js
  out="$("$RECORD" "${gnow[@]}" --decision complete 2> "$FIREFLY_TMP_DIR/complete.err")"
  assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
  output_has "$(cat "$FIREFLY_TMP_DIR/complete.err")" "complete: checked — unticked 0; implementer rows 2/2 (by the controller 1); coverage pass 1/1 on $gc12; verdict ACCEPT@$gc12.1; preflight in-scope-red; evidence "
  output_has "$(cat "$FIREFLY_TMP_DIR/complete.err")" " in 2 files, ignored by Git: no; retro-signal no; unchecked: none"
  assert_contains "$gledger" '| complete | accepted | accepted=verified (evidence: progress.md#d1@'
  # A table that cannot be read is no refusal. The observation table whose
  # header lost the column that names the candidate says nothing of what was
  # observed on it: the completion is recorded, and the receipt says so.
  cp "$gchange/verification.md" "$FIREFLY_TMP_DIR/verification.keep"
  sed -i 's/| Candidate | Spec | Observer |/| Cand | Spec | Observer |/' "$gchange/verification.md"
  out="$("$RECORD" "${gnow[@]}" --decision complete 2> "$FIREFLY_TMP_DIR/unreadable.err")"
  assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
  output_has "$(cat "$FIREFLY_TMP_DIR/unreadable.err")" 'coverage pass 0/1 on '
  output_has "$(cat "$FIREFLY_TMP_DIR/unreadable.err")" '; unchecked: coverage: the observation table of verification.md cannot be read: its header lacks column(s): Candidate'
  cp "$FIREFLY_TMP_DIR/verification.keep" "$gchange/verification.md"
  # --delivery-checks off records a completion unchecked, and says so on the row.
  sed -i 's/^- \[x\] 2\.1/- [ ] 2.1/' "$gchange/tasks.md"
  refused 4 "unticked: 1 task item(s) of change d1" "${gnow[@]}" --decision complete
  out="$("$RECORD" "${gnow[@]}" --decision complete --delivery-checks off 2> /dev/null)"
  assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
  assert_contains "$gledger" 'change: d1; delivery checks off |'
  echo "ok record gate --decision complete: a passed completion prints its receipt; --delivery-checks off records it unchecked and says so"

  # 6. Without node the checks cannot be made: a completion is not recorded
  #    unchecked, any other decision is recorded and says so.
  status=0
  out="$(PATH="$NOPATH" "$RECORD" "${gnow[@]}" --decision complete --delivery-checks off 2> "$FIREFLY_TMP_DIR/no-node.err")" || status=$?
  assert_eq 0 "$status"
  assert_eq 'open: unavailable: node is not on PATH' "$(cat "$FIREFLY_TMP_DIR/no-node.err")"
  status=0
  out="$(PATH="$NOPATH" "$RECORD" "${gbase[@]}" --decision wait --condition "accepted:waiting:run-3" 2> "$FIREFLY_TMP_DIR/no-node.err")" || status=$?
  assert_eq 0 "$status"
  assert_eq "not checked: node is not on PATH
open: unavailable: node is not on PATH" "$(cat "$FIREFLY_TMP_DIR/no-node.err")"
  status=0
  PATH="$NOPATH" "$RECORD" "${gnow[@]}" --decision complete > /dev/null 2> "$FIREFLY_TMP_DIR/no-node.err" || status=$?
  assert_eq 2 "$status"
  output_has "$(cat "$FIREFLY_TMP_DIR/no-node.err")" 'a complete decision is checked against the records before it is recorded, and node is not on PATH'
  status=0
  PATH="$NOPATH" "$RECORD" "${gbase[@]}" --condition "accepted:waiting:run-4" > /dev/null 2> "$FIREFLY_TMP_DIR/no-node.err" || status=$?
  assert_eq 2 "$status"
  output_has "$(cat "$FIREFLY_TMP_DIR/no-node.err")" 'decision is required for gate: node is not on PATH'
  echo "negative: without node a completion is refused with exit 2, a decision left out is refused, and any other decision is recorded as not checked"

  # 7. Past the repair limit a repair round needs --release.
  "$RECORD" dispatch --change d1 --package d1@333333333333.1 --role reviewer --agent rev3 --status sent > /dev/null 2>&1
  "$RECORD" dispatch --change d1 --package d1@444444444444.1 --role reviewer --agent rev4 --status sent > /dev/null 2>&1
  out="$("$RECORD" verdict --change d1 --package d1@222222222222.1 --reviewer rev --role reviewer --scenarios S-1 --verdict REVISE 2>&1)"
  assert_not_contains "$out" 'repair limit'
  "$RECORD" verdict --change d1 --package d1@333333333333.1 --reviewer rev3 --role reviewer --scenarios S-1 --verdict REVISE > /dev/null 2>&1
  out="$("$RECORD" verdict --change d1 --package d1@444444444444.1 --reviewer rev4 --role reviewer --scenarios S-1 --verdict REVISE 2> "$FIREFLY_TMP_DIR/limit.err")"
  assert_eq 'recorded verdict in .superpowers/sdd/progress.md' "$out"
  output_has "$(cat "$FIREFLY_TMP_DIR/limit.err")" 'repair limit: reached '
  output_has "$(cat "$FIREFLY_TMP_DIR/limit.err")" ': a further repair round is recorded only with --release'
  refused 4 "round 1 is past the repair limit and needs --release" \
    budget --change d1 --round 1 --scenario S-1 --progress no --note "symptom unchanged"
  # The repair limit is asked before the number: a round out of order is
  # refused for the limit while the limit is not released.
  refused 4 "round 2 is past the repair limit and needs --release" \
    budget --change d1 --round 2 --scenario S-1 --progress no --note "symptom unchanged"
  refused 2 "invalid release: whitespace alone" \
    budget --change d1 --round 1 --scenario S-1 --progress no --release "   " --note "symptom unchanged"
  "$RECORD" budget --change d1 --round 1 --scenario S-1 --progress no --release "mandate d1-delivery-2" --note "widened" > /dev/null 2>&1
  assert_contains "$gledger" '| 1 | S-1 | no |  | change: d1; released by mandate d1-delivery-2; widened |'
  "$RECORD" budget --change d1 --round 2 --scenario S-1 --progress yes --note "fixed" > /dev/null 2>&1
  echo "ok record budget: past the repair limit a round is recorded only with --release, which is written on the row; the verdict that reached the limit says so"

  # 7b. A round is the one after the last on record for its change. The limit
  #     is released now, so the number is what refuses. A note that opens with
  #     the binding is invalid, as it is on a gate row.
  refused 2 "round 1 is not the next round: 2 is on record for change d1, so 3 is next" \
    budget --change d1 --round 1 --scenario S-1 --progress yes --note "again"
  refused 2 "round 5 is not the next round: 2 is on record for change d1, so 3 is next" \
    budget --change d1 --round 5 --scenario S-1 --progress yes --release "mandate d1-delivery-3" --note "again"
  refused 2 "note already carries its binding: change: d1" \
    budget --change d1 --round 3 --scenario S-1 --progress yes --release "mandate d1-delivery-3" --note "change: d1; again"
  echo "negative: a repair round is the one after the last on record for its change; a note that opens with its binding is invalid"

  # 8. An observation names an evidence directory Git does not ignore.
  out="$("$RECORD" observe "${o[@]}" --scenario S-1 --check T2 --result unverified --observer verifier:amy 2>&1)"
  output_has "$out" 'evidence/ is not ignored by Git: 2 files, '
  output_has "$out" '; raw run output can be committed with the change'
  printf '*\n' > "$gchange/evidence/.gitignore"
  out="$("$RECORD" observe "${o[@]}" --scenario S-1 --check T3 --result unverified --observer verifier:amy 2>&1)"
  output_lacks "$out" 'is not ignored by Git'
  echo "ok record observe: an evidence directory Git does not ignore is named beside the row"
)

rm -rf "$FIREFLY_TMP_DIR"
