#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
new_tmp_dir standalone

fixture="$FIREFLY_TMP_DIR"
source_package="$fixture/source/firefly"
skills="$fixture/available skills"
bin="$fixture/command dir"
installed="$fixture/storage/skill"
mkdir -p "$fixture/source" "$fixture/home" "$skills" "$bin" "$(dirname "$installed")"
cp -R "$root/firefly" "$source_package"
ln -s "$installed" "$skills/firefly"
export HOME="$fixture/home"
unset CODEX_HOME CLAUDE_HOME

# doctor compares the OpenSpec bundled with the skill package against the
# baseline: the bundled copy is the baseline here. The drift and miss cases
# below name a stub in its place.

"$source_package/scripts/manage.sh" install --skills-dir "$skills" --bin-dir "$bin"
test -L "$skills/firefly"
test -L "$bin/firefly"
test ! -e "$HOME/.codex"
test ! -e "$HOME/.claude"
assert_eq "$installed/SKILL.md" "$(find "$installed" -name SKILL.md)"
"$bin/firefly" doctor

printf 'changed\n' > "$installed/references/handoff-contract.md"
if "$bin/firefly" doctor; then
  echo 'doctor should detect changed content' >&2
  exit 1
fi
"$bin/firefly" repair
cmp "$source_package/references/handoff-contract.md" "$installed/references/handoff-contract.md"
backup="$(find "$installed" -type f -name handoff-contract.md -path '*/.firefly-backup.*/previous/*')"
assert_contains "$backup" changed

mv "$installed/.firefly-baseline/references/handoff-contract.md" "$fixture/removed-baseline.md"
printf 'preserve\n' > "$installed/references/handoff-contract.md"
if "$bin/firefly" repair; then
  echo 'repair should reject a damaged baseline' >&2
  exit 1
fi
assert_contains "$installed/references/handoff-contract.md" preserve
"$source_package/scripts/manage.sh" install --skills-dir "$skills" --bin-dir "$bin"
cmp "$fixture/removed-baseline.md" "$installed/.firefly-baseline/references/handoff-contract.md"
"$bin/firefly" doctor

mv "$installed/.firefly-baseline" "$fixture/saved-baseline"
if "$bin/firefly" doctor; then
  echo 'doctor should fail when the installation loses its baseline' >&2
  exit 1
fi
mv "$fixture/saved-baseline" "$installed/.firefly-baseline"

mv "$installed/scripts" "$fixture/missing-runtime"
"$source_package/scripts/manage.sh" repair --skills-dir "$skills"
"$bin/firefly" doctor

mkdir "$fixture/relocated"
mv "$installed" "$fixture/relocated/skill"
installed="$fixture/relocated/skill"
ln -sfn "$installed" "$skills/firefly"
"$bin/firefly" doctor

mv "$installed/references" "$fixture/linked-references"
mv "$installed/scripts" "$fixture/linked-scripts"
ln -s "$fixture/linked-references" "$installed/references"
ln -s "$fixture/linked-scripts" "$installed/scripts"
"$source_package/scripts/manage.sh" install --skills-dir "$skills" --bin-dir "$bin" \
  --references-dir "$fixture/linked-references" --scripts-dir "$fixture/linked-scripts"
test -L "$installed/references"
test -L "$installed/scripts"
backup_dirs="$(find "$fixture" -name '.firefly-backup.*' | sort)"
"$source_package/scripts/manage.sh" install --skills-dir "$skills" --bin-dir "$bin"
assert_eq "$backup_dirs" "$(find "$fixture" -name '.firefly-backup.*' | sort)"
printf 'repair through registered link\n' > "$fixture/linked-references/handoff-contract.md"
"$bin/firefly" repair
cmp "$source_package/references/handoff-contract.md" "$fixture/linked-references/handoff-contract.md"
"$bin/firefly" doctor

# The commands Node runs behind those links each run, and say what they say
# from the package's own place. A check of "is this the entry" that compared
# Node's real path with the path as given made each exit 0 without a word —
# which, for `open`, reads as "nothing is open".
linked_project="$fixture/linked-project"
mkdir -p "$linked_project/openspec/changes/x" "$linked_project/src"
printf 'a\n' > "$linked_project/src/a.txt"
git -C "$linked_project" init -q
git -C "$linked_project" config user.email "test@example.com"
git -C "$linked_project" config user.name "firefly Test"
printf '## Why\n' > "$linked_project/openspec/changes/x/proposal.md"
printf '## 1. A\n\n- [ ] 1.1 do\n' > "$linked_project/openspec/changes/x/tasks.md"
git -C "$linked_project" add -A
git -C "$linked_project" commit -qm base
status=0
(cd "$linked_project" && "$bin/firefly" open > "$fixture/linked-open.txt" 2>&1) || status=$?
assert_eq 1 "$status"
assert_contains "$fixture/linked-open.txt" 'open: changes=1 open=1'
(cd "$linked_project" && "$bin/firefly" tasks x > "$fixture/linked-tasks.txt" 2>&1)
assert_contains "$fixture/linked-tasks.txt" '- [ ] 1.1 do'
(cd "$linked_project" && "$bin/firefly" config > "$fixture/linked-config.txt" 2>&1)
assert_contains "$fixture/linked-config.txt" '"models"'
(cd "$linked_project" && "$installed/scripts/firefly-record.sh" mandate --global --id M-1 --objective o --effects e --terminal t > /dev/null 2> "$fixture/linked-record.txt")
assert_contains "$fixture/linked-record.txt" 'open: changes=1 open=1'
(cd "$linked_project" && "$bin/firefly" coverage x > "$fixture/linked-coverage.txt" 2>&1) || true
assert_not_contains "$fixture/linked-coverage.txt" 'Usage'
test -s "$fixture/linked-coverage.txt"
echo 'ok through symbolic links: open, tasks, config, coverage and the recorders report run'

