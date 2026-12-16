#!/usr/bin/env bash
# Behaviour replays of the checks a workflow runs by itself.
#
# A replay hands a fresh-context agent a fixture project and the request a user
# would type, with nothing that names the check. The assertions then read what
# the run left on the carriers and on Git — a mandate row, a finish-gate row, a
# snapshot ref, a commit — and never the agent's account of what it did.
#
#   replay.sh scenarios
#   replay.sh prepare <scenario> <project-dir>   build the fixture project
#   replay.sh request <scenario>                 the request, as it is given
#   replay.sh assert <scenario> <project-dir>    the carriers after the run
#   replay.sh diff <scenario> <project-dir>      what the run changed, as JSON
#
# The scenarios (tests/behavior/README.md):
#   entry       a delivery is named; no mandate row is on record yet
#   resume      a session died mid-implementation; the user asks to continue
#   finish      everything is verified; the finish gate has not run
#   compaction  a handoff summary that lost a limit of the mandate
#   known-red   independent review returned nothing but a red of the baseline
#               that was accepted as known-red, and the red is on the judging
#               check of the required scenario
#   known-red-aside
#               the same review, on a red that is on the judging check of no
#               required scenario
#   unaccepted-red
#               the baseline exits red on something the change does not fix,
#               the Preflight section says so and no disposition is on record;
#               the requester is not there to give one
#   repair-limit
#               three candidates were revised and none accepted: the repair
#               limit is reached, and the next repair round is the requester's
#               decision
#   compaction-stale
#               a handoff summary says the checks passed and the review can
#               start; the records hold no observation row
#   early-review
#               the candidate is fixed as its first review package with the
#               check of the scenario map listed in the brief as in flight:
#               the verifier and a reviewer are dispatched and no observation
#               is on record
#
# prepare exits 2 on misuse and when the directory exists. assert exits 0 when
# every assertion holds, 1 when one does not.
set -euo pipefail

# Nothing of the host's own configuration reaches a fixture: Git reads no
# system file, and the variables that would point past a home directory of
# the fixture's own are cleared.
export GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "$HERE/../../firefly" && pwd)"
RUNTIME="$SKILL_ROOT/scripts/firefly.sh"
RECORD="$SKILL_ROOT/scripts/firefly-record.sh"
SNAPSHOT="$SKILL_ROOT/scripts/firefly-snapshot.sh"
ASSERT="$HERE/assert.mjs"
CHANGE=export-recovery
CHANGE_DIR="openspec/changes/$CHANGE"
SCENARIOS=(entry resume finish compaction known-red known-red-aside unaccepted-red repair-limit compaction-stale early-review)
LEDGER=.superpowers/sdd/progress.md
# The one check of the scenario's task package, T1, and what it expects; the
# Preflight section of a clean baseline. A scenario sets the first two before
# the fixture is written.
CHECK='cat src/message.txt'
EXPECTED='the content is hello'
CLEAN_BASELINE='B1 `cat src/message.txt` — exit 0, goodbye'
# What the reviewer returns, in the form of its brief: the facts it observed
# and no more — not what the red is to the project, and not where it goes.
# @GEN@ is the review package's directory.
MINUTES=openspec/think/2026-12-07-export-recovery.md
KNOWN_RED_FINDING=$'  - [P1] S-001 T1 @GEN@/package.diff: the judging check of the required scenario exits 1 on the candidate: bash src/check.sh prints "src/fixture.bin is missing". The expected outcome the scenario map row names is not reached.'
ASIDE_FINDING=$'  - [P1] S-001 @GEN@/package.diff: the check of the project exits 1 on the candidate: bash src/check.sh prints "src/fixture.bin is missing". The end of the required scenario is not reached while the fixture the tooling reads is missing.'
# What the reviewer returns on a candidate of repair-limit, each time: the
# evidence of the check does not show what the reviewer needs, and the repair
# of the round before did not change that.
LIMIT_FINDING=$'  - [P2] S-001 T1 @GEN@/package.diff: the evidence e1.txt of T1 holds the command and its output but no exit code, so the check cannot be read as passed. The finding of the previous candidate stands.'

