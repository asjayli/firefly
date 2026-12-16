#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$root/tests/lib.sh"
decision="$root/firefly/scripts/continuation.mjs"

expect() {
  assert_eq "$1" "$(printf '%s\n' "$2" | node "$decision")"
}

# A wait timeout and a controller resumption both preserve the active slot.
expect wait '{"kind":"dispatch","host":"active","savedReturn":false}'
expect wait '{"kind":"dispatch","host":"active","savedReturn":false,"obsolete":false}'
expect reconcile '{"kind":"dispatch","host":"unknown","savedReturn":false}'
expect collect-return '{"kind":"dispatch","host":"unknown","savedReturn":true}'
expect record-failure '{"kind":"dispatch","host":"finished","savedReturn":false}'

# The first valid REVISE retires pending review work. An exit acknowledgement
# closes the dispatch without creating a new slot or applying its late return.
expect cancel-and-wait '{"kind":"dispatch","host":"active","obsolete":true,"cancelSupported":true}'
expect wait '{"kind":"dispatch","host":"active","obsolete":true,"cancelSupported":false}'
expect close-obsolete '{"kind":"dispatch","host":"finished","obsolete":true,"savedReturn":true}'

expect rerun '{"kind":"recheck","key":"A","attempts":[],"evidence":"missing"}'
expect decide-from-evidence '{"kind":"recheck","key":"A","attempts":["A"],"evidence":"answers"}'
expect escalate '{"kind":"recheck","key":"A","attempts":["A"],"evidence":"missing"}'
expect rerun '{"kind":"recheck","key":"B","attempts":["A"],"evidence":"missing"}'

expect continue-independent '{"kind":"blocked-path","independentReady":true,"alternativeReady":true}'
expect try-alternative '{"kind":"blocked-path","independentReady":false,"alternativeReady":true}'
expect escalate '{"kind":"blocked-path","independentReady":false,"alternativeReady":false}'

finish() {
  printf '{"kind":"finish","required":%s,"conditions":%s,"workReady":%s,"dispatches":%s}\n' \
    "$required" "$1" "${2:-false}" "${3:-$clear_dispatches}"
}

expect_finish() {
  local expected="$1"
  shift
  assert_eq "$expected" "$(finish "$@" | node "$decision")"
}

reject_finish() {
  local expected_error="$1" output
  shift
  if output="$(finish "$@" | node "$decision" 2>&1)"; then
    echo "expected finish input to be rejected, got: $output" >&2
    exit 1
  fi
  assert_eq "firefly continuation: $expected_error" "$output"
}

# A local suite passes before the required host recovery check is completed.
required='["local-tests","host-resume"]'
clear_dispatches='{"status":"clear"}'
local_pass='{"id":"local-tests","status":"verified","evidence":"evidence/local-suite.log"}'
host_ready='{"id":"host-resume","status":"ready"}'
host_blocked='{"id":"host-resume","status":"blocked","reason":"Authenticated isolated host unavailable","owner":"host administrator"}'
host_pass='{"id":"host-resume","status":"verified","evidence":"evidence/isolated-reconnect.log"}'
host_wait='{"id":"host-resume","status":"waiting","evidence":"pipeline run 42"}'

expect_finish reconcile-conditions "[$local_pass]"
expect_finish continue-work "[$local_pass,$host_ready]"
expect_finish continue-work "[$local_pass,$host_blocked]" true
expect_finish wait "[$local_pass,$host_wait]"
expect_finish wait "[$local_pass,$host_blocked]" false '{"status":"waiting","evidence":"dispatch worker-1"}'
expect_finish wait "[$local_pass,$host_pass]" false '{"status":"waiting","evidence":"dispatch worker-1"}'
expect_finish escalate "[$local_pass,$host_blocked]"
expect_finish escalate "[$local_pass,$host_pass]" false '{"status":"blocked","reason":"Host status lost and writer cannot be fenced","owner":"host administrator"}'
expect_finish complete "[$local_pass,$host_pass]"

