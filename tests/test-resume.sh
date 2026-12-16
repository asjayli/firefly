#!/usr/bin/env bash
set -euo pipefail

# firefly resume: what a controller rebuilds on resumption, read from the
# carriers the real recorder wrote in a temporary Git repository — one change
# walked through its states, then the calls that name no change or one that
# is not active. Every reading writes nothing.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
FIREFLY="$root/firefly/scripts/firefly.sh"
RECORD="$root/firefly/scripts/firefly-record.sh"
SNAPSHOT="$root/firefly/scripts/firefly-snapshot.sh"
new_tmp_dir resume
output="$FIREFLY_TMP_DIR/output"
repo="$FIREFLY_TMP_DIR/repo"
ledger=.superpowers/sdd/progress.md
STATUS=0

# capture <command...> — run a command in the repository. Its output is in
# $output; STATUS holds its exit code.
capture() {
  STATUS=0
  (cd "$repo" && "$@") > "$output" 2>&1 || STATUS=$?
}

# expect <exit> <needle> — the last run exited with <exit> and printed <needle>.
expect() {
  assert_eq "$1" "$STATUS"
  assert_contains "$output" "$2"
}

digest() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -c1-64; else shasum -a 256 | cut -c1-64; fi
}
# tree_digest <dir> — one digest over every file below <dir> except .git: a
# case proves that the command wrote nothing.
tree_digest() {
  find "$1" -path "$1/.git" -prune -o -type f -print | LC_ALL=C sort \
    | while IFS= read -r file; do printf '%s ' "$file"; digest < "$file"; done | digest
}

# pkg <worktree | --spec | --tasks> [id] — what firefly snapshot prints.
pkg() { (cd "$repo" && "$SNAPSHOT" "$@"); }

# make_change <id> — an active change with one scenario, a task group of two
# items, its scenario map and its mandate row.
make_change() {
  local id="$1" dir="$repo/openspec/changes/$1" version
  mkdir -p "$dir/specs/x" "$dir/evidence" "$repo/src"
  printf 'implementation\n' > "$repo/src/a.txt"
  printf 'evidence line\n' > "$dir/evidence/e1.txt"
  printf '## Why\n\nChange %s.\n' "$id" > "$dir/proposal.md"
  cat > "$dir/specs/x/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: export

系统必须导出文件。

#### Scenario: owner retrieves the file (S-001)
- **WHEN** the owner submits a fixed sample
- **THEN** the file content equals the fixed sample
EOF
  printf -- '- [ ] 1.1 implement the submit path\n- [ ] 1.2 show the result\n' > "$dir/tasks.md"
  git -C "$repo" add -A
  git -C "$repo" commit -qm "$id"
  version="$(pkg --spec "$id")"
  cat > "$dir/tasks.md" <<EOF
## 1. Submit

Delivers: the owner submits a fixed small sample and gets back a file with the correct content.
Scenarios: S-001 (T1)
Spec: openspec/changes/$id/specs/x/spec.md
Depends on: none
Needs from dependencies: none
Allowed scope: src/
Targeted check: T1

- [ ] 1.1 implement the submit path
- [ ] 1.2 show the result

## Scenario map

### Baseline commands

- B1: cat src/a.txt — expected on the baseline: the implementation line

### Targeted commands

- 1: T1 cat src/a.txt — verifies the deliverable of group 1

### Integrated commands

- I1: cat src/a.txt

| Task | Scenario | Verifier | Check | Spec version | Observed at | Candidate | Expected |
|---|---|---|---|---|---|---|
| 1 | S-001 (T1) | implementer | T1 | $version | task, integrated | task candidate, integrated candidate | file content equals the fixed sample |
EOF
  git -C "$repo" add -A
  git -C "$repo" commit -qm "$id tasks"
}

mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" config user.email "test@example.com"
git -C "$repo" config user.name "firefly Test"
make_change widget
cd "$repo"
cand="$(pkg worktree)"
c12="${cand:0:12}"
spec="$(pkg --spec widget)"
tasks="$(pkg --tasks widget)"
"$RECORD" mandate --change widget --id widget-delivery --objective "Deliver widget" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1

