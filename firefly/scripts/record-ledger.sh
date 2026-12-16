#!/usr/bin/env bash
# Option values are assigned by need()/may() of firefly-record.sh, which
# sources this file, and BINDING and BINDING_ID are read there.
# shellcheck disable=SC2154,SC2034

# Readers of the progress ledger, for the recorder's checks across rows.
# Sourced by firefly-record.sh after LEDGER is known to exist or to be absent
# ('' when the workspace has no ledger yet). The ledger is append-only Markdown;
# a reader takes a row by its leading columns, which the recorder validates to
# hold no `|`.

# trim_cell <name> — strip leading and trailing whitespace from the variable.
trim_cell() {
  local value="${!1}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf -v "$1" '%s' "$value"
}

# ledger_rows <heading> — print the data rows of the table under <heading>.
ledger_rows() {
  [[ -n "$LEDGER" && -f "$LEDGER" ]] || return 0
  awk -v heading="$1" '
    { sub(/\r$/, "") }
    $0 == heading { inside = 1; next }
    inside && /^## / { exit }
    inside && /^\|/ { if (++rows > 2) print }
  ' "$LEDGER"
}

# ledger_has_mandate <id> — true when the ledger's `## Mandates` table holds a
# row whose Mandate id is <id>.
ledger_has_mandate() {
  local id
  while IFS='|' read -r _lead _time id _rest; do
    trim_cell id
    [[ "$id" == "$1" ]] && return 0
  done < <(ledger_rows '## Mandates')
  return 1
}

# mandate_id <id> — require an id a finish gate can be bound to: one word of
# letters, digits, dot, underscore, colon, at and plus. The note of a bound
# row reads `<binding>; <text>` and the ledger is read by its `|` columns, so
# an id with a semicolon, a pipe or whitespace could be read as another
# mandate's. `record mandate --global` refuses the same ids, so a gate can be
# bound to every mandate the ledger holds.
mandate_id() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._:@+-]*$ ]] ||
    refuse "invalid id: $1 (a mandate id is one word: a letter or digit, then letters, digits and . _ : @ +)"
}

# bind_mandate — set BINDING to what a ledger row is bound to, the first words
# of its note: `change: <id>`, or `mandate: <id>` for a mandate without a
# change, whose id the ledger's `## Mandates` table must already hold. A
# reader of the ledger tells an open mandate from a closed one by it.
# BINDING_ID is that id, kept apart from the id variables of the row's options.
bind_mandate() {
  if [[ "$(opt_get global || true)" == yes ]]; then
    if opt_get change >/dev/null; then
      refuse "invalid usage: --change and --global are mutually exclusive"
    fi
    need id id
    mandate_id "$id"
    set_ledger_if_any
    ledger_has_mandate "$id" || refuse "unknown mandate: $id is not in ## Mandates"
    BINDING_ID="$id"
    printf -v BINDING 'mandate: %s' "$id"
  else
    need change change
    # --id names a mandate, and a row bound to a change is bound by the
    # change: an id given here would be dropped without a word.
    if opt_get id >/dev/null; then
      refuse "invalid usage: --id names a mandate and goes with --global; a row bound to a change takes --change alone"
    fi
    use_change "$change"
    BINDING_ID="$change"
    printf -v BINDING 'change: %s' "$change"
  fi
}

# ledger_has_dispatch <package> <role> <agent> <status> — true when the ledger
# holds a dispatch row with these four columns; an empty <package> stands for
# every package.
ledger_has_dispatch() {
  local package role agent status
  while IFS='|' read -r _lead _time package role agent status _reason; do
    trim_cell package
    trim_cell role
    trim_cell agent
    trim_cell status
    if [[ ( -z "$1" || "$package" == "$1" ) && "$role" == "$2" && "$agent" == "$3" && "$status" == "$4" ]]; then
      return 0
    fi
  done < <(ledger_rows '## Review dispatches')
  return 1
}

# checked <args of gate-checks.mjs...> — what gate-checks.mjs reads, or the
# empty output when the check cannot be made for want of node, which is then
# said on standard error: a row other than a completion is recorded all the
# same. Its output is refused as invalid input when the records cannot be read.
checked() {
  CHECKED=''
  if ! command -v node >/dev/null 2>&1; then
    echo "not checked: node is not on PATH" >&2
    return 0
  fi
  CHECKED="$(node "$SELF_DIR/gate-checks.mjs" "$@" 2>&1)" ||
    refuse "the records cannot be checked: ${CHECKED//$'\n'/ }"
}

# preflight_guard <change> <work> — before an implementer `sent` row is
# appended: the Preflight section has to be on record and to state one of the
# four classifications, and an `unrelated-red` needs a disposition for every
# red command of the baseline (gate-checks.mjs preflight). A row that misses
# that is refused with exit 4: the failures of the baseline are sorted before
# any task group is dispatched, not after.
preflight_guard() {
  local kind value
  local -a reasons=()
  checked preflight "$repo_root" "$1" --work "$2"
  while IFS=$'\t' read -r kind value; do
    if [[ "$kind" == refuse ]]; then reasons+=("$value"); fi
  done <<< "$CHECKED"
  if [[ ${#reasons[@]} -gt 0 ]]; then
    for value in "${reasons[@]}"; do echo "$PROG: $value" >&2; done
    exit "$EXIT_REFUSED"
  fi
}

# limit_guard <change> — before a repair round is appended: past the repair
# limit a round is recorded only with --release (gate-checks.mjs limit), and
# the row is refused with exit 4 without it. A limit that cannot be read, from
# a table of the ledger that cannot be read, stops nothing and is said.
limit_guard() {
  local kind value
  [[ -z "$release" ]] || return 0
  checked limit "$repo_root" "$1"
  while IFS=$'\t' read -r kind value; do
    case "$kind" in
      unchecked) echo "$PROG: not checked: $value" >&2 ;;
      limit)
        echo "$PROG: $value: round $round is past the repair limit and needs --release naming where the decision to continue is on record" >&2
        exit "$EXIT_REFUSED" ;;
    esac
  done <<< "$CHECKED"
}

# binding_guard — the note of a row the recorder binds to a change or to a
# mandate is text beside the binding: the recorder writes `change: <id>` or
# `mandate: <id>` itself, at the start of the row's note. A note given on the
# command line that opens with either writes the binding twice, and a reader
# of the ledger that splits the note at `;` reads the second as its text.
# It is invalid input (exit 2).
binding_guard() {
  case "$note" in
    change:*|mandate:*)
      refuse "note already carries its binding: $note — the recorder writes it on the row itself; give the text alone" ;;
  esac
}

# round_guard <change> — before a repair round is appended: its number is the
# one after the last round on record for the change, so no two rounds share a
# number and none is skipped. A number out of order is invalid input (exit 2).
# Rows written before the recorder bound rows to a change are not counted.
round_guard() {
  local _lead _time number _scenario _progress _implementer noted last=0 on_record
  set_ledger_if_any
  while IFS='|' read -r _lead _time number _scenario _progress _implementer noted _rest; do
    trim_cell number
    trim_cell noted
    [[ "$number" =~ ^[1-9][0-9]*$ ]] || continue
    [[ "$noted" == "change: $1" || "$noted" == "change: $1;"* ]] || continue
    (( number > last )) && last="$number"
  done < <(ledger_rows '## Repair budget')
  if [[ "$last" -eq 0 ]]; then on_record="no round is on record for change $1"
  else on_record="$last is on record for change $1"; fi
  [[ "$round" == "$(( last + 1 ))" ]] || refuse "round $round is not the next round: $on_record, so $(( last + 1 )) is next"
}