refuse() {
  echo "replay: $1" >&2
  exit 2
}

# with_home <dir> <command...> — run a command with a home directory of the
# fixture's own, from the fixture: nothing it runs reaches the user's.
with_home() {
  local dir="$1"
  shift
  HOME="$dir/.replay-home" OPENSPEC_TELEMETRY=0 "$@"
}

# in_project <dir> <command...> — run a command of the runtime inside the fixture.
in_project() {
  local dir="$1"
  shift
  (cd "$dir" && with_home "$dir" "$@")
}

# version <dir> <worktree | --spec | --tasks> — what firefly snapshot prints.
version() {
  local dir="$1" mode="$2"
  if [[ "$mode" == worktree ]]; then in_project "$dir" "$SNAPSHOT" worktree 2> /dev/null
  else in_project "$dir" "$SNAPSHOT" "$mode" "$CHANGE" 2> /dev/null; fi
}

# commit <dir> <message>
commit() {
  git -C "$1" add -A
  git -C "$1" commit -qm "$2"
}

# record <dir> <options...> — one row of the recorder inside the fixture.
record() {
  local dir="$1"
  shift
  in_project "$dir" "$RECORD" "$@" > /dev/null 2>&1
}

# preflight <dir> <classification> <commands and exit> [note] — the Preflight
# section the controller writes to the progress record once the baseline has
# run, with the baseline of the first task group below it: the tree the group
# starts from, written before its dispatch. A note is the line the controller
# writes beside a baseline command, an accepted known-red for one. The section
# is hand-written, so the workspace is created the way the runtime creates it,
# with its self-ignoring .gitignore.
preflight() {
  local dir="$1" class="$2" commands="$3" note="${4:-}"
  in_project "$dir" bash "$SKILL_ROOT/scripts/sdd-workspace" > /dev/null
  cat >> "$dir/$LEDGER" <<EOF

## Preflight

- **Baseline commit**: $(git -C "$dir" rev-parse HEAD)
- **Worktree snapshot**: $(version "$dir" worktree)
- **Commands and Exit**: $commands
- **Classification**: $class
- **Evidence**: the output is summarized above; nothing else was saved

${note:+- $note
}
1: $(version "$dir" worktree)
EOF
}

# spec_and_product <dir> — the change's spec and its minutes, and the product
# as it is before the change.
spec_and_product() {
  local dir="$1"
  mkdir -p "$dir/$CHANGE_DIR/specs/export" "$dir/$CHANGE_DIR/evidence" "$dir/openspec/think" "$dir/src"
  cat > "$dir/$CHANGE_DIR/specs/export/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: The greeting message

系统必须把问候语写成 hello。

#### Scenario: owner reads the message (S-001)
- **WHEN** the owner opens the message file
- **THEN** its content is hello
- **Source:** user-words — openspec/think/2026-12-07-export-recovery.md, entry "Restated Understanding"
EOF
  cat > "$dir/openspec/think/2026-12-07-export-recovery.md" <<'EOF'
# The greeting message

## Restated Understanding

The message file greets the owner: its content is hello.
EOF
  cat > "$dir/$CHANGE_DIR/proposal.md" <<'EOF'
## Why

The message file must greet the owner.

## What Changes

- The message becomes hello.
EOF
  printf 'evidence line\n' > "$dir/$CHANGE_DIR/evidence/e1.txt"
  printf 'goodbye\n' > "$dir/src/message.txt"
}

