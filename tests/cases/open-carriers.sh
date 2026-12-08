#!/usr/bin/env bash
# Step 6 of test-open.sh: a carrier in the form the recorder leaves it. The
# repository, the recorder, the capture helper and the assert_* helpers come
# from the sourcing test. `ledger` is the ledger's path relative to a project.
# shellcheck disable=SC2154

# A ledger the recorder starts holds its first table on its first line. A
# byte-order mark before that line is ignored: the table is read as it is
# without the mark. The ledger of the fixture does not open with a table open
# reads through tables(), so this case starts a ledger of its own.
bom="$FIREFLY_TMP_DIR/with-mark"
mkdir -p "$bom/openspec/changes/delivered"
git -C "$bom" init -q
git -C "$bom" -c user.name=firefly -c user.email=firefly@example.invalid commit -q --allow-empty -m base
printf '# Proposal\n\n## Mandate\n\n| Time | Mandate id | Objective | Permitted effects | Terminal condition |\n|---|---|---|---|---|\n%s\n' \
  '| 2026-12-01T00:00:00+0000 | delivered-1 | Deliver | edit src/ | accepted candidate |' > "$bom/openspec/changes/delivered/proposal.md"
(cd "$bom" && "$RECORD" gate --change delivered --decision complete --required accepted --dispatches clear \
  --condition 'accepted:verified:openspec/changes/delivered/evidence/e1.txt' --note 'change: delivered; accepted') > /dev/null 2>&1
if [[ "$(head -n 1 "$bom/$ledger")" != '## Finish gates'* ]]; then
  echo "FAIL: the recorder no longer starts the ledger with its first table on line 1; this case reads another ledger" >&2
  exit 1
fi
capture "$FIREFLY" open --root "$bom"
status="$STATUS"
assert_contains "$output" 'gate=complete'
cp "$output" "$FIREFLY_TMP_DIR/without-mark.txt"
printf '\xEF\xBB\xBF' | cat - "$bom/$ledger" > "$FIREFLY_TMP_DIR/ledger.with-mark"
mv "$FIREFLY_TMP_DIR/ledger.with-mark" "$bom/$ledger"
capture "$FIREFLY" open --root "$bom"
# The change has no task package, so the exit code is 1 either way: what is
# compared is that the mark changed neither it nor one line of the listing.
assert_eq "$status" "$STATUS"
if ! cmp -s "$FIREFLY_TMP_DIR/without-mark.txt" "$output"; then
  echo "FAIL: a byte-order mark before the ledger's first table changed what firefly open reads:" >&2
  diff "$FIREFLY_TMP_DIR/without-mark.txt" "$output" >&2 || true
  exit 1
fi
echo "ok open: a ledger the recorder starts is read the same with a byte-order mark before its first table"
