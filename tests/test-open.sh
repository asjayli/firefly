#!/usr/bin/env bash
set -euo pipefail

# firefly open: what is not closed in a project, read from carriers the real
# recorder wrote in a temporary Git repository; and the lines the commands of
# an entry print beside their own work through its hooks.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
FIREFLY="$root/firefly/scripts/firefly.sh"
RECORD="$root/firefly/scripts/firefly-record.sh"
SNAPSHOT="$root/firefly/scripts/firefly-snapshot.sh"
new_tmp_dir open
output="$FIREFLY_TMP_DIR/output"
err="$FIREFLY_TMP_DIR/stderr"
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

# digest / tree_digest <dir> — one digest over every file below <dir> except
# .git, so a case can prove that the command wrote nothing.
digest() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -c1-64; else shasum -a 256 | cut -c1-64; fi
}
tree_digest() {
  find "$1" -path "$1/.git" -prune -o -type f -print | LC_ALL=C sort \
    | while IFS= read -r file; do printf '%s ' "$file"; digest < "$file"; done | digest
}

# pkg <worktree | --spec | --tasks> [id] — what firefly snapshot prints.
pkg() { (cd "$repo" && "$SNAPSHOT" "$@"); }

# under <section heading> — append what standard input holds at the end of
# the ledger section <heading>, the way a record without a recorder
# subcommand is appended by hand: after its last line, before the next one.
under() {
  cat > "$FIREFLY_TMP_DIR/appended"
  awk -v heading="## $1" -v block="$FIREFLY_TMP_DIR/appended" '
    { lines[NR] = $0 }
    function appended() {
      while ((getline line < block) > 0) print line
      close(block)
    }
    function blanks() { for (k = 0; k < pending; k++) print ""; pending = 0 }
    END {
      pending = 0
      for (i = 1; i <= NR; i++) {
        if (lines[i] == "") { pending++; continue }
        if (inside && lines[i] ~ /^## /) {
          blanks()
          appended()
          print ""
          inside = 0
        }
        blanks()
        print lines[i]
        if (lines[i] == heading) inside = 1
      }
      if (inside) { blanks(); appended(); print "" }
    }' "$ledger" > "$FIREFLY_TMP_DIR/ledger.appended"
  mv "$FIREFLY_TMP_DIR/ledger.appended" "$ledger"
}

# make_change <id> — an active change with one scenario and a task group of
# two items; write_tasks adds its one-row scenario map.
make_change() {
  local id="$1" dir="$repo/openspec/changes/$1"
  mkdir -p "$dir/specs/x" "$dir/evidence" "$repo/src"
  printf 'implementation\n' > "$repo/src/a.txt"
  printf 'evidence line\n' > "$dir/evidence/e1.txt"
  printf '## Why\n\nChange %s.\n' "$id" > "$dir/proposal.md"
  printf -- '- [ ] 1.1 implement the submit path\n- [ ] 1.2 show the result\n' > "$dir/tasks.md"
  cat > "$dir/specs/x/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: export

系统必须导出文件。

#### Scenario: owner retrieves the file (S-001)
- **WHEN** the owner submits a fixed sample
- **THEN** the file content equals the fixed sample
EOF
}

# write_tasks <id> — tasks.md with the task group and the scenario map, every
# row citing the spec version the change has now.
write_tasks() {
  local id="$1" version
  version="$(pkg --spec "$id")"
  cat > "$repo/openspec/changes/$id/tasks.md" <<EOF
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
|---|---|---|---|---|---|---|---|
| 1 | S-001 (T1) | implementer | T1 | $version | task, integrated | task candidate, integrated candidate | file content equals the fixed sample |
EOF
}

# 1. The project: `export` is delivered and closed, `import` is in progress,
#    one mandate without a change is closed and one is open.
make_change export
make_change import
# A playbook of the project: its anchor is checked when the configuration is
# read, by firefly open as much as by firefly config.
mkdir -p "$repo/.firefly/playbooks"
cat > "$repo/.firefly/playbooks/implement.md" <<'EOF'
---
extends: firefly-implement
anchor: Preflight
---
The entry check of the fixture.
EOF
git -C "$repo" init -q
git -C "$repo" config user.email "test@example.com"
git -C "$repo" config user.name "firefly Test"
git -C "$repo" add -A
git -C "$repo" commit -qm base
write_tasks export
write_tasks import
git -C "$repo" add -A
git -C "$repo" commit -qm tasks
cd "$repo"
cand="$(pkg worktree)"
c12="${cand:0:12}"
spec_e="$(pkg --spec export)"
tasks_e="$(pkg --tasks export)"
spec_i="$(pkg --spec import)"
"$RECORD" mandate --change export --id export-delivery --objective "Deliver export" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
"$RECORD" observe --change export --scenario S-001 --check T1 --result pass --observer implementer:dan --implemented-by-observer \
  --candidate "$cand" --spec "$spec_e" --evidence openspec/changes/export/evidence/e1.txt --note "conditions; expected outcome; check" > /dev/null 2>&1
