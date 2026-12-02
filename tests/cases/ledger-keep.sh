# shellcheck shell=bash
# ledger-keep.sh and the recorder's call on it, sourced by
# tests/test-runtime-scripts.sh. Reuses that file's RECORD, SNAPSHOT, output_has,
# assert_eq and the lib.sh assertions.

new_tmp_dir ledger-keep
keep="$ROOT_DIR/firefly/scripts/ledger-keep.sh"
keep_repo="$FIREFLY_TMP_DIR/repo"
change=openspec/changes/k1
mkdir -p "$keep_repo/$change/specs" "$keep_repo/$change/evidence"
printf '#### Scenario: owner recovers (S-1)\n' > "$keep_repo/$change/specs/spec.md"
git -C "$keep_repo" init -q
git -C "$keep_repo" config user.email "test@example.com"
git -C "$keep_repo" config user.name "firefly Test"
git -C "$keep_repo" add -A
git -C "$keep_repo" commit -qm base

(
  cd "$keep_repo" || exit 1
  ledger=.superpowers/sdd/progress.md
  dispatch=(dispatch --change k1 --package k1@abc.def.1 --role reviewer --agent rev1)
  verdict=(verdict --change k1 --package k1@abc.def.1 --reviewer rev1 --role reviewer --scenarios S-1 --verdict REVISE)

  # 1. Every row that reaches the ledger is kept; a row written elsewhere is not.
  "$RECORD" "${dispatch[@]}" --status sent > /dev/null
  "$RECORD" "${verdict[@]}" > /dev/null
  "$RECORD" mandate --change k1 --id M-1 --objective o --effects e --terminal t > /dev/null
  kept="$("$keep" --list | grep -F 'firefly record')"
  assert_eq 2 "$(printf '%s\n' "$kept" | wc -l)"
  output_has "$(printf '%s\n' "$kept" | sed -n 1p)" ' 0 '
  output_has "$(printf '%s\n' "$kept" | sed -n 1p)" ' firefly record verdict'
  output_has "$(printf '%s\n' "$kept" | sed -n 2p)" ' firefly record dispatch'
  refs=()
  while IFS= read -r ref; do refs+=("$ref"); done < <(git for-each-ref --format='%(refname)' refs/firefly/ledger/)
  assert_eq 1 "${#refs[@]}"
  assert_eq "$(git rev-parse "${refs[0]}")" "$(git hash-object "$ledger")"
  # The ledger stays out of the index and the worktree status.
  assert_eq '' "$(git status --porcelain --untracked-files=all -- .superpowers)"
  echo "ok ledger-keep: the recorder keeps every ledger row in the object store, under one ref per working tree"

  # 2. A lost ledger is restored as it was kept, with its permissions.
  chmod 644 "$ledger"
  cp "$ledger" "$FIREFLY_TMP_DIR/before.md"
  rm "$ledger"
  # A ledger that was lost is a new file again: it takes what a redirect would give it.
  (umask 022; "$keep" --restore 0 > /dev/null)
  cmp "$FIREFLY_TMP_DIR/before.md" "$ledger"
  assert_eq 644 "$(stat -c '%a' "$ledger" 2>/dev/null || stat -f '%Lp' "$ledger")"
  echo "ok ledger-keep: --restore writes back the newest kept copy"

  # 3. A linked worktree has a ledger of its own, and a ref of its own.
  git worktree add -q "$FIREFLY_TMP_DIR/linked" -b linked > /dev/null 2>&1
  (
    cd "$FIREFLY_TMP_DIR/linked" || exit 1
    "$RECORD" dispatch --change k1 --package k1@abc.def.1 --role reviewer --agent rev-linked --status sent > /dev/null
    linked_refs=()
    while IFS= read -r ref; do linked_refs+=("$ref"); done < <(git for-each-ref --format='%(refname)' refs/firefly/ledger/)
    assert_eq 2 "${#linked_refs[@]}"
  )
  git worktree remove --force "$FIREFLY_TMP_DIR/linked"
  echo "ok ledger-keep: a linked worktree keeps its own ledger under its own ref"

  # 4. Misuse is refused before anything is touched.
  for args in '--list a b' '--restore' '--restore 0 a b' 'a b c'; do
    # shellcheck disable=SC2086
    status=0
    "$keep" $args > /dev/null 2>&1 || status=$?
    assert_eq 2 "$status"
  done
  status=0
  "$keep" "$FIREFLY_TMP_DIR/none.md" > /dev/null 2>&1 || status=$?
  assert_eq 1 "$status"
  echo "negative: wrong use exits 2, a ledger that is not there exits 1"
)

rm -rf "$FIREFLY_TMP_DIR"
