#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VALIDATOR="$ROOT_DIR/firefly/scripts/validate-openspec-cn.mjs"

assert_contains() {
  local haystack="$1"
  local needle="$2"

  if [[ "$haystack" != *"$needle"* ]]; then
    echo "expected output to contain: $needle" >&2
    exit 1
  fi
}

assert_exit_code() {
  local actual="$1"
  local expected="$2"

  if [[ "$actual" != "$expected" ]]; then
    echo "expected exit code $expected but got $actual" >&2
    exit 1
  fi
}

# Validate $2 (all, or a change ID) of the project copy $1. The exit code
# lands in lint_status and the merged output in lint_output.
run_lint() {
  lint_status=0
  lint_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$1" "$2" 2>&1)" || lint_status=$?
}

# After run_lint: the lint failed with $1 in its output and no input SHA-256.
assert_lint_failure() {
  local needle="$1"

  assert_exit_code "$lint_status" "1"
  assert_contains "$lint_output" "$needle"
  if [[ "$lint_output" == *"Validation input SHA-256:"* ]]; then
    echo "a failed lint must not print the input SHA-256, got: $lint_output" >&2
    exit 1
  fi
}

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

project_dir="$tmp_dir/project"
bin_dir="$tmp_dir/bin"
log_file="$tmp_dir/openspec.log"
mkdir -p "$project_dir/openspec/specs/main" \
  "$project_dir/openspec/changes/change/specs/capability" \
  "$project_dir/openspec/think" \
  "$bin_dir"

cat > "$project_dir/openspec/config.yaml" <<'EOF'
schema: spec-driven
EOF

# The record file a delta Source line points at. It lives in the original
# project only: the staging copy does not hold it.
cat > "$project_dir/openspec/think/2026-11-24-minutes.md" <<'EOF'
# 2026-11-24 需求记录

## 变更需求

- 用户原话：不得修改源规格文件。

## 修改需求

- 负责人确认：应当保留现有需求结构。
EOF

cat > "$project_dir/openspec/changes/change/proposal.md" <<'EOF'
## Why

验证中文严格校验适配器。

## What Changes

- 新增中文强制词校验。
EOF

# The delta follows the delta spec contract: a stable ID on every scenario
# heading and one Source line in every scenario block. The main spec carries
# neither, and is not linted.
cat > "$project_dir/openspec/specs/main/spec.md" <<'EOF'
## Purpose

这是一段足够长的主规格目的说明，用于避免严格校验将目的描述过短视为警告。

## Requirements

### Requirement: 中文主规格
系统必须保留中文正文，同时仍满足 OpenSpec 的严格校验。

#### Scenario: 处理中文强制词
- **WHEN** 需求正文使用必须
- **THEN** 校验通过

### Requirement: 多行中文主规格
系统提供以下能力：
系统必须在后续正文行中保留强制词。

#### Scenario: 处理多行需求正文
- **WHEN** 强制词位于正文的非首行
- **THEN** 校验通过
EOF

cat > "$project_dir/openspec/changes/change/specs/capability/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: 中文变更需求
系统不得修改源规格文件。

#### Scenario: 处理中文变更需求 (S-001)
- **WHEN** 变更需求使用不得
- **THEN** 校验通过
- **Source:** user-words — openspec/think/2026-11-24-minutes.md, entry "变更需求"

## MODIFIED Requirements

### Requirement: 中文修改需求
系统应当保留现有需求结构。

#### Scenario: 处理中文修改需求 (S-002)
- **WHEN** 修改需求使用应当
- **THEN** 校验通过
- **Source:** owner-confirmed — openspec/think/2026-11-24-minutes.md, entry "修改需求"
EOF

cat > "$bin_dir/openspec" <<EOF
#!/usr/bin/env bash
set -euo pipefail
echo "\$*" >> "$log_file"
if [[ "\${FAKE_OPENSPEC_SCOPED:-}" == 1 ]]; then
  test ! -e openspec/changes/unrelated
  test ! -e openspec/changes/archive
  test ! -e openspec/specs/main
  grep -q '^MUST 系统不得修改源规格文件' openspec/changes/change/specs/capability/spec.md
  exit 0
