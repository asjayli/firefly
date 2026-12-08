#!/usr/bin/env bash
# Mutation check of the test suite. Each mutation in cases.mjs removes or
# loosens one control of the runtime or of the text that carries a safety
# rule, in a copy of the working tree; the whole test suite must then fail on
# at least one test it did not fail on before. The control must be unchanged:
# an entry whose original wording is gone stops the run, so a rewrite cannot
# leave a mutation that no longer mutates anything.
#
# Not a test-*.sh: a run takes minutes, and CI runs it on main only.
#
#   tests/mutation/run.sh [mutation-id...]
#
# Exit 0 when every mutation is detected, 1 when one survives, 2 when the
# unmutated copy or an entry is unusable. A test that exits 77 skipped; a
# skipped test detects nothing.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CASES="$ROOT/tests/mutation/cases.mjs"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/firefly-mutation.XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT
export TMPDIR="$WORK/tmp"
mkdir -p "$TMPDIR"

command -v node >/dev/null 2>&1 || { echo "mutation: node is required" >&2; exit 2; }

# copy_tree <dest> — the working tree as it is, tracked or not, without what
# Git ignores: a clean copy that includes uncommitted changes. The copy is
# made a working tree of its own: a test may read the tree as Git does, the
# untracked files among them.
copy_tree() {
  mkdir -p "$1"
  git -C "$ROOT" ls-files -z --cached --others --exclude-standard |
    tar -C "$ROOT" -c --null -T - -f - | tar -x -C "$1"
  git -C "$1" init -q
}

# run_suite <tree> — the tests that fail on the copy at <tree>, one per line.
run_suite() {
  local tree="$1" test status
  for test in "$tree"/tests/test-*.sh; do
    status=0
    (cd "$tree" && bash "$test" > "$WORK/log.$(basename "$test")" 2>&1) || status=$?
    # 77 is a skip: a test that did not run detects nothing.
    [[ "$status" -ne 0 && "$status" -ne 77 ]] && printf '%s\n' "$(basename "$test")"
  done
}

ids=("$@")
[[ ${#ids[@]} -gt 0 ]] || mapfile -t ids < <(node "$CASES" --list)

echo "mutation: copying the working tree"
control_tree="$WORK/control"
copy_tree "$control_tree"
mapfile -t control < <(run_suite "$control_tree")
if [[ ${#control[@]} -gt 0 ]]; then
  printf 'mutation: the unmutated copy already fails (%s); nothing to compare against\n' "${control[*]}" >&2
  exit 2
fi
echo "mutation: the unmutated copy passes every test"

detected=0
survived=()
for id in "${ids[@]}"; do
  tree="$WORK/mutated"
  rm -rf -- "$tree"
  copy_tree "$tree"
  if ! note="$(node "$CASES" "$id" "$tree")"; then
    printf 'mutation: %s is unusable: %s\n' "$id" "$note" >&2
    exit 2
  fi
  mapfile -t failures < <(run_suite "$tree")
  found=()
  for failure in "${failures[@]}"; do
    [[ " ${control[*]-} " == *" $failure "* ]] || found+=("$failure")
  done
  if [[ ${#found[@]} -gt 0 ]]; then
    detected=$((detected + 1))
    printf '%s\tDETECTED\tby %s\n' "$id" "${found[*]}"
  else
    survived+=("$id")
    printf '%s\tSURVIVED\t%s\n' "$id" "$note"
  fi
done

echo "mutation: $detected of ${#ids[@]} detected, ${#survived[@]} survived"
[[ ${#survived[@]} -eq 0 ]] || exit 1
