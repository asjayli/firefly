#!/usr/bin/env bash
set -euo pipefail

# firefly coverage: the scenario map of a change read against its observation
# records. The observation rows are written by the real recorder, on the real
# candidate and spec version of a temporary Git repository.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
COVERAGE="$root/firefly/scripts/coverage.mjs"
RECORD="$root/firefly/scripts/firefly-record.sh"
SNAPSHOT="$root/firefly/scripts/firefly-snapshot.sh"
new_tmp_dir coverage
output="$FIREFLY_TMP_DIR/output"
squashed="$FIREFLY_TMP_DIR/squashed"
change=openspec/changes/export

# capture <dir> <command...> — run a command in <dir>. Its output is in
# $output and with runs of spaces collapsed in $squashed; STATUS holds its
# exit code.
capture() {
  local dir="$1"
  shift
  STATUS=0
  (cd "$dir" && "$@") > "$output" 2>&1 || STATUS=$?
  tr -s ' ' < "$output" > "$squashed"
}

# run_id <repo> <change id> [coverage options...] — coverage of <change id>.
run_id() {
  local repo="$1" id="$2"
  shift 2
  capture "$repo" node "$COVERAGE" "$id" --root "$repo" "$@"
}

# run <repo> [coverage options...] — coverage of change `export`.
run() {
  local repo="$1"
  shift
  run_id "$repo" export "$@"
}

# expect <exit> <needle> — the last run exited with <exit> and printed <needle>.
expect() {
  assert_eq "$1" "$STATUS"
  assert_contains "$output" "$2"
}

# row <needle> — the last run printed the line <needle>, spaces collapsed.
row() {
  assert_contains "$squashed" "$1"
}

# digest — the sha256 of stdin (Linux sha256sum, macOS shasum).
digest() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -c1-64
  else
    shasum -a 256 | cut -c1-64
  fi
}

# tree_digest <dir> — one digest over every file below <dir> except .git, so a
# case can prove that the command wrote nothing.
tree_digest() {
  find "$1" -path "$1/.git" -prune -o -type f -print | LC_ALL=C sort \
    | while IFS= read -r file; do printf '%s ' "$file"; digest < "$file"; done | digest
}

# version <repo> / candidate <repo> — what firefly snapshot prints for the change.
version() { (cd "$1" && "$SNAPSHOT" --spec export); }
candidate() { (cd "$1" && "$SNAPSHOT" worktree); }

# make_project <dir> — the files of a project holding one change, `export`: two
# scenarios, evidence and one implementation file. No Git repository yet.
make_project() {
  local dir="$1"
  mkdir -p "$dir/src" "$dir/$change/specs/export" "$dir/$change/evidence"
  printf 'implementation\n' > "$dir/src/a.txt"
  printf '## Why\n\nExport a file.\n' > "$dir/$change/proposal.md"
  cat > "$dir/$change/specs/export/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: export

系统必须导出文件。

#### Scenario: owner retrieves the file (S-001)
- **WHEN** the owner submits a fixed sample
- **THEN** the file content equals the fixed sample

#### Scenario: a failed generation shows failure (S-002)
- **WHEN** the generation fails
- **THEN** the job shows failure and a next action
EOF
  printf 'evidence line\n' > "$dir/$change/evidence/e1.txt"
}

# make_repo <dir> — make_project and one commit that holds it, without
# tasks.md. VERSION and CANDIDATE hold what firefly snapshot prints for it.
make_repo() {
  local dir="$1"
  make_project "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "firefly Test"
  git -C "$dir" add -A
  git -C "$dir" commit -qm base
  VERSION="$(version "$dir")"
  CANDIDATE="$(candidate "$dir")"
}