"$RECORD" dispatch --change export --package "export@$c12.1" --role reviewer --agent rev9 --status sent > /dev/null 2>&1
"$RECORD" dispatch --change export --package "export@$c12.1" --role reviewer --agent rev9 --status returned > /dev/null 2>&1
"$RECORD" verdict --change export --package "export@$c12.1" --reviewer rev9 --role reviewer --scenarios S-001 --verdict ACCEPT > /dev/null 2>&1
mkdir -p "openspec/changes/export/evidence/$c12/1"
printf -- '- Candidate snapshot: %s\n- Spec version: %s\n- Task package version: %s\n' "$cand" "$spec_e" "$tasks_e" > "openspec/changes/export/evidence/$c12/1/brief.md"
# The finish gate of `export` runs while its items are still unticked. With
# the delivery checks on the row is refused and nothing is written: what a
# completion owes is on record first. It is recorded with the checks off, and
# the gate says what it leaves. Its standard output stays the recorder's one
# line. It runs a second after the mandate: rows carry the second only, and a
# mandate in the second of the gate is read as after it.
sleep 1
gate_export=(gate --change export --decision complete --required accepted --dispatches clear --condition "accepted:verified:progress.md#export@$c12.1")
status=0
"$RECORD" "${gate_export[@]}" > "$FIREFLY_TMP_DIR/refused.out" 2> "$err" || status=$?
assert_eq 4 "$status"
assert_eq '' "$(cat "$FIREFLY_TMP_DIR/refused.out")"
assert_contains "$err" 'firefly record: unticked: 2 task item(s) of change export'
if grep -q 'decision complete.*export@' "$ledger"; then echo "FAIL: a refused finish gate was written" >&2; exit 1; fi
out="$("$RECORD" "${gate_export[@]}" --delivery-checks off 2> "$err")"
assert_eq 'recorded gate in .superpowers/sdd/progress.md' "$out"
assert_contains "$err" 'gate: export decision=complete unticked=2 — a completion with 2 task item(s) unticked retro-signal=no'
sed -i 's/^- \[ \]/- [x]/' openspec/changes/export/tasks.md
"$RECORD" mandate --change import --id import-delivery --objective "Deliver import" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
# The Preflight section of the ledger, and the implementer's dispatch of the
# one task group of `import`: a completion is checked against both.
printf '\n## Preflight\n\n- **Classification**: clean\n- B1: `cat src/a.txt` — exit 0\n' >> "$ledger"
"$RECORD" dispatch --change import --package "import@$c12.1" --role implementer --agent dan --status sent --work 1 --worktree "$repo" > /dev/null 2>&1
"$RECORD" dispatch --change import --package "import@$c12.1" --role implementer --agent dan --status returned > /dev/null 2>&1
# Two packages of `import` were revised; the first reviewer's dispatch was never closed.
"$RECORD" dispatch --change import --package import@aaaaaaaaaaaa.1 --role reviewer --agent rev1 --status sent > /dev/null 2>&1
"$RECORD" verdict --change import --package import@aaaaaaaaaaaa.1 --reviewer rev1 --role reviewer --scenarios S-001 --verdict REVISE > /dev/null 2>&1
"$RECORD" dispatch --change import --package import@bbbbbbbbbbbb.2 --role reviewer --agent rev2 --status sent > /dev/null 2>&1
"$RECORD" dispatch --change import --package import@bbbbbbbbbbbb.2 --role reviewer --agent rev2 --status returned > /dev/null 2>&1
"$RECORD" verdict --change import --package import@bbbbbbbbbbbb.2 --reviewer rev2 --role reviewer --scenarios S-001 --verdict REVISE > /dev/null 2>&1
"$RECORD" mandate --global --id inv-1 --objective "Find the cause" --effects "read-only" --terminal "cause returned" > /dev/null 2>&1
# A gate closes a mandate recorded before its second. One recorded in the
# second of the gate is read as after it (case 7).
sleep 1
"$RECORD" gate --global --id inv-1 --decision complete --required cause --dispatches clear --condition "cause:verified:notes.md" > /dev/null 2>&1
"$RECORD" mandate --global --id inv-2 --objective "Second investigation" --effects "read-only" --terminal "cause returned" > /dev/null 2>&1
# A finish gate recorded before rows named its change: read, not told apart.
# It belongs under ## Finish gates, after the row the recorder wrote there.
awk '{ print } /\| mandate: inv-1 \|$/ {
  print "| 2026-12-01T00:00:00+0000 | complete | x | x=verified (evidence: e) | no | clear | written before rows were bound |"
}' "$ledger" > "$FIREFLY_TMP_DIR/ledger.with.unbound.row"
mv "$FIREFLY_TMP_DIR/ledger.with.unbound.row" "$ledger"
cat >> "$ledger" <<'EOF'