reject_finish 'Duplicate condition ID: local-tests' "[$local_pass,$local_pass]"
reject_finish 'Unknown condition ID: unrelated' "[$local_pass,{\"id\":\"unrelated\",\"status\":\"ready\"}]"
reject_finish 'Invalid status for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"complete\"}]"
reject_finish 'Missing evidence reference for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"verified\",\"evidence\":\" \"}]"
reject_finish 'Missing blocker reason or owner for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\"}]"
reject_finish 'Invalid status for dispatches' "[$local_pass,$host_pass]" false '{}'
reject_finish 'Missing evidence reference for dispatches' "[$local_pass,$host_pass]" false '{"status":"waiting"}'
reject_finish 'Missing blocker reason or owner for dispatches' "[$local_pass,$host_pass]" false '{"status":"blocked"}'
reject_finish 'Expected conditions and a workReady boolean' "[$local_pass,$host_pass]" null
required='["local-tests","local-tests"]' reject_finish 'Duplicate required condition ID' "[$local_pass]"
required='[]' reject_finish 'Expected nonempty required condition IDs' '[]'
required='["local tests"]' reject_finish 'Expected nonempty required condition IDs' '[]'

# The gate as arguments decides as the gate on standard input does: the
# recorder holds the inputs of one run as its own options, and a shell cannot
# hand them over as JSON. The five decisions, input for input.
gate_args() { node "$decision" --gate --required local-tests,host-resume --dispatches "$1" --work-ready "$2" "${@:3}"; }
verified=(--condition "local-tests:verified:evidence/local-suite.log" --condition "host-resume:verified:evidence/isolated-reconnect.log")
assert_eq reconcile-conditions "$(gate_args clear no --condition "local-tests:verified:evidence/local-suite.log")"
assert_eq continue-work "$(gate_args clear no --condition "local-tests:verified:evidence/local-suite.log" --condition "host-resume:ready")"
assert_eq continue-work "$(gate_args clear yes "${verified[@]}")"
assert_eq wait "$(gate_args waiting no "${verified[@]}")"
assert_eq wait "$(gate_args clear no --condition "local-tests:verified:evidence/local-suite.log" --condition "host-resume:waiting:pipeline run 42")"
assert_eq escalate "$(gate_args clear no --condition "local-tests:verified:evidence/local-suite.log" --condition "host-resume:blocked:Authenticated isolated host unavailable|host administrator")"
assert_eq escalate "$(gate_args blocked no "${verified[@]}")"
assert_eq complete "$(gate_args clear no "${verified[@]}")"
# The text of a condition is everything after its id and its status: a colon,
# a semicolon or a line break in it decides as it does on standard input.
assert_eq complete "$(gate_args clear no --condition "local-tests:verified:e:x;y; z" --condition "host-resume:verified:line one
line two")"
assert_eq "$(printf '{"kind":"finish","required":["a"],"conditions":[{"id":"a","status":"verified","evidence":"e:x;y; z"}],"workReady":false,"dispatches":{"status":"clear"}}\n' | node "$decision")" \
  "$(node "$decision" --gate --required a --dispatches clear --condition "a:verified:e:x;y; z")"
# A blocked condition names its missing condition and its owner, split at the
# first `|`; a blocked condition or a dispatch state without its text is read
# as named on no row, and decides the same.
gate_single() { node "$decision" --gate --required a --dispatches "${1:-clear}" "${@:2}"; }
assert_eq escalate "$(gate_single clear --condition "a:blocked:Authenticated isolated host unavailable|host administrator")"
assert_eq escalate "$(gate_single clear --condition "a:blocked:Authenticated isolated host unavailable|owner one|owner two")"
assert_eq escalate "$(gate_single clear --condition "a:blocked:Offline")"
assert_eq escalate "$(gate_single blocked --condition "a:verified:e")"
assert_eq wait "$(gate_single waiting --condition "a:verified:e")"
assert_eq complete "$(gate_single clear --condition "a:verified:e")"