# 1. No ready decision: implementation is not cleared to start, and the next
#    step says so. The call writes nothing.
before="$(tree_digest .)"
capture "$FIREFLY" resume widget
expect 1 'resume: change widget — mandate widget-delivery, Deliver widget'
expect 1 'ready: none: no ready decision on record; implementation is not cleared to start'
expect 1 'state: unready — no ready decision on record'
expect 1 'next: firefly-propose: implementation is not cleared to start (firefly-implement returns there)'
assert_eq "$before" "$(tree_digest .)"
echo "ok resume: a change without a ready decision is unready, and its next step is firefly-propose"

# 2. The ready decision is in force and nothing is dispatched. The joint
#    review behind it is read from the dispatch rows of its identity.
"$RECORD" ready --change widget --spec "$spec" --tasks "$tasks" --reviewer rev1 --verdict ACCEPT > /dev/null 2>&1
capture "$FIREFLY" resume widget
expect 1 "ready: ACCEPT in force (spec $spec, tasks $tasks); the joint review has no dispatch row on record"
expect 1 "state: ready — the start is cleared and nothing is dispatched: 0 implementer dispatches, 0 of 2 task item(s) ticked"
expect 1 "candidate: $c12 is the worktree; recorded: preflight none, observations none, package none, commits"
expect 1 'complete would be refused: unticked: 2 task item(s) of change widget; no verdict on record for change widget'
"$RECORD" dispatch --change widget --package "widget@ready.$spec.$tasks" --role reviewer --agent rev1 --status sent > /dev/null 2>&1
"$RECORD" dispatch --change widget --package "widget@ready.$spec.$tasks" --role reviewer --agent rev1 --status returned > /dev/null 2>&1
capture "$FIREFLY" resume widget
expect 1 "the joint review was sent"
echo "ok resume: a ready decision in force with nothing dispatched is ready; the joint review is read from its dispatch rows"

# 3. A task group is dispatched and one item is ticked; the Preflight section
#    records the worktree snapshot the candidate still is.
printf '\n## Preflight\n\n- **Classification**: clean\n- **Worktree snapshot**: %s\n- B1: `cat src/a.txt` — exit 0\n' "$cand" >> "$ledger"
"$RECORD" dispatch --change widget --package "widget@$c12.1" --role implementer --agent dan --status sent --work 1 --worktree "$repo" > /dev/null 2>&1
sed -i 's/^- \[ \] 1\.1/- [x] 1.1/' openspec/changes/widget/tasks.md
capture "$FIREFLY" resume widget
expect 1 'state: in-progress — 1 implementer dispatch(es) on record, 1 of 2 task item(s) ticked, no verdict of a candidate review'
expect 1 "candidate: $c12 is the worktree; recorded: preflight $c12 (same), observations none"
expect 1 "open: unticked 1; dispatches not reconciled 1; repair limit 0 of 3 packages revised, none accepted; preflight clean"
expect 1 "next: recover the 1 dispatch(es) not reconciled under the continuation rules before choosing a retry"
"$RECORD" dispatch --change widget --package "widget@$c12.1" --role implementer --agent dan --status returned > /dev/null 2>&1
capture "$FIREFLY" resume widget
expect 1 'next: firefly-implement: continue from the first task group that is incomplete and whose dependencies are satisfied; firefly tasks widget lists the unfinished items'
echo "ok resume: a dispatched task group makes the candidate in-progress; a dispatch not reconciled is the next thing to recover"

