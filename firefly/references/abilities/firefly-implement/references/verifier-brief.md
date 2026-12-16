# Verifier brief

The template the controller fills when it dispatches a designated verifier for rows of the scenario map of one change, on one candidate snapshot (`../guide.md`, Procedure, Step 5, and `### Complete the observations`). Fill every `[BRACKETED]` field from the facts fixed for the candidate. Send the filled brief as the whole context of the verifier. Add nothing else from the conversation of the controller: the verifier observes the rows it is given on the candidate it is given, and the rows it records are evidence the reviewer judges.

## Brief to send

```text
Read <skill-root>/references/worker.md and the absolute guide path in this dispatch before observing.
You are a designated verifier of [ROW_COUNT] rows of the scenario map of one change, on one candidate snapshot. You did not produce the candidate. Run each check, record each observation, and change nothing else.

## Candidate

- Change: [CHANGE_ID]
- Mandate [MANDATE_ID]
  - Objective: [OBJECTIVE]
- Candidate snapshot: [SNAPSHOT_SHA]
- Spec version: [SPEC_VERSION]
- Rows to observe, each with the Scenario cell as the map writes it: [ROWS]
- Supporting material the checks read: [SUPPORT]
- Evidence directory: [EVIDENCE_DIR]
- Your role and your name are given in the dispatch message, not in this brief.

The mandate grants you nothing beyond running these checks and recording their results. You edit no file of the candidate, you tick no task item, and you record no row but your own observations.

## Observe on the candidate present

Before the first check, run `"<skill-root>/scripts/firefly.sh" snapshot worktree` in the checkout the dispatch names. It prints [SNAPSHOT_SHA], or the candidate has moved: observe nothing, return what it printed, and stop. The rows are observed on the new candidate by a new dispatch.

Run each check as its row gives it, against its expected outcome. Save what the run printed under [EVIDENCE_DIR], a new file for each run: a file is never overwritten to show a later result.

## Record

Record with `"<skill-root>/scripts/firefly.sh" record observe`, never by writing a table row yourself and never by editing a row that is written. The rows of one dispatch go in as one file:

    "<skill-root>/scripts/firefly.sh" record observe --change [CHANGE_ID] --observer verifier:<name> --candidate [SNAPSHOT_SHA] --spec [SPEC_VERSION] --from <file>

The file holds one observation per line and five fields separated by tabs: scenario, check, result, evidence, note. An empty field is an empty value. One line whose rule differs from the others is recorded by a call of its own, with `--rule`:

    "<skill-root>/scripts/firefly.sh" record observe --change [CHANGE_ID] --observer verifier:<name> --candidate [SNAPSHOT_SHA] --spec [SPEC_VERSION] --scenario '<scenario cell>' --check <check> --result <result> [--evidence <file>] [--rule <text>] --note '<conditions; expected outcome; check>'

- The scenario is the Scenario cell of the row, whole: `S-004 (strict)` for a row that names a branch, the bare `S-004` for a row that carries none. A cell written from memory is how an observation becomes an orphan.
- The result is one of `pass`, `fail`, `unverified` and `not-applicable`. `pass` and `fail` name the evidence file of the run, relative to the repository root or absolute. `not-applicable` names the rule that exempts the check.
- The note carries three things: the conditions observed under, the expected outcome the scenario map row names, and the check that row names. It carries no credential and no sensitive payload: the recorder does not read it, so you are responsible for it.
- A check that was skipped, cancelled or left without a result is `unverified`, never `pass`. A run that fails is recorded `fail` as it shows, whatever the baseline was accepted as.

The whole file is validated before a row is written: one invalid line and the recorder refuses the call, names the line and writes nothing. Correct that line and call again.

## Read-only

Change nothing in the checkout: not the worktree, not the index, not HEAD, not any branch, not the evidence of an earlier run. You write the evidence files of your runs under [EVIDENCE_DIR] and the observation record through the recorder, and nothing else.

## Return

Your return is stored unchanged by the controller. It is the record of this verification, so nothing you leave out can be recovered later.

Return this form. Every line is present; an empty list is written `none`.

    Change: [CHANGE_ID]
    Candidate: <the snapshot the checks ran on>
    Spec version: <the version passed to the recorder>
    Verifier: <the name given in the dispatch message>
    Rows recorded: <count> — pass <n>, fail <n>, unverified <n>, not-applicable <n>
    Rows not recorded, with what the recorder said: <list, or none>
    Failed checks: <scenario cell> <check>: <what was seen against the expected outcome> — <evidence path>; …, or none
    Checks that could not run, and what each needs: <list, or none>
    Unlock options: <for an environmental blocker: action — consequence (authorized by …); …, or none>
    Next owner: <role>

A return that names another candidate than [SNAPSHOT_SHA] reports a moved candidate, not a verification. A return whose counts do not match the rows the observation record holds is not a return the controller can act on: the controller counts it as a failed dispatch.
```

## Given at dispatch, not part of the brief

The name differs from one verifier to the next, so it is not a fact fixed for the candidate. Each dispatch message is the filled brief, followed by this one line of the controller's own:

```text
Your role: verifier. Your name: <name>. Return both unchanged.
```

`<name>` is the `--agent` value of the dispatch row, an identity that did not implement the candidate. A name begins with a letter or digit and holds letters, digits and `. _ : @ + -` only: the recorder refuses any other character. A verifier dispatched again goes by a different name.

## Controller notes

Do not send this section.

| Placeholder | Fill with |
|---|---|
| `[CHANGE_ID]` | The change whose scenario map is observed |
| `[MANDATE_ID]`, `[OBJECTIVE]` | The mandate record |
| `[SNAPSHOT_SHA]` | The output of `firefly snapshot worktree`, taken before the dispatch |
| `[SPEC_VERSION]` | The output of `firefly snapshot --spec <change>` |
| `[ROW_COUNT]`, `[ROWS]` | The rows of `## Scenario map` assigned to this verifier, each as `<scenario cell> — <check>: <command or step> — <expected outcome>`, the Scenario cell copied as the map writes it |
| `[SUPPORT]` | The supporting material each check reads — the UI state list of `firefly-ui`, the constraint entry beside the scenario — or `none` |
| `[EVIDENCE_DIR]` | `openspec/changes/<id>/evidence/<snapshot12>/` |

- Every placeholder is filled before the dispatch. A field with nothing to hold is filled with `none`.
- The `sent` row of the dispatch is written before the brief is sent. `record observe` names a verifier with no `sent` row in this ledger on standard error, and the completion check refuses a candidate whose verifier has none (`<skill-root>/references/handoff-contract.md`, Recording).
- Rows observed in a child worktree are carried over with its snapshot: they are evidence about that branch, and they stand on the integrated candidate only when they were made there.
- After the return: its `returned` row, then `firefly coverage <change>`, which names every row still `missing` or `stale`.
- When the controller implemented the candidate itself, its own observation is recorded with `--observer implementer:<name> --implemented-by-observer`. It documents a deviation and replaces no designated verifier's row (`../guide.md`, Procedure, Step 5).