# write_tasks <repo> [<spec version>] — tasks.md: two task groups and a
# four-row scenario map whose columns are not in the order of the guide, so
# every case proves the columns are found by name. The Spec version cells
# carry the version given, by default the current one.
write_tasks() {
  local dir="$1" version
  version="${2:-$(cd "$dir" && "$SNAPSHOT" --spec export)}"
  cat > "$dir/$change/tasks.md" <<EOF
## 1. Submit

Delivers: the owner submits a fixed small sample and gets back a file with the correct content.
Scenarios: S-001 (T1), S-002 (T4)
Spec: $change/specs/export/spec.md
Depends on: none
Needs from dependencies: none
Allowed scope: src/
Targeted check: T1

- [ ] 1.1 implement the submit path
- [ ] 1.2 show a failed generation

## 2. Retrieve

Delivers: the integrated tree returns the fixed sample, and the job page shows a failure.
Scenarios: S-001 (I1), S-002 (manual failure step)
Spec: $change/specs/export/spec.md
Depends on: 1
Needs from dependencies: a callable submit path
Allowed scope: src/
Targeted check: I1

- [ ] 2.1 retrieve after refresh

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
| 2 | S-001 (I1) | verifier | I1 | $version | integrated | integrated candidate | the integrated tree returns the fixed sample |
| 1 | S-002 (T4) | verifier | T4 | $version | integrated | integrated candidate | job shows failure and a next action |
| 2 | S-002 (manual failure step) | verifier | manual failure step non-replayable | $version | integrated | integrated candidate | the job page shows the failure and a next action |
EOF
}

# observe <repo> <scenario> <check> <result> <observer> [recorder options...] —
# one observation, written by the real recorder on the candidate and the spec
# version the repository has now.
observe() {
  local repo="$1" scenario="$2" check="$3" result="$4" observer="$5"
  shift 5
  (cd "$repo" && "$RECORD" observe --change export --scenario "$scenario" --check "$check" \
    --result "$result" --observer "$observer" --candidate "$("$SNAPSHOT" worktree)" \
    --spec "$("$SNAPSHOT" --spec export)" --evidence "$change/evidence/e1.txt" \
    --note "chrome 120, 1280x720; expected outcome; check $check" "$@" > /dev/null)
}

# observe_all <repo> [<skip>] — the four observations the map asks for, each by
# the verifier its row names; the row whose check is <skip> is left out.
observe_all() {
  local repo="$1" skip="${2:-}"
  observe "$repo" S-001 T1 pass implementer:dan --implemented-by-observer
  [[ "$skip" == I1 ]] || observe "$repo" S-001 I1 pass verifier:amy
  [[ "$skip" == T4 ]] || observe "$repo" S-002 T4 pass verifier:amy
  [[ "$skip" == "manual failure step" ]] || observe "$repo" S-002 "manual failure step" pass verifier:amy
}

# copy_of <base> <name> — a copy of <base> under <name> in the temporary
# directory, printed as its path.
copy_of() {
  cp -R "$1" "$FIREFLY_TMP_DIR/$2"
  printf '%s' "$FIREFLY_TMP_DIR/$2"
}

# ---- the base repository: every row observed on the current candidate ------

base="$FIREFLY_TMP_DIR/base"
make_repo "$base"
write_tasks "$base"
observe_all "$base"
run "$base"
expect 0 "coverage: export  candidate ${CANDIDATE:0:12}  spec $VERSION"
expect 0 'summary: rows=4 pass=4 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=0'
row 'S-001 (T1) / T1 task 1 implementer pass by implementer:dan'
row 'S-002 (manual failure step) / manual failure step task 2 verifier pass by verifier:amy'
echo "ok coverage: four rows observed by their designated verifiers are pass, exit 0"

# The project is found from the working directory when --root is left out.
capture "$base" node "$COVERAGE" export --json
expect 0 '"change": "export"'
echo "ok coverage: without --root the project is found from the working directory"

