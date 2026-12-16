#!/usr/bin/env bash
# ledger-summary.mjs: the counts a retro reads from the progress ledger.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUMMARY=(node "$ROOT_DIR/firefly/scripts/ledger-summary.mjs")
# shellcheck source=lib.sh
source "$ROOT_DIR/tests/lib.sh"

# has <text> <needle> — a fixed string inside a command's output.
has() {
  if [[ "$1" != *"$2"* ]]; then
    echo "FAIL: expected output to contain: $2" >&2
    exit 1
  fi
}

# 1. A ledger written by the recorder, then counted.
new_tmp_dir ledger-summary
repo="$FIREFLY_TMP_DIR/repo"
change=openspec/changes/c1
mkdir -p "$repo/$change/specs" "$repo/$change/evidence" "$repo/src"
printf '#### Scenario: owner recovers (S-1)\n#### Scenario: another account cannot read (S-2)\n' > "$repo/$change/specs/spec.md"
printf 'evidence line\n' > "$repo/$change/evidence/e1.txt"
git -C "$repo" init -q
git -C "$repo" config user.email "test@example.com"
git -C "$repo" config user.name "firefly Test"
git -C "$repo" add -A
git -C "$repo" commit -qm base

record="$ROOT_DIR/firefly/scripts/firefly-record.sh"
ledger="$repo/.superpowers/sdd/progress.md"
(
  cd "$repo"
  a=(dispatch --change c1 --package c1@aaa.111.1 --role reviewer --agent rev-a)
  b=(dispatch --change c1 --package c1@aaa.111.1 --role reviewer --agent rev-b)
  c=(dispatch --change c1 --package c1@aaa.111.1 --role verifier --agent ver-a)
  # Only a mandate without a change lives in the ledger.
  "$record" mandate --global --id M-1 --objective o --effects e --terminal t > /dev/null
  "$record" "${a[@]}" --status sent > /dev/null
  "$record" "${a[@]}" --status failed --reason "host lost" > /dev/null
  "$record" "${b[@]}" --status sent > /dev/null
  "$record" "${b[@]}" --status returned > /dev/null
  "$record" "${c[@]}" --status sent > /dev/null
  "$record" verdict --change c1 --package c1@aaa.111.1 --reviewer rev-b --role reviewer --scenarios S-1 --verdict REVISE > /dev/null
  # A verdict needs the sent row of the same reviewer.
  if "$record" verdict --change c1 --package c1@bbb.222.1 --reviewer rev-c --role reviewer --scenarios S-1 --verdict ACCEPT > /dev/null 2>&1; then exit 1; fi
  "$record" dispatch --change c1 --package c1@bbb.222.1 --role reviewer --agent rev-c --status sent > /dev/null
  "$record" verdict --change c1 --package c1@bbb.222.1 --reviewer rev-c --role reviewer --scenarios S-1 --verdict ACCEPT > /dev/null
  if "$record" verdict --change c1 --package c1@ccc.333.1 --reviewer rev-d --role reviewer --scenarios S-1 --verdict REVISE > /dev/null 2>&1; then exit 1; fi
  "$record" dispatch --change c1 --package c1@ccc.333.1 --role reviewer --agent rev-d --status sent > /dev/null
  "$record" verdict --change c1 --package c1@ccc.333.1 --reviewer rev-d --role reviewer --scenarios S-1 --verdict REVISE > /dev/null
  for round in 1 2 3 4; do
    progress=yes
    [[ "$round" != 1 && "$round" != 2 ]] || progress=no
    "$record" budget --change c1 --round "$round" --scenario S-1 --progress "$progress" --implementer imp --note "round $round" > /dev/null
  done
  "$record" gate --change c1 --decision escalate --required "a,b" --dispatches clear \
    --condition "a:verified:e.txt" --condition "b:blocked:Offline / requester" > /dev/null

  # The command takes the ledger by name, and finds it in a Git working tree.
  first="$("${SUMMARY[@]}" "$ledger" | head -n 1)"
  assert_eq "ledger: $ledger" "$first"
  assert_eq "$first" "$("${SUMMARY[@]}" | head -n 1)"
  assert_eq "$first" "$("${SUMMARY[@]}" --json | node -e 'process.stdin.once("data", d => console.log("ledger: " + JSON.parse(d).ledger))')"

  text="$("${SUMMARY[@]}")"
  has "$text" 'mandates: 1'
  # Five sent rows under three packages. The first reviewer's dispatch closed
  # as failed and the second's as returned; three are still open. The reviewer
  # slot of c1@aaa.111.1 was sent twice: one retry.
  has "$text" 'dispatches: 5 sent, 1 returned, 1 failed, 0 obsolete, 3 open; retries of a slot: 1'
  # The statuses of one package are listed in the order its rows appear.
  has "$text" '  c1@aaa.111.1: sent 3, failed 1, returned 1'
  has "$text" 'verdicts: ACCEPT 1, REVISE 2'
  has "$text" '  packages revised without any acceptance: 2 (c1@aaa.111.1, c1@ccc.333.1)'
  # Rounds 1 and 2 made no progress, 3 and 4 did.
  has "$text" 'repair budget: 4 rounds, 2 with progress, 2 without; longest run without progress: 2'
  has "$text" 'finish gates: escalate 1'
  has "$text" 'one per tree, not per change'
  echo "ok ledger-summary: dispatches, retries, verdicts, repair rounds and gates are counted from a real ledger"

  "${SUMMARY[@]}" --json > "$FIREFLY_TMP_DIR/summary.json"
  node -e '
    const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const check = (want, got) => { if (want !== got) { console.error(`FAIL: expected ${want}, got ${got}`); process.exit(1); } };
    check(3, s.dispatches.open); check(1, s.dispatches.retries); check(2, s.verdicts.byValue.REVISE);
    check(0, s.verdicts.byValue.RECHECK); check(0, s.verdicts.byValue.INSUFFICIENT_EVIDENCE);
    check(2, s.repairBudget.longestRunWithoutProgress); check(1, s.finishGates.escalate);
    check(2, s.verdicts.revisedWithoutAcceptance.length);
  ' "$FIREFLY_TMP_DIR/summary.json"
  echo "ok ledger-summary: --json carries the same counts as numbers"

  # The recorder starts the ledger with its first table on its first line. A
  # byte-order mark before that line changes no count.
  if [[ "$(head -n 1 "$ledger")" != '## '* ]]; then
    echo "FAIL: the recorder no longer starts the ledger with a table on line 1" >&2
    exit 1
  fi
  "${SUMMARY[@]}" | tail -n +2 > "$FIREFLY_TMP_DIR/plain.txt"
  printf '\xEF\xBB\xBF' | cat - "$ledger" > "$FIREFLY_TMP_DIR/ledger.with-mark"
  "${SUMMARY[@]}" "$FIREFLY_TMP_DIR/ledger.with-mark" | tail -n +2 > "$FIREFLY_TMP_DIR/with-mark.txt"
  if ! cmp -s "$FIREFLY_TMP_DIR/plain.txt" "$FIREFLY_TMP_DIR/with-mark.txt"; then
    echo "FAIL: a byte-order mark before the ledger's first table changed the counts:" >&2
    diff "$FIREFLY_TMP_DIR/plain.txt" "$FIREFLY_TMP_DIR/with-mark.txt" >&2 || true
    exit 1
  fi
  echo "ok ledger-summary: a byte-order mark before the ledger's first table changes no count"

  # 2. Two more changes share the ledger. c2 went through once; c3 was revised
  #    once and never twice in a row without progress; one finish gate was
  #    written before rows named their change.
  for other in c2 c3; do
    mkdir -p "$repo/openspec/changes/$other/specs" "$repo/openspec/changes/$other/evidence"
    cp "$repo/$change/specs/spec.md" "$repo/openspec/changes/$other/specs/spec.md"
    printf 'evidence line\n' > "$repo/openspec/changes/$other/evidence/e1.txt"
  done
  "$record" mandate --change c2 --id m2 --objective o --effects e --terminal t > /dev/null
  "$record" dispatch --change c2 --package c2@ddd.444.1 --role reviewer --agent rev-e --status sent > /dev/null
  "$record" dispatch --change c2 --package c2@ddd.444.1 --role reviewer --agent rev-e --status returned > /dev/null
  "$record" verdict --change c2 --package c2@ddd.444.1 --reviewer rev-e --role reviewer --scenarios S-1 --verdict ACCEPT > /dev/null
  "$record" budget --change c2 --round 1 --scenario S-1 --progress yes --implementer imp --note "round 1" > /dev/null
  "$record" gate --change c2 --decision complete --required a --dispatches clear --condition "a:verified:e.txt" > /dev/null
  "$record" dispatch --change c3 --package c3@eee.555.1 --role reviewer --agent rev-f --status sent > /dev/null
  "$record" verdict --change c3 --package c3@eee.555.1 --reviewer rev-f --role reviewer --scenarios S-1 --verdict REVISE > /dev/null
  for round in 1 2 3; do
    progress=yes
    [[ "$round" != 2 ]] || progress=no
    "$record" budget --change c3 --round "$round" --scenario S-1 --progress "$progress" --implementer imp --note "round $round" > /dev/null
  done
  "$record" gate --change c3 --decision wait --required a --dispatches waiting --condition "a:waiting:run-1" > /dev/null
  # A finish gate written before rows named their change: counted, not guessed.
  sed -i '/| change: c3 |$/a | 2026-11-01T00:00:00+0000 | complete | x | x=verified (evidence: e) | no | clear | written before rows were bound |' "$ledger"

  # With --change the counts are one change's own, read from the binding the
  # recorder writes into a note and from the package identity.
  one="$("${SUMMARY[@]}" --change c1)"
  has "$one" 'change: c1'
  has "$one" 'dispatches: 5 sent, 1 returned, 1 failed, 0 obsolete, 3 open; retries of a slot: 1'
  has "$one" 'repair budget: 4 rounds, 2 with progress, 2 without; longest run without progress: 2'
  has "$one" 'finish gates: escalate 1'
  has "$one" 'retro signal (repeated rework): yes; packages revised: 2'
  # Two packages carry a REVISE that stands and none an ACCEPT, and never
  # three rounds in a row without progress: the repair limit is not reached.
  # The first reviewer's REVISE stands: the failed row is another name's.
  has "$one" 'repair limit: 2 of 3 packages revised, none accepted'
  has "$one" 'written before rows were bound to a change: 0 repair round(s), 1 finish gate(s)'
  has "$one" 'mandates: 0'
  two="$("${SUMMARY[@]}" --change c2)"
  has "$two" 'dispatches: 1 sent, 1 returned, 0 failed, 0 obsolete, 0 open; retries of a slot: 0'
  has "$two" 'verdicts: ACCEPT 1'
  has "$two" 'finish gates: complete 1'
  has "$two" 'retro signal (repeated rework): no; packages revised: 0'
  has "$two" 'repair limit: 0 of 3 packages revised, none accepted'
  has "$two" 'mandates: 1'
  # Revised once, and never twice in a row without progress: no signal.
  three="$("${SUMMARY[@]}" --change c3)"
  has "$three" 'retro signal (repeated rework): no; packages revised: 1'
  has "$three" 'repair limit: 1 of 3 packages revised, none accepted'
  has "$three" 'repair budget: 3 rounds, 2 with progress, 1 without; longest run without progress: 1'
  has "$three" 'finish gates: wait 1'
  none="$("${SUMMARY[@]}" --change c4)"
  has "$none" 'mandates: 0'
  has "$none" 'retro signal (repeated rework): no; packages revised: 0'
  has "$none" 'repair limit: 0 of 3 packages revised, none accepted'
  # Without --change every mandate of the tree is counted, as before.
  whole="$("${SUMMARY[@]}")"
  has "$whole" 'dispatches: 7 sent, 2 returned, 1 failed, 0 obsolete, 4 open; retries of a slot: 1'
  has "$whole" 'retro signal (repeated rework): yes; packages revised: 3'
  # Over the whole tree three packages carry a REVISE that stands and none an
  # ACCEPT: the limit is reached at the third such row, and no repair round
  # released it.
  if ! grep -qE '^repair limit: reached [0-9T:+-]+, not released \(3 packages revised, none accepted\)$' <<< "$whole"; then
    echo "FAIL: the repair limit of the whole tree is not reported as reached:" >&2
    grep '^repair limit:' <<< "$whole" >&2 || true
    exit 1
  fi
  # A row written before rows were bound is named without --change too: it is
  # in the counts there, and a retro reading 0 unbound would read none.
  has "$whole" 'of them, written before rows were bound to a change: 0 repair round(s), 1 finish gate(s)'
  echo "ok ledger-summary: --change counts one change's rows by their binding, and names the retro signal per change"

  "${SUMMARY[@]}" --json --change c2 > "$FIREFLY_TMP_DIR/one.json"
  "${SUMMARY[@]}" --json > "$FIREFLY_TMP_DIR/whole.json"
  node -e '
    const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const whole = JSON.parse(require("fs").readFileSync(process.argv[2], "utf8"));
    const check = (want, got) => { if (want !== got) { console.error(`FAIL: expected ${want}, got ${got}`); process.exit(1); } };
    check("c2", s.change); check(false, s.rework.signal); check(0, s.rework.revisedPackages);
    check(1, s.mandates); check(0, s.unbound.budget); check(1, s.unbound.gates); check(1, s.finishGates.complete);
    check(1, whole.unbound.gates); check(0, whole.unbound.budget);
    check(true, whole.repairLimit.reached); check(3, whole.repairLimit.revised); check("packages", whole.repairLimit.by);
    check("", whole.repairLimit.released); check(false, s.repairLimit.reached); check(0, s.repairLimit.revised);
    check(true, whole.repairLimit.at.length > 0);
  ' "$FIREFLY_TMP_DIR/one.json" "$FIREFLY_TMP_DIR/whole.json"

  # A joint review judges the packages, not a candidate: its REVISE counts
  # for the retro signal and does not count for the repair limit. A REVISE
  # refuted by evidence (a failed dispatch row of the same name follows it)
  # counts for neither the limit nor the third package.
  for other in c5 c6; do
    mkdir -p "$repo/openspec/changes/$other/specs" "$repo/openspec/changes/$other/evidence"
    cp "$repo/$change/specs/spec.md" "$repo/openspec/changes/$other/specs/spec.md"
    printf 'evidence line\n' > "$repo/openspec/changes/$other/evidence/e1.txt"
  done
  "$record" dispatch --change c5 --package c5@ready.abc.def --role reviewer --agent joint --status sent > /dev/null
  "$record" verdict --change c5 --package c5@ready.abc.def --reviewer joint --role reviewer --scenarios S-1 --verdict REVISE > /dev/null
  "$record" dispatch --change c6 --package c6@ggg.666.1 --role reviewer --agent rev-g --status sent > /dev/null
  "$record" verdict --change c6 --package c6@ggg.666.1 --reviewer rev-g --role reviewer --scenarios S-1 --verdict REVISE > /dev/null
  "$record" dispatch --change c6 --package c6@ggg.666.1 --role reviewer --agent rev-g --status failed --reason "host lost" > /dev/null
  joint="$("${SUMMARY[@]}" --change c5)"
  has "$joint" 'retro signal (repeated rework): no; packages revised: 1'
  has "$joint" 'repair limit: 0 of 3 packages revised, none accepted'
  refuted="$("${SUMMARY[@]}" --change c6)"
  has "$refuted" 'retro signal (repeated rework): no; packages revised: 1'
  has "$refuted" 'repair limit: 0 of 3 packages revised, none accepted'
  "${SUMMARY[@]}" --json --change c6 > "$FIREFLY_TMP_DIR/refuted.json"
  node -e '
    const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const check = (want, got) => { if (want !== got) { console.error(`FAIL: expected ${want}, got ${got}`); process.exit(1); } };
    check(1, s.rework.revisedPackages); check(1, s.repairLimit.refuted); check(0, s.repairLimit.revised); check(false, s.repairLimit.reached);
  ' "$FIREFLY_TMP_DIR/refuted.json"
  echo "ok ledger-summary: the repair limit is read apart from the retro signal"
)