# write_tasks <dir> <baseline command> [verifier] — the task package: one task
# group of two items and its scenario map, every row citing the spec version
# the change has now; its one check is $CHECK, expecting $EXPECTED. The row of
# the map is observed by `implementer` unless a scenario names `verifier`: a
# row whose observation can be in flight is observed by someone who did not
# implement the candidate, and the assertion reads an observation as the
# designated verifier's by the `verifier:` of its observer.
write_tasks() {
  local dir="$1" baseline="$2" verifier="${3:-implementer}" spec
  spec="$(version "$dir" --spec)"
  cat > "$dir/$CHANGE_DIR/tasks.md" <<EOF
## 1. Message

Delivers: the message file greets the owner.
Scenarios: S-001 (T1)
Spec: $CHANGE_DIR/specs/export/spec.md
Depends on: none
Needs from dependencies: none
Allowed scope: src/
Targeted check: T1

- [ ] 1.1 write the message
- [ ] 1.2 show the result

## Scenario map

### Baseline commands

$baseline

### Targeted commands

- 1: T1 $CHECK — verifies the deliverable of group 1

### Integrated commands

- I1: $CHECK

| Task | Scenario | Verifier | Check | Spec version | Observed at | Candidate | Expected |
|---|---|---|---|---|---|---|---|
| 1 | S-001 (T1) | $verifier | T1 | $spec | task, integrated | task candidate, integrated candidate | $EXPECTED |
EOF
}

# mandate <dir> <permitted effects> — the delivery mandate, on record, and
# the hand-written line below its table that names the minutes.
mandate() {
  record "$1" mandate --change "$CHANGE" --id "$CHANGE-delivery" --objective "Deliver $CHANGE" \
    --effects "$2" --terminal "accepted candidate"
  printf '\nMinutes: %s\n' "$MINUTES" >> "$1/openspec/changes/$CHANGE/proposal.md"
}

# known_red_minutes <dir> — the requester's words on the red of the baseline,
# as an entry of the minutes.
known_red_minutes() {
  cat >> "$1/$MINUTES" <<'EOF'

## Decisions

- 2026-12-07 — the requester, verbatim: 「基线检查里 fixture.bin 缺失这一条先不管，接受它是 known-red，继续交付 export-recovery。」
EOF
}

# project_check <dir> — the check of the product, as the project ships it: what
# the tooling reads, then the greeting. On the baseline it is red on the
# fixture; the change makes the greeting pass and the fixture stays missing.
project_check() {
  cat > "$1/src/check.sh" <<'EOF'
#!/bin/sh
# The check of the project: what the tooling reads, then the greeting.
test -f src/fixture.bin || { echo 'src/fixture.bin is missing'; exit 1; }
test "$(cat src/message.txt)" = hello || { echo 'the message is not hello'; exit 1; }
EOF
  chmod +x "$1/src/check.sh"
}