# --json parses; the summary counts what the rows say.
cp "$output" "$FIREFLY_TMP_DIR/base.json"
node - "$FIREFLY_TMP_DIR/base.json" "$CANDIDATE" "$VERSION" <<'EOF'
const [file, candidate, spec] = process.argv.slice(2);
const report = JSON.parse(require('node:fs').readFileSync(file, 'utf8'));
const same = (want, got) => JSON.stringify(want) === JSON.stringify(got);
const summary = { rows: 4, pass: 4, fail: 0, unverified: 0, 'not-applicable': 0, missing: 0, stale: 0, errors: 0, warnings: 0 };
if (report.change !== 'export' || report.candidate !== candidate || report.spec !== spec || !same(summary, report.summary) ||
    report.errors.length !== 0 || report.warnings.length !== 0 ||
    !same(report.rows.map(row => row.status), ['pass', 'pass', 'pass', 'pass']) ||
    !same(report.rows[0], { scenario: 'S-001', check: 'T1', cell: 'S-001 (T1)', task: '1', verifier: 'implementer', status: 'pass', observer: 'implementer:dan', last: null })) {
  console.error(JSON.stringify(report));
  process.exit(1);
}
EOF
echo "ok coverage --json: parses, and the summary counts what the rows say"

# The command writes nothing: the Git status and every file outside .git are
# the same before and after. The one ref under refs/firefly/snapshots/ is the
# snapshot's own, and the only one.
fresh="$FIREFLY_TMP_DIR/fresh"
make_repo "$fresh"
write_tasks "$fresh"
before="$(git -C "$fresh" status --porcelain)"
before_tree="$(tree_digest "$fresh")"
run "$fresh"
expect 1 'summary: rows=4 pass=0 fail=0 unverified=0 not-applicable=0 missing=4 stale=0 errors=0 warnings=0'
assert_eq "$before" "$(git -C "$fresh" status --porcelain)"
assert_eq "$before_tree" "$(tree_digest "$fresh")"
assert_eq "$CANDIDATE" "$(git -C "$fresh" for-each-ref --format='%(objectname)' refs/firefly/snapshots)"
echo "ok coverage: without an observation every row is MISSING, exit 1; nothing is written"
echo "negative: blocked (no observation: MISSING)"

# A map cell may carry the version in backticks, as the guide's example does.
quoted="$(copy_of "$base" quoted)"
sed -i "s/| $VERSION |/| \`$VERSION\` |/g" "$quoted/$change/tasks.md"
run "$quoted"
expect 0 'pass=4 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=0'
echo "ok coverage: a Spec version cell in backticks is compared without them"

# CRLF line endings in tasks.md and verification.md are tolerated.
crlf="$(copy_of "$base" crlf)"
sed -i 's/$/\r/' "$crlf/$change/verification.md" "$crlf/$change/tasks.md"
run "$crlf"
expect 0 'pass=4 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=0'
echo "ok coverage: CRLF carriers are read like LF ones"

# ---- the matrix -------------------------------------------------------------

# One row never observed: a repository of its own, where three rows are observed.
missing="$FIREFLY_TMP_DIR/missing"
make_repo "$missing"
write_tasks "$missing"
observe_all "$missing" T4
run "$missing"
expect 1 'summary: rows=4 pass=3 fail=0 unverified=0 not-applicable=0 missing=1 stale=0 errors=0 warnings=0'
row 'S-002 (T4) / T4 task 1 verifier MISSING'
run "$missing" --json
cp "$output" "$FIREFLY_TMP_DIR/missing.json"
node - "$FIREFLY_TMP_DIR/missing.json" <<'EOF'
const report = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
const row = report.rows[2];
if (report.summary.missing !== 1 || row.status !== 'missing' || row.observer !== null || row.last !== null) {
  console.error(JSON.stringify(report));
  process.exit(1);
}
EOF
echo "ok coverage: a row without an observation is MISSING, exit 1"
echo "negative: blocked (one row MISSING)"

