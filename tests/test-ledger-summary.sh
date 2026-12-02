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
)

# 2. A ledger that is not there, a tree that is not a repository.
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
echo "negative: a missing ledger, a tree outside Git and one name too many exit 2"

echo "ledger summary test passed"