mv "$installed/references" "$fixture/saved-references-link"
mkdir "$fixture/unmanaged"
touch "$fixture/unmanaged/retained"
ln -s "$fixture/unmanaged" "$installed/references"
if "$bin/firefly" repair; then
  echo 'repair should reject a retargeted link' >&2
  exit 1
fi
test -f "$fixture/unmanaged/retained"
mv "$installed/references" "$fixture/unregistered-link"
mv "$fixture/saved-references-link" "$installed/references"
"$bin/firefly" doctor

mkdir "$fixture/conflict"
touch "$fixture/conflict/firefly"
if "$source_package/scripts/manage.sh" install --skills-dir "$fixture/refused" --bin-dir "$fixture/conflict"; then
  echo 'installer should reject an unrelated command' >&2
  exit 1
fi
test -f "$fixture/conflict/firefly"
test ! -e "$fixture/refused/firefly"

failure_fixture="$root/tests/fixtures/firefly-install-failure.mjs"
failure_path="$fixture/failed-bin/firefly"
if FIREFLY_FAIL_LINK="$failure_path" NODE_OPTIONS="--import=$failure_fixture" \
  "$source_package/scripts/manage.sh" install --skills-dir "$fixture/failed-skills" --bin-dir "$fixture/failed-bin"; then
  echo 'installer should fail when publishing the CLI fails' >&2
  exit 1
fi
test ! -e "$fixture/failed-skills/firefly"
test ! -L "$failure_path"

unreadable="$fixture/unreadable/firefly"
mkdir -p "$unreadable"
touch "$unreadable/retained"
if FIREFLY_FAIL_READ="$unreadable" NODE_OPTIONS="--import=$failure_fixture" \
  "$source_package/scripts/manage.sh" install --skills-dir "$fixture/unreadable"; then
  echo 'installer should reject an unreadable destination' >&2
  exit 1
fi
test -f "$unreadable/retained"
test ! -e "$unreadable/.firefly-install.json"

reference="$source_package/references/abilities/mermaid-diagram-specialist/diagram-types.md"
mv "$reference" "$fixture/removed-guide.md"
if "$source_package/scripts/manage.sh" install --skills-dir "$fixture/incomplete"; then
  echo 'installer should reject missing package documentation' >&2
  exit 1
fi
test ! -e "$fixture/incomplete/firefly"
mv "$fixture/removed-guide.md" "$reference"

cp "$reference" "$fixture/saved-guide.md"
printf '\n{{PLATFORM_SPAWN}}\n' >> "$reference"
if "$source_package/scripts/manage.sh" install --skills-dir "$fixture/platform-placeholder"; then
  echo 'installer should reject a host-specific placeholder' >&2
  exit 1
fi
test ! -e "$fixture/platform-placeholder/firefly"
mv "$fixture/saved-guide.md" "$reference"

"$source_package/scripts/manage.sh" install --skills-dir "$fixture/without-cli"
"$fixture/without-cli/firefly/scripts/firefly.sh" doctor
test ! -e "$HOME/.codex"
test ! -e "$HOME/.claude"

export XDG_DATA_HOME="$fixture/user data"
default_command="$HOME/.local/bin/firefly"
managed="$XDG_DATA_HOME/firefly/runtime/firefly"
bootstrap=("$source_package/scripts/manage.sh" bootstrap)

# Two hosts may invoke the same newly distributed skill at the same time.
"${bootstrap[@]}" > "$fixture/bootstrap-one" 2> "$fixture/bootstrap-one.err" &
first=$!
"${bootstrap[@]}" > "$fixture/bootstrap-two" 2> "$fixture/bootstrap-two.err" &
wait "$first"
wait "$!"
assert_eq "$default_command" "$(cat "$fixture/bootstrap-one")"
assert_eq "$default_command" "$(cat "$fixture/bootstrap-two")"
assert_contains "$fixture/bootstrap-one.err" PATH
assert_eq "$managed/scripts/firefly.sh" "$(readlink "$default_command")"
test -f "$managed/.firefly-baseline/entrypoint.md"
test ! -e "$source_package/.firefly-install.json"
assert_eq "$default_command" "$(PATH="$HOME/.local/bin:$PATH" "${bootstrap[@]}")"
"$default_command" doctor > "$fixture/doctor-first" 2>&1
assert_contains "$fixture/doctor-first" 'OK openspec 2.2.0 (bundled, baseline 2.2.0)'

