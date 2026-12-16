#!/usr/bin/env bash
# The finish-gate row of firefly-record.sh, kept apart so the recorder stays
# under the 500-line limit. Sourced by it: gate_row runs in its `gate)`
# branch, sets row, heading and note, or refuses.
# shellcheck disable=SC2154,SC2034

# Three things happen before the row is written:
#   1. the inputs of the run are validated, as before (exit 2);
#   2. the gate decides for these inputs, by continuation.mjs, and a decision
#      given on the command line has to be what it decides — a decision
#      transcribed by hand is where the row and the gate came apart;
#   3. a `complete` decision bound to a change is checked against the records
#      by gate-checks.mjs: a row that contradicts them, or that misses a record
#      a delivery owes, is refused with exit 4 and nothing is written. Any
#      other decision is written as asked, with at most three lines on
#      standard error saying what a complete decision would be refused for.
#      A format that cannot be read is never a refusal: the receipt says
#      `unchecked`, and the change is left to the controller and the reviewer.
# `--delivery-checks off` skips the check, says so on the row, and is read
# back by `firefly open`.

EXIT_REFUSED=4
DELIVERY_CHECKS=''
DECIDED_BY_GATE=no

# gate_decide — set DECIDED_BY_GATE, and refuse a decision the gate does not
# decide for these inputs. Without node the gate cannot be computed: the
# decision is required as given and is not compared.
gate_decide() {
  local given="$decision" computed
  local -a args=()
  args=(--gate --required "$required" --dispatches "$dispatches" --work-ready "$work_ready")
  for condition in ${CONDITIONS[@]+"${CONDITIONS[@]}"}; do args+=(--condition "$condition"); done
  if ! command -v node >/dev/null 2>&1; then
    [[ -n "$given" ]] || refuse "decision is required for gate: node is not on PATH, so the gate cannot decide it"
    return 0
  fi
  computed="$(node "$SELF_DIR/continuation.mjs" "${args[@]}" 2>&1)" ||
    refuse "the gate cannot decide for these inputs: ${computed//$'\n'/ }"
  if [[ -n "$given" && "$given" != "$computed" ]]; then
    refuse "decision $given is not what the gate decides for these inputs: $computed"
  fi
  decision="$computed"
  [[ -n "$given" ]] || DECIDED_BY_GATE=yes
}