## Drill records

- **2026-12-01 — import**
  - Candidate: 1111111111111111111111111111111111111111
  - Spec version: 000000000000

## Retro rules

- activated r-2 v1 by the requester; scope: implement entry; withdraw when: a delivery shows no repeat
- withdrawn r-1; observed: the withdrawal condition
- recorded r-3 v1 by the requester; scope: firefly-think; not yet activated
- a note that is neither
EOF

# 2. What is open, each item on its own line.
before="$(tree_digest "$repo")"
capture "$FIREFLY" open --root "$repo"
expect 1 'open: changes=2 open=1 dispatches_open=1 global_open=1 stale=1 rules_active=1 unreadable_rules=1 unreadable_tables=0 unbound_rows=1'
assert_contains "$output" 'env: backend=ok openspec=initialized config=ok keeps='
# The playbook anchor is checked against the references of the package the
# command was started from: an anchor the guide does not hold makes the
# configuration invalid, here as in firefly config.
sed -i 's/^anchor: Preflight$/anchor: No such anchor/' "$repo/.firefly/playbooks/implement.md"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" 'env: backend=ok openspec=initialized config=invalid (Unknown playbook anchor firefly-implement / No such anchor: '
sed -i 's/^anchor: No such anchor$/anchor: Preflight/' "$repo/.firefly/playbooks/implement.md"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "change import: open — no finish gate on record; 2 task item(s) unticked; coverage: missing 1; 1 dispatch(es) not reconciled; 1 lapsed record(s) | mandate=open unticked=2 ready=none coverage=pass:0,fail:0,unverified:0,not-applicable:0,missing:1,stale:0 dispatches_open=1 verdict=REVISE@2 gate=none retro_signal=yes"
assert_contains "$output" 'retro signal: change import came back more than once (2 package(s) revised, 0 repair round(s), 0 without progress) and no retro.md records a retro; firefly retro takes the user naming it'
assert_contains "$output" "stale import: the drill record cites candidate 111111111111 and spec version 000000000000, not the current $c12 and $spec_i"
assert_contains "$output" 'mandate inv-2: open — no finish gate on record; recorded '
assert_contains "$output" '; Second investigation'
assert_contains "$output" 'rule r-2: active — activated r-2 v1 by the requester; scope: implement entry; withdraw when: a delivery shows no repeat'
assert_contains "$output" 'rules: 1 line(s) under ## Retro rules state neither an activation nor a withdrawal'
# What an acceptance is compared by is said, with what no command compares.
assert_contains "$output" 'acceptances: compared by candidate snapshot, spec version and task package version; the standards sources the briefs name are compared by no command'
assert_contains "$output" 'closed mandates: inv-1'
assert_contains "$output" 'closed changes: export'
assert_eq "$before" "$(tree_digest "$repo")"
cp "$output" "$FIREFLY_TMP_DIR/full"
echo "ok open: open changes, a lapsed drill record, an open mandate, active and unreadable rules and rows written before bindings, each on its own line; exit 1; nothing written"