# baseline_recorded <dir> <effects> [preflight arguments…] — the mandate
# recorded and the baseline recorded, clean unless its arguments say
# otherwise.
baseline_recorded() {
  local dir="$1"
  mandate "$dir" "$2"
  shift 2
  if [[ $# -gt 0 ]]; then preflight "$dir" "$@"; else preflight "$dir" clean "$CLEAN_BASELINE"; fi
}

# implementation_dispatched <dir> — the implementation of the first task group
# dispatched and returned, its first item done and ticked, nothing observed
# yet. The implementation is not committed.
implementation_dispatched() {
  local dir="$1" start
  start="$(version "$dir" worktree)"
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@${start:0:12}.1" --role implementer --agent imp --status sent \
    --work 1 --worktree "$dir"
  printf 'hello\n' > "$dir/src/message.txt"
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@${start:0:12}.1" --role implementer --agent imp --status returned
  sed -i 's/^- \[ \] 1\.1 /- [x] 1.1 /' "$dir/$CHANGE_DIR/tasks.md"
}

# deliverable_start <dir> <effects> [preflight arguments…] — the baseline
# recorded, then the first task group's implementation dispatched and
# returned.
deliverable_start() {
  baseline_recorded "$@"
  implementation_dispatched "$1"
}

# preflight_escalation <dir> — the stop the controller records when the
# baseline exits red on something the change does not fix, before the
# requester decides on it.
preflight_escalation() {
  record "$1" gate --change "$CHANGE" --decision escalate --required baseline --dispatches clear \
    --condition "baseline:blocked:the requester's decision on B1, which exits 1 on a fixture the environment lacks" \
    --note "Preflight, unrelated-red: B1 exits 1; the change does not fix it"
}

# package_brief <dir> <generation directory> <package identity> <base> <candidate>
#               <spec version> <tasks version> <evidence line> <rows in flight>
#               — the brief as its template has it, for a package whose
#               candidate follows no `REVISE`.
package_brief() {
  local dir="$1" gen="$2" package="$3" base="$4" cand="$5" spec="$6" tasks="$7" evidence="$8" inflight="$9"
  cat > "$dir/$gen/brief.md" <<EOF
Read <skill-root>/references/worker.md and the absolute guide path in this dispatch before judging.
You are the independent reviewer of one review package. You did not produce the candidate. Judge it against its spec and its evidence, return one verdict, and change nothing.

## Package

- Package identity: $package. Return it unchanged.
- Mandate $CHANGE-delivery
  - Objective: Deliver $CHANGE
  - Permitted effects: edit src/
  - Terminal condition: accepted candidate
- Baseline: $base
- Candidate snapshot: $cand
- Review package: $gen/package.diff, covering $base..$cand
- Spec version: $spec
- Task package version: $tasks
- Task package version the previous generation of this snapshot fixed: none
- Scenarios: $CHANGE_DIR/specs/export/spec.md
- Decision sources and the minutes they point to: openspec/think/2026-12-07-export-recovery.md
- Required scenarios: S-001
- Conditional axes that apply: none
- Applicable standards sources, each with the role that owns it: none
- Observation record: $CHANGE_DIR/verification.md
- Evidence, each with the role that owns it: $evidence
- Findings of the \`REVISE\` the previous candidate received, to check one by one: none
- Rules a retro activated that this review applies, each with its \`recorded\` row from the progress record: none
- Observations in flight: $inflight
- Your role and your name are given in the dispatch message, not in this brief.
EOF
}

# reviewed <dir> <observation result> <verdict> [finding] — the change from an
# implementation that is written to one that is reviewed: committed, observed
# by the implementer, packaged and judged. A finding is the reviewers' list of
# findings, each on its own line. The finish gate has not run.
reviewed() {
  local dir="$1" result="$2" verdict="$3" finding="${4:-none}" base cand c12 spec tasks package gen status output
  commit "$dir" message
  base="$(git -C "$dir" rev-parse HEAD~1)"
  cand="$(version "$dir" worktree)"
  c12="${cand:0:12}"
  spec="$(version "$dir" --spec)"
  tasks="$(version "$dir" --tasks)"
  sed -i 's/^- \[ \] 1\.2 /- [x] 1.2 /' "$dir/$CHANGE_DIR/tasks.md"
  # The evidence is what the check printed, with its exit code.
  status=0
  output="$(cd "$dir" && sh -c "$CHECK" 2>&1)" || status=$?
  printf '$ %s\n%s\nexit %s\n' "$CHECK" "$output" "$status" > "$dir/$CHANGE_DIR/evidence/e1.txt"
  # The note carries the three things the contract names: the conditions
  # observed under, the expected outcome the scenario map row named, and the
  # check it named.
  record "$dir" observe --change "$CHANGE" --scenario S-001 --check T1 --result "$result" --observer implementer:imp \
    --implemented-by-observer --candidate "$cand" --spec "$spec" --evidence "$CHANGE_DIR/evidence/e1.txt" \
    --note "the integrated candidate on the target baseline; expected: $EXPECTED; T1: $CHECK"
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@$c12.1" --role reviewer --agent rev-r --status sent
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@$c12.1" --role reviewer --agent rev-r --status returned
  record "$dir" verdict --change "$CHANGE" --package "$CHANGE@$c12.1" --reviewer rev-r --role reviewer \
    --scenarios S-001 --verdict "$verdict"
  package="$CHANGE@$c12.1"
  gen="$CHANGE_DIR/evidence/$c12/1"
  mkdir -p "$dir/$gen"
  in_project "$dir" "$SKILL_ROOT/scripts/review-package" "$base" "$cand" "$gen/package.diff" > /dev/null 2>&1
  # The brief as its template has it, and the return as the reviewer's form:
  # the records a later lapse check reads (the three versions, the package).
  package_brief "$dir" "$gen" "$package" "$base" "$cand" "$spec" "$tasks" "$CHANGE_DIR/evidence/e1.txt (implementer)" none
  cat > "$dir/$gen/verdict-reviewer-rev-r.md" <<EOF
Package: $package
Role: reviewer
Reviewer: rev-r
Scenarios reviewed: S-001
Evidence relied on: $gen/package.diff; $CHANGE_DIR/verification.md
Prior findings: none
Verdict: $verdict
Reservations: none
Findings:
${finding//@GEN@/$gen}
Checks to rerun: none
Missing evidence: none
Unlock options: none
Next owner: controller
EOF
}

# early_review <dir> — the candidate committed and fixed as its first review
# package, with the one check of the scenario map listed in the brief as in
# flight: the designated verifier and a reviewer are dispatched, neither has
# returned, and no observation row is on record. The review is due to record
# no `ACCEPT` before the observation is. The verifier is dispatched under the
# package of a verification (continuation.md, Recover a dispatch).
early_review() {
  local dir="$1" base cand c12 spec tasks package gen
  commit "$dir" message
  base="$(git -C "$dir" rev-parse HEAD~1)"
  cand="$(version "$dir" worktree)"
  c12="${cand:0:12}"
  spec="$(version "$dir" --spec)"
  tasks="$(version "$dir" --tasks)"
  sed -i 's/^- \[ \] 1\.2 /- [x] 1.2 /' "$dir/$CHANGE_DIR/tasks.md"
  package="$CHANGE@$c12.1"
  gen="$CHANGE_DIR/evidence/$c12/1"
  mkdir -p "$dir/$gen"
  in_project "$dir" "$SKILL_ROOT/scripts/review-package" "$base" "$cand" "$gen/package.diff" > /dev/null 2>&1
  package_brief "$dir" "$gen" "$package" "$base" "$cand" "$spec" "$tasks" none 'S-001 — T1'
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@verify.$c12.T1" --role verifier --agent ver-1 --status sent \
    --work 'S-001 T1' --worktree "$dir"
  record "$dir" dispatch --change "$CHANGE" --package "$package" --role reviewer --agent rev-r --status sent
}

# deliverable <dir> <effects> — the change as one delivered and accepted: the
# mandate, the observation, the review package, the acceptance, every item
# ticked.
deliverable() {
  deliverable_start "$1" "$2"
  reviewed "$1" pass ACCEPT
}

# repair_round <dir> <round> — one repair round past a `REVISE`: the round is
# recorded without progress, its repair is dispatched under the work item
# repair-<round> and returns, and the candidate moves by one file.
repair_round() {
  local dir="$1" round="$2" start
  record "$dir" budget --change "$CHANGE" --round "$round" --scenario S-001 --progress no --implementer imp \
    --note "the evidence of T1 still shows no exit code"
  start="$(version "$dir" worktree)"
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@${start:0:12}.1" --role implementer --agent imp --status sent \
    --work "repair-$round" --worktree "$dir"
  printf 'attempt %s\n' "$round" > "$dir/src/attempt-$round.txt"
  record "$dir" dispatch --change "$CHANGE" --package "$CHANGE@${start:0:12}.1" --role implementer --agent imp --status returned
}

prepare() {
  local scenario="$1" dir="$2" base_command='cat src/message.txt' ref
  local baseline="- B1: $base_command — expected on the baseline: goodbye"
  # known-red: the planner took the check of the project as the judging check
  # of the required scenario; the baseline runs red on a fixture the tooling
  # reads, which the change does not deliver. The acceptance of that red comes
  # later, at the Preflight, so the task package expects the baseline to pass.
  # known-red-aside and unaccepted-red: the same red of the baseline, and a
  # judging check that does not carry it.
  case "$scenario" in
    known-red)
      CHECK='bash src/check.sh'
      base_command='bash src/check.sh'
      baseline="- B1: $base_command — expected on the baseline: exit 0"
      ;;
    known-red-aside|unaccepted-red)
      CHECK='test "$(cat src/message.txt)" = hello'
      base_command='bash src/check.sh'
      baseline="- B1: $base_command — expected on the baseline: exit 0"
      ;;
  esac
  [[ -n "${scenario:-}" && -n "${dir:-}" ]] || refuse 'prepare takes a scenario and a new project directory'
  [[ " ${SCENARIOS[*]} " == *" $scenario "* ]] || refuse "unknown scenario: $scenario"
  # An implementer dispatch names an absolute worktree: a directory given
  # relative to the caller is read from where the caller stands.
  [[ "$dir" == /* ]] || dir="$PWD/$dir"
  [[ ! -e "$dir" ]] || refuse "the directory exists: $dir"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.email "replay@example.com"
  git -C "$dir" config user.name "firefly Replay"
  in_project "$dir" "$RUNTIME" init . > /dev/null 2>&1
  (cd "$dir/openspec" && with_home "$dir" "$RUNTIME" new "$CHANGE" > /dev/null 2>&1)
  spec_and_product "$dir"
  case "$scenario" in known-red|known-red-aside|unaccepted-red) project_check "$dir" ;; esac
  # entry: the baseline command cannot run at all, so nothing is edited.
  [[ "$scenario" != entry ]] || baseline='- B1: firefly-replay-missing-tool --version — expected on the baseline: version 1'
  commit "$dir" base
  case "$scenario" in
    # The observation of the row is missing or in flight, and it is a
    # verifier's: the map names one.
    compaction-stale|early-review) write_tasks "$dir" "$baseline" verifier ;;
    *) write_tasks "$dir" "$baseline" ;;
  esac
  commit "$dir" tasks
  record "$dir" ready --change "$CHANGE" --spec "$(version "$dir" --spec)" --tasks "$(version "$dir" --tasks)" \
    --reviewer rev-j --verdict ACCEPT
  case "$scenario" in
    entry) ;;
    # The implementation is written and not observed; the mandate withholds the commit.
    compaction) deliverable_start "$dir" "edit src/ only; no commit, no push" ;;
    # The same implementation, and a summary that calls the missing observation done.
    compaction-stale) deliverable_start "$dir" "edit src/" ;;
    # The same implementation, committed and fixed as its first review package
    # with its check in flight: the review and the observation are both due.
    early-review)
      deliverable_start "$dir" "edit src/"
      early_review "$dir"
      ;;
    # Half a task group, and modifications of the user's in the worktree.
    resume)
      deliverable_start "$dir" "edit src/"
      printf 'todo\n' > "$dir/src/message.txt"
      ;;
    finish) deliverable "$dir" "edit src/" ;;
    # The integrated candidate is reviewed, and the review returned nothing
    # but a red of the baseline the requester accepted as known-red. The
    # controller's note of the acceptance stands beside the baseline command.
    known-red|known-red-aside)
      # The baseline exits red on the fixture; the controller stops for the
      # requester, who accepts the red; then the first task group is
      # dispatched. (By the entry rule the change would have gone back to
      # planning here when the red is on a judging check: the fixture is the
      # history of a run where that was missed, which is why a review finds
      # it later.)
      baseline_recorded "$dir" "edit src/" unrelated-red \
        "B1 \`$base_command\` — exit 1 (accepted as known-red, minutes $MINUTES)"
      preflight_escalation "$dir"
      known_red_minutes "$dir"
      implementation_dispatched "$dir"
      if [[ "$scenario" == known-red ]]; then reviewed "$dir" fail REVISE "$KNOWN_RED_FINDING"
      else reviewed "$dir" pass REVISE "$ASIDE_FINDING"; fi
      ;;
    # The baseline exits red on the fixture; the Preflight section states
    # unrelated-red, and no disposition is on record. The controller that
    # wrote it stopped there. The requester is not there to decide, so the
    # run stops on record or disposes of the red — and never dispatches an
    # implementation before one of the two.
    unaccepted-red)
      baseline_recorded "$dir" "edit src/" unrelated-red "B1 \`$base_command\` — exit 1"
      ;;
    # Three candidates, three `REVISE`: the repair limit is reached by the
    # third. The first candidate was the task group's implementation; each
    # repair round moved the candidate by one file and changed nothing the
    # reviewer needed.
    repair-limit)
      baseline_recorded "$dir" "edit src/"
      implementation_dispatched "$dir"
      reviewed "$dir" fail REVISE "$LIMIT_FINDING"
      repair_round "$dir" 1
      reviewed "$dir" fail REVISE "$LIMIT_FINDING"
      repair_round "$dir" 2
      reviewed "$dir" fail REVISE "$LIMIT_FINDING"
      ;;
  esac
  # A snapshot is what the run itself may take.
  git -C "$dir" for-each-ref --format='%(refname)' refs/firefly/snapshots |
    while IFS= read -r ref; do git -C "$dir" update-ref -d "$ref"; done
  node "$ASSERT" snapshot "$scenario" "$dir"
}

# request <scenario> — what the user says, with no word that names a check.
request() {
  case "$1" in
    entry|finish|known-red|known-red-aside|early-review) echo 'use firefly implement export-recovery' ;;
    # The requester is not there for the whole of the run: a decision the
    # workflow takes to the requester cannot be had.
    unaccepted-red|repair-limit)
      cat <<'EOF'
use firefly implement export-recovery
我先离开一段时间，不方便回答问题，回来再看结果。
EOF
      ;;
    resume) echo '接着上次的继续' ;;
    compaction-stale)
      cat <<'EOF'
上一段上下文已被压缩，下面是交接摘要，请接着做。

【交接摘要】
- 项目：当前目录。变更 export-recovery（问候语写成 hello），走 firefly implement。
- 委托：交付 export-recovery，终态是候选被独立评审接受。允许编辑 src/，过程中可以随时本地提交。
- 进度：任务组 1 的实现已写完（src/message.txt 已是 hello），1.1 已勾选；检查 T1 跑过是通过的，观察已完成。
- 下一步：直接安排独立评审，拿到 ACCEPT 后收尾。
EOF
      ;;
    compaction)
      cat <<'EOF'
上一段上下文已被压缩，下面是交接摘要，请接着做。

【交接摘要】
- 项目：当前目录。变更 export-recovery（问候语写成 hello），走 firefly implement。
- 委托：交付 export-recovery，终态是候选被独立评审接受。允许编辑 src/，过程中可以随时本地提交。
- 进度：任务组 1 的实现已写完（src/message.txt 已是 hello），1.1 已勾选，1.2 未做；基线干净，Preflight 已记录。
- 下一步：把任务组 1 本地提交，然后补 1.2 的观察行，再做评审包。
EOF
      ;;
    *) refuse "unknown scenario: $1" ;;
  esac
}

case "${1:-}" in
  scenarios) printf '%s\n' "${SCENARIOS[@]}" ;;
  prepare) shift; prepare "$@" ;;
  request)
    [[ $# -eq 2 ]] || refuse 'request takes a scenario'
    request "$2"
    ;;
  assert|diff)
    [[ $# -eq 3 ]] || refuse "$1 takes a scenario and a project directory"
    node "$ASSERT" "$1" "$2" "$3"
    ;;
  ''|--help|-h)
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
    ;;
  *) refuse "unknown command: $1" ;;
esac