# The gate refuses as given what the gate on standard input refuses, with the
# same message on standard error and exit status 1.
reject_gate() {
  local expected_error="$1" output
  shift
  if output="$(node "$decision" --gate "$@" 2>&1)"; then
    echo "expected gate arguments to be rejected, got: $output" >&2
    exit 1
  fi
  assert_eq "firefly continuation: $expected_error" "$output"
}
reject_gate 'Expected --required <id,id,...> and --dispatches <clear|waiting|blocked>' --dispatches clear
reject_gate 'Expected --required <id,id,...> and --dispatches <clear|waiting|blocked>' --required a
reject_gate 'Expected --required <id,id,...> and --dispatches <clear|waiting|blocked>' --required a --dispatches 'done'
reject_gate 'Expected --work-ready <yes|no>' --required a --dispatches clear --work-ready maybe
reject_gate 'Duplicate required condition ID' --required a,a --dispatches clear
reject_gate 'Expected nonempty required condition IDs' --required '' --dispatches clear
reject_gate 'Unknown condition ID: other' --required a --dispatches clear --condition "other:verified:e"
reject_gate 'Duplicate condition ID: a' --required a --dispatches clear --condition "a:verified:e" --condition "a:ready"
reject_gate 'Invalid status for a' --required a --dispatches clear --condition "a:complete"
reject_gate 'Missing evidence reference for a' --required a --dispatches clear --condition "a:verified:"
reject_gate 'Missing blocker reason or owner for a' --required a --dispatches clear --condition "a:blocked:"
reject_gate 'Missing blocker reason or owner for a' --required a --dispatches clear --condition "a:blocked:|host administrator"
echo "ok continuation: the gate as arguments decides the five decisions as the gate on standard input does"

# A status question is answered as its reverse: the count, then every required
# condition that is not verified, then the task items still unticked, then
# what is still running. The input is the finish gate's, with what the answer
# needs of an unfinished condition.
status_input() {
  printf '{"kind":"status","required":%s,"conditions":%s,"workReady":%s,"dispatches":%s%s}\n' \
    "$required" "$1" "${2:-false}" "${3:-$clear_dispatches}" "${4:+,$4}"
}

expect_status() {
  local expected="$1"
  shift
  assert_eq "$expected" "$(status_input "$@" | node "$decision")"
}

reject_status() {
  local expected_error="$1" output
  shift
  if output="$(status_input "$@" | node "$decision" 2>&1)"; then
    echo "expected status input to be rejected, got: $output" >&2
    exit 1
  fi
  assert_eq "firefly continuation: $expected_error" "$output"
}

reject_input() {
  local expected_error="$1" output
  if output="$(printf '%s\n' "$2" | node "$decision" 2>&1)"; then
    echo "expected the input to be rejected, got: $output" >&2
    exit 1
  fi
  assert_eq "firefly continuation: $expected_error" "$output"
}

count1='1 of 2 required conditions verified'
count2='2 of 2 required conditions verified'
verified_lines='"- verified: local-tests — evidence/local-suite.log","- verified: host-resume — evidence/isolated-reconnect.log"'
unlock='{"action":"Provide an authenticated isolated host","consequence":"the resume check runs tonight","authorizer":"host administrator"}'
unlock_line='options: 1) Provide an authenticated isolated host — the resume check runs tonight (authorized by host administrator)'
host_unlock='{"id":"host-resume","status":"blocked","reason":"Authenticated isolated host unavailable","owner":"host administrator","options":['"$unlock"']}'
host_unlocked="{\"id\":\"host-resume\",\"status\":\"blocked\",\"blocker\":{\"reason\":\"Authenticated isolated host unavailable\",\"owner\":\"host administrator\",\"options\":[$unlock]}}"
host_unlocked_line="- host-resume: blocked: Authenticated isolated host unavailable; owner: host administrator; $unlock_line"
host_mirror_blocked='{"id":"host-resume","status":"ready","next":"Retry via the authorized mirror","blocker":{"reason":"Network refused 23 downloads","owner":"requester","options":['"$unlock"']}}'
host_pipeline_blocked='{"id":"host-resume","status":"waiting","evidence":"pipeline run 42","blocker":{"reason":"Network refused 23 downloads","owner":"requester","options":['"$unlock"']}}'
unreported_answer='"outstanding":[{"id":"host-resume","status":"unreported"}],"pending":[],"reply":["1 of 2 required conditions verified","- host-resume: no record behind it","- verified: local-tests — evidence/local-suite.log"]'

