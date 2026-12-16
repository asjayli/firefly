#!/usr/bin/env bash
# Step 7 of test-open.sh: an escalation on record that the run then passed. A
# change whose last `escalate` finish-gate row is followed by rows of its own
# and by no decision — a mandate row recorded again, a release, a completion —
# is listed with `escalation_passed`; a decision on record ends it. The
# repository of the fixture is its own, as in open-carriers.sh.
# shellcheck disable=SC2154

esc="$FIREFLY_TMP_DIR/passed"
mkdir -p "$esc/openspec/changes/export"
git -C "$esc" init -q
git -C "$esc" -c user.name=firefly -c user.email=firefly@example.invalid commit -q --allow-empty -m base
printf '# Proposal\n\n## Mandate\n\n| Time | Mandate id | Objective | Permitted effects | Terminal condition |\n|---|---|---|---|---|\n%s\n' \
  '| 2026-12-01T00:00:00+0000 | export-1 | Deliver | edit src/ | accepted candidate |' > "$esc/openspec/changes/export/proposal.md"
esc_record() { (cd "$esc" && "$RECORD" "$@") > /dev/null 2>&1; }
# esc_gate — the time of the change's `escalate` gate row.
esc_gate() { awk -F' \\| ' '$2 == "escalate" { print substr($1, 3) }' "$esc/$ledger" | tail -1; }
esc_open() { capture "$FIREFLY" open --root "$esc"; }

# The escalation on record, and nothing after it: nothing was passed.
esc_record gate --change export --decision escalate --required accepted --dispatches blocked \
  --condition 'accepted:blocked:the reviewer named a decision of the requester'
esc_open
assert_contains "$output" 'gate=escalate'
assert_not_contains "$output" 'escalation_passed'
# Rows of the change follow it, and no decision does: the escalation was passed.
sleep 1
esc_record dispatch --change export --package export@111111111111.1 --role reviewer --agent rev --status sent
esc_record dispatch --change export --package export@111111111111.1 --role reviewer --agent rev --status returned
esc_record verdict --change export --package export@111111111111.1 --reviewer rev --role reviewer --scenarios S-1 --verdict REVISE
esc_open
assert_contains "$output" "escalation_passed: yes — escalate at $(esc_gate), 3 row(s) after it, no decision on record"
capture "$FIREFLY" open --root "$esc" --json
assert_contains "$output" '"escalation": {'
# A mandate row recorded again is a decision on record: the escalation is answered.
sleep 1
esc_record mandate --change export --id export-2 --objective 'Deliver export as the requester decided' --effects 'edit src/' --terminal 'accepted candidate'
esc_open
assert_not_contains "$output" 'escalation_passed'
echo "ok open: an escalation followed by rows of its change and no decision on record is listed as passed; a mandate recorded again ends it"
