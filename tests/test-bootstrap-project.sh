#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOTSTRAP="$ROOT_DIR/firefly/scripts/bootstrap-project.sh"

assert_contains() {
  local haystack="$1"
  local needle="$2"
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "expected output to contain: $needle" >&2
    exit 1
  fi
}

assert_file_exists() {
  local path="$1"
  if [[ ! -e "$path" ]]; then
    echo "expected path to exist: $path" >&2
    exit 1
  fi
}

# Run bootstrap under the fake openspec PATH and assert it fails with the
# expected reason. Asserting stderr prevents a wrong-cause failure from passing.
run_fail() {
  local desc="$1"
  local expect="$2"
  shift 2
  local out
  if out="$(PATH="$bin_dir:$PATH" "$@" 2>&1)"; then
    echo "expected failure but succeeded: $desc" >&2
    exit 1
  fi
  if [[ -n "$expect" && "$out" != *"$expect"* ]]; then
    echo "$desc: expected stderr to contain [$expect]; got: $out" >&2
    exit 1
  fi
}

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

project_dir="$tmp_dir/project"
bin_dir="$tmp_dir/bin"
mkdir -p "$project_dir" "$bin_dir"

fake_log="$tmp_dir/openspec.log"
cat > "$bin_dir/openspec" <<EOF
#!/usr/bin/env bash
set -euo pipefail
echo "\$*" >> "$fake_log"
echo "\$PWD" >> "$fake_log"
target_dir="\${@: -1}"
mkdir -p "\$target_dir/openspec"
printf 'schema: spec-driven\n' > "\$target_dir/openspec/config.yaml"
touch "\$target_dir/upstream-extra"
EOF
chmod +x "$bin_dir/openspec"

help_output="$("$BOOTSTRAP" --help)"
assert_contains "$help_output" "Bootstrap OpenSpec in the current project"

default_output="$(PATH="$bin_dir:$PATH" "$BOOTSTRAP" "$project_dir")"
assert_contains "$default_output" "Running openspec init --tools none"
assert_file_exists "$project_dir/openspec"
assert_file_exists "$fake_log"
assert_contains "$(cat "$fake_log")" "init --tools none ."
assert_contains "$(cat "$fake_log")" "firefly-bootstrap."
test ! -e "$project_dir/upstream-extra"
assert_contains "$(cat "$project_dir/openspec/config.yaml")" '默认用简体中文'

line_count="$(wc -l < "$fake_log" | tr -d ' ')"
if [[ "$line_count" != "2" ]]; then
  echo "expected default openspec init to run exactly once" >&2
  exit 1
fi

second_output="$(PATH="$bin_dir:$PATH" "$BOOTSTRAP" "$project_dir")"
assert_contains "$second_output" "OpenSpec already initialized"

incomplete_project_dir="$tmp_dir/project-incomplete"
mkdir -p "$incomplete_project_dir/openspec"

incomplete_output="$(PATH="$bin_dir:$PATH" "$BOOTSTRAP" "$incomplete_project_dir")"
assert_contains "$incomplete_output" "Running openspec init --tools none"
test -f "$incomplete_project_dir/openspec/config.yaml"

yml_project="$tmp_dir/project-yml"
mkdir -p "$yml_project/openspec"
printf 'schema: spec-driven\n' > "$yml_project/openspec/config.yml"
assert_contains "$(PATH="$bin_dir:$PATH" "$BOOTSTRAP" "$yml_project")" "OpenSpec already initialized"
test ! -e "$yml_project/openspec/config.yaml"

if command -v openspec >/dev/null 2>&1; then
  real_project="$tmp_dir/real-project"
  mkdir -p "$real_project/.claude/commands/openspec" "$tmp_dir/user-home"
  touch "$real_project/.claude/commands/openspec/retained.md"
  HOME="$tmp_dir/user-home" "$BOOTSTRAP" "$real_project"
  test -f "$real_project/.claude/commands/openspec/retained.md"
  test -f "$real_project/openspec/config.yaml"
  test -d "$real_project/openspec/specs"
  test -d "$real_project/openspec/changes"
  test ! -e "$real_project/.codex"
else
  # A missing backend is reported as a skip (exit 77), never passed
  # over in silence: a green run must mean the real-backend cases ran.
  echo "SKIP: openspec is not installed; the real-backend cases did not run" >&2
  exit 77
fi

# Robustness: a symbolic link anywhere in the project_dir path is refused.
real_parent="$tmp_dir/real-parent"
link_parent="$tmp_dir/link-parent"
mkdir -p "$real_parent"
ln -s "$real_parent" "$link_parent"
symlink_project="$link_parent/project"
mkdir -p "$symlink_project"
run_fail "symlinked project path component" "refusing symlinked project path component" "$BOOTSTRAP" "$symlink_project"

# Robustness: an explicitly empty project_dir is refused.
run_fail "empty project_dir" "project_dir must not be empty" "$BOOTSTRAP" ""

# Robustness: a newline embedded in project_dir is refused.
run_fail "newline in project_dir" "must not contain newline" "$BOOTSTRAP" $'proj\nname'

# Robustness: a symlinked openspec output is refused before initialization.
symlink_openspec_project="$tmp_dir/project-openspec-symlink"
mkdir -p "$symlink_openspec_project"
ln -s "$tmp_dir" "$symlink_openspec_project/openspec"
run_fail "symlinked openspec output" "refusing symlinked initializer output" "$BOOTSTRAP" "$symlink_openspec_project"

# Robustness: a symlinked openspec internal entry is refused before init scans it.
symlink_inside_project="$tmp_dir/project-openspec-inside"
mkdir -p "$symlink_inside_project/openspec"
ln -s "$tmp_dir" "$symlink_inside_project/openspec/changes"
run_fail "symlinked openspec internal entry" "refusing symlinked initializer output" "$BOOTSTRAP" "$symlink_inside_project"

# Robustness: an unknown option is refused.
run_fail "unknown option" "unsupported option" "$BOOTSTRAP" "--bogus" "$tmp_dir/project-bogus"

# Robustness: more than one project_dir is refused.
multi_a="$tmp_dir/project-multi-a"
multi_b="$tmp_dir/project-multi-b"
mkdir -p "$multi_a" "$multi_b"
run_fail "multiple project_dir" "only one project_dir" "$BOOTSTRAP" "$multi_a" "$multi_b"

echo "bootstrap project test passed"