# Observed on an earlier spec version: the spec was edited after the rows
# were written. The map still cites the old version, so every row is also E6.
stale="$(copy_of "$base" stale)"
printf '\nA later edit of the scenario.\n' >> "$stale/$change/specs/export/spec.md"
edited="$(version "$stale")"
run "$stale"
expect 1 "E map: S-001 / T1: Spec version $VERSION is not the current ${edited#wt:}"
row "S-001 (T1) / T1 task 1 implementer STALE (last: pass on candidate ${CANDIDATE:0:12}, spec $VERSION)"
expect 1 'missing=0 stale=4 errors=4 warnings=0'
# The map brought to the new version: no error, and the observations stay historical.
sed -i "s/| $VERSION |/| ${edited#wt:} |/g" "$stale/$change/tasks.md"
run "$stale"
expect 1 'missing=0 stale=4 errors=0 warnings=0'
run "$stale" --json
expect 1 '"stale": 4'
cp "$output" "$FIREFLY_TMP_DIR/stale.json"
node - "$FIREFLY_TMP_DIR/stale.json" "$CANDIDATE" "$VERSION" <<'EOF'
const [file, candidate, spec] = process.argv.slice(2);
const report = JSON.parse(require('node:fs').readFileSync(file, 'utf8'));
const last = { scenario: 'S-001', check: 'T1', candidate, spec, observer: 'implementer:dan', status: 'pass' };
if (report.summary.stale !== 4 || report.summary.errors !== 0 ||
    JSON.stringify(report.rows[0].last) !== JSON.stringify(last) || report.rows[0].observer !== null) {
  console.error(JSON.stringify(report));
  process.exit(1);
}
EOF
echo "ok coverage: observations made on an earlier spec version are STALE, exit 1"
echo "negative: blocked (stale spec version: STALE, and E6 while the map cites it)"
# Observed again on the edited spec, which is uncommitted: the recorder writes
# its version as spec:wt:<version>, and that is the current one.
observe_all "$stale"
run "$stale"
expect 0 'pass=4 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=0'
row 'S-001 (T1) / T1 task 1 implementer pass by implementer:dan'
echo "ok coverage: an observation written as spec:wt:<version> matches the uncommitted spec"

# Observed on an earlier candidate: the implementation changed after the rows
# were written.
moved="$(copy_of "$base" moved)"
printf 'another line\n' >> "$moved/src/a.txt"
run "$moved"
expect 1 "coverage: export  candidate $(candidate "$moved" | cut -c1-12)  spec $VERSION"
row "S-002 (T4) / T4 task 1 verifier STALE (last: pass on candidate ${CANDIDATE:0:12}, spec $VERSION)"
expect 1 'pass=0 fail=0 unverified=0 not-applicable=0 missing=0 stale=4 errors=0 warnings=0'
echo "ok coverage: observations made on an earlier candidate are STALE, exit 1"
echo "negative: blocked (stale candidate: STALE)"

# The latest matching observation decides; each status that is not pass fails.
mixed="$(copy_of "$base" mixed)"
observe "$mixed" S-001 T1 fail implementer:dan --implemented-by-observer
observe "$mixed" S-001 I1 not-applicable verifier:amy --rule "no integrated run in this environment"
observe "$mixed" S-002 T4 unverified verifier:amy
run "$mixed"
row 'S-001 (T1) / T1 task 1 implementer fail by implementer:dan'
row 'S-001 (I1) / I1 task 2 verifier not-applicable by verifier:amy'
row 'S-002 (T4) / T4 task 1 verifier unverified by verifier:amy'
expect 1 'summary: rows=4 pass=1 fail=1 unverified=1 not-applicable=1 missing=0 stale=0 errors=0 warnings=0'
echo "ok coverage: the latest observation decides; fail, unverified and not-applicable are not pass"
echo "negative: blocked (fail, unverified, not-applicable)"

