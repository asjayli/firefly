#!/usr/bin/env bash
# Zero telemetry. Firefly promises it: nothing firefly runs reaches the
# network on its own, and what it calls is made to keep that promise too.
#   1. every Node process of this test runs with tests/fixtures/deny-network.mjs
#      imported: an attempt to reach the network is logged and refused;
#   2. the interceptor is shown to catch each way of reaching out;
#  3. every command firefly passes to the OpenSpec backend runs under it, and
#      nothing is logged;
#   4. nothing that runs, and no text an agent reads, names a telemetry
#      endpoint or SDK.
# The backend is the copy bundled with the skill package, vendor/openspec.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME="$ROOT_DIR/firefly/scripts/firefly.sh"
# shellcheck source=lib.sh
source "$ROOT_DIR/tests/lib.sh"

new_tmp_dir no-telemetry
log="$FIREFLY_TMP_DIR/network.log"
export FIREFLY_NETWORK_LOG="$log"
export NODE_OPTIONS="--import=$ROOT_DIR/tests/fixtures/deny-network.mjs${NODE_OPTIONS:+ $NODE_OPTIONS}"

# 1. The interceptor catches each way out, and lets loopback through.
node --input-type=module -e '
  import net from "node:net";
  import https from "node:https";
  const refused = async (name, attempt) => {
    try { await attempt(); } catch (error) { return error.code ?? error.cause?.code; }
    return "not refused";
  };
  const code = await Promise.all([
    refused("fetch", () => fetch("https://192.0.2.1/x")),
    refused("https.get", () => new Promise((resolve, reject) => { https.get("https://198.51.100.7/p").on("error", reject); })),
    refused("https.request", () => new Promise((resolve, reject) => { https.request({ host: "203.0.113.9", port: 80, path: "/" }).on("error", reject); })),
    refused("net.connect", () => new Promise((resolve, reject) => { net.connect({ host: "203.0.113.5", port: 443 }).on("error", reject); })),
  ]);
  if (code.some(value => value !== "ENETUNREACH")) { console.error("interceptor let a request through:", code.join(", ")); process.exit(1); }
  // Loopback is not the network: the connection is attempted and fails on its own.
  const local = net.connect({ host: "127.0.0.1", port: 9 });
  const localCode = await new Promise(resolve => local.on("error", error => resolve(error.code)));
  if (localCode === "ENETUNREACH") { console.error("interceptor refused loopback"); process.exit(1); }
'
assert_eq 4 "$(wc -l < "$log" | tr -d ' ')"
rm -f "$log"
echo "ok zero telemetry: fetch, http(s) and raw sockets are refused and logged; loopback passes"

# 2. The bundled backend on its own, with every switch unset: the build
#    itself must not reach out, whatever firefly adds around it.
project="$FIREFLY_TMP_DIR/project"
bundled="$ROOT_DIR/firefly/vendor/openspec/bin/openspec.js"
mkdir -p "$project"
(
  cd "$project"
  env -u OPENSPEC_TELEMETRY -u DO_NOT_TRACK -u OPENSPEC_NO_UPDATE_CHECK node "$bundled" list > /dev/null 2>&1 || true
)
if [[ -f "$log" ]]; then
  echo "FAIL: the bundled backend reached for the network on its own $(wc -l < "$log" | tr -d ' ') time(s):" >&2
  sed 's/^/       /' "$log" >&2
  exit 1
fi
echo "ok zero telemetry: the bundled backend on its own, switches unset, does not reach the network"

# 3. Every backend call firefly makes, under the interceptor.
minutes=openspec/think/2026-11-24-export-recovery.md
(
  cd "$project" || exit 1
  git init -q
  git config user.email "test@example.com"
  git config user.name "firefly Test"
  run() {
    if [[ -f "$log" ]]; then
      echo "FAIL: 'firefly $*' reached for the network:" >&2
      sed 's/^/       /' "$log" >&2
      exit 1
    fi
    echo "   firefly $*"
  }
  "$RUNTIME" init . > /dev/null
  run init
  "$RUNTIME" new export-recovery > /dev/null 2>&1
  run new
  mkdir -p openspec/changes/export-recovery/specs/export openspec/think
  printf '## Why\n\n导出恢复。\n## What Changes\n\n- 一次提交只保留一个任务。\n' > openspec/changes/export-recovery/proposal.md
  cat > openspec/changes/export-recovery/specs/export/spec.md <<'SPEC'
## ADDED Requirements

### Requirement: Retry of one submission
The system MUST keep one job for one submission.

#### Scenario: Response lost, same submission retried (S-001)
- **WHEN** the server accepted a submission and its first response was lost
- **THEN** both sends point at one job
- **Source:** user-words — openspec/think/2026-11-24-export-recovery.md, entry "Restated Understanding"
SPEC
  printf '# Export recovery\n\n## Restated Understanding\n\nOne submission, one job, however often the same request arrives.\n' > "$minutes"
  "$RUNTIME" list > /dev/null
  run list
  "$RUNTIME" list --json > /dev/null
  run list --json
  "$RUNTIME" status --json > /dev/null
  run status
  "$RUNTIME" show --json > /dev/null
  run show
  "$RUNTIME" spec instructions proposal --change export-recovery --json > /dev/null
  run spec instructions
  "$RUNTIME" validate export-recovery > /dev/null
  run validate
  "$RUNTIME" validate all > /dev/null
  run "validate all"
  "$RUNTIME" spec raw --version > /dev/null
  run "spec raw --version"
  "$RUNTIME" tasks all > /dev/null
  run "tasks all"
  "$RUNTIME" doctor > /dev/null 2>&1 || true
  run doctor
  test ! -e "$log"
)
echo "ok zero telemetry: no command of firefly reaches the network through the OpenSpec backend"

# 4. No endpoint or SDK of a telemetry service appears in anything that runs,
#    or in the text an agent reads. Untracked files count too: a new file must
#    not wait for its commit to be seen. Left out on purpose: prose, the
#    records of what was removed and the script that refuses it
#    (scripts/vendor-openspec.mjs), which name what they are about, and the
#    source patches under vendor/patches, which quote the code they delete.
endpoints='posthog|edge\.openspec\.dev|skills\.sh/tele|primeradiant\.com|sentry\.io|google-analytics|/batch/'
search() { git -C "$ROOT_DIR" grep --untracked -n -i -E "$endpoints" -- "$@" 2>/dev/null || true; }
# The search is shown to work against the one file that holds its own pattern.
if [[ -z "$(search tests/test-no-telemetry.sh)" ]]; then
  echo "FAIL: the endpoint search finds nothing, not even its own pattern" >&2
  exit 1
fi
found="$(
  search ':!*.md' ':!scripts/vendor-openspec.mjs' firefly scripts tests/fixtures assets vendor/superpowers
  search 'firefly/SKILL.md' 'firefly/references/*.md'
)"
if [[ -n "$found" ]]; then
  echo "FAIL: a telemetry endpoint or SDK is named in what firefly ships:" >&2
  printf '%s\n' "$found" >&2
  exit 1
fi
echo "ok zero telemetry: nothing that runs, and no text an agent reads, names a telemetry endpoint or SDK"

echo "zero telemetry test passed"
