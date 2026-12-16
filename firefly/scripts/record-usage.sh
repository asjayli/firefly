#!/usr/bin/env bash
# The help text of firefly record, kept apart so the recorder stays under the
# 500-line limit. Sourced by firefly-record.sh; `firefly record --help`
# prints it.

record_usage() {
  cat <<'EOF'
Usage: firefly record <subcommand> [options]

Append one row to the carrier of a handoff fact, or, for `observe --from`,
the rows of a file. The input is validated in full first; a rejected call
writes nothing.

Subcommands:
  mandate  (--change <id> | --global) --id <text> --objective <text>
           --effects <text> --terminal <text>
  observe  --change <id> --scenario <S-xxx> --check <name>
           --result <pass|fail|unverified|not-applicable> --observer <role:name>
           --candidate <tree-sha> --spec <version> --note <text>
           [--implemented-by-observer] [--evidence <path>] [--rule <text>]
           or the rows of a file: --change <id> --observer <role:name>
           --candidate <tree-sha> --spec <version> --from <file> [--rule <text>]
  ready    --change <id> --spec <ver> --tasks <ver> --reviewer <name>
           --verdict <value> [--note <text>]
  verdict  --change <id> --package <package identity> --reviewer <name> --role <role>
           --scenarios <ids> --verdict <value>
           [--reservation "<kind>:<text>:touches-required=<yes|no>"]...
  dispatch --change <id> --package <package identity> --role <role> --agent <name>
           --status <sent|started|returned|failed|obsolete> [--handle <id>] [--reason <text>]
           [--work <N>|repair-<n> --worktree <absolute-path>]
  budget   --change <id> --round <n> --scenario <S-xxx> --progress <yes|no>
           [--implementer <name>] [--release <text>] --note <text>
  gate     (--change <id> | --global --id <mandate id>) [--decision <value>]
           --required <id,id,...> --dispatches <clear|waiting|blocked>
           [--condition "<id>:<status>[:<evidence>]"]... [--work-ready <yes|no>]
           [--delivery-checks off] [--note <text>]

Values:
  verdict                   ACCEPT | REVISE | RECHECK | INSUFFICIENT_EVIDENCE
  role (verdict, dispatch)  verifier | reviewer | implementer
  observer                  <role>:<name>, the role being verifier | implementer | reviewer
  reservation kind          unverified-item | uncovered-input | non-blocking-finding
  gate decision             continue-work | reconcile-conditions | wait | escalate | complete
  gate condition status     ready | waiting | verified | blocked
  dispatch --work           the work item of an implementer's sent row, required
                            on it: a task group number, or repair-<n>
  budget --release          where the decision to continue past the repair
                            limit is on record
  budget --round            the next round of the change: one more than the
                            last round on record for it
  gate --delivery-checks    off, the only value: a completion recorded without
                            the check against the records, which the row says
  observe --note            required: the conditions observed under (environment,
                            inputs, viewport), the expected outcome the scenario
                            map row named, and the check it named. A blocked
                            gate condition names its missing condition and owner
                            where another names its evidence.
  observe --scenario        S-<number>, or S-<number> (<label>) for a row of the
                            scenario map that branches the scenario; the label
                            holds no pipe
  observe --from            a file holding one observation per line, five fields
                            separated by tabs: scenario, check, result,
                            evidence, note; an empty field is an empty value.
                            The change, observer, candidate, spec version and
                            rule are the command line's. The file is validated
                            in full first: one invalid line refuses the call,
                            names the line and writes nothing

Rows follow rows. A dispatch that started, returned or became obsolete, and a
verdict, are written only behind the `sent` row of the same package, role and
name. `failed` stands alone: a return that names an identity no `sent` row
carries is handled as a failed dispatch.

The note of a gate row opens with what the row is bound to, `change: <id>` or
`mandate: <id>`, and the note of a budget row with `change: <id>`. The recorder
writes it from the id it validated, so `firefly open` can tell open work from
closed; a `--note` that opens with either is rejected, the binding being
written once. The gate of a mandate without a change is recorded with
`--global --id <mandate id>`, which the ledger's `## Mandates` must already hold.

The finish gate decides its own row. `--decision` may be left out: the row
then carries what the gate decides for the inputs given. A decision given is
refused when it is not what the gate decides for them. The decision needs
node; where node is not on PATH it is required as given and is not compared.

Three rows are checked against the records before they are written, and
refused with exit 4 when they contradict a record or miss one a delivery owes
(a record that cannot be read is never a refusal: the row says `unchecked`):
  - dispatch, the sent row of an implementer, before any task group is started:
    the `## Preflight` section of the progress ledger is on record and states
    one of its four classifications (a section that is missing, or states
    `none (<what is missing>)`, is refused: the baseline is recorded first);
    an `unrelated-red` has a disposition for every red command of the baseline
    — accepted as known-red with its minutes, or `fixed by task group <N>` for
    a task group that maps no scenario, which is dispatched first and is the
    `--work` of that dispatch
  - budget, a repair round past the repair limit (three packages revised, none
    accepted) without `--release`
  - gate, a `complete` decision bound to a change: every task item of the task
    package is ticked; every task group with a ticked item has an implementer
    `sent` row; every row of the scenario map is observed on the current
    candidate under the current spec version, none missing, stale or failed;
    a verdict of a candidate review is on record, its latest one is ACCEPT and
    still holds on the candidate; the Preflight section refuses nothing; no
    dispatch is open while the row says clear; every verifier whose observation
    stands on the candidate has its `sent` row
A change without a task package is checked against nothing: its receipt says
`complete: unchecked — no task package`. Any other decision is written as
asked. What a completion would be refused for now is said on standard error,
three lines at most, the repair limit being a line of its own; a completion
that passed prints its receipt there. `--delivery-checks off` records a
completion unchecked, says so on the row, and `firefly open` shows the change
as closed with the delivery checks off. Where node is not on PATH, a
`complete` decision is refused with exit 2 and every other decision is
recorded, with a line saying that it was not checked.

After a verdict that reaches the repair limit, the limit is said on standard
error: a further repair round is then recorded only with `--release`. The
reading is provisional until a return that does not stand has its `failed`
dispatch row. After an observation, at most two lines on standard error: a
verifier with no `sent` verifier dispatch row of its name in this ledger is
named — observed in a sub-worktree, the row is in the ledger of the target
baseline — and an evidence directory that Git does not ignore is named:
`firefly new` opens the directory with an ignore file, so raw run output
stays out of Git.

Rejected with exit 2:
  - a value outside its list; an observer of the wrong form
  - a required option missing or empty; an option the subcommand does not take;
    an option given twice (except --reservation and --condition)
  - observe: pass or fail without --evidence naming a non-empty regular file,
    relative to the repository root or absolute; not-applicable without --rule;
    a scenario not written S-<number> or absent from the change's specs
  - observe --from: a line that does not hold five fields; --from together with
    --scenario, --check, --result, --evidence or --note; a --from that is not
    a non-empty regular file
  - dispatch: an implementer's sent row without --work, or with a --work that
    is not a task group number or repair-<n>; --work without an absolute
    --worktree or the other way round, or either on a row that is not sent
  - dispatch or verdict: no `sent` row for the same package, role and name
  - gate: --decision not what the gate decides for the inputs; --id given with
    --change (an id names a mandate and goes with --global); a condition
    outside --required; a required ID without a condition unless the decision
    is reconcile-conditions; verified or waiting without evidence; blocked
    without its missing condition and owner; --delivery-checks with a value
    other than off
  - gate --global and mandate --global: an id that is not one word (a letter or
    digit, then letters, digits and . _ : @ +); gate --global: --change and
    --global together, or an id the ledger's ## Mandates does not hold
  - ready: a --spec or --tasks version that is not what firefly snapshot
    prints (12 hex characters, `wt:` in front while uncommitted)
  - a --change without a directory openspec/changes/<id>; not inside a Git repository
  - a --round that is not a positive integer
  - budget: a --round that is not the one after the last round on record for
    the change
  - budget or gate: a --note that opens with `change:` or `mandate:`
  - a --reservation not of the form <kind>:<text>:touches-required=<yes|no>
  - budget: a --release that is whitespace alone
  - a package identity, reviewer, agent, implementer or observer name that
    cannot go into a file name (a letter or digit, then letters, digits,
    . _ : @ + -)

Rejected with exit 3:
  - verdict ACCEPT carrying a reservation with touches-required=yes

An ACCEPT records its reservation list even when the list is empty ("none").
EOF
}