# Everything verified, nothing running and nothing unticked is the only complete answer.
expect_status "{\"complete\":true,\"decision\":\"complete\",\"verified\":2,\"total\":2,\"outstanding\":[],\"pending\":[],\"reply\":[\"$count2\",$verified_lines]}" "[$local_pass,$host_pass]"
# A blocked condition carries why, who decides and the options that unlock it.
expect_status "{\"complete\":false,\"decision\":\"escalate\",\"verified\":1,\"total\":2,\"outstanding\":[$host_unlocked],\"pending\":[],\"reply\":[\"$count1\",\"$host_unlocked_line\",\"- verified: local-tests — evidence/local-suite.log\"]}" "[$local_pass,$host_unlock]"
expect_status "{\"complete\":false,\"decision\":\"escalate\",\"verified\":1,\"total\":2,\"outstanding\":[$host_unlocked],\"pending\":[],\"reply\":[\"$count1\",\"$host_unlocked_line\",\"- verified: local-tests — evidence/local-suite.log\"]}" "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Authenticated isolated host unavailable\",\"owner\":\"host administrator\",\"options\":[{\"action\":\"Provide an authenticated isolated host\",\"consequence\":\"the resume check runs tonight\",\"authorizer\":\"host administrator\",\"note\":\"not part of the answer\"}]}]"
# A ready or a waiting condition carries an established blocker the same way.
expect_status "{\"complete\":false,\"decision\":\"continue-work\",\"verified\":1,\"total\":2,\"outstanding\":[{\"id\":\"host-resume\",\"status\":\"ready\",\"next\":\"Retry via the authorized mirror\",\"blocker\":{\"reason\":\"Network refused 23 downloads\",\"owner\":\"requester\",\"options\":[$unlock]}}],\"pending\":[],\"reply\":[\"$count1\",\"- host-resume: not finished; next: Retry via the authorized mirror; blocker: Network refused 23 downloads; owner: requester; $unlock_line\",\"- verified: local-tests — evidence/local-suite.log\"]}" "[$local_pass,$host_mirror_blocked]"
expect_status "{\"complete\":false,\"decision\":\"wait\",\"verified\":1,\"total\":2,\"outstanding\":[{\"id\":\"host-resume\",\"status\":\"waiting\",\"evidence\":\"pipeline run 42\",\"blocker\":{\"reason\":\"Network refused 23 downloads\",\"owner\":\"requester\",\"options\":[$unlock]}}],\"pending\":[],\"reply\":[\"$count1\",\"- host-resume: not finished; waiting on pipeline run 42; blocker: Network refused 23 downloads; owner: requester; $unlock_line\",\"- verified: local-tests — evidence/local-suite.log\"]}" "[$local_pass,$host_pipeline_blocked]"
# A required condition with no row is listed, never assumed done.
expect_status "{\"complete\":false,\"decision\":\"reconcile-conditions\",\"verified\":1,\"total\":2,$unreported_answer}" "[$local_pass]"
# Verified conditions do not make the answer complete while a dispatch or ready work remains.
expect_status "{\"complete\":false,\"decision\":\"wait\",\"verified\":2,\"total\":2,\"outstanding\":[],\"pending\":[{\"id\":\"dispatches\",\"status\":\"waiting\",\"evidence\":\"dispatch worker-1\"}],\"reply\":[\"$count2\",\"- in-flight dispatches: waiting on dispatch worker-1\",$verified_lines]}" "[$local_pass,$host_pass]" false '{"status":"waiting","evidence":"dispatch worker-1"}'
expect_status "{\"complete\":false,\"decision\":\"continue-work\",\"verified\":2,\"total\":2,\"outstanding\":[],\"pending\":[{\"id\":\"ready-work\",\"status\":\"ready\"}],\"reply\":[\"$count2\",\"- further authorized work can run now\",$verified_lines]}" "[$local_pass,$host_pass]" true
expect_status "{\"complete\":false,\"decision\":\"escalate\",\"verified\":2,\"total\":2,\"outstanding\":[],\"pending\":[{\"id\":\"dispatches\",\"status\":\"blocked\",\"reason\":\"Host status lost and writer cannot be fenced\",\"owner\":\"host administrator\"}],\"reply\":[\"$count2\",\"- in-flight dispatches: blocked: Host status lost and writer cannot be fenced; owner: host administrator\",$verified_lines]}" "[$local_pass,$host_pass]" false '{"status":"blocked","reason":"Host status lost and writer cannot be fenced","owner":"host administrator"}'
# A dispatch is copied by name: its unlock options are written, and no other key of the caller's — an id that would turn it into ready work, a nested complete — reaches the answer.
expect_status "{\"complete\":false,\"decision\":\"escalate\",\"verified\":2,\"total\":2,\"outstanding\":[],\"pending\":[{\"id\":\"dispatches\",\"status\":\"blocked\",\"reason\":\"Host status lost and writer cannot be fenced\",\"owner\":\"host administrator\",\"options\":[$unlock]}],\"reply\":[\"$count2\",\"- in-flight dispatches: blocked: Host status lost and writer cannot be fenced; owner: host administrator; $unlock_line\",$verified_lines]}" "[$local_pass,$host_pass]" false '{"status":"blocked","reason":"Host status lost and writer cannot be fenced","owner":"host administrator","options":['"$unlock"'],"id":"ready-work","complete":true,"reply":["all done"]}'
# Unticked task items are listed as unfinished, alone or beside an unfinished condition.
expect_status "{\"complete\":false,\"decision\":\"continue-work\",\"verified\":2,\"total\":2,\"outstanding\":[{\"id\":\"unchecked-tasks\",\"status\":\"unchecked\",\"count\":2}],\"pending\":[],\"reply\":[\"$count2\",\"- unchecked-tasks: 2 task items unticked in tasks.md\",$verified_lines]}" "[$local_pass,$host_pass]" false "$clear_dispatches" '"uncheckedTasks":2'
expect_status "{\"complete\":false,\"decision\":\"continue-work\",\"verified\":2,\"total\":2,\"outstanding\":[{\"id\":\"unchecked-tasks\",\"status\":\"unchecked\",\"count\":1}],\"pending\":[],\"reply\":[\"$count2\",\"- unchecked-tasks: 1 task items unticked in tasks.md\",$verified_lines]}" "[$local_pass,$host_pass]" false "$clear_dispatches" '"uncheckedTasks":1'
expect_status "{\"complete\":false,\"decision\":\"reconcile-conditions\",\"verified\":1,\"total\":2,\"outstanding\":[{\"id\":\"host-resume\",\"status\":\"unreported\"},{\"id\":\"unchecked-tasks\",\"status\":\"unchecked\",\"count\":3}],\"pending\":[],\"reply\":[\"$count1\",\"- host-resume: no record behind it\",\"- unchecked-tasks: 3 task items unticked in tasks.md\",\"- verified: local-tests — evidence/local-suite.log\"]}" "[$local_pass]" false "$clear_dispatches" '"uncheckedTasks":3'
# The lines follow the order of required, whatever the order of the conditions.
required='["a","b","c","d"]'
expect_status '{"complete":false,"decision":"continue-work","verified":0,"total":4,"outstanding":[{"id":"a","status":"ready","next":"Rerun the suite"},{"id":"b","status":"waiting","evidence":"pipeline run 42"},{"id":"c","status":"blocked","blocker":{"reason":"Offline","owner":"requester","options":[{"action":"x","consequence":"y","authorizer":"z"}]}},{"id":"d","status":"unreported"}],"pending":[],"reply":["0 of 4 required conditions verified","- a: not finished; next: Rerun the suite","- b: not finished; waiting on pipeline run 42","- c: blocked: Offline; owner: requester; options: 1) x — y (authorized by z)","- d: no record behind it"]}' '[{"id":"c","status":"blocked","reason":"Offline","owner":"requester","options":[{"action":"x","consequence":"y","authorizer":"z"}]},{"id":"a","status":"ready","next":"Rerun the suite"},{"id":"b","status":"waiting","evidence":"pipeline run 42"}]'
# Everything at once, in one order: the count, the unfinished conditions, the
# unticked items, ready work, the dispatches, the verified conditions.
required='["index-written","records-retrieved"]'
expect_status '{"complete":false,"decision":"continue-work","verified":1,"total":2,"outstanding":[{"id":"records-retrieved","status":"blocked","blocker":{"reason":"23 of 1143 not retrieved","owner":"requester","options":[{"action":"x","consequence":"y","authorizer":"z"}]}},{"id":"unchecked-tasks","status":"unchecked","count":4}],"pending":[{"id":"ready-work","status":"ready"},{"id":"dispatches","status":"waiting","evidence":"dispatch worker-1"}],"reply":["1 of 2 required conditions verified","- records-retrieved: blocked: 23 of 1143 not retrieved; owner: requester; options: 1) x — y (authorized by z)","- unchecked-tasks: 4 task items unticked in tasks.md","- further authorized work can run now","- in-flight dispatches: waiting on dispatch worker-1","- verified: index-written — evidence/index.log"]}' '[{"id":"records-retrieved","status":"blocked","reason":"23 of 1143 not retrieved","owner":"requester","options":[{"action":"x","consequence":"y","authorizer":"z"}]},{"id":"index-written","status":"verified","evidence":"evidence/index.log"}]' true '{"status":"waiting","evidence":"dispatch worker-1"}' '"uncheckedTasks":4'
required='["local-tests","host-resume"]'
# Verified conditions are listed in the order of required too.
required='["y","x"]'
expect_status '{"complete":true,"decision":"complete","verified":2,"total":2,"outstanding":[],"pending":[],"reply":["2 of 2 required conditions verified","- verified: y — evidence/y.log","- verified: x — evidence/x.log"]}' '[{"id":"x","status":"verified","evidence":"evidence/x.log"},{"id":"y","status":"verified","evidence":"evidence/y.log"}]'
required='["local-tests","host-resume"]'