fi
grep -q '^MUST 系统必须保留中文正文' openspec/specs/main/spec.md
grep -q '^MUST 系统必须在后续正文行中保留强制词' openspec/specs/main/spec.md
grep -q '^MUST 系统不得修改源规格文件' openspec/changes/change/specs/capability/spec.md
grep -q '^MUST 系统应当保留现有需求结构' openspec/changes/change/specs/capability/spec.md
if [[ "\${FAKE_OPENSPEC_FAIL_ON:-}" == "\$1 \$2" ]]; then
  exit 9
fi
EOF
chmod +x "$bin_dir/openspec"
mkdir -p "$tmp_dir/staging"

missing_status=0
missing_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$project_dir" 2>&1)" || missing_status=$?
assert_exit_code "$missing_status" 2
assert_contains "$missing_output" 'firefly validate all'
test ! -e "$log_file"

set +e
_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$project_dir" all 2>&1)"
status=$?
set -e

assert_exit_code "$status" "0"
assert_contains "$(cat "$log_file")" "validate --specs --strict --no-interactive"
assert_contains "$(cat "$log_file")" "validate --changes --strict --no-interactive"
assert_contains "$_output" "Validation input SHA-256:"
if grep -q '^MUST ' "$project_dir/openspec/specs/main/spec.md"; then
  echo "validator modified the source main spec" >&2
  exit 1
fi
if grep -q '^MUST ' "$project_dir/openspec/changes/change/specs/capability/spec.md"; then
  echo "validator modified the source change spec" >&2
  exit 1
fi
if compgen -G "$tmp_dir/staging/firefly-openspec-cn-*" >/dev/null; then
  echo "validator left a staging directory after success" >&2
  exit 1
fi

archived_change_project="$tmp_dir/archived-change"
cp -R "$project_dir" "$archived_change_project"
mkdir -p "$archived_change_project/openspec/changes/archive/old-change/specs/legacy"
# The archived change keeps scenarios without an ID or a Source line: an
# archived change is not an active one and is never linted.
cat > "$archived_change_project/openspec/changes/archive/old-change/proposal.md" <<'EOF'
## Why

历史变更。

## What Changes

- 历史行为。
EOF
cat > "$archived_change_project/openspec/changes/archive/old-change/specs/legacy/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: 历史需求
系统提供历史功能。

#### Scenario: 历史场景
- **WHEN** 调用历史功能
- **THEN** 返回历史结果
EOF

set +e
_archived_change_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$archived_change_project" all 2>&1)"
archived_change_status=$?
set -e

assert_exit_code "$archived_change_status" "0"

quoted_schema_project="$tmp_dir/quoted-schema"
cp -R "$project_dir" "$quoted_schema_project"
printf 'schema: "spec-driven" # supported YAML scalar\n' > "$quoted_schema_project/openspec/config.yaml"

set +e
_quoted_schema_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$quoted_schema_project" all 2>&1)"
quoted_schema_status=$?
set -e

assert_exit_code "$quoted_schema_status" "0"

block_schema_project="$tmp_dir/block-schema"
cp -R "$project_dir" "$block_schema_project"
cat > "$block_schema_project/openspec/config.yaml" <<'EOF'
schema: >-
  spec-driven
EOF

set +e
_block_schema_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$block_schema_project" all 2>&1)"
block_schema_status=$?
set -e

assert_exit_code "$block_schema_status" "0"

tagged_schema_project="$tmp_dir/tagged-schema"
cp -R "$project_dir" "$tagged_schema_project"
printf 'schema: !!str spec-driven\n' > "$tagged_schema_project/openspec/config.yaml"

set +e
_tagged_schema_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$tagged_schema_project" all 2>&1)"
tagged_schema_status=$?
set -e

assert_exit_code "$tagged_schema_status" "0"

missing_modal_project="$tmp_dir/missing-modal"
cp -R "$project_dir" "$missing_modal_project"
sed -i 's/系统必须保留中文正文/系统提供中文正文/' "$missing_modal_project/openspec/specs/main/spec.md"

set +e
missing_modal_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$missing_modal_project" all 2>&1)"
missing_modal_status=$?
set -e

assert_exit_code "$missing_modal_status" "1"
assert_contains "$missing_modal_output" "缺少强制词"

chinese_header_project="$tmp_dir/chinese-header"
cp -R "$project_dir" "$chinese_header_project"
sed -i 's/^### Requirement:/### 需求:/' "$chinese_header_project/openspec/specs/main/spec.md"

set +e
chinese_header_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$chinese_header_project" all 2>&1)"
chinese_header_status=$?
set -e

assert_exit_code "$chinese_header_status" "1"
assert_contains "$chinese_header_output" "不支持中文结构标题"