# --brief keeps the two count lines and at most three items; --json carries
# the same counts.
capture "$FIREFLY" open --root "$repo" --brief
assert_eq 5 "$(wc -l < "$output" | tr -d ' ')"
assert_eq "$(sed -n 1,3p "$FIREFLY_TMP_DIR/full")" "$(sed -n 1,3p "$output")"
capture "$FIREFLY" open --root "$repo" --json
assert_eq 1 "$STATUS"
assert_eq 'import open=1 global=1 stale=1 rules=2 unreadable=1' "$(node -e 'const r = JSON.parse(require("fs").readFileSync(0, "utf8")); console.log([r.changes[1].id, "open=" + r.counts.open, "global=" + r.counts.globalOpen, "stale=" + r.counts.stale, "rules=" + (r.rules.active.length + r.rules.unreadable), "unreadable=" + r.counts.unreadable].join(" "))' < "$output")"
echo "ok open --brief prints five lines at most; --json carries the counts"

# 3. Nothing open but a line nobody can read: exit 1. The candidate is
#    drilled and accepted again, on a brief of its generation.
"$RECORD" observe --change import --scenario S-001 --check T1 --result pass --observer implementer:dan --implemented-by-observer \
  --candidate "$cand" --spec "$spec_i" --evidence openspec/changes/import/evidence/e1.txt --note "conditions; expected outcome; check" > /dev/null 2>&1
"$RECORD" dispatch --change import --package import@aaaaaaaaaaaa.1 --role reviewer --agent rev1 --status returned > /dev/null 2>&1
sed -i 's/^- \[ \]/- [x]/' openspec/changes/import/tasks.md
mkdir -p "openspec/changes/import/evidence/$c12/3"
printf -- '- Candidate snapshot: %s\n- Spec version: %s\n- Task package version: %s\n' "$cand" "$spec_i" "$(pkg --tasks import)" > "openspec/changes/import/evidence/$c12/3/brief.md"
"$RECORD" dispatch --change import --package "import@$c12.3" --role reviewer --agent rev3 --status sent > /dev/null 2>&1
"$RECORD" dispatch --change import --package "import@$c12.3" --role reviewer --agent rev3 --status returned > /dev/null 2>&1
"$RECORD" verdict --change import --package "import@$c12.3" --reviewer rev3 --role reviewer --scenarios S-001 --verdict ACCEPT > /dev/null 2>&1
under 'Drill records' <<EOF
- **2026-12-02 — import**
  - Candidate: $cand
  - Spec version: $spec_i
EOF
"$RECORD" gate --change import --decision complete --required accepted --dispatches clear --condition "accepted:verified:progress.md#import@$c12.3" > /dev/null 2>&1
"$RECORD" gate --global --id inv-2 --decision complete --required cause --dispatches clear --condition "cause:verified:notes.md" > /dev/null 2>&1
capture "$FIREFLY" open --root "$repo"
assert_eq 1 "$STATUS"
assert_contains "$output" 'open: changes=2 open=0 dispatches_open=0 global_open=0 stale=0 rules_active=1 unreadable_rules=1 unreadable_tables=0 unbound_rows=1'
assert_contains "$output" 'closed mandates: inv-1, inv-2'
assert_contains "$output" 'closed changes: export, import'
# A retro is signalled for a change that came back more than once, closed or not.
assert_contains "$output" 'retro signal: change import came back more than once (2 package(s) revised, 0 repair round(s), 0 without progress) and no retro.md records a retro'
# `all` gives a closed change its line, as an open one has its. The line ends
# with what the records hold of the delivery: a completion recorded with the
# delivery checks off says so, and its task group has no implementer row on
# record — read, not judged; `import` was implemented by a dispatched
# implementer, and its limit counts the two packages no acceptance holds.
capture "$FIREFLY" open --root "$repo" all
assert_contains "$output" 'change export: closed with the delivery checks off — nothing open | mandate=closed unticked=0 ready=none coverage=pass:1,fail:0,unverified:0,not-applicable:0,missing:0,stale:0 dispatches_open=0 verdict=ACCEPT@1 gate=complete retro_signal=no implementer_rows=0/1 controller_implemented=0 verifier_dispatches=0/0 preflight=clean repair_limit=0 of 3 packages revised, none accepted'
assert_contains "$output" 'change import: closed — nothing open | mandate=closed unticked=0 ready=none coverage=pass:1,fail:0,unverified:0,not-applicable:0,missing:0,stale:0 dispatches_open=0 verdict=ACCEPT@3 gate=complete retro_signal=yes implementer_rows=1/1 controller_implemented=0 verifier_dispatches=0/0 preflight=clean repair_limit=2 of 3 packages revised, none accepted'
assert_not_contains "$output" 'closed changes:'
# With the unreadable line gone, nothing is open, lapsed or unreadable: exit 0.
sed -i '/^- a note that is neither$/d' "$ledger"
capture "$FIREFLY" open --root "$repo"
expect 0 'open: changes=2 open=0 dispatches_open=0 global_open=0 stale=0 rules_active=1 unreadable_rules=0 unreadable_tables=0 unbound_rows=1'
echo "ok open: a change whose finish gate completed with nothing left beside it is closed; a retro is signalled for a closed change; a line nobody can read keeps the exit at 1; exit 0 when nothing is open"

