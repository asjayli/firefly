#!/usr/bin/env bash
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