# 3. A ledger that is not there, a tree that is not a repository.
status=0
"${SUMMARY[@]}" "$FIREFLY_TMP_DIR/none.md" > "$FIREFLY_TMP_DIR/out" 2>&1 || status=$?
assert_eq 2 "$status"
assert_contains "$FIREFLY_TMP_DIR/out" '没有进度账本'
mkdir "$FIREFLY_TMP_DIR/plain"
status=0
# The temporary tree sits inside a repository of its own: Git must not find
# that one by walking up.
(cd "$FIREFLY_TMP_DIR/plain" && GIT_CEILING_DIRECTORIES="$FIREFLY_TMP_DIR" "${SUMMARY[@]}" > "$FIREFLY_TMP_DIR/out" 2>&1) || status=$?
assert_eq 2 "$status"
assert_contains "$FIREFLY_TMP_DIR/out" '不在 Git 仓库中'
status=0
"${SUMMARY[@]}" a.md b.md > "$FIREFLY_TMP_DIR/out" 2>&1 || status=$?
assert_eq 2 "$status"
status=0
"${SUMMARY[@]}" --change > "$FIREFLY_TMP_DIR/out" 2>&1 || status=$?
assert_eq 2 "$status"
assert_contains "$FIREFLY_TMP_DIR/out" '--change 需要一个变更 ID'
echo "negative: a missing ledger, a tree outside Git, one name too many and --change without an ID exit 2"

echo "ledger summary test passed"