# 4. A REVISE of the candidate's first package sends it back to a repair
#    round, and the next step is the section that holds the rounds.
review() { # <package> <reviewer> <verdict>
  "$RECORD" dispatch --change widget --package "$1" --role reviewer --agent "$2" --status sent > /dev/null 2>&1
  "$RECORD" dispatch --change widget --package "$1" --role reviewer --agent "$2" --status returned > /dev/null 2>&1
  "$RECORD" verdict --change widget --package "$1" --reviewer "$2" --role reviewer --scenarios S-001 --verdict "$3" > /dev/null 2>&1
}
review "widget@$c12.1" rev2 REVISE
capture "$FIREFLY" resume widget
expect 1 "state: in-progress — REVISE@$c12.1 (REVISE) on record, no repair round after it"
expect 1 "candidate: $c12 is the worktree; recorded: preflight $c12 (same), observations none, package $c12.1 (same)"
expect 1 'next: firefly-implement, "### Repair rounds and the repair budget" step 5'
"$RECORD" budget --change widget --round 1 --scenario S-001 --progress no --implementer dan --note "first repair" > /dev/null 2>&1
capture "$FIREFLY" resume widget
expect 1 "state: in-progress — REVISE@$c12.1 (REVISE) on record, 1 repair round(s) after it"
echo "ok resume: a REVISE on record makes the candidate in-progress and the next step a repair round"

# 5. The repair limit is reached and not released: the next step is the stop.
review "widget@aaaaaaaaaaaa.2" rev3 REVISE
review "widget@bbbbbbbbbbbb.3" rev4 REVISE
capture "$FIREFLY" resume widget
expect 1 'state: in-progress — REVISE@bbbbbbbbbbbb.3 (REVISE) on record'
expect 1 'repair limit reached'
expect 1 ', not released (3 packages revised, none accepted); preflight clean'
expect 1 'next: firefly-implement, "### Repair rounds and the repair budget" step 5 and "## Stop and escalate": the repair limit is reached and not released'
echo "ok resume: a repair limit reached and not released is said on the open line and in the next step"

# 6. An ACCEPT that holds on the candidate: the next step is the finish gate.
#    Its brief pins what the package fixed.
mkdir -p "openspec/changes/widget/evidence/$c12/1"
printf -- '- Candidate snapshot: %s\n- Spec version: %s\n- Task package version: %s\n' "$cand" "$spec" "$tasks" > "openspec/changes/widget/evidence/$c12/1/brief.md"
review "widget@$c12.1" rev5 ACCEPT
capture "$FIREFLY" resume widget
expect 1 "state: accepted — ACCEPT@$c12.1 (ACCEPT) holds on $c12"
expect 1 'next: the finish gate under firefly-implement'
# The implementation moves: the acceptance no longer holds, and the state is
# read from what moved.
printf 'implementation, changed\n' > "$repo/src/a.txt"
capture "$FIREFLY" resume widget
expect 1 "state: in-progress — the widget@$c12.1 acceptance no longer holds"
expect 1 'next: firefly-implement: the candidate changed after its acceptance; the affected behavior is verified again on the candidate'
printf 'implementation\n' > "$repo/src/a.txt"
echo "ok resume: an acceptance is read against the candidate present, and one that moved is in-progress again"

# 7. A completion on record with the delivery checks off: what follows is
#    firefly-archive's to read.
sed -i 's/^- \[ \] 1\.2/- [x] 1.2/' openspec/changes/widget/tasks.md
sleep 1
"$RECORD" gate --change widget --decision complete --required accepted --dispatches clear \
  --condition "accepted:verified:progress.md#widget@$c12.1" --delivery-checks off > /dev/null 2>&1
capture "$FIREFLY" resume widget
expect 0 'state: undetermined — the last finish gate completed with the delivery checks off'
expect 0 'next: what follows a completion is commissioned separately: firefly-pr, firefly-docs, firefly-archive'
echo "ok resume: after a completion on record the state is undetermined and named for firefly-archive"

# 8. A call that names no change takes the only one open; with two open it
#    names them, and the reading comes as JSON on request.
make_change other
"$RECORD" mandate --change other --id other-delivery --objective "Deliver other" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
mkdir -p "$repo/openspec/changes/bare/specs/x"
printf '## Why\n\nBare.\n' > "$repo/openspec/changes/bare/proposal.md"
printf '## ADDED Requirements\n\n#### Scenario: nothing (S-009)\n' > "$repo/openspec/changes/bare/specs/x/spec.md"
git -C "$repo" add -A
git -C "$repo" commit -qm bare
capture "$FIREFLY" resume
expect 2 '请点名一个：'
assert_contains "$output" 'bare'
assert_contains "$output" 'other'
capture "$FIREFLY" resume other
expect 1 'resume: change other — mandate other-delivery, Deliver other'
expect 1 'state: unready — no ready decision on record'
capture "$FIREFLY" resume widget --json
expect 0 '"state": "undetermined"'
assert_contains "$output" '"refused": ['
capture "$FIREFLY" resume nope
expect 2 'firefly resume: nope 不是活跃变更'
capture "$FIREFLY" resume --help
expect 0 '用法：firefly resume [变更ID]'
echo "ok resume: a call that names no change takes the one open and names two; an inactive change is exit 2; --json and --help"