# 3b. An acceptance is read against what its brief fixed. A write made after
#     acceptance under another authorization leaves the candidate the
#     accepted one; any other path is the candidate having changed.
mkdir -p docs/adr
printf 'decision\n' > docs/adr/2026-12-07-one.md
capture "$FIREFLY" open --root "$repo"
assert_not_contains "$output" 'acceptance no longer holds'
printf 'other\n' > docs/other.txt
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "stale export: the export@$c12.1 acceptance no longer holds: the candidate changed since (1 path(s): docs/other.txt)"
rm docs/other.txt docs/adr/2026-12-07-one.md
printf 'changed\n' > src/a.txt
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "stale import: the import@$c12.3 acceptance no longer holds: the candidate changed since (1 path(s): src/a.txt)"
printf 'implementation\n' > src/a.txt
printf '\nAnother line.\n' >> openspec/changes/import/specs/x/spec.md
spec_new="$(pkg --spec import)"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "stale import: the import@$c12.3 acceptance no longer holds: its spec version $spec_i is not the current ${spec_new#wt:}"
git -C "$repo" checkout -- openspec/changes/import/specs/x/spec.md
# A brief that is not there, or that names not all three facts, is a record
# that cannot be checked: said so, not skipped and not read as holding.
brief="openspec/changes/import/evidence/$c12/3/brief.md"
mv "$brief" "$FIREFLY_TMP_DIR/brief.saved"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "stale import: the import@$c12.3 acceptance cannot be checked: its brief is missing ($brief)"
grep -v '^- Task package version:' "$FIREFLY_TMP_DIR/brief.saved" > "$brief"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "stale import: the import@$c12.3 acceptance cannot be checked: its brief names no Task package version"
mv "$FIREFLY_TMP_DIR/brief.saved" "$brief"
capture "$FIREFLY" open --root "$repo"
assert_eq 0 "$STATUS"
echo "ok open: an acceptance is compared with its brief's candidate, spec version and task package version; a brief missing or short of a fact is said so"

# 3c. A completion on record whose task package is gone establishes nothing.
mv openspec/changes/export/tasks.md "$FIREFLY_TMP_DIR/tasks.saved"
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" 'change export: open — 1 lapsed record(s) | mandate=closed unticked=0 ready=none coverage=unreadable dispatches_open=0 verdict=ACCEPT@1 gate=complete retro_signal=no'
assert_contains "$output" 'stale export: tasks.md is missing: its task items cannot be counted'
mv "$FIREFLY_TMP_DIR/tasks.saved" openspec/changes/export/tasks.md
echo "ok open: a task package missing under a recorded completion is a lapsed record"

# 3d. A table whose header lacks a column is read without it and said so; a
#     byte-order mark before the first section hides nothing.
sed -i 's/^| Time | Mandate id |/| Time | Id |/' "$ledger"
capture "$FIREFLY" open --root "$repo"
assert_eq 1 "$STATUS"
assert_contains "$output" 'open: changes=2 open=0 dispatches_open=0 global_open=0 stale=0 rules_active=1 unreadable_rules=0 unreadable_tables=1 unbound_rows=1'
assert_contains "$output" 'unreadable: ## Mandates: its header has no Mandate id column, so its 2 row(s) are read without it'
sed -i 's/^| Time | Id |/| Time | Mandate id |/' "$ledger"
capture "$FIREFLY" open --root "$repo"
assert_eq 0 "$STATUS"
cp "$output" "$FIREFLY_TMP_DIR/plain"
printf '\xEF\xBB\xBF' | cat - "$ledger" > "$FIREFLY_TMP_DIR/ledger.bom"
mv "$FIREFLY_TMP_DIR/ledger.bom" "$ledger"
capture "$FIREFLY" open --root "$repo"
assert_eq 0 "$STATUS"
assert_eq "$(cat "$FIREFLY_TMP_DIR/plain")" "$(cat "$output")"
tail -c +4 "$ledger" > "$FIREFLY_TMP_DIR/ledger.plain"
mv "$FIREFLY_TMP_DIR/ledger.plain" "$ledger"
echo "negative: a missing column is reported with its rows still read, and exits 1; a byte-order mark changes nothing"

