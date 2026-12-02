#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$ROOT_DIR/scripts/check-release-metadata.sh"

# shellcheck source=lib.sh
source "$ROOT_DIR/tests/lib.sh"

# The check script resolves the repository root from its own location, so the
# negative cases run against a copy of the files it reads. The real tree is
# never tampered with: a test killed halfway leaves nothing behind.
new_tmp_dir release-metadata
copy="$FIREFLY_TMP_DIR/repo"
mkdir -p "$copy/scripts" "$copy/firefly"
cp "$ROOT_DIR/VERSION" "$ROOT_DIR/CHANGELOG.md" "$ROOT_DIR/README.md" "$ROOT_DIR/README_EN.md" \
  "$ROOT_DIR/LICENSE" "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$copy/"
cp "$ROOT_DIR/firefly/LICENSE" "$copy/firefly/"
cp "$CHECK" "$copy/scripts/"
check=("$copy/scripts/check-release-metadata.sh")

expect_check_failure() {
  local label="$1"
  local status=0
  "${check[@]}" >"$FIREFLY_TMP_DIR/check.out" 2>&1 || status=$?
  if [[ "$status" -eq 0 ]]; then
    echo "FAIL: check passed despite tampered $label" >&2
    exit 1
  fi
}

version="$(cat "$copy/VERSION")"

# 1. The copy of a clean tree passes the check.
"${check[@]}"

# 2. A malformed VERSION is rejected.
printf 'not-a-version\n' > "$copy/VERSION"
expect_check_failure "VERSION"
cp "$ROOT_DIR/VERSION" "$copy/VERSION"

# 3. A CHANGELOG without the current version is rejected.
sed -i "s/\[$version\]/[0.0.0-tampered]/" "$copy/CHANGELOG.md"
expect_check_failure "CHANGELOG.md"
cp "$ROOT_DIR/CHANGELOG.md" "$copy/CHANGELOG.md"

# 4. A README that names another current version is rejected.
sed -i "s/当前版本：$version/当前版本：0.0.0-tampered/" "$copy/README.md"
expect_check_failure "README.md"
cp "$ROOT_DIR/README.md" "$copy/README.md"

# The distributable license must equal the repository license.
printf 'different license\n' > "$copy/firefly/LICENSE"
expect_check_failure "package license"
cp "$ROOT_DIR/LICENSE" "$copy/firefly/LICENSE"

"${check[@]}"
echo "release metadata test passed"