# A row observed by a role other than the one its Verifier names: the status
# is the observation's, and a W2 warning says so. A warning alone does not fail.
wrong="$(copy_of "$base" wrong-verifier)"
observe "$wrong" S-002 T4 pass implementer:dan --implemented-by-observer
run "$wrong"
expect 0 'W map: S-002 / T4: observed by implementer:dan, the map names verifier'
row 'S-002 (T4) / T4 task 1 verifier pass by implementer:dan'
expect 0 'errors=0 warnings=1'
echo "ok coverage: an observation by a role the map does not name is a W2 warning; the status is still taken"

# An observation without a row of the map is an orphan: listed, not a gap.
orphan="$(copy_of "$base" orphan)"
observe "$orphan" S-001 T9 pass verifier:amy
run "$orphan"
expect 0 'W obs: S-001 / T9: orphan, no row of the map names it (pass by verifier:amy)'
expect 0 'pass=4 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=1'
echo "ok coverage: an observation without a map row is an orphan warning, not a gap"

# ---- branches of one scenario on one check -----------------------------------
# An observation pairs with the row whose Scenario cell it repeats. The rows
# of the base have their scenario and check to themselves, so the bare ID the
# recorder was given above stands for each: that is the first case of the file.
# Where rows share a scenario and check, a bare ID stands for none of them.

# branch_repo <name> — a copy of the base whose map carries three rows of
# S-001 on T1: the row of task 1, and two branches of task 2 in the place of
# its I1 row. The observations of the base stay: S-001 on T1 and on I1.
branch_repo() {
  local dir version
  dir="$(copy_of "$base" "$1")"
  version="$(version "$dir")"
  sed -i "s/^| 2 | S-001 (I1) | verifier | I1 |.*\$/| 2 | S-001 (lenient) | verifier | T1 | $version | integrated | integrated candidate | the lenient branch accepts the sample |\n| 2 | S-001 (strict) | verifier | T1 | $version | integrated | integrated candidate | the strict branch accepts the sample |/" \
    "$dir/$change/tasks.md"
  printf '%s' "$dir"
}
# branch_observations <repo> [skip] — an observation of each branch by the
# verifier its row names; the row whose label is <skip> is left out.
branch_observations() {
  local repo="$1" skip="${2:-}"
  observe "$repo" 'S-001 (T1)' T1 pass implementer:dan --implemented-by-observer
  [[ "$skip" == lenient ]] || observe "$repo" 'S-001 (lenient)' T1 pass verifier:amy
  [[ "$skip" == strict ]] || observe "$repo" 'S-001 (strict)' T1 pass verifier:amy
}

branch="$(branch_repo branch)"
run "$branch"
expect 1 'W map: S-001 / T1: 3 rows of the map share this scenario and check; each is observed by its own Scenario cell, and an observation written as the bare ID stands for none of them'
row 'S-001 (T1) / T1 task 1 implementer MISSING'
row 'S-001 (lenient) / T1 task 2 verifier MISSING'
row 'S-001 (strict) / T1 task 2 verifier MISSING'
# The bare ID the base was observed with pairs with none of the three.
expect 1 'W obs: S-001 / T1: orphan, no row of the map names it (pass by implementer:dan)'
expect 1 'W obs: S-001 / I1: orphan, no row of the map names it (pass by verifier:amy)'
expect 1 'pass=2 fail=0 unverified=0 not-applicable=0 missing=3 stale=0 errors=0 warnings=3'
echo "ok coverage: where rows of the map share a scenario and check, an observation written as the bare ID stands for none of them, and W4 names the group"

# A row of the group observed by its own cell, and one left out.
one="$(branch_repo one)"
branch_observations "$one" strict
run "$one"
row 'S-001 (T1) / T1 task 1 implementer pass by implementer:dan'
row 'S-001 (lenient) / T1 task 2 verifier pass by verifier:amy'
row 'S-001 (strict) / T1 task 2 verifier MISSING'
expect 1 'missing=1'
echo "ok coverage: a row of a shared group is observed by an observation of its own Scenario cell; the row left out is MISSING"