unsupported_schema_project="$tmp_dir/unsupported-schema"
cp -R "$project_dir" "$unsupported_schema_project"
sed -i 's/spec-driven/custom-schema/' "$unsupported_schema_project/openspec/config.yaml"

set +e
unsupported_schema_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$unsupported_schema_project" all 2>&1)"
unsupported_schema_status=$?
set -e

assert_exit_code "$unsupported_schema_status" "1"
assert_contains "$unsupported_schema_output" "仅支持 spec-driven schema"

set +e
_native_failure_output="$(TMPDIR="$tmp_dir/staging" FAKE_OPENSPEC_FAIL_ON='validate --changes' FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$project_dir" all 2>&1)"
native_failure_status=$?
set -e

assert_exit_code "$native_failure_status" "9"
assert_contains "$(cat "$log_file")" "validate --changes --strict --no-interactive"
if compgen -G "$tmp_dir/staging/firefly-openspec-cn-*" >/dev/null; then
  echo "validator left a staging directory after native failure" >&2
  exit 1
fi

symlink_project="$tmp_dir/symlink"
cp -R "$project_dir" "$symlink_project"
target_file="$tmp_dir/target-spec.md"
cp "$project_dir/openspec/specs/main/spec.md" "$target_file"
rm -f "$symlink_project/openspec/specs/main/spec.md"
ln -s "$target_file" "$symlink_project/openspec/specs/main/spec.md"

set +e
_symlink_output="$(TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$symlink_project" all 2>&1)"
symlink_status=$?
set -e

assert_exit_code "$symlink_status" "1"
assert_contains "$_symlink_output" "路径超出项目范围"
if [[ "$(cat "$target_file")" != *"系统必须保留中文正文"* ]] || [[ "$(cat "$target_file")" == *"^MUST "* ]]; then
  echo "validator followed a symlink and modified a file outside openspec/" >&2
  exit 1
fi
if grep -q '^MUST ' "$symlink_project/openspec/specs/main/spec.md"; then
  echo "validator modified the source symlink file" >&2
  exit 1
fi

scoped_project="$tmp_dir/scoped-project"
cp -R "$project_dir" "$scoped_project"
mkdir -p "$scoped_project/openspec/changes/archive" "$scoped_project/openspec/changes/unrelated/specs"
ln -s . "$scoped_project/openspec/changes/archive/loop"
ln -s . "$scoped_project/openspec/changes/unrelated/specs/loop"
cp "$project_dir/openspec/changes/change/proposal.md" "$scoped_project/openspec/changes/unrelated/proposal.md"
scoped_output="$(FAKE_OPENSPEC_SCOPED=1 FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$scoped_project" change)"
assert_contains "$scoped_output" "Validation input SHA-256:"
assert_contains "$(cat "$log_file")" 'validate change --type change --strict --no-interactive'
if loop_output="$(FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$scoped_project" all 2>&1)"; then
  echo 'expected a cycle in an active change spec tree to fail validation' >&2
  exit 1
fi
assert_contains "$loop_output" '目录循环'

staged_spec="$project_dir/openspec/changes/change/specs/capability/spec.md"
if staged_output="$(FIREFLY_STAGING_TEST_SPEC="$staged_spec" \
  NODE_OPTIONS="--import=$ROOT_DIR/tests/fixtures/validation-staging-change.mjs" \
  FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$project_dir" all 2>&1)"; then
  echo 'expected the adapter to inspect the staged content before injecting' >&2
  exit 1
fi
assert_contains "$staged_output" 'Requirement 缺少强制词'

# Delta spec lint. In the fixture delta the scenarios sit at lines 6 and 16,
# their Source lines at 9 and 19.
delta_spec="openspec/changes/change/specs/capability/spec.md"

# E1: a scenario heading without a stable ID fails, for the change and for all.
missing_id_project="$tmp_dir/missing-id"
cp -R "$project_dir" "$missing_id_project"
sed -i 's/ (S-001)//' "$missing_id_project/$delta_spec"
run_lint "$missing_id_project" change
assert_lint_failure "$delta_spec:6 Scenario 标题缺少稳定 ID"
run_lint "$missing_id_project" all
assert_lint_failure "$delta_spec:6 Scenario 标题缺少稳定 ID"

