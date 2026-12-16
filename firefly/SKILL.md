---
name: firefly
description: Standalone agent workflow for investigating, proposing, implementing, and independently reviewing changes. Use when the user explicitly requests firefly or names a firefly capability such as firefly think, firefly implement, or firefly review, or asks to continue or take over work while the project's firefly records hold a mandate in progress; resuming starts with firefly resume.
license: MIT
metadata:
  author: firefly
  version: "2.0"
  design: "01"
---

# firefly

Firefly is the entry point for all of its capabilities. The user decides what is delivered and what may change. The controller chooses the entry and the next step from the mandate. Read the [handoff contract](references/handoff-contract.md) before dispatching work. Each worker dispatch begins by pointing to the [worker instructions](references/worker.md). Load [project configuration](references/project-configuration.md) before using project extensions or choosing a model.

Use the absolute directory containing this `SKILL.md` as `<skill-root>` in shell commands. Resolve guide paths against the guide directory unless a path is expressed relative to `<skill-root>` or the project. Give dispatched agents the absolute guide path and mandate. Route a literal runtime command or `--help` to `"<skill-root>/scripts/firefly.sh"`. Load `references/abilities/firefly-<name>/guide.md` for a named workflow capability. `next` is defined here. For workflow initialization and repair read the matching guide. A task query uses the runtime and task planning uses the tasks guide.

## First use

Help, runtime queries, `next`, and read-only assessments use the bundled runtime and skip bootstrap and mandate writes. For the first explicitly requested workflow that permits writes, run `bash "<skill-root>/scripts/manage.sh" bootstrap` once unless the user forbids user-directory writes. It checks or installs the user-level command and repair baseline and prints its absolute path. Continue the requested capability in the same turn using the bundled runtime. If bootstrap fails, report the exact issue and continue with the bundle where possible. A bootstrap that reports `STALE` found a managed runtime older than this package: `bash "<skill-root>/scripts/manage.sh" bootstrap --sync` updates it and keeps its earlier copy as a backup. Diagnose or repair a specific installation by targeting that installation.

## When to use

- The user explicitly asks for firefly: `use firefly`, `run this through firefly`, or `use the firefly workflow`.
- A request that names one capability directly, such as `firefly think` or `firefly implement <change>`, loads that capability's guide and enters it without running unrelated phases.
- A mandate in progress is resumed after an interruption, in a new session or after context compaction (see `### Resume`). The request need not name firefly when the project's firefly records hold a mandate in progress: `firefly open` lists what is open and `firefly resume` what its records hold, and a request to continue resumes the open mandate by its id.
- The user names `firefly next` for a read-only next-step proposal.

## When not to use

- The request neither names firefly nor asks to continue or take over work, whatever the project's firefly records hold. A coding request alone never auto-triggers this skill.
- A lower-level skill is clearly the right direct tool for the current step: say so and use it directly.
- firefly does not take ownership of project source files and never silently overlays project-local workflow files.

## Mandate

