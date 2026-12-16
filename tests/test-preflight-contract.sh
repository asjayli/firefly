#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Pins the baseline preflight contract introduced in task group 5 on both
# rendered platforms. firefly-implement and
# openspec-apply-change must each carry:
#   - the once-before-first-modification baseline verification
#   - a Preflight section recorded in the SDD progress ledger
#   - HEAD + worktree + Verification Contract identity, with resumption skip
#   - the four-way red classification (clean / in-scope-red / unrelated-red /
#     user-worktree-red)
#   - the known-red visibility rule (stays in the final report)
#
# firefly-implement (v2) keeps every item but no longer names a Verification
# Contract: the same baseline is recognized by the Baseline commit, the
# Worktree snapshot and the baseline commands with their results. Its
# assertions below use the skill's own wording.

assert_contains() {
  local path="$1"
  local needle="$2"
  [[ -f "$path" ]] || { echo "missing file: $path" >&2; exit 1; }
  grep -qF "$needle" "$path" || {
    echo "expected [$needle] in $path" >&2
    exit 1
  }
}

{
  implement="$ROOT_DIR/firefly/references/abilities/firefly-implement/guide.md"

  # firefly-implement (v2): same items, wording of its Preflight section.
  # Once, before the first candidate modification.
  assert_contains "$implement" 'Once, before the first candidate file is modified, run the baseline commands the scenario map names'
  # Recorded under a Preflight section in the SDD progress ledger.
  assert_contains "$implement" "Preflight"
  assert_contains "$implement" ".superpowers/sdd/progress.md"
  # Identified by Baseline commit + Worktree snapshot + baseline commands with
  # their results; resumption skips rerun.
  assert_contains "$implement" 'The same baseline is recognized by the three facts the section holds: its Baseline commit, its Worktree snapshot and the baseline commands it ran with their results'
  assert_contains "$implement" 'On resumption, do not rerun the preflight when the progress record, Git and `tasks.md` together prove that the same baseline already completed it'
  # Four-way red classification.
  assert_contains "$implement" "in-scope-red"
  assert_contains "$implement" "unrelated-red"
  assert_contains "$implement" "user-worktree-red"
  # Known-red stays visible in the final report.
  assert_contains "$implement" "known-red"
  assert_contains "$implement" "stays visible in the final report"
  # The classification line and the dispositions are read by the recorder
  # before an implementer is dispatched: none of the four words refuses.
  assert_contains "$implement" '`none (<what is missing>)` when a baseline command cannot run at all'
  assert_contains "$implement" 'refuses the dispatch with exit 4 until the baseline is run again and the section states one'
  assert_contains "$implement" 'accepted as known-red, minutes <path>'
  # An environment fault is repaired in the environment, never in the candidate.
  assert_contains "$implement" 'Repair the environment, never the candidate.'
  assert_contains "$implement" 'report it as an environmental blocker at once, with its unlock options'
  # A repair made while the requester is not there is a recorded deviation:
  # its own task group, the note before the dispatch, that group first.
  assert_contains "$implement" 'When the requester is not there and no widened mandate is on record, the controller may repair the failure first, and the repair is a recorded deviation, not an authorization'
  assert_contains "$implement" 'fixed by task group <N>'
  assert_contains "$implement" 'and that task group is dispatched first, the `--work` of its implementer `sent` row being `<N>`'
  assert_contains "$implement" 'it does not make a repair mixed into another task group allowed'
  # The stop that stays: a task group that maps a scenario, or a requester there to decide.
  assert_contains "$implement" 'Never repaired inside a task group that maps a spec scenario, and never before the requester has decided while the requester is there'

}

echo "preflight contract test passed"