# gate_checks — the third step of the file header. Sets RECEIPT and LIMIT.
gate_checks() {
  local result kind value budget
  local -a args=(gate "$repo_root" "$BINDING_ID") reasons=()
  [[ "$BINDING" == change:* ]] || return 0
  if [[ "$DELIVERY_CHECKS" == off ]]; then
    note="$note; delivery checks off"
    return 0
  fi
  if ! command -v node >/dev/null 2>&1; then
    # The checks need node. A completion is not recorded unchecked; every
    # other decision is recorded, and says that it was not checked.
    if [[ "$decision" == complete ]]; then
      refuse "a complete decision is checked against the records before it is recorded, and node is not on PATH: record it where node is, or with --delivery-checks off to record it unchecked"
    fi
    echo "not checked: node is not on PATH" >&2
    return 0
  fi
  [[ "$decision" != escalate ]] || return 0
  [[ "$decision" != complete ]] || args+=(--complete)
  [[ "$dispatches" != clear ]] || args+=(--dispatches clear)
  result="$(node "$SELF_DIR/gate-checks.mjs" "${args[@]}" 2>&1)" ||
    refuse "the records cannot be checked: ${result//$'\n'/ }"
  RECEIPT=''
  LIMIT=''
  while IFS=$'\t' read -r kind value; do
    case "$kind" in
      refuse|would) reasons+=("$value") ;;
      receipt) RECEIPT="$value" ;;
      limit) LIMIT="$value" ;;
    esac
  done <<< "$result"
  if [[ "$decision" == complete ]]; then
    if [[ ${#reasons[@]} -gt 0 ]]; then
      for value in "${reasons[@]}"; do echo "$PROG: $value" >&2; done
      exit "$EXIT_REFUSED"
    fi
    [[ -z "$RECEIPT" ]] || echo "$RECEIPT" >&2
    return 0
  fi
  # What a completion would be refused for, three lines at most; the repair
  # limit is its own line when it is reached.
  budget=3
  if [[ -n "$LIMIT" ]]; then
    echo "$LIMIT" >&2
    budget=2
  fi
  for value in "${reasons[@]:0:$budget}"; do echo "complete would be refused: $value" >&2; done
  if [[ ${#reasons[@]} -gt $budget ]]; then
    echo "complete would be refused: (+$(( ${#reasons[@]} - budget )) more)" >&2
  fi
}

# gate_row — one row per run of the finish gate: what it was asked, and what
# it decided. It is bound to its change, or with --global --id to a mandate
# the ledger holds (bind_mandate); the binding opens the note.
gate_row() {
  local option id rest state evidence condition
  bind_mandate
  may decision decision
  may note note
  may delivery-checks DELIVERY_CHECKS
  [[ -z "$DELIVERY_CHECKS" || "$DELIVERY_CHECKS" == off ]] ||
    refuse "invalid delivery-checks: $DELIVERY_CHECKS (off is the only value)"
  # A decision may be left out: the gate decides it (gate_decide).
  [[ -z "$decision" ]] || enum decision "$decision" continue-work reconcile-conditions wait escalate complete
  for option in required dispatches; do need "$option" "$option"; done
  enum dispatches "$dispatches" clear waiting blocked
  required_ids=()
  IFS=, read -r -a required_ids <<< "$required"
  [[ ${#required_ids[@]} -gt 0 ]] || refuse "invalid required: $required"
  for id in ${required_ids[@]+"${required_ids[@]}"}; do
    [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || refuse "invalid required condition ID: $id"
  done
  work_ready=no
  if [[ -n "$(opt_get work-ready || true)" ]]; then
    work_ready="$(opt_get work-ready)"
    enum "work ready" "$work_ready" yes no
  fi
  conditions_text=''
  seen_ids=()
  for condition in ${CONDITIONS[@]+"${CONDITIONS[@]}"}; do
    id="${condition%%:*}"
    rest="${condition#*:}"
    state="${rest%%:*}"
    evidence=''
    [[ "$rest" != *:* ]] || evidence="${rest#*:}"
    in_set "$id" ${required_ids[@]+"${required_ids[@]}"} || refuse "unknown condition ID: $id"
    in_set "$id" ${seen_ids[@]+"${seen_ids[@]}"} && refuse "duplicate condition ID: $id"
    enum "condition status" "$state" ready waiting verified blocked
    if [[ "$state" == verified || "$state" == waiting ]]; then
      [[ "$condition" == *:*:* && -n "$evidence" ]] || refuse "evidence is required for a $state condition: $id"
    fi
    if [[ "$state" == blocked ]]; then
      [[ "$condition" == *:*:* && -n "$evidence" ]] ||
        refuse "a blocked condition names its missing condition and owner: $id"
    fi
    seen_ids+=("$id")
    conditions_text="${conditions_text:+$conditions_text; }$id=$state${evidence:+ (evidence: $evidence)}"
  done
  if [[ -n "$decision" && "$decision" != reconcile-conditions ]]; then
    for id in ${required_ids[@]+"${required_ids[@]}"}; do
      in_set "$id" ${seen_ids[@]+"${seen_ids[@]}"} || refuse "missing condition: $id"
    done
  fi
  gate_decide
  binding_guard
  note="$BINDING${note:+; $note}"
  [[ "$DECIDED_BY_GATE" != yes ]] || note="$note; decided by the gate"
  gate_checks
  row="| $(cell "$stamp") | $(cell "$decision") | $(cell "$required") | $(cell "$conditions_text") | $work_ready | $(cell "$dispatches") | $(cell "$note") |"
  heading='## Finish gates'
}
