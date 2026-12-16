# shellcheck shell=bash
# Recorder guards, sourced by tests/test-runtime-scripts.sh: every refusal of
# firefly-record.sh, the two carrier repairs of record-markdown.sh, and the
# finish-gate row. Each `refused` call checks the exit code, the message and
# that nothing was written.

new_tmp_dir recorder-guards
guard="$FIREFLY_TMP_DIR/repo"
guard_change=openspec/changes/g1
mkdir -p "$guard/$guard_change/specs/x" "$guard/$guard_change/evidence" "$guard/src"
printf '#### Scenario: owner recovers (S-1)\n#### Scenario: another account cannot read (S-2)\n' > "$guard/$guard_change/specs/x/spec.md"
printf 'evidence line\n' > "$guard/$guard_change/evidence/e1.txt"
: > "$guard/$guard_change/evidence/empty.txt"
printf 'code\n' > "$guard/src/a.js"
git -C "$guard" init -q
git -C "$guard" config user.email "test@example.com"
git -C "$guard" config user.name "firefly Test"
git -C "$guard" add -A
git -C "$guard" commit -qm base

(
  cd "$guard" || exit 1
  tree="$(git rev-parse 'HEAD^{tree}')"
  spec="$("$SNAPSHOT" --spec g1)"
  ledger=.superpowers/sdd/progress.md
  observations="$guard_change/verification.md"
  # o — the options every observation of this change shares.
  o=(--change g1 --candidate "$tree" --spec "$spec" --note "conditions; expected outcome; check")
  dispatch=(dispatch --change g1 --package g1@abc.def.1 --role reviewer --agent rev1)
  verdict=(verdict --change g1 --package g1@abc.def.1 --reviewer rev1 --role reviewer --scenarios S-1 --verdict ACCEPT)
  gate=(gate --change g1 --required "local-tests,review" --dispatches clear)

  # refused <message> <args...> — exit 2, the message, and nothing written.
  refused() {
    local message="$1" before after status=0 out
    shift
    before="$(tree_digest .)"
    out="$("$RECORD" "$@" 2>&1)" || status=$?
    after="$(tree_digest .)"
    if [[ "$status" -ne 2 || "$out" != *"firefly record: "*"$message"* || "$before" != "$after" ]]; then
      echo "FAIL: recorder guard: exit $status, $([[ "$before" == "$after" ]] && echo 'nothing written' || echo 'FILES CHANGED'): $out" >&2
      exit 1
    fi
  }

  # 1. Evidence is a non-empty regular file: a device, a directory and an
  #    empty file support no result.
  for evidence in /dev/null . "$guard_change/evidence/empty.txt"; do
    refused "(must be a non-empty regular file)" \
      observe "${o[@]}" --scenario S-1 --check k --result pass --observer verifier:amy --evidence "$evidence"
  done
  echo "negative: a device, a directory and an empty file are no evidence"

  # 1b. The rows of a file: what the command line gives is shared, each line
  #     carries scenario, check, result, evidence and note. The file is
  #     validated in full before any row is written.
  common=(--change g1 --candidate "$tree" --spec "$spec" --observer verifier:amy)
  rows_file() {
    printf '%s\t%s\t%s\t%s\t%s\n' "$@" > "$guard/observations.tsv"
  }
  rows_file 'S-1' k pass "$guard_change/evidence/e1.txt" 'conditions; expected outcome; check k' \
    'S-9' k2 pass "$guard_change/evidence/e1.txt" 'conditions; expected outcome; check k2'
  refused "unknown scenario: S-9 is not in the specs of change g1 (line 2 of $guard/observations.tsv)" \
    observe "${common[@]}" --from observations.tsv
  refused "invalid usage: with --from the scenario, check, result, evidence and note of a row are the fields of its line" \
    observe "${common[@]}" --from observations.tsv --scenario S-1
  printf 'S-1\tk\tpass\n' > "$guard/short.tsv"
  refused "invalid line: 3 field(s) where 5 are expected: scenario, check, result, evidence, note, separated by tabs (line 1 of $guard/short.tsv)" \
    observe "${common[@]}" --from short.tsv
  : > "$guard/empty.tsv"
  refused "invalid from: $guard/empty.tsv (must be a non-empty regular file)" observe "${common[@]}" --from empty.tsv
  rows_file 'S-1' k pass "$guard_change/evidence/e1.txt" 'conditions; expected outcome; check k' \
    'S-1' k2 unverified '' 'conditions; expected outcome; check k2'
  out="$("$RECORD" observe "${common[@]}" --from observations.tsv 2> /dev/null)"
  assert_eq "recorded 2 observations in $guard_change/verification.md" "$out"
  assert_eq 2 "$(grep -c '^| 20' "$observations")"
  assert_contains "$observations" '| S-1 | k2 | '"$tree"' | spec:'"$spec"' | verifier:amy | no | conditions; expected outcome; check k2 | unverified |  |  |'
  echo "ok record observe --from: one invalid line writes nothing and is named; a valid file writes its rows in order"

  # 1c. Between the two passes the world moves. The recorder takes its
  #     timestamp once before it validates and again for each row it appends;
  #     a `date` on the PATH that loses the evidence of the second row at its
  #     second call stands for a file that is gone in between. The refusal
  #     names the line and the row that stays.
  printf 'second evidence\n' > "$guard_change/evidence/e2.txt"
  rows_file 'S-1' k3 pass "$guard_change/evidence/e1.txt" 'conditions; expected outcome; check k3' \
    'S-1' k4 pass "$guard_change/evidence/e2.txt" 'conditions; expected outcome; check k4'
  mkdir "$FIREFLY_TMP_DIR/bin"
  real_date="$(command -v date)"
  printf '#!/usr/bin/env bash\ncalls=$(($(cat %q 2>/dev/null || echo 0) + 1))\nprintf %%s "$calls" > %q\n[[ "$calls" -ne 2 ]] || rm -f -- %q\nexec %q "$@"\n' \
    "$FIREFLY_TMP_DIR/bin/date.calls" "$FIREFLY_TMP_DIR/bin/date.calls" "$guard/$guard_change/evidence/e2.txt" "$real_date" > "$FIREFLY_TMP_DIR/bin/date"
  chmod +x "$FIREFLY_TMP_DIR/bin/date"
  status=0
  out="$(PATH="$FIREFLY_TMP_DIR/bin:$PATH" "$RECORD" observe "${common[@]}" --from observations.tsv 2>&1)" || status=$?
  [[ "$status" -eq 2 ]] || { echo "FAIL: second pass: exit $status: $out" >&2; exit 1; }
  output_has "$out" "invalid evidence: $guard/$guard_change/evidence/e2.txt (must be a non-empty regular file) (line 2 of $guard/observations.tsv)"
  output_has "$out" "1 observation row(s) written before it stay on the record"
  assert_contains "$observations" '| S-1 | k3 |'
  assert_eq 0 "$(grep -c '| k4 |' "$observations" || true)"
  echo "negative: an evidence file lost between the two passes refuses its line; the row before it stays"

  # 2. A scenario is a stable ID the change's specs carry.
  refused "invalid scenario: not a scenario" observe "${o[@]}" --scenario "not a scenario" --check k --result unverified --observer verifier:amy
  # A branch label stands in brackets behind the ID and holds no pipe.
  refused "invalid scenario: S-1 (a|b)" observe "${o[@]}" --scenario "S-1 (a|b)" --check k --result unverified --observer verifier:amy
  refused "invalid scenario: S-1 branch" observe "${o[@]}" --scenario "S-1 branch" --check k --result unverified --observer verifier:amy
  refused "unknown scenario: S-9 is not in the specs of change g1" observe "${o[@]}" --scenario S-9 --check k --result unverified --observer verifier:amy
  refused "note is required for observe" observe --change g1 --scenario S-1 --check k --result unverified --observer verifier:amy --candidate "$tree" --spec "$spec"
  test ! -e .superpowers
  echo "negative: a scenario outside the specs and a missing note are refused before anything is written"

  # 3. Rows follow rows.
  refused "no sent dispatch for g1@abc.def.1 / reviewer / rev1: a returned row follows a sent row" "${dispatch[@]}" --status returned
  refused "no sent dispatch for g1@abc.def.1 / reviewer / rev1: a started row follows a sent row" "${dispatch[@]}" --status started --handle host-1
  refused "no sent dispatch for g1@abc.def.1 / reviewer / rev1: an obsolete row follows a sent row" "${dispatch[@]}" --status obsolete
  refused "no sent dispatch for g1@abc.def.1 / reviewer / rev1: a verdict follows a sent row" "${verdict[@]}"
  test ! -e .superpowers
  "$RECORD" "${dispatch[@]}" --status failed --reason "never started" > /dev/null
  echo "negative: returned, started, obsolete and a verdict need the sent row; failed stands alone"

  # 4. The finish-gate row.
  refused "invalid decision: maybe" "${gate[@]}" --decision maybe
  refused "required is required for gate" gate --change g1 --decision complete --dispatches clear
  refused "invalid required condition ID:" gate --change g1 --decision complete --required ",," --dispatches clear
  refused "invalid dispatches: done" gate --change g1 --decision complete --required local-tests --dispatches "done"
  refused "unknown condition ID: other" "${gate[@]}" --decision complete --condition "other:verified:e.txt"
  refused "evidence is required for a verified condition: local-tests" "${gate[@]}" --decision complete --condition "local-tests:verified" --condition "review:verified:v.md"
  refused "evidence is required for a waiting condition: local-tests" "${gate[@]}" --decision wait --condition "local-tests:waiting"
  refused "a blocked condition names its missing condition and owner: local-tests" "${gate[@]}" --decision escalate --condition "local-tests:blocked"
  refused "invalid condition status: done" "${gate[@]}" --decision complete --condition "local-tests:done:e.txt"
  refused "duplicate condition ID: local-tests" "${gate[@]}" --decision complete --condition "local-tests:verified:e.txt" --condition "local-tests:verified:e.txt"
  refused "missing condition: review" "${gate[@]}" --decision complete --condition "local-tests:verified:e.txt"
  "$RECORD" "${gate[@]}" --decision complete --condition "local-tests:verified:verification.md#S-1" --condition "review:verified:progress.md#g1@abc.def.1" --work-ready no > /dev/null
  # The gate decides for these inputs: a decision that is not what it decides
  # is invalid; the conditions given decide what can be recorded.
  refused "decision reconcile-conditions is not what the gate decides for these inputs: continue-work" \
    "${gate[@]}" --decision reconcile-conditions --condition "local-tests:ready"
  refused "decision complete is not what the gate decides for these inputs: continue-work" \
    "${gate[@]}" --decision complete --condition "local-tests:verified:e.txt" --condition "review:ready"
  refused "decision wait is not what the gate decides for these inputs: continue-work" \
    "${gate[@]}" --decision wait --condition "local-tests:waiting:run" --condition "review:ready"
  # A decision other than reconcile-conditions needs every required condition
  # on the row; the gate is asked only once the inputs are complete.
  refused "missing condition: review" "${gate[@]}" --decision wait --condition "local-tests:waiting:run"
  "$RECORD" "${gate[@]}" --decision reconcile-conditions --condition "local-tests:waiting:run-1" > /dev/null
  assert_eq 1 "$(grep -cF '| complete | local-tests,review |' "$ledger")"
  # The note opens with what the row is bound to: its change.
  assert_contains "$ledger" '| local-tests=verified (evidence: verification.md#S-1); review=verified (evidence: progress.md#g1@abc.def.1) | no | clear | change: g1 |'
  assert_contains "$ledger" '| reconcile-conditions | local-tests,review | local-tests=waiting (evidence: run-1) | no | clear | change: g1 |'
  # A gate without a change is bound to a mandate the ledger already holds.
  refused "id is required for gate" gate --global --decision complete --required a --dispatches clear
  refused "unknown mandate: M-x is not in ## Mandates" gate --global --id M-x --decision complete --required a --dispatches clear
  refused "invalid usage: --change and --global are mutually exclusive" gate --global --change g1 --id M-x --decision complete --required a --dispatches clear
  # --id names a mandate: beside --change it would be dropped without a word.
  refused "invalid usage: --id names a mandate and goes with --global" gate --change g1 --id other --decision complete --required a --dispatches clear
  # An id a gate can be bound to is one word, at the gate and where it is recorded.
  for bad in 'a;b' 'c|d' ' spaced '; do
    refused "invalid id: $bad (a mandate id is one word" gate --global --id "$bad" --decision complete --required a --dispatches clear
    refused "invalid id: $bad (a mandate id is one word" mandate --global --id "$bad" --objective o --effects e --terminal t
  done
  "$RECORD" mandate --global --id M-g --objective o --effects e --terminal t > /dev/null
  "$RECORD" gate --global --id M-g --decision complete --required a --dispatches clear --condition "a:verified:e.txt" --note "reconciled" > /dev/null
  assert_contains "$ledger" '| complete | a | a=verified (evidence: e.txt) | no | clear | mandate: M-g; reconciled |'
  echo "ok record gate: the inputs of one finish-gate run are on record, bound to its change or to a mandate; an incomplete inventory is recorded as such"

  # 5. Every other refusal of the recorder, one call each.
  refused "invalid option: --reservation needs a value" "${verdict[@]}" --reservation
  refused "invalid option: --condition needs a value" "${gate[@]}" --decision complete --condition
  refused "invalid option: --change needs a value" observe --change
  refused "invalid option for observe: stray" observe stray
  refused "invalid option for observe: --reservation" observe "${o[@]}" --scenario S-1 --check k --result unverified --observer verifier:amy --reservation "unverified-item:x:touches-required=no"
  refused "invalid option for verdict: --condition" "${verdict[@]}" --condition "a:verified:e"
  for option in id objective effects terminal; do
    args=()
    for other in id objective effects terminal; do [[ "$other" == "$option" ]] || args+=("--$other" v); done
    refused "$option is required for mandate" mandate --change g1 "${args[@]}"
  done
  refused "invalid change: ../g1" mandate --change ../g1 --id i --objective o --effects e --terminal t
  refused "invalid change: archive" mandate --change archive --id i --objective o --effects e --terminal t
  refused "invalid change: .hidden" observe --change .hidden --scenario S-1 --check k --result unverified --observer verifier:amy --candidate "$tree" --spec "$spec" --note n
  for option in scenario check result observer; do
    args=()
    for other in scenario check result observer; do
      case "$other" in
        scenario|check) value=k ;;
        result) value=unverified ;;
        observer) value=verifier:amy ;;
      esac
      [[ "$other" == "$option" ]] || args+=("--$other" "$value")
    done
    refused "$option is required for observe" observe "${o[@]}" "${args[@]}"
  done
  refused "invalid observer name: a/b" observe "${o[@]}" --scenario S-1 --check k --result unverified --observer verifier:a/b
  refused "invalid candidate tree: 0000000000000000000000000000000000000000" \
    observe --change g1 --scenario S-1 --check k --result unverified --observer verifier:amy --spec "$spec" --candidate 0000000000000000000000000000000000000000 --note n
  refused "invalid candidate tree: $(git rev-parse HEAD)" \
    observe --change g1 --scenario S-1 --check k --result unverified --observer verifier:amy --spec "$spec" --candidate "$(git rev-parse HEAD)" --note n
  refused "invalid spec version: xyz" observe --change g1 --scenario S-1 --check k --result unverified --observer verifier:amy --candidate "$tree" --spec xyz --note n
  for option in spec tasks reviewer; do
    args=()
    for other in spec tasks reviewer; do [[ "$other" == "$option" ]] || args+=("--$other" v); done
    refused "$option is required for ready" ready --change g1 "${args[@]}" --verdict ACCEPT
  done
  refused "invalid reviewer: a b" ready --change g1 --spec s --tasks t --reviewer "a b" --verdict ACCEPT
  for option in package reviewer role scenarios verdict; do
    args=()
    for other in package reviewer role scenarios verdict; do
      case "$other" in
        package) value=g1@abc.def.1 ;;
        reviewer) value=rev1 ;;
        role) value=reviewer ;;
        scenarios) value=S-1 ;;
        verdict) value=REVISE ;;
      esac
      [[ "$other" == "$option" ]] || args+=("--$other" "$value")
    done
    refused "$option is required for verdict" verdict --change g1 "${args[@]}"
  done
  refused "invalid package: a b" verdict --change g1 --package "a b" --reviewer r --role reviewer --scenarios S-1 --verdict REVISE
  refused "invalid reviewer: a b" verdict --change g1 --package p --reviewer "a b" --role reviewer --scenarios S-1 --verdict REVISE
  for option in package role agent status; do
    args=()
    for other in package role agent status; do
      case "$other" in
        package) value=g1@abc.def.1 ;;
        role) value=reviewer ;;
        agent) value=rev1 ;;
        status) value=sent ;;
      esac
      [[ "$other" == "$option" ]] || args+=("--$other" "$value")
    done
    refused "$option is required for dispatch" dispatch --change g1 "${args[@]}"
  done
  refused "invalid package: a b" dispatch --change g1 --package "a b" --role reviewer --agent a --status sent
  refused "invalid agent: a b" dispatch --change g1 --package p --role reviewer --agent "a b" --status sent
  refused "handle is only valid for a started dispatch" "${dispatch[@]}" --status sent --handle host-1
  for option in round scenario progress; do
    args=()
    for other in round scenario progress; do [[ "$other" == "$option" ]] || args+=("--$other" v); done
    refused "$option is required for budget" budget --change g1 "${args[@]}" --note n
  done
  for round in -1 1.5 01; do
    refused "invalid round: $round" budget --change g1 --round "$round" --scenario S-1 --progress no --note n
  done
  refused "invalid implementer: a b" budget --change g1 --round 1 --scenario S-1 --progress no --implementer "a b" --note n
  echo "negative: every other refusal of the recorder, one call each"

  # 6. The ledger must be usable: a linked .superpowers is refused.
  rm -rf .superpowers
  mkdir "$FIREFLY_TMP_DIR/elsewhere"
  ln -s "$FIREFLY_TMP_DIR/elsewhere" .superpowers
  refused "cannot use the progress ledger" "${dispatch[@]}" --status sent
  rm .superpowers

  # 7. Evidence outside the change is recorded, and said so.
  out="$("$RECORD" observe "${o[@]}" --scenario S-2 --check k --result pass --observer verifier:amy --evidence src/a.js 2>&1)"
  output_has "$out" "warning: evidence is outside "
  output_has "$out" "/openspec/changes/g1/evidence: "
  assert_contains "$observations" '| S-2 | k |'
  echo "ok record observe: evidence outside the change is recorded with a warning"

  # 8. A carrier written with CRLF keeps one table and its line endings.
  "$RECORD" observe "${o[@]}" --scenario S-1 --check crlf --result unverified --observer verifier:amy > /dev/null
  sed -i 's/$/\r/' "$observations"
  "$RECORD" observe "${o[@]}" --scenario S-1 --check crlf-2 --result unverified --observer verifier:amy > /dev/null
  assert_eq 1 "$(grep -c $'^## Observations' "$observations")"
  # The two written here, and the second row of the file in 1b.
  assert_eq 3 "$(grep -c $'| unverified |  |  |\r$' "$observations")"
  echo "ok record observe: a CRLF carrier keeps one Observations table and CRLF endings"

  # 9. The replacement keeps the mode of the carrier it replaces.
  chmod 644 "$observations"
  "$RECORD" observe "${o[@]}" --scenario S-1 --check mode --result unverified --observer verifier:amy > /dev/null
  assert_eq 644 "$(stat -c '%a' "$observations" 2>/dev/null || stat -f '%Lp' "$observations")"
  rm "$observations"
  (umask 022; "$RECORD" observe "${o[@]}" --scenario S-1 --check mode --result unverified --observer verifier:amy > /dev/null)
  assert_eq 644 "$(stat -c '%a' "$observations" 2>/dev/null || stat -f '%Lp' "$observations")"
  echo "ok record observe: the carrier keeps its mode, and a new one follows the umask"

  # 9b. Beside an observation: a verifier with no `sent` verifier dispatch row
  #     of its name in this ledger is named; one that has it, and an observer
  #     of another role, are not.
  out="$("$RECORD" observe "${o[@]}" --scenario S-2 --check k-9b --result unverified --observer verifier:vic 2>&1)"
  output_has "$out" 'no sent dispatch for verifier vic in this ledger: an observation follows its dispatch; observed in a sub-worktree, the dispatch row is in the ledger of the target baseline'
  "$RECORD" dispatch --change g1 --package g1@abc.def.1 --role verifier --agent vic --status sent > /dev/null 2>&1
  out="$("$RECORD" observe "${o[@]}" --scenario S-2 --check k-9b-2 --result unverified --observer verifier:vic 2>&1)"
  [[ "$out" != *'no sent dispatch'* ]] || { echo "FAIL: a dispatched verifier is named: $out" >&2; exit 1; }
  out="$("$RECORD" observe "${o[@]}" --scenario S-2 --check k-9b-3 --result unverified --observer implementer:imp 2>&1)"
  [[ "$out" != *'no sent dispatch'* ]] || { echo "FAIL: an observer that is not a verifier is named: $out" >&2; exit 1; }
  echo "ok record observe: a verifier without its dispatch row in this ledger is named beside the row"

  # 10. The carrier must be a regular file in a writable directory.
  rm "$observations"
  mkdir "$observations"
  refused "carrier is not a regular file" observe "${o[@]}" --scenario S-1 --check k --result unverified --observer verifier:amy
  rmdir "$observations"
  ln -s "$FIREFLY_TMP_DIR/elsewhere/target.md" "$observations"
  refused "carrier is not a regular file" observe "${o[@]}" --scenario S-1 --check k --result unverified --observer verifier:amy
  rm "$observations"
  chmod 555 "$guard_change"
  if [[ "$(id -u)" -ne 0 ]]; then
    refused "cannot write in" observe "${o[@]}" --scenario S-1 --check k --result unverified --observer verifier:amy
  fi
  chmod 755 "$guard_change"
  echo "negative: a directory, a symlink or an unwritable directory is no carrier"
)

rm -rf "$FIREFLY_TMP_DIR"