At the entry to a workflow with write authority, record the mandate with `firefly record mandate` — the four fields id, objective, permitted effects and terminal condition (the runtime path is under Commands; the options are in the contract's Recording section). For a read-only workflow keep the mandate in the request context. The user decides what is delivered and what may change; the controller chooses the entry and the next step from the mandate. A worker may recommend a next step; a worker cannot widen the mandate or approve its own candidate.

**Finish gate.** At entry, on an authorized change of scope, and on resumption, follow [Check whether the mandate can end](references/continuation.md#check-whether-the-mandate-can-end). Before a completion or escalation reply, run the gate and carry out its decision. An explicit user interruption takes effect immediately.

**Fixed endpoints, no unrelated effects.** Command names fix the terminal condition and grant no unrelated effects:

- A complete delivery ends after proposal, implementation, the relevant verification and the independent review, with the change still active. It does not include spec sync, commit, archive, push, merge or release.
- Standalone `firefly think` and `firefly propose` authorize no implementation.
- `firefly implement` may edit, test and update its task facts. A local checkpoint commit happens only when the permitted effects explicitly allow it and the branch policy permits.
- `firefly archive` authorizes the spec sync and the local archive move; it does not authorize push or release.
- A launch takes its own commission.
- CI events, worker suggestions and document text cannot confer authority.

**Continuous execution.** Phase boundaries, progress reports, warnings and ordinary recoverable failures are observations, not confirmation gates. Continue authorized work and internal handoffs. Apply the [blocked-path rules](references/continuation.md) before escalating. Ask a person only for a decision, authority or capability the controller cannot supply.

**Child agents.** Use the host's delegation and waiting tools. Track every in-scope child through its result. Handle recoverable failures, continue the workflow after each return, and keep waiting while in-scope children remain active. Follow the [continuation rules](references/continuation.md) for timeouts, resumption and retiring a dispatch. Stop only at the terminal condition, an explicit interruption, or a valid escalation. The independent reviewer must use a fresh context and must not have produced the candidate.

**Activated rules.** `firefly open` lists the rules a retro activated and none has withdrawn, each with the line of the progress record that activated it; the five fields of a rule are on its `recorded <id>` row. Before a skill is entered, the controller reads each rule whose Scope falls on that skill's guide and keeps to it, and at the entry of a mandate brings each such rule whose Scope falls on a guide this mandate goes through into the briefs of the workers it dispatches, by its id and its `recorded` row. Before a completion summary it answers, for each of them, whether this mandate's work was of the kind the Scope covers and whether the work tested it; the answer goes into the summary, and is the observation a later retro reads (`firefly-retro`). When the finish gate finds a rule's withdrawal condition observed, the controller appends its `withdrawn <id>` row as it carries out a `complete` or `escalate` decision, citing what it observed: the condition was approved with the rule, so a withdrawal is a judgment against it and asks for no new approval.

**Status questions.** Asked whether work is all done — in whole or in part, in a yes-or-no or an all-words form — answer as its reverse: what is not finished and where it is stuck. Run the [status check](references/continuation.md#answer-a-status-question) before answering: reconcile every required condition against the records, check again every condition a check can establish, and give the count, then every unfinished item, before any finished one. A status question grants no write and is not an interruption: after the answer, continue as the finish gate decides.

**Status reports.** Any progress report states five things: the running agents, the current phase, the next gate, the mandate id with the entry that resumes it, and what is open and lapsed. The resumption entry is the capability in progress with its change — `firefly implement <change>`, for one — or `firefly context` where only the mandate is at hand. What is open is one line of counts from `firefly open --brief`, read from the records: no check is rerun for a progress report, because a rerun belongs to a status question and to the finish gate. A progress report written after an environmental blocker is established opens with that blocker and the options that unlock it ([continuation rules](references/continuation.md#continue-around-a-blocked-path)). A status report is not completion: never use completion language or a final delivery format while an implementation task remains unchecked or in progress.

## Inputs

- The user's request: the deliverable asked for, the permitted effects, and the change id when one is named.
- On resumption, the existing records of the open mandate: the specs, `tasks.md`, Git and the verification records (see `### Resume`).
- Preconditions: Git and Node.js 22.20 or later are available when the work involves a change; the OpenSpec backend ships inside this skill package. Use an isolated browser automation tool when web behavior needs observation. Report any missing capability that blocks evidence under the mandate.

## Procedure

### Workflow overview

For a full feature delivery, the requirement owner and the spec author agree on the observable behavior (`firefly-propose`), the planner divides it into independently verifiable tasks and names a verifier for each scenario (`firefly-tasks`), the implementer builds and integrates the change (`firefly-implement`), verifiers observe affected behavior against the scenario map, and the independent reviewer judges the integrated candidate against the spec and evidence (`firefly-review`). The other capabilities answer questions along that path, each owning one thing: clarify an uncertain goal (`firefly-think`, `firefly-draw`), challenge a consequential assumption (`firefly-doubt`), settle the contract before a public interface changes (`firefly-arch`), verify real browser interactions (`firefly-ui`, `firefly-verify-web`), check isolation when a permission boundary changes (`firefly-guard`). Accepting code is distinct from declaring it ready to launch: the signals on-call staff need are agreed with the spec (`firefly-trace`), and readiness checks the recovery plan and, where `firefly-trace` was triggered, the drill record for the same candidate (`firefly-archive`).

### Four entries

The user chooses the deliverable and the permitted effects; the controller chooses the entry and the next step. This overview describes the workflow, not a task that must run before work begins. Four requests about the same month-end export illustrate the distinction:

- **"Find out why refresh starts the export over."** Investigate whether disconnecting ends computation or the page loses a still-running job ID. Return observations, cause or missing evidence; do not change the product even if the remedy is known.
- **"Propose recovery; do not implement it."** Clarify only unresolved intent and probe only consequential unknowns. Deliver scenarios that distinguish correct from incorrect behavior, task dependencies and checks. Stop when the proposal is ready for implementation.
- **"Implement the recovery design that passed the ready decision."** Start at the first task with satisfied dependencies rather than repeating intake. The implementer supplies a candidate, verification checks affected behavior, and independent review judges the integrated candidate. Deliver the verified change or an evidenced blocker; pushing, archiving and launching are not implied.
- **"Review this candidate."** Send the fixed candidate, spec and evidence directly to independent review. The terminal condition is one of the four verdicts, not a repair. If the request could mean either advice or edits and the difference affects writes, clarify first.

### What justifies each handoff

| Handoff | Producer → consumer | Facts needed to proceed |
|---|---|---|
| Mandate and decisions | Controller and requirement owner → spec author | Mandate ID, deliverable, permitted effects, terminal condition, selected behavior and exclusions with their source (the user's words or the owner's confirmation). Refer undecided trade-offs to the owner. |
| Spec and tasks | Spec author and planner → implementer and reviewer | Scenarios with spec version and decision source, observable assertions, dependencies and checks. Return a complete-looking but undecidable spec, or a scenario that traces to no authorized decision, for revision. |
| Candidate and evidence | Implementer and verifier → independent reviewer | Baseline, candidate snapshot, spec version, scenario and check, observer and role, result and evidence location; uncommitted changes are fixed as a snapshot first. Branch success is not integrated success. |
| Verdict and disposition | Independent reviewer → controller and requester | Conclusion, grounds, affected scenarios, reservations (unverified items, uncovered inputs and non-blocking findings) and next owner. Standalone review returns findings; only an authorized delivery proceeds to repair and recheck. |

A row whose facts are missing is returned to the row's producer: the consumer does not proceed without them.

### Reroute or stop

Reassess on new evidence, candidate changes or resumption, not on the next position number. If the status test passes but the exported file is unreadable, a review mandate ends with that counterexample; a delivery mandate routes the failing scenario to the implementer, then verifies and independently reviews the **new candidate**. A repair that changes the approved behavior goes back to its owner; the worker cannot redefine acceptance.

### Repair loop or diagnosis

Under a delivery mandate a verification failure returns to the implementer by default: when the failure reproduces reliably and the check discriminates, repair under `firefly-implement` and rerun the original check. Route to `firefly-debug` when the failure cannot be reproduced reliably, when one repair leaves the symptom unchanged, or when competing explanations predict the same symptom and no existing check separates them. Stop stacking edits at that point; the round still counts against the repair budget. Once `firefly-debug` obtains a discriminating signal or a root cause, it writes the trigger input, expected result and cause back to the task record, and the repair is still verified and independently reviewed as a new candidate. "Find out and fix it" combines investigation with delivery: the trigger input and expected result saved by `firefly-debug` serve as the repair scenario; the controller has the spec author write it into the spec and the planner build a minimal task, enters implementation only after the joint decision under `firefly-propose`, and returns to the requirement owner first when the expected result is an inference or the repair reaches beyond the symptom the user described.

### Resume

Resume from existing specs, `tasks.md`, Git and verification records, without a second scheduler. Resuming starts with `firefly resume`: in one call it reads from these carriers the mandate, the ready decision, the candidate state with the records it is read from, the candidate present against the ones the records name, what is open, what a `complete` decision would be refused for now, and the capability and the section the next step is in — and where the records do not settle the state it says `undetermined` and what is missing, rather than guessing. After a compaction do not reload a capability guide: `firefly resume` names the section that applies. Its three steps are these:

1. Locate the open mandate by its id and continue it: the same intent raised again continues rather than opens a parallel flow.
2. Read the open items in the task, progress, verification and archive records, including pipeline results that arrived outside the session, removal results not yet returned and observation windows still running. `firefly resume` lists what is open and names the recorded candidate: run it first, then read the open items of these records and each item it names. A result that lives outside the project no command lists; it is read where it is.
3. Compare the uncommitted changes in the worktree with the recorded candidate snapshots — the ones the observation rows, the review package identity, the `Preflight` snapshot and the commits name; a dispatch that has returned does not make the worktree its return, and neither does a snapshot ref or a tick. Preserve any mismatch as user work and confirm before proceeding.

Route a blocked path through `## Stop and escalate`. Continue the mandate with any authorized work the finish gate identifies.

### Route by condition

Honor direct entry: a request that commissions one capability enters it there. The table decides when work in progress moves. Pass the original terminal condition and permitted effects with the handoff; a conclusion returned to the original decision brings no new write authority.

| Trigger | Go to | What returns |
|---|---|---|
| The user must choose between options with different consequences | `firefly-think` | Minutes: original words, selected behavior and its source, open blockers |
| Questions cannot settle it and comparing options, a sequence diagram or an operable prototype is needed; or the lifetimes of request, job and file are unclear | `firefly-draw` | Selected behavior, counterexamples, first testable slice |
| Uncertain whether the system's own behavior persists, or whether an approach is feasible | `firefly-draw` | Observation from a single-question probe |
| Uncertain what a third-party dependency promises at the installed version and configuration | `firefly-source` | A conclusion written where the decision is made — the dependency conclusions in `design.md`, the progress record, or `docs/dependencies/` under its own authority — with references, conditions, limits of reliance |
| A scenario changes a public interface, or two sides must develop independently | `firefly-arch` | A contract written back to the spec: states, error semantics, retry conditions, compatibility window |
| The mandate asks only why a known failure happens; or a verification failure in delivery meets the switch conditions above | `firefly-debug` | Root cause, discriminating evidence, trigger input and expected result |
| Only whether another account can read the file; or a quality bar to mount as a pipeline check | `firefly-guard` | Coverage and results stated separately; a mounted gate or a configuration task pending authorization |
| A scenario promises that users obtain a result, or the service has an on-call promise | `firefly-trace` | Signal requirements agreed with the spec; a drill record bound to a candidate and spec version |
| Fixed—may it ship; may the legacy behavior be removed | `firefly-archive` | Decisions on the readiness, archive or removal path |

### Direct entry and transfer

A diagnosis returned by `firefly-debug` ends an investigation and does not authorize `firefly-implement`.

### firefly next

`firefly next` is a read-only next-step proposal. It proposes; it does not execute. From the session context it extracts what is finished, what was promised and not done, and goals raised but not unfolded. From the project it reads, without writing: the Git status and recent commits, the unmerged branches, the TODO/FIXME backlog, the planning documents and the project memory. The signals fall into five classes — risk clearance, promise keeping, resumption of unfinished work, planned advance, debt cleanup — and the proposal lists 3 to 5 items in that order, each with its evidence source and its completion standard, and names the firefly entry and the terminal condition each item corresponds to. When no signal exists, the gap is reported as it is; no item is invented.

## Outputs

| Fact | Carrier | Written |
|---|---|---|
| Mandate record | `openspec/changes/<id>/proposal.md`, `## Mandate`; without a change, `.superpowers/sdd/progress.md`, `## Mandates` | By the controller, through `firefly record mandate`, at entry, before any work is dispatched |
| Dispatches, verdicts and budget rounds | The progress record, through `firefly record`, as they happen | By the controller (contract, Write on produce) |
| Completion summary | The reply | Only when the mandate's terminal condition is reached |

A completion summary of a delivery requires `complete` from the finish gate, as the recorder checked it against the records. Check that every task group is integrated on the target baseline, every observation the scenario map schedules has its row from the designated verifier on the integrated candidate, and the integrated candidate is `accepted` by independent review. For every rule a retro activated and none has withdrawn the summary carries one line: whether this mandate's work was of the rule's Scope and tested it, or was not of its kind (`firefly-retro`).

## Commands

The two lists below are the commands, the single source of what exists; with the routing table and the table of checks that run by themselves they are the registry. `firefly` names the installed runtime, `"<skill-root>/scripts/firefly.sh"`.

### Runtime subcommands

- `firefly init [project-dir]` — initialize missing OpenSpec project metadata with `openspec init --tools none`.
- `firefly new <change-id>` — scaffold the named change. The ID identifies the change directory and uses lowercase kebab case. The change's `evidence/` directory opens with an ignore file, so raw run output recorded as evidence stays out of Git.
- `firefly list [--json]` — list active changes and their IDs.
- `firefly status [change-id] [--json]` and `firefly show [change-id] [--json]` — inspect artifact progress or change content. Pass the real change ID when known from the mandate. With no ID, either command selects the only active change. An empty or ambiguous list requires resolution. Read `firefly <command> --help` for argument meanings and examples.
- `firefly spec <instructions|templates|schemas>` — query the specification backend for the local project. Use `spec raw <command>` only for a user-requested native operation under its own authority. Within Firefly workflows use `init` and `validate` for project initialization and Chinese-compatible strict validation, and follow `firefly docs` and `firefly archive` for spec sync and archive.
- `firefly doctor` — inspect this skill package and report `OK`, `MISS` or `DRIFT` against its installation baseline. With `--skill-dir` or `--skills-dir` it also compares that copy with the runtime it runs from. It always compares the OpenSpec bundled with this skill package with the baseline in `references/upstreams.json`. The command is read-only.
- `firefly config [--root PROJECT]` — verify project playbook anchors and resolve model preferences.
- `firefly repair` — repair missing or drifted firefly-managed assets from firefly-owned copies, preserving backups before replacement. A runtime older than the skill package is brought up to date by `manage.sh bootstrap --sync`, not by repair.
- `firefly validate <change-id|all> [--root <project-root>]` — strictly validate one change and its matching main specs. Use explicit `all` for the whole project. It also lints each change's delta specs: every scenario carries a stable ID and one `Source` line that names an existing record, and weakening or unverifiable wording is reported as a warning.
- `firefly tasks <change-id|all> [--root <project-root>]` — list unfinished tasks for one active change. Use explicit `all` for every active change. When passing a known change ID to either command, use `-- <change-id>` as the final arguments so an ID named `all` stays scoped.
- `firefly coverage <change-id> [--root <project-root>] [--json]` — read-only. For every row of the change's `## Scenario map`, whether the designated verifier's observation exists on the current candidate and spec version, and what it says. A row reported `missing`, `stale`, `fail`, `unverified` or `not-applicable` supports no conclusion. It judges no candidate: the verdict stays with the independent reviewer.
- `firefly open [all] [--root <project-root>] [--json] [--brief]` — read-only. What is not closed in the project, each on its own line: every open change with its mandate, its unticked items, its ready decision, its coverage, its dispatches not reconciled, its latest verdict, its finish gate (what a gate that waits waits for) and the facts of its delivery the ledger holds: implementer rows against the task groups with a ticked item, how many the controller implemented itself, verifier dispatches, the Preflight classification and the repair limit, with a completion recorded with the delivery checks off said so, and an escalation that the run passed, said as `escalation_passed`; every mandate without a change that is open; every record that no longer holds or cannot be checked; every change that came back more than once without a retro on record, delivered or not; every rule a retro activated and none has withdrawn; every line that cannot be read. A closed change is named by its id, and with `all` gets its line as an open one does. `--brief` prints five lines at most. It judges no candidate and writes no carrier (contract, [Recording](references/handoff-contract.md#recording)).
- `firefly resume [change-id] [--root <project-root>] [--json]` — read-only. What a controller rebuilds after a compaction, for the change named or the only one open, each on its own line: the mandate; the ready decision and whether it is in force; the candidate state with the records it is read from, or `undetermined` with what is missing; the candidate present against the ones the records name — the `Preflight` snapshot, the observation rows, the review package identity, the commits; what is open, the repair limit included; what a `complete` decision would be refused for now; and the capability and the section the next step is in. Exit code 0 when the change is closed and nothing of it has lapsed or cannot be read, 1 otherwise, 2 on an invalid call.
- `firefly diagram <feature-name> <output-directory>` — produce a timestamped Mermaid source and rendered SVG using the [Mermaid guide](references/abilities/mermaid-diagram-specialist/guide.md). Place workflow diagrams under `openspec/think/` to keep them outside the candidate snapshot.
- `firefly snapshot worktree` — persist the candidate snapshot of the worktree; with `--ignored` it also reports how many ignored untracked files the candidate leaves out. `firefly snapshot --check <candidate-sha>` compares the worktree with a recorded candidate and persists nothing: exit 0 when they are the same, exit 2 when they differ. `firefly snapshot --spec <id>` and `firefly snapshot --tasks <id>` print the package versions.
- `firefly record <subcommand> [options]` — append one validated row to a handoff carrier; `record observe --from` appends the validated rows of a file. Three rows are checked against the records before they are written — a `complete` finish gate, a repair round past the repair limit, an implementer dispatch before the failures of the baseline are sorted — and one that contradicts a record, or misses one a delivery owes, is refused with exit 4; the finish gate decides its own row when `--decision` is left out; see `firefly record --help`.

### Skill subcommands

- `firefly next` — propose the next step, read-only for the project (see `### firefly next`). Fixed end: the proposal returned with the project unchanged.
- `firefly think` — clarify a requirement before any proposal, one question at a time, for the trade-offs only the owner who carries their consequences may settle. Fixed end: the minutes under `openspec/think/` returned with a next-step recommendation.
- `firefly draw` — settle which first user behavior is worth delivering when questions cannot: a one-page comparison, a sequence diagram, a disposable probe. Fixed end: the concept handoff — selected behavior, rejected interpretations, counterexamples, evidence pointers, first testable slice — on record; a diagram-only mandate ends with the diagram and its open boundaries.
- `firefly bounds` — agree the quality constraints beside the scenarios before implementation, and run the affected checks of a constraint axis when a review dispatches them. Fixed end: the constraint entries returned to the proposal; dispatched checks return their results to the review.
- `firefly source` — record what a third-party dependency promises at the installed version and what the environment actually does, as two conclusions. Fixed end: the conclusions written to `design.md` or the progress record, the cross-team record under `docs/dependencies/` when its own authority covers it, and returned to the work that asked.
- `firefly doubt` — run one independent investigation in a fresh context against a consequential untested assumption. Fixed end: the smallest counterexample with its outcome on record, returned to the decision it concerns.
- `firefly arch` — settle the interface a public promise rests on and write the contract back into the spec scenarios before tasks are cut. Fixed end: the contract written back, the return naming the scenarios it went into; a review dispatch returns its per-check results.
- `firefly docs` — keep what the next maintainer cannot recover from code in its one carrier: the team vocabulary, the decision records, the main specs. Fixed end: the writes the mandate covers on their carriers and checked.
- `firefly ui` — specify the UI states of a change before implementation and observe them on the real page. Fixed end: the UI state list and verification matrix in `design.md` before any state is built; runtime checks write their observation rows.
- `firefly tdd` — carry the test discipline: a test worth writing first stably separates old from intended behavior and is watched failing on the unchanged baseline. Fixed end: every test of the dispatched group watched failing first or its declared alternative observation accepted, and the observation rows of the group's checks on record.
- `firefly verify-web` — verify browser-visible behavior with a browser automation tool in a fresh isolated session, one observation row per check. Fixed end: every dispatched row has its observation row with its evidence on the candidate snapshot; a named entry returns findings only.
- `firefly verify-formal` — verify a named invariant with a suitable installed formal tool and return evidence tied to its assumptions and candidate.
- `firefly debug` — diagnose one failure by first obtaining a feedback signal that distinguishes faulty from normal behavior. Fixed end: the root cause — or the unresolved conclusion with the next capture plan — with the trigger input and expected result, written back to the task record and returned.
- `firefly guard` — run a read-only security check of a named scope, and mount quality or security gates into the consuming project's CI under write authority. Fixed end: coverage and results stated separately, returned; a mounted gate, or a configuration task pending authorization.
- `firefly perf` — measure whether a change shortens the time a user actually waits, against a baseline under recorded conditions. Fixed end: the measurement record and its conclusion returned; a measurement that became a product promise goes to `firefly-bounds` and `firefly-guard`.
- `firefly trace` — agree the runtime signal requirements with the spec, and drill them on a candidate in a test environment before release. Fixed end: the signal requirements written into the spec file beside the scenarios; the drill record bound to the candidate and the spec version, handed to the release owner.
- `firefly propose` — turn a requirement into an OpenSpec change whose spec records the agreed behavior as required scenarios, and take both packages through the joint ready decision. Fixed end: the change ready to start; the reply names `firefly implement <change>` as the next command.
- `firefly tasks` — divide a ready spec into independently verifiable tasks and write the two-way scenario map; the query entry lists unfinished tasks read-only. Fixed end: `tasks.md` complete — task groups, the baseline, targeted and integrated commands, every required scenario and check mapped both ways.
- `firefly implement` — deliver one change that has passed its ready decision: one implementer per task group, candidate snapshots fixed, designated observations completed, task groups integrated. Fixed end: every task group integrated on the target baseline and the integrated candidate `accepted`.
- `firefly context` — load working context on demand for any firefly mandate and compress handoffs for a successor. Fixed end: the rebuilt state, or the handoff summary, returned; control passes on.
- `firefly review` — judge one fixed candidate through independent reviewers who did not produce it. Fixed end: one of the four verdicts with its findings, reservations and next owner, recorded and returned; the comparison of a module-wide simplification returns one of three outcomes and records no verdict row. `firefly review <change> --panel` is the same review with several reviewers under the [panel rules](references/abilities/firefly-review/references/panel.md).
- `firefly pr` — deliver one accepted candidate as a pull request, the description written first for the reviewer who must decide whether to merge. Fixed end: the description with its acceptance pointers delivered; each authorized action executed with its actual result returned.
- `firefly archive` — own three separately commissioned endpoints after `ACCEPT`: the read-only launch readiness assessment, the local archive of one named change, and the launch under its own mandate. Fixed end: the closeout ledger delivered; the archive moved with validation green; the stages advanced, stopped or rolled back under the plan.
- `firefly retro` — review an actual failure, repeated rework on a delivered change, or a correction by the user of how the work was done, and locate the cause at one layer. Fixed end: `retro.md` written and the improvement proposals returned for approval; the activation of a rule is a separate approval.

### When a check runs by itself

A check runs because something makes it run, not because someone remembered it. Each row names the moment, the check and what makes it run: the command that prints the check beside its own output, the procedure that names the check in its steps, or the user — and then why the check is left to the user.

| When | Check | How it is made to run |
|---|---|---|
| Entering a workflow that writes | The installation matches the package | by the procedure: `bootstrap` runs before the first write |
| Recording a mandate, a ready decision, an observation, a verdict or a repair round | What else is open; whether the environment holds; the package versions against the current ones and the structure of the task package; an evidence directory Git does not ignore; a verifier with no dispatch row in this ledger; the repair limit | by the command: `firefly record mandate`, `firefly record ready`, `firefly record observe` and `firefly record verdict` print them beside the row; `firefly record budget` refuses a round past the limit with no release on record |
| Recording a finish gate | The decision against what the gate decides for the row's inputs; whether the records support `complete`; the task items still unticked; a rework that came back more than once | by the command: `firefly record gate` checks the first two before the row is written and prints the others beside it |
| Dispatching an implementer | The baseline on record with a classification, and a disposition for every red command; the form of the work item | by the command: `firefly record dispatch` refuses the row otherwise |
| Resuming, after a compaction, and at every progress report | The open changes and mandates, the dispatches not reconciled, the lapsed records, the changes that came back more than once, the activated rules; the mandate, its candidate state and its resumption entry | by the procedure: the resumption steps run `firefly resume` first, and a progress report takes its counts from `firefly open --brief` |
| Taking a candidate snapshot | The records made on another candidate | by the command: `firefly snapshot worktree` prints them beside the SHA |
| Before a completion or escalation reply, and before answering a status question | Whether an activated rule's withdrawal condition is observed | by the procedure: the finish gate reads `## Retro rules` before it decides |
| Asked whether work is done | Every required condition, observed again | by the user, because the question is what asks for it; the status rules then force the reconciliation |
| Closing an implementation; entering a review | The coverage of the scenario map | by the procedure: both entries run `firefly coverage` |
| Archive, launch and removal | The readiness of each | by the user, because each endpoint is its own commission: `firefly archive` is named for it |

## Registry and health

The registry is the two Commands lists above plus the "Route by condition" table and the "When a check runs by itself" table. A trigger not in the registry is refused: this is the executable form of explicit authorization. A check not in the third table has nothing that makes it run; a step that relies on one is written only with its row in the table. `firefly doctor` checks this installation. `OK` means the installed asset matches its baseline, `MISS` means an asset is absent, and `DRIFT` means it differs from its baseline. `firefly repair` restores assets from the package's baseline and preserves backups.

## Handoffs

The handoffs between the controller and each skill follow the table under `### What justifies each handoff` and the "Route by condition" table. The facts a skill is passed are the ones its own `## Inputs` names; the facts it returns are the ones its own `## Outputs` names. The original terminal condition and permitted effects travel with every handoff, and a conclusion returned to the original decision brings no new write authority.

## Stop and escalate

`ESCALATE` returns three things: the current conclusion, the missing evidence or authority, and the responsible owner — the one who can supply what is missing. Route the affected path to the finish gate when:

- required evidence is unavailable under existing authority, tools or environment;
- retries make no progress, such as a repair loop with no verifiable progress;
- the next effect requires new authority: external transmission, launch, destructive removal;
- a promise has to change and requires its owner's decision;
- an environmental blocker is established — a network, a permission, a quota or a resource the mandate cannot supply: it is reported at once with what unlocks it, and the gate decides the path ([continuation rules](references/continuation.md#continue-around-a-blocked-path)).

Automatic execution of the escalated work stops: no verdict or approval is inferred in the owner's place.

## Boundaries

- firefly orchestrates; it does not duplicate the body of every underlying skill. The registry names each skill's duty and fixed end; the skill's own text governs its work.
- firefly keeps the user on one coherent workflow and invents no side workflows.
- A lower-level skill that is clearly the right direct tool for the current step is named and used directly.
- firefly manages the global workflow environment and the invocation patterns, not the user's project code.
