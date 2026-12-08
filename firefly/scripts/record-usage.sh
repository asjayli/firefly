#!/usr/bin/env bash
# The help text of firefly record, kept apart so the recorder stays under the
# 500-line limit. Sourced by firefly-record.sh; `firefly record --help`
# prints it.

record_usage() {
  cat <<'EOF'
Usage: firefly record <subcommand> [options]

Append one row to the carrier of a handoff fact. The input is validated in
full first; a rejected call writes nothing.

Subcommands:
  mandate  (--change <id> | --global) --id <text> --objective <text>
           --effects <text> --terminal <text>
  observe  --change <id> --scenario <S-xxx> --check <name>
           --result <pass|fail|unverified|not-applicable> --observer <role:name>
           --candidate <tree-sha> --spec <version> --note <text>
           [--implemented-by-observer] [--evidence <path>] [--rule <text>]
  ready    --change <id> --spec <ver> --tasks <ver> --reviewer <name>
           --verdict <value> [--note <text>]
  verdict  --change <id> --package <package identity> --reviewer <name> --role <role>
           --scenarios <ids> --verdict <value>
           [--reservation "<kind>:<text>:touches-required=<yes|no>"]...
  dispatch --change <id> --package <package identity> --role <role> --agent <name>
           --status <sent|started|returned|failed|obsolete> [--handle <id>] [--reason <text>]
           [--work <task-or-check-id> --worktree <absolute-path>]
  budget   --change <id> --round <n> --scenario <S-xxx> --progress <yes|no>
           [--implementer <name>] --note <text>
  gate     (--change <id> | --global --id <mandate id>) --decision <value>
           --required <id,id,...> --dispatches <clear|waiting|blocked>
           [--condition "<id>:<status>[:<evidence>]"]... [--work-ready <yes|no>]
           [--note <text>]

Values:
  verdict                   ACCEPT | REVISE | RECHECK | INSUFFICIENT_EVIDENCE
  role (verdict, dispatch)  verifier | reviewer | implementer
  observer                  <role>:<name>, the role being verifier | implementer | reviewer
  reservation kind          unverified-item | uncovered-input | non-blocking-finding
  gate decision             continue-work | reconcile-conditions | wait | escalate | complete
  gate condition status     ready | waiting | verified | blocked
  observe --note            required: the conditions observed under (environment,
                            inputs, viewport), the expected outcome the scenario
                            map row named, and the check it named. A blocked
                            gate condition names its missing condition and owner
                            where another names its evidence.

Rows follow rows. A dispatch that started, returned or became obsolete, and a
verdict, are written only behind the `sent` row of the same package, role and
name. `failed` stands alone: a return that names an identity no `sent` row
carries is handled as a failed dispatch.

The note of a gate row opens with what the row is bound to, `change: <id>` or
`mandate: <id>`, and the note of a budget row with `change: <id>`. The recorder
writes it from the id it validated, so `firefly open` can tell open work from
closed. The gate of a mandate without a change is recorded with
`--global --id <mandate id>`, which the ledger's `## Mandates` must already hold.

Rejected with exit 2:
  - a value outside its list; an observer of the wrong form
  - a required option missing or empty; an option the subcommand does not take;
    an option given twice (except --reservation and --condition)
  - observe: pass or fail without --evidence naming a non-empty regular file,
    relative to the repository root or absolute; not-applicable without --rule;
    a scenario not written S-<number> or absent from the change's specs
  - dispatch or verdict: no `sent` row for the same package, role and name
  - gate: --id given with --change (an id names a mandate and goes with
    --global); a condition outside --required; a required ID without a condition
    unless the decision is reconcile-conditions; verified or waiting without
    evidence; blocked without its missing condition and owner
  - gate --global and mandate --global: an id that is not one word (a letter or
    digit, then letters, digits and . _ : @ +); gate --global: --change and
    --global together, or an id the ledger's ## Mandates does not hold
  - ready: a --spec or --tasks version that is not what firefly snapshot
    prints (12 hex characters, `wt:` in front while uncommitted)
  - a --change without a directory openspec/changes/<id>; not inside a Git repository
  - a --round that is not a positive integer
  - a --reservation not of the form <kind>:<text>:touches-required=<yes|no>
  - a package identity, reviewer, agent, implementer or observer name that
    cannot go into a file name (a letter or digit, then letters, digits,
    . _ : @ + -)

Rejected with exit 3:
  - verdict ACCEPT carrying a reservation with touches-required=yes

An ACCEPT records its reservation list even when the list is empty ("none").
EOF
}