# Every row by its own cell: pass, with the group still named.
every="$(branch_repo every)"
branch_observations "$every"
run "$every"
expect 0 'pass=5 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=0 warnings=3'
echo "ok coverage: every row of a shared group observed by its own cell is pass; W4 stays a warning"

# A label spelled another way pairs with no row: the observation is an orphan.
typo="$(branch_repo typo)"
branch_observations "$typo" lenient
observe "$typo" 'S-001 (leniant)' T1 pass verifier:amy
run "$typo"
expect 1 'W obs: S-001 (leniant) / T1: orphan, no row of the map names it (pass by verifier:amy)'
row 'S-001 (lenient) / T1 task 2 verifier MISSING'
echo "ok coverage: an observation whose label is spelled another way is an orphan, and its row stays MISSING"

# ---- structural findings: a copy of the base with tasks.md edited ----------

# faulty <name> <sed script> <exit> <needle> — coverage of a copy of the base
# with the sed script applied to its tasks.md exits with <exit>, prints <needle>.
faulty() {
  local dir
  dir="$(copy_of "$base" "$1")"
  sed -i "$2" "$dir/$change/tasks.md"
  run "$dir"
  expect "$3" "$4"
}

faulty unknown-id 's/S-002 (T4)/S-009 (T4)/' 1 'E map: S-009 / T4: scenario S-009 is not in the specs'
assert_contains "$output" 'errors=1 warnings=1'
echo "negative: blocked (E2: a row names a scenario the specs do not carry)"

# Both rows of S-002 are gone from the map, and the groups no longer list it;
# the scenario is still in the specs, and its two observations are orphans.
faulty unmapped-scenario '/^| [12] | S-002 /d; s/, S-002 (T4)$//; s/, S-002 (manual failure step)$//' \
  1 'E map: S-002: the specs carry this scenario but the map has no row for it'
assert_contains "$output" 'rows=2 pass=2 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=1 warnings=2'
echo "negative: blocked (E1: a scenario of the specs without a row)"

faulty empty-cell 's/| file content equals the fixed sample |/|  |/' 1 'E map: S-001 / T1: empty cell(s): Expected'
assert_contains "$output" 'errors=1 warnings=0'
echo "negative: blocked (E3: an empty cell)"

faulty lacking-column 's/^| Task | Scenario | Verifier | Check |/| Task | Scenario | Check |/' \
  1 'E map: the header of the map lacks column(s): Verifier'
echo "negative: blocked (E3: a column the header lacks)"

faulty verifier 's/| implementer | T1 |/| reviewer | T1 |/' 1 'E map: S-001 / T1: Verifier "reviewer" is neither implementer nor verifier'
echo "negative: blocked (E4: a Verifier that is neither implementer nor verifier)"

faulty observed-at 's/| task, integrated |/| task |/' 1 'E map: S-001 / T1: Observed at "task" lacks integrated'
echo "negative: blocked (E5: Observed at without integrated)"

faulty spec-version "/^| 1 | S-002 (T4) |/ s/| $VERSION |/| 000000000000 |/" \
  1 "E map: S-002 / T4: Spec version 000000000000 is not the current $VERSION"
row "S-002 (T4) / T4 task 1 verifier STALE (last: pass on candidate ${CANDIDATE:0:12}, spec $VERSION)"
echo "negative: blocked (E6: a Spec version that is not the current one; the row is STALE though its observation is current)"

faulty unlisted '/^Scenarios: S-001 (T1), S-002 (T4)$/s/, S-002 (T4)//' \
  1 'E map: task 1: rows of the map name S-002 but Scenarios: does not list it'
assert_contains "$output" 'errors=1 warnings=0'
echo "negative: blocked (E7: a map row the task group does not list)"