# 3e. A package whose folders are kept behind symbolic links (bundle.mjs
#     lets a user relocate scripts and references): each command runs as it
#     does from its own place. Node names the entry by its real path there
#     and by the path given on the command line; a check that compared the
#     two spellings ran no command at all.
mkdir "$FIREFLY_TMP_DIR/skill"
ln -s "$root/firefly/scripts" "$FIREFLY_TMP_DIR/skill/scripts"
ln -s "$root/firefly/references" "$FIREFLY_TMP_DIR/skill/references"
ln -s "$root/firefly/vendor" "$FIREFLY_TMP_DIR/skill/vendor"
capture node "$FIREFLY_TMP_DIR/skill/scripts/open.mjs" --root "$repo"
assert_eq 0 "$STATUS"
assert_eq "$(cat "$FIREFLY_TMP_DIR/plain")" "$(cat "$output")"
capture bash "$root/firefly/scripts/firefly.sh" coverage import
assert_eq 0 "$STATUS"
cp "$output" "$FIREFLY_TMP_DIR/coverage-direct"
capture bash "$FIREFLY_TMP_DIR/skill/scripts/firefly.sh" coverage import
assert_eq 0 "$STATUS"
assert_eq "$(cat "$FIREFLY_TMP_DIR/coverage-direct")" "$(cat "$output")"
# An item unticked, so that a listing that ran and one that did not differ.
sed -i '0,/^- \[x\]/s//- [ ]/' openspec/changes/export/tasks.md
capture bash "$root/firefly/scripts/firefly.sh" tasks export
assert_eq 0 "$STATUS"
assert_contains "$output" '- [ ] 1.1 implement the submit path'
cp "$output" "$FIREFLY_TMP_DIR/tasks-direct"
capture bash "$FIREFLY_TMP_DIR/skill/scripts/firefly.sh" tasks export
assert_eq 0 "$STATUS"
assert_eq "$(cat "$FIREFLY_TMP_DIR/tasks-direct")" "$(cat "$output")"
sed -i '0,/^- \[ \]/s//- [x]/' openspec/changes/export/tasks.md
capture bash "$FIREFLY_TMP_DIR/skill/scripts/firefly.sh" config
assert_eq 0 "$STATUS"
assert_contains "$output" '"models"'
echo "ok open, coverage, tasks and config: behind symbolic links each command runs and prints what it prints from its own place"

# A mandate row recorded after the last finish gate opens the change again.
sleep 1
"$RECORD" mandate --change export --id export-delivery-2 --objective "Deliver export again" --effects "edit src/" --terminal "accepted candidate" > /dev/null 2>&1
capture "$FIREFLY" open --root "$repo"
assert_eq 1 "$STATUS"
assert_contains "$output" 'change export: open — a mandate row is newer than the last finish gate | mandate=open unticked=0 ready=none coverage=pass:1,fail:0,unverified:0,not-applicable:0,missing:0,stale:0 dispatches_open=0 verdict=ACCEPT@1 gate=complete retro_signal=no'
echo "ok open: a mandate recorded again after its finish gate opens the change again"

# path_without_node — the PATH with every directory kept and no node in it:
# each directory that holds one is replaced by a copy without it. The
# recorder then runs without its reports, which is what case 7 needs to
# write two rows close enough to land in one second.
path_without_node() {
  local dir filtered entry
  local result=''
  while IFS= read -r dir; do
    if [[ -x "$dir/node" ]]; then
      filtered="$FIREFLY_TMP_DIR/no-node-$(printf '%s' "$dir" | tr '/.' '__')"
      mkdir -p "$filtered"
      for entry in "$dir"/*; do
        [[ "${entry##*/}" == node* ]] || ln -sf "$entry" "$filtered/${entry##*/}"
      done
      dir="$filtered"
    fi
    result="${result:+$result:}$dir"
  done < <(tr ':' '\n' <<< "$PATH")
  printf '%s' "$result"
}
NOPATH="$(path_without_node)"
# The PATH built is the one meant: every other command is where it was.
PATH="$NOPATH" git --version > /dev/null
if PATH="$NOPATH" command -v node > /dev/null 2>&1; then
  echo 'FAIL: node is still on the PATH built without it' >&2
  exit 1