# E1: an ID is unique within one change, across all of its spec files.
duplicate_id_project="$tmp_dir/duplicate-id"
cp -R "$project_dir" "$duplicate_id_project"
mkdir -p "$duplicate_id_project/openspec/changes/change/specs/other"
cat > "$duplicate_id_project/openspec/changes/change/specs/other/spec.md" <<'EOF'
## ADDED Requirements

### Requirement: 复用 ID 的需求
系统禁止复用场景 ID。

#### Scenario: 复用另一个场景的 ID (S-001)
- **WHEN** 两个场景使用同一 ID
- **THEN** 校验失败
- **Source:** agent-inference — openspec/think/2026-11-24-minutes.md, entry "变更需求"
EOF
run_lint "$duplicate_id_project" change
assert_lint_failure "openspec/changes/change/specs/other/spec.md:6 Scenario ID 重复：(S-001) 已在 $delta_spec:6 使用"

# The same ID in another change is not a duplicate.
shared_id_project="$tmp_dir/shared-id"
cp -R "$project_dir" "$shared_id_project"
cp -R "$shared_id_project/openspec/changes/change" "$shared_id_project/openspec/changes/second"
run_lint "$shared_id_project" all
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "Validation input SHA-256:"

# E2: every scenario block holds exactly one Source line.
missing_source_project="$tmp_dir/missing-source"
cp -R "$project_dir" "$missing_source_project"
sed -i '/^- \*\*Source:\*\* user-words/d' "$missing_source_project/$delta_spec"
run_lint "$missing_source_project" change
assert_lint_failure "$delta_spec:6 Scenario 缺少 Source 行"

duplicate_source_project="$tmp_dir/duplicate-source"
cp -R "$project_dir" "$duplicate_source_project"
sed -i 's/^- \*\*Source:\*\* user-words.*$/&\n&/' "$duplicate_source_project/$delta_spec"
run_lint "$duplicate_source_project" change
assert_lint_failure "$delta_spec:6 Scenario 有 2 条 Source 行"

# E2: the kind is one of the three, the separator is the em dash, and the
# record file exists under the original project root.
bad_kind_project="$tmp_dir/bad-kind"
cp -R "$project_dir" "$bad_kind_project"
sed -i 's/user-words —/guessed —/' "$bad_kind_project/$delta_spec"
run_lint "$bad_kind_project" change
assert_lint_failure "$delta_spec:9 Source 的 kind 非法：「guessed」"

plain_dash_project="$tmp_dir/plain-dash"
cp -R "$project_dir" "$plain_dash_project"
sed -i 's/user-words —/user-words -/' "$plain_dash_project/$delta_spec"
run_lint "$plain_dash_project" change
assert_lint_failure "$delta_spec:9 Source 缺少分隔符「—」"

missing_record_project="$tmp_dir/missing-record"
cp -R "$project_dir" "$missing_record_project"
sed -i 's|user-words — openspec/think/2026-11-24-minutes.md|user-words — openspec/think/missing.md|' "$missing_record_project/$delta_spec"
run_lint "$missing_record_project" change
assert_lint_failure "$delta_spec:9 Source 指向的需求记录文件不存在：openspec/think/missing.md"

empty_pointer_project="$tmp_dir/empty-pointer"
cp -R "$project_dir" "$empty_pointer_project"
sed -i 's|user-words — openspec/think/2026-11-24-minutes.md|user-words —|' "$empty_pointer_project/$delta_spec"
run_lint "$empty_pointer_project" change
assert_lint_failure "$delta_spec:9 Source 未给出需求记录文件"

# W3: a Source line names the entry of its record file. One that names the
# file alone is a warning on each such line, and the change still validates.
no_entry_project="$tmp_dir/no-entry"
cp -R "$project_dir" "$no_entry_project"
sed -i -e 's|, entry "变更需求"||' -e 's|, entry "修改需求"||' "$no_entry_project/$delta_spec"
FAKE_OPENSPEC_SCOPED=1 run_lint "$no_entry_project" change
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "warning: $delta_spec:9 Source 未指明条目（W3："
assert_contains "$lint_output" "warning: $delta_spec:19 Source 未指明条目（W3："
if [[ "$(grep -c '^warning: ' <<< "$lint_output")" != 2 ]]; then
  echo "FAIL: expected the two W3 warnings alone, got:" >&2
  echo "$lint_output" >&2
  exit 1
fi