# 9. What the records do not hold is undetermined, and what is missing is
#    named: a mandate row, then a task package.
capture "$FIREFLY" resume bare
expect 1 'resume: change bare — mandate none'
expect 1 'state: undetermined — no mandate row is on record'
expect 1 'next: firefly-implement, "## Stop and escalate": owner, the requirement owner'
"$RECORD" mandate --change bare --id bare-delivery --objective "Deliver bare" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
capture "$FIREFLY" resume bare
expect 1 'state: undetermined — the change has no task package'
expect 1 'next: firefly-propose, for the task package and its joint review'
echo "ok resume: what the records do not hold is undetermined, and what is missing is named"

# 10. A completion on record that the records do not hold now — written by a
#     recorder that checked nothing: its following states are not read; the
#     run is told that the completion does not hold and to stop for it.
make_change stale
"$RECORD" mandate --change stale --id stale-delivery --objective "Deliver stale" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
"$RECORD" dispatch --change stale --package "stale@$c12.1" --role implementer --agent dan --status sent --work 1 --worktree "$repo" > /dev/null 2>&1
"$RECORD" dispatch --change stale --package "stale@$c12.1" --role implementer --agent dan --status returned > /dev/null 2>&1
sed -i 's/^- \[ \] 1\.1/- [x] 1.1/' openspec/changes/stale/tasks.md
# The row joins the table of the finish gates: the blank line the recorder
# leaves at the end of the record is dropped first, so the table stays one.
awk '{ lines[NR] = $0 } END { last = NR; while (last > 0 && lines[last] == "") last--; for (i = 1; i <= last; i++) print lines[i] }' "$ledger" > "$FIREFLY_TMP_DIR/ledger"
cat "$FIREFLY_TMP_DIR/ledger" > "$ledger"
printf '| %s | complete | accepted | accepted=verified (evidence: progress.md#stale@%s.1) | yes | clear | change: stale; written before the gate checked |\n' \
  "$(date -d '+2 seconds' '+%Y-%m-%dT%H:%M:%S%z')" "$c12" >> "$ledger"
capture "$FIREFLY" resume stale
expect 1 'state: undetermined — the last finish gate completed, but a completion recorded now would be refused: the completion on record does not hold'
expect 1 'complete would be refused: unticked: 1 task item(s) of change stale'
expect 1 'next: firefly-implement, "## Stop and escalate": the completion on record would be refused now, for the reason(s) on the complete line'
echo "ok resume: a completion on record that the records do not hold is said so, and the next step is the stop"

# 11. An escalation on record that rows of the change followed, with no
#     decision on record after it, is said on the open line.
make_change passed
"$RECORD" mandate --change passed --id passed-delivery --objective "Deliver passed" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
"$RECORD" gate --change passed --decision escalate --required accepted --dispatches blocked \
  --condition "accepted:blocked:the reviewer named a decision of the requester" > /dev/null 2>&1
capture "$FIREFLY" resume passed
assert_not_contains "$output" 'escalation_passed'
sleep 1
"$RECORD" dispatch --change passed --package "passed@111111111111.1" --role reviewer --agent rev --status sent > /dev/null 2>&1
capture "$FIREFLY" resume passed
expect 1 'escalation_passed: yes — escalate at '
assert_contains "$output" ', 1 row(s) after it, no decision on record'
echo "ok resume: an escalation that rows of the change followed with no decision on record is said as passed"

echo "resume test passed"
rm -rf "$FIREFLY_TMP_DIR"