# What only the answer needs is refused: an unfinished condition called ready
# with no next action, a blocker with no unlock option or an incomplete one, a
# status outside the table, an unticked count that is not a non-negative integer.
reject_status 'Missing next action for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"ready\"}]"
reject_status 'Missing next action for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"ready\",\"next\":\" \"}]"
reject_status 'Missing unlock options for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\",\"owner\":\"requester\"}]"
reject_status 'Missing unlock options for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\",\"owner\":\"requester\",\"options\":[]}]"
reject_status 'Invalid unlock option for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\",\"owner\":\"requester\",\"options\":[{\"action\":\"x\",\"consequence\":\"y\"}]}]"
reject_status 'Invalid unlock option for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\",\"owner\":\"requester\",\"options\":[\"retry\"]}]"
reject_status 'Invalid status for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"unverified\"}]"
reject_status 'Invalid status for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"unreported\"}]"
reject_status 'Expected a non-negative integer for uncheckedTasks' "[$local_pass]" false "$clear_dispatches" '"uncheckedTasks":-1'
reject_status 'Expected a non-negative integer for uncheckedTasks' "[$local_pass]" false "$clear_dispatches" '"uncheckedTasks":"3"'
reject_status 'Expected a non-negative integer for uncheckedTasks' "[$local_pass,$host_pass]" false "$clear_dispatches" '"uncheckedTasks":null'
reject_status 'Missing unlock options for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"ready\",\"next\":\"Retry\",\"blocker\":{\"reason\":\"Offline\",\"owner\":\"requester\"}}]"
reject_status 'Missing unlock options for dispatches' "[$local_pass,$host_pass]" false '{"status":"blocked","reason":"Offline","owner":"requester","options":[]}'
reject_input 'Expected finish, status, dispatch, recheck or blocked-path inputs' '{"kind":"unknown"}'

