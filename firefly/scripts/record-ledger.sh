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
# holds a dispatch row with these four columns.
ledger_has_dispatch() {
  local package role agent status
  while IFS='|' read -r _lead _time package role agent status _reason; do
    trim_cell package
    trim_cell role
    trim_cell agent
    trim_cell status
    if [[ "$package" == "$1" && "$role" == "$2" && "$agent" == "$3" && "$status" == "$4" ]]; then
      return 0
    fi
  done < <(ledger_rows '## Review dispatches')
  return 1
}