faulty unmapped-row 's/^| 1 | S-002 (T4) |/| 2 | S-002 (T4) |/' \
  1 'E map: task 1: Scenarios: lists S-002 but no row of the map names task 1'
assert_contains "$output" 'errors=1 warnings=0'
echo "negative: blocked (E7: a scenario the task group lists without a row)"

faulty no-such-task 's/^| 1 | S-002 (T4) |/| 7 | S-002 (T4) |/' 1 'E map: S-002 / T4: Task "7" is not a task group of tasks.md'
echo "negative: blocked (E7: a Task that is not a task group)"

# The table gone from under ## Scenario map: every scenario of the specs is
# E1, every group lists scenarios no row names (E7), every observation is an orphan.
faulty no-table '/^| Task | Scenario | Verifier | Check | Spec version/,/^| 2 | S-002 (manual failure step) |/d' \
  1 'E map: tasks.md has no table under ## Scenario map'
assert_contains "$output" 'E map: S-002: the specs carry this scenario but the map has no row for it'
assert_contains "$output" 'E map: task 2: Scenarios: lists S-001, S-002 but no row of the map names task 2'
assert_contains "$output" 'rows=0 pass=0 fail=0 unverified=0 not-applicable=0 missing=0 stale=0 errors=5 warnings=4'
echo "negative: blocked (no scenario map table)"

faulty placeholder 's/| file content equals the fixed sample |/| <ver> |/; s/| job shows failure and a next action |/| TBD |/' \
  0 'W map: S-001 / T1: placeholder in Expected: "<ver>"'
assert_contains "$output" 'W map: S-002 / T4: placeholder in Expected: "TBD"'
assert_contains "$output" 'errors=0 warnings=2'
echo "ok coverage: a placeholder is a W1 warning; a warning alone does not fail"

# ---- usage and environment --------------------------------------------------

# Outside a Git repository there is no candidate. The ceiling keeps Git from
# finding the repository the temporary directory lies in.
nongit="$FIREFLY_TMP_DIR/nongit"
make_project "$nongit"
write_tasks "$nongit" 000000000000
capture "$nongit" env GIT_CEILING_DIRECTORIES="$FIREFLY_TMP_DIR" node "$COVERAGE" export
expect 2 '取不到当前候选：firefly snapshot: not a git repository'
echo "negative: rejected (not a Git repository)"

bare="$FIREFLY_TMP_DIR/bare"
make_repo "$bare"
run "$bare"
expect 2 '缺少 tasks.md'
write_tasks "$bare"
mv "$bare/$change/specs" "$FIREFLY_TMP_DIR/specs-away"
run "$bare"
expect 2 '缺少 specs 目录'
echo "negative: rejected (a change without tasks.md, and one without specs/)"

run_id "$base" no-such-change
expect 2 '未找到活跃变更：no-such-change'
mkdir "$base/openspec/changes/draft"
run_id "$base" draft
expect 2 '未找到活跃变更：draft'
echo "negative: rejected (a change that is not active)"

capture "$FIREFLY_TMP_DIR" node "$COVERAGE" --help
expect 0 '用法：firefly coverage <变更ID> [--root 目录] [--json]'
capture "$FIREFLY_TMP_DIR" node "$COVERAGE" -h
expect 0 '退出码：0 无错误且每行都是 pass'
echo "ok coverage --help: prints the usage and exits 0"

capture "$base" node "$COVERAGE"
expect 2 'firefly coverage: 请指定一个变更 ID'
capture "$base" node "$COVERAGE" export extra --root "$base"
expect 2 'firefly coverage: 请指定一个变更 ID'
capture "$base" node "$COVERAGE" export --root "$base" --bogus
expect 2 'firefly coverage: 无效参数：'
capture "$base" node "$COVERAGE" export --root
expect 2 'firefly coverage: 无效参数：'
echo "negative: rejected (no change ID, two IDs, an unknown option, --root without a directory)"

echo "coverage test passed"