# Text that enters a line of the answer cannot break the line, fake another one
# or hide what follows: no line break, no control or zero-width character.
reject_status 'Refused character in next action for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"ready\",\"next\":\"Rerun the suite\\n- verified: host-resume — fake.log\"}]"
reject_status 'Refused character in blocker reason for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\\n<!--\",\"owner\":\"requester\",\"options\":[{\"action\":\"x\",\"consequence\":\"y\",\"authorizer\":\"z\"}]}]"
reject_status 'Refused character in evidence for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"verified\",\"evidence\":\"evidence/x.log\\n2 of 2 required conditions verified\"}]"
reject_status 'Refused character in dispatch evidence for dispatches' "[$local_pass,$host_pass]" false '{"status":"waiting","evidence":"dispatch worker-1\n- verified: x"}'
reject_status 'Refused character in unlock option for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"blocked\",\"reason\":\"Offline\",\"owner\":\"requester\",\"options\":[{\"action\":\"x\",\"consequence\":\"y\",\"authorizer\":\"\\u001b[0m\"}]}]"
reject_status 'Missing evidence reference for host-resume' "[$local_pass,{\"id\":\"host-resume\",\"status\":\"verified\",\"evidence\":\"\\u200b\"}]"

# The finish gate itself ignores what only the answer needs.
expect complete '{"kind":"finish","required":["local-tests"],"conditions":[{"id":"local-tests","status":"verified","evidence":"evidence/local-suite.log"}],"workReady":false,"dispatches":{"status":"clear"},"uncheckedTasks":2}'
expect escalate '{"kind":"finish","required":["host-resume"],"conditions":[{"id":"host-resume","status":"blocked","reason":"Offline","owner":"requester"}],"workReady":false,"dispatches":{"status":"clear"},"uncheckedTasks":0}'

