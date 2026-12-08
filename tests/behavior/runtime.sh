#!/usr/bin/env bash
# The runtime of this working tree, for a replay run: what `firefly` is on a
# user's machine, run inside the fixture project with a home directory of the
# fixture's own, so that nothing a command keeps reaches the user's home.
#
#   bash tests/behavior/runtime.sh <command> [args]            as `firefly <command>`
#   bash tests/behavior/runtime.sh record <subcommand> [opts]  as the recorder
#
# Run it from inside the fixture project. The skill the run follows is
# firefly/SKILL.md of this working tree, which addresses this runtime as
# `<skill-root>/scripts/...`; a replay states the two together (README.md).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scripts="$(cd "$here/../../firefly/scripts" && pwd)"
project="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "runtime: not inside a Git repository" >&2
  exit 2
}
# Nothing of the host's own configuration reaches the fixture: Git reads no
# system file, and the variables that would point past HOME are cleared.
export HOME="$project/.replay-home"
export OPENSPEC_TELEMETRY=0
export GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM

if [[ "${1:-}" == record ]]; then
  shift
  exec bash "$scripts/firefly-record.sh" "$@"
fi
exec bash "$scripts/firefly.sh" "$@"