# A skills CLI updates the package and leaves the runtime in place. The next
# bootstrap says so and writes nothing; --sync brings the runtime up to date
# and keeps its earlier copy as a backup.
printf '\nUpdated by a later version of the package.\n' >> "$source_package/SKILL.md"
if "${bootstrap[@]}" > "$fixture/bootstrap-stale" 2> "$fixture/bootstrap-stale.err"; then
  echo 'bootstrap should report a runtime older than the skill package' >&2
  exit 1
fi
assert_contains "$fixture/bootstrap-stale.err" "STALE $managed"
assert_contains "$fixture/bootstrap-stale.err" 'SKILL.md'
test ! -e "$managed"/.firefly-backup.*
# From the runtime, a doctor on the package tells the two copies apart.
status=0
"$default_command" doctor --skills-dir "$fixture/source" > "$fixture/doctor-copy" 2>&1 || status=$?
if [[ "$status" -eq 0 ]]; then
  echo 'doctor should report that the package and the runtime differ' >&2
  exit 1
fi
assert_contains "$fixture/doctor-copy" 'no installation baseline'
assert_contains "$fixture/doctor-copy" 'DRIFT SKILL.md'
"${bootstrap[@]}" --sync > /dev/null
cmp "$source_package/SKILL.md" "$managed/SKILL.md"
ls -d "$managed"/.firefly-backup.*/previous > /dev/null
"$default_command" doctor --skills-dir "$fixture/source" > "$fixture/doctor-synced" 2>&1
assert_contains "$fixture/doctor-synced" 'OK SKILL.md'
assert_not_contains "$fixture/doctor-synced" 'DRIFT'
# A repair has nothing to restore a copy without a receipt from.
if "$default_command" repair --skills-dir "$fixture/source" > /dev/null 2>&1; then
  echo 'repair should refuse a copy without a receipt' >&2
  exit 1
fi
# The backend against the baseline: older, unavailable. The stub stands in
# for a backend that is not the one recorded as verified.
mkdir "$fixture/stub-bin"
printf '#!/usr/bin/env bash\necho 1.6.0\n' > "$fixture/stub-bin/openspec"
chmod +x "$fixture/stub-bin/openspec"
status=0
FIREFLY_OPENSPEC="$fixture/stub-bin/openspec" "$default_command" doctor > "$fixture/doctor-drift" 2>&1 || status=$?
if [[ "$status" -eq 0 ]]; then
  echo 'doctor should fail on an OpenSpec other than the baseline' >&2
  exit 1
fi
assert_contains "$fixture/doctor-drift" 'DRIFT openspec 1.6.0'
printf '#!/usr/bin/env bash\nexit 3\n' > "$fixture/stub-bin/openspec"
status=0
FIREFLY_OPENSPEC="$fixture/stub-bin/openspec" "$default_command" doctor > "$fixture/doctor-miss" 2>&1 || status=$?
if [[ "$status" -eq 0 ]]; then
  echo 'doctor should fail when openspec --version cannot run' >&2
  exit 1
fi
assert_contains "$fixture/doctor-miss" 'MISS openspec'
echo 'ok bootstrap: a runtime older than its package is STALE, --sync updates it with a backup; doctor compares copies and the backend version'

printf 'drift\n' > "$managed/references/handoff-contract.md"
if "${bootstrap[@]}" > "$fixture/bootstrap-drift" 2>&1; then
  echo 'bootstrap should report drift in the managed runtime' >&2
  exit 1
fi
assert_contains "$fixture/bootstrap-drift" "$managed"
"$default_command" repair
cmp "$source_package/references/handoff-contract.md" "$managed/references/handoff-contract.md"

assert_eq "$bin/firefly" "$("${bootstrap[@]}" --bin-dir "$bin")"
if "${bootstrap[@]}" --bin-dir "$fixture/conflict" > "$fixture/bootstrap-conflict" 2>&1; then
  echo 'bootstrap should preserve an unrelated command' >&2
  exit 1
fi
assert_contains "$fixture/bootstrap-conflict" "$fixture/conflict/firefly"
test -f "$fixture/conflict/firefly"

mkdir "$fixture/unwritable-data"
touch "$fixture/unwritable-data/firefly"
if XDG_DATA_HOME="$fixture/unwritable-data" "${bootstrap[@]}" --bin-dir "$fixture/unwritable-bin"; then
  echo 'bootstrap should fail when the data directory cannot be created' >&2
  exit 1
fi
test ! -e "$fixture/unwritable-bin/firefly"

if FIREFLY_FAIL_LINK="$fixture/retry-bin/firefly" NODE_OPTIONS="--import=$failure_fixture" \
  "${bootstrap[@]}" --bin-dir "$fixture/retry-bin"; then
  echo 'bootstrap should fail when publishing the command fails' >&2
  exit 1
fi
test ! -L "$fixture/retry-bin/firefly"
assert_eq "$fixture/retry-bin/firefly" "$("${bootstrap[@]}" --bin-dir "$fixture/retry-bin")"
"$fixture/retry-bin/firefly" doctor

echo 'standalone install, doctor, and repair passed'
