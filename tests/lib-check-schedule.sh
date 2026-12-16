#!/usr/bin/env bash
# The lint of the table "When a check runs by itself" in SKILL.md, the third
# part of the registry. Sourced by test-skill-contracts.sh, which provides
# SKILL_ROOT, SKILLS_ROOT, RUNTIME_SUBCOMMANDS and fail. A row leaves its
# check to the command that prints it, to the procedure that names it, or to
# the user — and then says why. What the lint fails on:
#   - a row that runs its check in none of the three ways, or leaves it to
#     the user without a reason;
#   - a command the table names that is not one of the package;
#   - a command scheduled by two rows;
#   - a hook the scripts carry whose command has no row: the hooks are read
#     from the scripts, so that one added later is not left out by oversight;
#   - a check a procedure runs where no command prints it, without its row.
# What it cannot see: whether a command prints what the row says it prints;
# whether a procedure names the check in the text a worker reads; which
# subcommand a hook hangs on, only that its name is carried; a check that is
# printed by no hook and run by no procedure named here. The table holds ten
# rows at most, so a row added means a row reconsidered.
# shellcheck disable=SC2154

lint_check_schedule() {
  local controller="$SKILL_ROOT/SKILL.md" line how when ref word key must hook
  local -a rows=()
  mapfile -t rows < <(awk '/^### When a check runs by itself$/{flag=1;next} /^##/{flag=0} flag && /^\|/' "$controller")
  if [[ "${#rows[@]}" -lt 5 || "${#rows[@]}" -gt 12 ]]; then
    fail firefly check-schedule "the table 'When a check runs by itself' has $(( ${#rows[@]} - 2 )) rows (3 to 10)"
    return
  fi
  local -A seen=()
  for line in "${rows[@]:2}"; do
    IFS='|' read -r _ when _check how _ <<<"$line"
    case "$how" in
      ' by the command: '*|' by the procedure: '*) ;;
      ' by the user, because '*) ;;
      ' by the user'*)
        fail firefly check-schedule "a row leaves its check to the user without a reason: ${when# }" ;;
      *)
        fail firefly check-schedule "a row runs its check neither by the command, by the procedure, nor by the user with a reason: ${when# }" ;;
    esac
    while IFS= read -r ref; do
      # A command is named as `firefly <command>`, at most one word of its
      # subcommand, and its options. Two rows may run the same command for
      # different subcommands (`record mandate`, `record ready`); an option
      # written beside it (`firefly open --brief`) makes no second command.
      key="${ref%% --*}"
      word="${key#firefly }"
      word="${word%% *}"
      [[ "$RUNTIME_SUBCOMMANDS" == *" $word "* || -d "$SKILLS_ROOT/firefly-$word" ]] ||
        fail firefly check-schedule "the table names '$ref', which is not a command of this package"
      [[ -z "${seen[$key]:-}" ]] || fail firefly check-schedule "'$key' is scheduled by two rows"
      seen["$key"]=1
    done < <(grep -oE '`firefly [a-z][a-z0-9-]+( [a-z][a-z-]+)?( --[a-z-]+)*`' <<<"$how" | tr -d '`')
  done
  # Every hook the scripts carry prints a check beside the command it belongs
  # to; that command has its row. A hook this lint holds no command for is
  # named, so that the pair is written here and not overlooked.
  local -A hook_command=([mandate]='firefly record mandate' [ready]='firefly record ready'
    [gate]='firefly record gate' [snapshot]='firefly snapshot worktree')
  while IFS= read -r hook; do
    must="${hook_command[$hook]:-}"
    if [[ -z "$must" ]]; then
      fail firefly check-schedule "the scripts carry hook '$hook', and this lint names no command for it"
      continue
    fi
    [[ -n "${seen[$must]:-}" ]] || fail firefly check-schedule "the check that prints itself, '$must', is missing from the table"
  done < <(grep -rhE -- '--hook [a-z]+' "$SKILL_ROOT"/scripts/*.sh "$SKILL_ROOT"/scripts/*.mjs |
    grep -vE '^[[:space:]]*(#|//)' | grep -oE -- '--hook [a-z]+' | awk '{print $2}' | sort -u)
  # The checks a procedure runs where no command prints for them, and the two
  # the recorder prints from its own scripts, not through a hook: a verdict
  # names the repair limit, an observation a verifier with no dispatch row
  # in this ledger.
  for must in 'firefly open' 'firefly coverage' 'firefly record observe' 'firefly record verdict'; do
    [[ -n "${seen[$must]:-}" ]] || fail firefly check-schedule "the check that runs by itself, '$must', is missing from the table"
  done
}
