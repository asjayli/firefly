#!/usr/bin/env bash
# Option values are assigned by need()/may() of firefly-record.sh, which
# sources this file; CHANGE_DIR, repo_root and stamp are read there.
# shellcheck disable=SC2154,SC2034

# The observation rows of firefly-record.sh, kept apart so the recorder stays
# under the 500-line limit. Sourced by it: observe_command runs in its
# `observe)` branch, sets row, target and heading, or refuses.
#
# One call appends one row. With --from it appends the rows of a file that
# was validated in full first: the lines of the file share what the command
# line gives once — the change, the observer, the candidate, the spec
# version, the rule — and each line carries scenario, check, result,
# evidence and note, separated by tabs.
#   First pass: every line is validated as a call of its own would be; one
#   invalid line refuses the file, names the line, and writes nothing.
#   Second pass: each row is validated again as it is appended, so a file
#   that changed in between, or an evidence file that disappeared, is caught
#   at its line; the rows before it stay on the record, and the refusal says
#   how many.

OBSERVE_WRITTEN=0
OBSERVE_LINE=''
OBSERVE_FILE=''
OBSERVE_LINES=()
OBSERVE_FIELDS=()
EVIDENCE=''

# observe_fields <line> — the five fields of one line of the file, in
# OBSERVE_FIELDS; a line that does not hold five is refused. The fields are
# cut at the tabs one by one: an empty field is a value a row may carry, and
# `read -a` with a tab as IFS would fold it into its neighbour.
observe_fields() {
  local line="$1" field
  OBSERVE_FIELDS=()
  while [[ "$line" == *$'\t'* ]]; do
    field="${line%%$'\t'*}"
    OBSERVE_FIELDS+=("$field")
    line="${line#*$'\t'}"
  done
  OBSERVE_FIELDS+=("$line")
  [[ ${#OBSERVE_FIELDS[@]} -eq 5 ]] ||
    refuse "invalid line: ${#OBSERVE_FIELDS[@]} field(s) where 5 are expected: scenario, check, result, evidence, note, separated by tabs"
}

# observe_line <scenario> <check> <result> <evidence> <note> — validate one
# observation; the evidence, made absolute, is left in EVIDENCE. Refuses on
# the spot.
observe_line() {
  local scenario="$1" check="$2" result="$3" evidence="$4" note="$5" base_scenario
  enum result "$result" "${RESULTS[@]}"
  # A scenario is a stable ID the change's specs carry, never free text:
  # coverage is read back by matching this column against the scenario map.
  # A row of the map that branches a scenario names its branch in brackets
  # behind the ID, `S-004 (strict)`, and is paired with an observation that
  # repeats the cell; the label holds no pipe.
  [[ "$scenario" =~ ^S-[0-9]+([[:space:]]+\([^|]+\))?$ ]] ||
    refuse "invalid scenario: $scenario (expected S-<number>, or S-<number> (<label>) with no pipe in the label)"
  base_scenario="${scenario%%[[:space:]]*}"
  grep -rqE "(^|[^A-Za-z0-9-])${base_scenario}([^A-Za-z0-9-]|$)" "$CHANGE_DIR/specs" 2>/dev/null ||
    refuse "unknown scenario: $base_scenario is not in the specs of change $change"
  if [[ "$result" == pass || "$result" == fail ]]; then
    [[ -n "$evidence" ]] || refuse "evidence is required for observe when result is $result"
    [[ "$evidence" == /* ]] || evidence="$repo_root/$evidence"
    [[ -f "$evidence" && -s "$evidence" ]] ||
      refuse "invalid evidence: $evidence (must be a non-empty regular file)"
    # Evidence belongs to the change. Elsewhere it is still recorded, and
    # said so: a path that is a device or a directory supports no result.
    case "$evidence" in
      "$CHANGE_DIR"/evidence/*) ;;
      *) echo "$PROG: warning: evidence is outside $CHANGE_DIR/evidence: $evidence" >&2 ;;
    esac
  fi
  if [[ "$result" == not-applicable && -z "$rule" ]]; then
    refuse "rule is required for observe when result is not-applicable"
  fi
  EVIDENCE="$evidence"
}

# observe_row <scenario> <check> <result> <evidence> <note> — the row the
# carrier takes for an observation that observe_line accepted.
observe_row() {
  local implemented=no
  if [[ "$(opt_get implemented-by-observer || true)" == yes ]]; then
    implemented=yes
  fi
  ROW="| $(cell "$stamp") | $(cell "$1") | $(cell "$2") | $(cell "$candidate") | $(cell "spec:$spec") | $(cell "$observer") | $implemented | $(cell "$5") | $3 | $(cell "${EVIDENCE#"$repo_root"/}") | $(cell "$rule") |"
}

# observe_file_check <index> — the line at <index> of the file, validated as
# a call of its own would be refused without it. Reads OBSERVE_LINES, sets
# OBSERVE_FIELDS and EVIDENCE.
observe_file_check() {
  observe_fields "${OBSERVE_LINES[$1]}"
  [[ -n "${OBSERVE_FIELDS[4]}" ]] || refuse "note is required for observe"
  observe_line "${OBSERVE_FIELDS[@]}"
}

# observe_command — the `observe)` branch of the recorder: what the command
# line gives is validated once, then the one row, or the lines of the file.
observe_command() {
  need change change
  use_change "$change"
  need observer observer
  [[ "$observer" == *:* && -n "${observer%%:*}" && -n "${observer#*:}" ]] || refuse "invalid observer: $observer"
  file_name "observer name" "${observer#*:}"
  enum "observer role" "${observer%%:*}" verifier implementer reviewer
  may rule rule
  may from from
  if [[ -z "$from" ]]; then
    local option
    for option in scenario check result; do need "$option" "$option"; done
    may evidence evidence
    may note note
    observe_line "$scenario" "$check" "$result" "$evidence" "$note"
  else
    [[ -z "$(opt_get scenario || true)$(opt_get check || true)$(opt_get result || true)$(opt_get evidence || true)$(opt_get note || true)" ]] ||
      refuse "invalid usage: with --from the scenario, check, result, evidence and note of a row are the fields of its line"
    [[ "$from" == /* ]] || from="$repo_root/$from"
    [[ -f "$from" && -s "$from" ]] || refuse "invalid from: $from (must be a non-empty regular file)"
    OBSERVE_FILE="$from"
    local line
    OBSERVE_LINES=()
    while IFS= read -r line || [[ -n "$line" ]]; do OBSERVE_LINES+=("$line"); done < "$from"
    # First pass, in a subshell of its own: nothing is written, and a line
    # that does not hold ends the call with its number.
    local index
    for index in "${!OBSERVE_LINES[@]}"; do
      [[ -n "${OBSERVE_LINES[$index]}" ]] || continue
      OBSERVE_LINE=$((index + 1))
      ( observe_file_check "$index" ) || exit "$EXIT_INVALID"
    done
    OBSERVE_LINE=''
  fi
  need candidate candidate
  [[ "$candidate" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ &&
    "$(git -C "$repo_root" cat-file -t "$candidate" 2>/dev/null)" == tree ]] ||
    refuse "invalid candidate tree: $candidate"
  need spec spec
  [[ "$spec" =~ ^(wt:)?[0-9a-f]{12}$ ]] || refuse "invalid spec version: $spec"
  if [[ -z "$from" ]]; then
    need note note
    observe_row "$scenario" "$check" "$result" "$evidence" "$note"
    row="$ROW"
  fi
  target="$CHANGE_DIR/verification.md"
  heading='## Observations'
}
# observe_rows — the second pass: each row validated again as it is
# appended, so a refusal names its line and the rows that stay.
observe_rows() {
  local index
  for index in "${!OBSERVE_LINES[@]}"; do
    [[ -n "${OBSERVE_LINES[$index]}" ]] || continue
    OBSERVE_LINE=$((index + 1))
    stamp="$(date '+%Y-%m-%dT%H:%M:%S%z')"
    observe_file_check "$index"
    observe_row "${OBSERVE_FIELDS[@]}"
    append_row "$target" "$heading" "$header" "$ROW"
    OBSERVE_WRITTEN=$((OBSERVE_WRITTEN + 1))
  done
  OBSERVE_LINE=''
}