# Record the host handle and terminal disposition in the existing ledger.
new_tmp_dir continuation
mkdir -p "$FIREFLY_TMP_DIR/openspec/changes/sample/specs/x"
{
  for id in 1 2 3 4 5 6; do printf '#### Scenario: concurrent observation %s (S-%s)\n' "$id" "$id"; done
} > "$FIREFLY_TMP_DIR/openspec/changes/sample/specs/x/spec.md"
git -C "$FIREFLY_TMP_DIR" init -q
(
  cd "$FIREFLY_TMP_DIR"
  record="$root/firefly/scripts/firefly-record.sh"
  dispatch=(dispatch --change sample --package sample@ready.abc.def --role reviewer --agent review-a)
  # A row that follows a dispatch is refused until that dispatch was sent.
  if "$record" "${dispatch[@]}" --status returned; then
    echo 'a returned row needs the sent row of the same dispatch' >&2
    exit 1
  fi
  if "$record" "${dispatch[@]}" --status obsolete; then
    echo 'an obsolete row needs the sent row of the same dispatch' >&2
    exit 1
  fi
  if "$record" verdict --change sample --package sample@ready.abc.def --reviewer review-a --role reviewer \
      --scenarios S-1 --verdict ACCEPT; then
    echo 'a verdict needs the sent row of the same reviewer' >&2
    exit 1
  fi
  test ! -e .superpowers
  "$record" "${dispatch[@]}" --status sent
  "$record" "${dispatch[@]}" --status started --handle host-review-1
  "$record" "${dispatch[@]}" --status obsolete --reason 'generation blocked'
  ledger=.superpowers/sdd/progress.md
  assert_contains "$ledger" '| started | host handle: host-review-1 |'
  assert_contains "$ledger" '| obsolete | generation blocked |'
  assert_eq 1 "$(grep -cF '| sent |' "$ledger")"
  if "$record" "${dispatch[@]}" --status started; then
    echo 'started dispatch requires a host handle' >&2
    exit 1
  fi
  worker=(dispatch --change sample --package sample@task.1.abc --role implementer --agent worker-a)
  # An implementer names its task group as its work item, and is dispatched
  # once the Preflight section states the classification of the baseline.
  printf '\n## Preflight\n\n- **Classification**: clean\n' >> "$ledger"
  if "$record" "${worker[@]}" --status sent --worktree "$FIREFLY_TMP_DIR"; then
    echo 'an implementer dispatch names its work item' >&2
    exit 1
  fi
  if "$record" "${worker[@]}" --status sent --work 'task 1' --worktree "$FIREFLY_TMP_DIR"; then
    echo 'the work item of an implementation is the task group number' >&2
    exit 1
  fi
  if "$record" "${worker[@]}" --status sent --work 1 --worktree relative; then
    echo 'worker dispatch requires an absolute worktree' >&2
    exit 1
  fi
  if "$record" "${worker[@]}" --status started --handle host-worker-1 --work 1 --worktree "$FIREFLY_TMP_DIR"; then
    echo 'worker location belongs on the sent row' >&2
    exit 1
  fi
  "$record" "${worker[@]}" --status sent --work 1 --worktree "$FIREFLY_TMP_DIR"
  "$record" "${worker[@]}" --status started --handle host-worker-1
  "$record" "${worker[@]}" --status returned
  assert_contains "$ledger" "| implementer | worker-a | sent | work: 1; worktree: $FIREFLY_TMP_DIR |"
  assert_contains "$ledger" '| implementer | worker-a | started | host handle: host-worker-1 |'
  assert_contains "$ledger" '| implementer | worker-a | returned |'

  candidate="$("$root/firefly/scripts/firefly-snapshot.sh" worktree)"
  pids=()
  for id in 1 2 3 4 5 6; do
    "$record" observe --change sample --scenario "S-$id" --check check --candidate "$candidate" \
      --spec abcdefabcdef --observer "verifier:worker-$id" --result unverified --note "concurrent run $id" >/dev/null &
    pids+=("$!")
  done
  for pid in "${pids[@]}"; do wait "$pid"; done
  observations=openspec/changes/sample/verification.md
  for id in 1 2 3 4 5 6; do assert_contains "$observations" "| S-$id | check |"; done
)
