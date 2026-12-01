#!/usr/bin/env bash
# Boundary cases of the two size reports: review-package's own header, and the
# count of ignored files that firefly snapshot worktree --ignored adds.
# Sourced by tests/test-runtime-scripts.sh. Reuses that file's REVIEW_PACKAGE,
# SNAPSHOT, output_has, assert_eq and the lib.sh assertions.

new_tmp_dir package-size
size_repo="$FIREFLY_TMP_DIR/repo"
evidence=openspec/changes/c1/evidence
mkdir -p "$size_repo/$evidence"
(
  cd "$size_repo" || exit 1
  git init -q
  git config user.email "test@example.com"
  git config user.name "firefly Test"
  git commit -q --allow-empty -m base
  base="$(git rev-parse HEAD)"

  # 1. A small change: the header names its size and the digest of its body,
  #    and nothing of it leaks to standard output.
  printf 'a\nb\n' > a.txt
  git add -A
  git commit -qm "two lines"
  out="$("$REVIEW_PACKAGE" "$base" HEAD "$evidence/small.diff")"
  assert_eq 1 "$(printf '%s\n' "$out" | wc -l)"
  output_has "$out" "wrote $size_repo/$evidence/small.diff: 1 commit(s), "
  output_has "$out" ", 1 files, "
  assert_eq "# Review package: ${base}..HEAD" "$(sed -n 1p "$evidence/small.diff")"
  output_has "$(sed -n 2p "$evidence/small.diff")" "# Package summary: 1 files, +2 -0 lines"
  output_has "$(sed -n 3p "$evidence/small.diff")" "# Review size: "
  recorded="$(sed -n 4p "$evidence/small.diff")"
  if [[ "$recorded" != '# Content SHA-256: '+([0-9a-f]) ]]; then
    echo "FAIL: the package does not record a content digest: $recorded" >&2
    exit 1
  fi
  # The digest is of the body that follows the four header lines.
  assert_eq "${recorded#'# Content SHA-256: '}" "$(tail -n +5 "$evidence/small.diff" | sha256sum | cut -d ' ' -f 1)"
  echo "ok review-package: the header states the size and the digest of the body it precedes"

  # 2. A binary file is counted and named: a diff cannot show it.
  printf '\0\1\2binary' > b.bin
  git add -A
  git commit -qm "binary"
  "$REVIEW_PACKAGE" "$base" HEAD "$evidence/binary.diff" > /dev/null
  output_has "$(sed -n 2p "$evidence/binary.diff")" "# Package summary: 2 files, +2 -0 lines, 1 binary (b.bin)"
  echo "ok review-package: a binary file is named in the summary"

  # 3. Over the threshold the package says so, on paper and on stderr.
  seq 1 3100 > big.txt
  "$REVIEW_PACKAGE" "$base" WORKTREE "$evidence/big.diff" > "$evidence/big.out" 2> "$evidence/big.err"
  # Here the candidate line comes second, so the report is one line lower.
  output_has "$(sed -n 3p "$evidence/big.diff")" "# Package summary: 3 files, +3102 -0 lines, 1 binary (b.bin)"
  output_has "$(sed -n 4p "$evidence/big.diff")" "# Review size: "
  output_has "$(sed -n 4p "$evidence/big.diff")" " lines, over the 3000-line threshold"
  assert_eq 1 "$(wc -l < "$evidence/big.err" | tr -d ' ')"
  output_has "$(cat "$evidence/big.err")" "review-package: the package is "
  output_has "$(cat "$evidence/big.err")" " lines, over the 3000-line threshold"
  # The tree form keeps its candidate on the second line, ahead of the report:
  # five header lines, then the blank line the body opens with.
  assert_eq 6 "$(awk 'NF == 0 { print NR; exit }' "$evidence/big.diff")"
  output_has "$(sed -n 2p "$evidence/big.diff")" "Candidate tree: "
  echo "ok review-package: a package over the threshold warns the one who dispatches it"

  # 4. The candidate leaves out what Git ignores; on request the snapshot says
  #    how much, without changing the SHA it prints or what it writes.
  printf '.secret-*/\n' > .gitignore
  mkdir -p .secret-keys
  printf 'k\n' > .secret-keys/prod.key
  printf 'p\n' > "$evidence/after-commit.log"
  sha="$("$SNAPSHOT" worktree)"
  assert_eq "$sha" "$("$SNAPSHOT" worktree --ignored 2> "$FIREFLY_TMP_DIR/ignored.err")"
  ignored="$(cat "$FIREFLY_TMP_DIR/ignored.err")"
  output_has "$ignored" "firefly snapshot: "
  output_has "$ignored" " ignored untracked file(s) are not part of the candidate"
  # One file is ignored here; a listing beside the count tells which.
  assert_eq 1 "$(printf '%s\n' "$ignored" | sed -n 's/^firefly snapshot: \([0-9]*\) ignored.*/\1/p')"
  assert_eq 0 "$("$SNAPSHOT" worktree 2>&1 >/dev/null | wc -l)"
  if "$SNAPSHOT" worktree --other 2> "$FIREFLY_TMP_DIR/refused.err"; then exit 1; fi
  output_has "$(cat "$FIREFLY_TMP_DIR/refused.err")" "worktree takes no argument other than --ignored"
  echo "ok snapshot worktree --ignored: counts the ignored files the candidate leaves out, and only on request"
)

rm -rf "$FIREFLY_TMP_DIR"