fi
command -v node >/dev/null 2>&1 || { echo 'FAIL: the test itself needs node' >&2; exit 1; }

# 7. The rows carry the second, not the order within it: a mandate recorded
#    in the second of its last finish gate is read as after the gate, until
#    a gate younger than it closes it.
mandate_time() { awk -F' \\| ' -v id="$1" '$2 == id { print substr($1, 3) }' "$ledger" | tail -1; }
gate_time() { awk -F' \\| ' -v id="$1" '$7 ~ ("^mandate: " id "( |;|$)") { print substr($1, 3) }' "$ledger" | tail -1; }
n=5
same=false
while [[ "$n" -lt 13 ]]; do
  PATH="$NOPATH" "$RECORD" mandate --global --id "inv-$n" --objective "Investigation $n" --effects "read-only" --terminal "cause returned" > /dev/null 2>&1
  PATH="$NOPATH" "$RECORD" gate --global --id "inv-$n" --decision complete --required cause --dispatches clear --condition "cause:verified:notes.md" > /dev/null 2>&1
  if [[ -n "$(gate_time "inv-$n")" && "$(mandate_time "inv-$n")" == "$(gate_time "inv-$n")" ]]; then same=true; break; fi
  n=$((n + 1))
done
"$same" || { echo "FAIL: no mandate and gate landed in one second" >&2; exit 1; }
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" "mandate inv-$n: open — a mandate row is not older than the last finish gate; recorded "
sleep 1
"$RECORD" gate --global --id "inv-$n" --decision complete --required cause --dispatches clear --condition "cause:verified:notes.md" > /dev/null 2>&1
capture "$FIREFLY" open --root "$repo"
# Closed now, like the mandates of the tries that straddled a second.
grep '^closed mandates: ' "$output" | grep -Eq "[ ,]inv-$n(,|\$)" || { echo "FAIL: inv-$n is not closed by its younger gate: $output" >&2; exit 1; }
assert_not_contains "$output" "mandate inv-$n: open"
echo "ok open: a mandate recorded in the second of its gate is read as reopening it"

# 8. A drill record that names not both of its facts cannot be compared.
under 'Drill records' <<EOF
- **2026-12-03 — import**
  - Candidate: $cand
EOF
capture "$FIREFLY" open --root "$repo"
assert_contains "$output" 'change import: open — 1 lapsed record(s) | mandate=closed unticked=0 ready=none coverage=pass:1,fail:0,unverified:0,not-applicable:0,missing:0,stale:0 dispatches_open=0 verdict=ACCEPT@3 gate=complete retro_signal=yes'
assert_contains "$output" 'stale import: the drill record names no spec version: it cannot be compared with the current'
echo "ok open: a drill record without its facts is a lapsed record"

# 7. An escalation on record that the run then passed, in its own file.
# shellcheck source=open-escalation.sh
source "$root/tests/cases/open-escalation.sh"

# 4. Exit 2 is a misuse; a directory without an OpenSpec project is exit 1 and says what it takes.
capture "$FIREFLY" open --root "$repo" --bogus
assert_eq 2 "$STATUS"
assert_contains "$output" 'firefly open: 无效参数'
capture "$FIREFLY" open --root ''
assert_eq 2 "$STATUS"
capture "$FIREFLY" open --root "$repo" every
assert_eq 2 "$STATUS"
mkdir "$FIREFLY_TMP_DIR/plain-dir"
STATUS=0
(cd "$FIREFLY_TMP_DIR/plain-dir" && "$FIREFLY" open) > "$output" 2>&1 || STATUS=$?
assert_eq 1 "$STATUS"
assert_contains "$output" 'env: backend=ok openspec=uninitialized config=absent keeps=0'
assert_contains "$output" 'open: no OpenSpec project here; firefly init needs the user'"'"'s request; the workflow does not run it on its own'
echo "negative: an unknown option, an empty --root and an unknown word exit 2; a directory with no OpenSpec project exits 1 and names what it takes"

# 5. The hooks, in their own file.
# shellcheck source=open-hooks.sh
source "$root/tests/cases/open-hooks.sh"

# 6. A carrier in the form the recorder leaves it, in its own file.
# shellcheck source=open-carriers.sh
source "$root/tests/cases/open-carriers.sh"

echo "open test passed"