# Accepted forms: a full-width comma, an absolute record path, and the Chinese
# dash —— with no space around it.
pointer_project="$tmp_dir/pointer-forms"
cp -R "$project_dir" "$pointer_project"
sed -i -e "s|user-words — openspec/think/2026-11-24-minutes.md, entry|user-words—$pointer_project/openspec/think/2026-11-24-minutes.md，entry|" \
  -e 's/owner-confirmed — /owner-confirmed——/' "$pointer_project/$delta_spec"
FAKE_OPENSPEC_SCOPED=1 run_lint "$pointer_project" change
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "Validation input SHA-256:"

# A stable ID has any number of digits.
short_id_project="$tmp_dir/short-id"
cp -R "$project_dir" "$short_id_project"
sed -i -e 's/(S-001)/(S-1)/' -e 's/(S-002)/(S-42)/' "$short_id_project/$delta_spec"
FAKE_OPENSPEC_SCOPED=1 run_lint "$short_id_project" change
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "Validation input SHA-256:"

# W1 and W2: a weakening word in a requirement body line (14) and in an
# assertion line (7), and a word no check can verify in a THEN line (8). 合理
# is on both lists and is reported once, under W2 (18). Every warning is a
# line on stderr ahead of the validation output, and the exit code stays 0.
wording_project="$tmp_dir/wording"
cp -R "$project_dir" "$wording_project"
sed -i \
  -e 's/系统应当保留现有需求结构。/系统应当视情况保留现有需求结构。/' \
  -e 's/变更需求使用不得/变更需求尽量使用不得/' \
  -e '8s/校验通过/系统正确校验/' \
  -e '18s/校验通过/系统合理校验/' \
  "$wording_project/$delta_spec"
FAKE_OPENSPEC_SCOPED=1 run_lint "$wording_project" change
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "warning: $delta_spec:14 含弱化词「视情况」（W1："
assert_contains "$lint_output" "warning: $delta_spec:7 含弱化词「尽量」（W1："
assert_contains "$lint_output" "warning: $delta_spec:8 THEN 含不可验证词「正确」（W2："
assert_contains "$lint_output" "warning: $delta_spec:18 THEN 含不可验证词「合理」（W2："
if [[ "${lint_output%%warning: *}" == *"Validation input SHA-256:"* ]] \
  || [[ "$lint_output" == *"含弱化词「合理」"* ]] \
  || [[ "$(grep -c '^warning: ' <<< "$lint_output")" != 4 ]]; then
  echo "expected four warnings ahead of the validation output, got: $lint_output" >&2
  exit 1
fi
# The warnings are on stderr: stdout holds the validation output alone.
wording_stdout="$(FAKE_OPENSPEC_SCOPED=1 TMPDIR="$tmp_dir/staging" FIREFLY_OPENSPEC="$bin_dir/openspec" node "$VALIDATOR" --root "$wording_project" change 2> /dev/null)"
if [[ "$wording_stdout" == *warning:* || "$wording_stdout" != *"Validation input SHA-256:"* ]]; then
  echo "warnings must go to stderr, stdout was: $wording_stdout" >&2
  exit 1
fi

# An assertion line placed in a requirement body (14) is reported once, as an
# assertion.
misplaced_project="$tmp_dir/misplaced-then"
cp -R "$project_dir" "$misplaced_project"
sed -i 's/^系统应当保留现有需求结构。$/- **THEN** 系统合理校验\n&/' "$misplaced_project/$delta_spec"
FAKE_OPENSPEC_SCOPED=1 run_lint "$misplaced_project" change
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "warning: $delta_spec:14 THEN 含不可验证词「合理」（W2："
if [[ "$lint_output" == *"含弱化词「合理」"* || "$(grep -c '^warning: ' <<< "$lint_output")" != 1 ]]; then
  echo "expected one warning, got: $lint_output" >&2
  exit 1
fi

# A main spec keeps its scenarios without IDs and is not linted for wording.
main_spec_project="$tmp_dir/main-spec-wording"
cp -R "$project_dir" "$main_spec_project"
sed -i 's/^- \*\*THEN\*\* 校验通过$/- **THEN** 系统正确校验/' "$main_spec_project/openspec/specs/main/spec.md"
run_lint "$main_spec_project" all
assert_exit_code "$lint_status" "0"
assert_contains "$lint_output" "Validation input SHA-256:"
if [[ "$lint_output" == *warning:* ]]; then
  echo "a main spec must not be linted, got: $lint_output" >&2
  exit 1
fi

echo "chinese OpenSpec validator test passed"
