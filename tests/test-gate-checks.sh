#!/usr/bin/env bash
# gate-checks.mjs: what the records hold about a delivery, read for the three
# rows the recorder checks — a `complete` finish gate, a repair round past the
# repair limit, an implementer dispatch before the baseline is sorted. Every
# check has three outcomes, and each has its case here: it passes, it is
# refused (the row contradicts a record or misses one a delivery owes), or it
# cannot be read (unchecked: said, never a refusal). The recorder refusing a
# row, and the receipt of a completion that passed, are in
# tests/cases/gate-guards.sh.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "$ROOT_DIR/tests/lib.sh"
command -v node >/dev/null 2>&1 || { echo "FAIL: the test needs node" >&2; exit 1; }

new_tmp_dir gate-checks
repo="$FIREFLY_TMP_DIR/repo"
change=openspec/changes/d1
mkdir -p "$repo/$change/specs/x" "$repo/$change/evidence" "$repo/src" "$repo/openspec/think"
printf '#### Scenario: owner recovers (S-1)\n' > "$repo/$change/specs/x/spec.md"
printf 'evidence line\n' > "$repo/$change/evidence/e1.txt"
printf 'code\n' > "$repo/src/a.js"
printf '## Why\n\nW\n' > "$repo/$change/proposal.md"
cat > "$repo/$change/tasks.md" <<'EOF'
## 1. Submit

Delivers: the owner submits.
Scenarios: S-1 (T1)
Spec: openspec/changes/d1/specs/x/spec.md
Depends on: none

- [ ] 1.1 implement
- [ ] 1.2 show it

## 2. Capture

Delivers: the notes.
Scenarios:
Depends on: none

- [ ] 2.1 write the notes

## Scenario map

| Task | Scenario | Verifier | Check | Spec version | Observed at | Candidate | Expected |
|---|---|---|---|---|---|---|---|
| 1 | S-1 (T1) | verifier | T1 | SPEC | task, integrated | task candidate, integrated candidate | recovered |
EOF
git -C "$repo" init -q
git -C "$repo" config user.email "test@example.com"
git -C "$repo" config user.name "firefly Test"
git -C "$repo" add -A
git -C "$repo" commit -qm base
spec="$(cd "$repo" && bash "$ROOT_DIR/firefly/scripts/firefly-snapshot.sh" --spec d1)"
sed -i "s/| SPEC |/| $spec |/" "$repo/$change/tasks.md"

# The cases run in one process: the module is read against a project the
# process writes into, through the real recorder for the rows that have one.
node --input-type=module - "$repo" "$ROOT_DIR/firefly/scripts" <<'EOF'
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
const [repo, scripts] = process.argv.slice(2);
const checks = await import(pathToFileURL(path.join(scripts, 'gate-checks.mjs')).href);
const { repairLimit, repairLine, rework } = await import(pathToFileURL(path.join(scripts, 'ledger-summary.mjs')).href);
const ledger = path.join(repo, '.superpowers', 'sdd', 'progress.md');
const tasks = path.join(repo, 'openspec', 'changes', 'd1', 'tasks.md');
const originalTasks = fs.readFileSync(tasks, 'utf8');

const check = (want, got, what) => {
  const left = JSON.stringify(want);
  const right = JSON.stringify(got);
  if (left !== right) { console.error(`FAIL: ${what}\n  expected: ${left}\n  actual:   ${right}`); process.exit(1); }
};
// preflight <body> — the Preflight section of the progress record, rewritten
// as the first section of the ledger.
const preflight = body => {
  const lines = fs.existsSync(ledger) ? fs.readFileSync(ledger, 'utf8').split('\n') : [];
  const start = lines.findIndex(line => /^##\s+Preflight\b/i.test(line));
  if (start >= 0) {
    let end = start + 1;
    while (end < lines.length && !/^##\s/.test(lines[end])) end += 1;
    lines.splice(start, end - start);
  }
  lines.unshift('## Preflight', '', ...body.split('\n'), '');
  fs.mkdirSync(path.dirname(ledger), { recursive: true });
  fs.writeFileSync(ledger, lines.join('\n'));
};
const facts = () => checks.facts(repo, 'd1');
const refusals = () => checks.wouldRefuse(repo, 'd1', facts()).refusals;
const tick = item => fs.writeFileSync(tasks, fs.readFileSync(tasks, 'utf8').replace(`- [ ] ${item} `, `- [x] ${item} `));
const record = (...args) => {
  const run = spawnSync('bash', [path.join(scripts, 'firefly-record.sh'), ...args], { cwd: repo, encoding: 'utf8' });
  if (run.status !== 0) { console.error(`FAIL: record ${args.join(' ')} exited ${run.status}: ${run.stderr}`); process.exit(1); }
};
// oldRow — a dispatch row of the version before the work item was required,
// appended to the table the recorder opened.
const oldRow = () => {
  const lines = fs.readFileSync(ledger, 'utf8').split('\n');
  const start = lines.indexOf('## Review dispatches');
  let end = start + 1;
  while (end < lines.length && !/^##\s/.test(lines[end])) end += 1;
  while (!lines[end - 1].startsWith('|')) end -= 1;
  lines.splice(end, 0, '| 2026-12-01T00:00:00+0000 | d1@111111111111.1 | implementer | imp | sent | before the work item was required |');
  fs.writeFileSync(ledger, lines.join('\n'));
};

// 1. Task groups, and the Preflight section read as written.
check([['1', ['S-1'], 2, 0], ['2', [], 1, 0]], facts().groups.map(g => [g.number, g.scenarios, g.items, g.ticked]), 'task groups');
preflight('- **Baseline commit**: HEAD\n- **Classification**: clean');
check(['sorted', 'clean'], [facts().pre.state, facts().pre.classification], 'a clean classification');
preflight('- **Classification**: in-scope-red');
check('in-scope-red', facts().pre.classification, 'in-scope-red');
preflight('- **Classification**: none (the baseline command cannot run)');
check(['none', 'none'], [facts().pre.state, facts().pre.classification], 'none');
preflight('- **Classification**: red');
check(['unclassified', 'unclassified'], [facts().pre.state, facts().pre.classification], 'a word outside the four');
fs.rmSync(ledger);
check('absent', facts().pre.state, 'no section');
console.log('ok gate-checks: a task group is read with its scenarios and its items; the Preflight section is read absent, none, unclassified, clean, in-scope-red');

// 2. An unrelated red: every red command needs a disposition that holds.
preflight(`- Classification: \`unrelated-red\` (pre-existing failure; no clean baseline is claimed)
- **Commands and Exit**:
  - B1 \`npm test\`: exit 1 (log)
  - Earlier attempts: exit 1 (log)
  - B2 \`npm run lint\`: exit 0`);
check(['red', 'unrelated-red', ['B1']], [facts().pre.state, facts().pre.classification, facts().pre.red], 'a red command is the one its exit names');
preflight('- **Commands and Exit**: B1 `npm test` — exit 1');
check(['unticked: 3 task item(s) of change d1', 'no verdict on record for change d1', 'Preflight states no classification'], refusals(), 'no classification line');
preflight('- **Classification**: `unrelated-red`\n- **Commands and Exit**: every command ran');
check(['unticked: 3 task item(s) of change d1', 'no verdict on record for change d1', 'preflight: unrelated-red on record and no baseline command recorded red'], refusals(), 'a red that names no command');
preflight(`- Classification: \`unrelated-red\`
- **Commands and Exit**: B1 \`npm test\` — exit 1
- B1: accepted as known-red, minutes openspec/think/missing.md`);
check(['unticked: 3 task item(s) of change d1', 'no verdict on record for change d1', 'preflight: unrelated-red on record, no disposition for B1'], refusals(), 'a minutes entry that is not there');
fs.writeFileSync(path.join(repo, 'openspec', 'think', 'known-red.md'), 'the requester, verbatim\n');
preflight(`- Classification: \`unrelated-red\`
- **Commands and Exit**: B1 \`npm test\` — exit 1
- B1: accepted as known-red, minutes openspec/think/known-red.md`);
check(['unticked: 3 task item(s) of change d1', 'no verdict on record for change d1'], refusals(), 'a known red the requester accepted');
check('preflight unrelated-red — B1 accepted as known-red', checks.preflightText(facts().pre), 'the section as it reads');
console.log('ok gate-checks: an unrelated red is refused without a disposition for every red command; a known red is disposed of by a minutes entry that exists');

// 3. A repair written into a task group: it holds for a group that exists
//    and maps no scenario, and the dispatch is the one it names.
const repaired = note => preflight(`- **Classification**: \`unrelated-red\`\n- **Commands and Exit**: B1 \`npm test\` — exit 1\n${note}`);
const run = (...args) => spawnSync('node', [path.join(scripts, 'gate-checks.mjs'), ...args], { encoding: 'utf8' }).stdout.split('\n').filter(Boolean).map(line => line.split('\t')[1]);
repaired('- B1: fixed by task group 1');
check(['preflight: fixed by task group 1 for B1: task group 1 maps S-1'], refusals().filter(r => r.startsWith('preflight')), 'a repair inside a group that delivers a scenario');
repaired('- B1: fixed by task group 9');
check(['preflight: fixed by task group 9 for B1: 9 is not a task group of change d1'], refusals().filter(r => r.startsWith('preflight')), 'a repair for no task group');
repaired('- B1: fixed by task group 2');
check([], refusals().filter(r => r.startsWith('preflight')), 'a repair in a group that maps no scenario');
check('preflight unrelated-red — B1 fixed by task group 2', checks.preflightText(facts().pre), 'the section as it reads');
check(['preflight: unrelated-red on record, fixed by task group 2: that task group is dispatched first, and this dispatch names 1'], run('preflight', repo, 'd1', '--work', '1'), 'the dispatch the note permits');
check([], run('preflight', repo, 'd1', '--work', '2'), 'the dispatch of the repair');
check(['record the Preflight section before an implementer is dispatched'], run('preflight', path.join(repo, '..'), 'd1'), 'no section');
console.log('ok gate-checks: a repair of an existing failure holds for a task group that exists and maps no scenario, and permits the dispatch of that group');

// 4. user-worktree-red has no disposition; a baseline run again is read by
//    its last classification.
preflight('- **Classification**: user-worktree-red\n- **Commands and Exit**: B1 `npm test` — exit 1');
check(["preflight: user-worktree-red on record: run the baseline again after the user's decision and record its classification"], refusals().filter(r => r.startsWith('preflight')), 'user-worktree-red');
preflight('- **Classification**: `unrelated-red`\n- **Commands and Exit**: B1 `npm test` — exit 1\n\nSecond run, after the environment was repaired:\n- **Classification**: clean\n- **Commands and Exit**: B1 `npm test` — exit 0');
check(['sorted', 'clean'], [facts().pre.state, facts().pre.classification], 'the last classification is the one in force');
console.log('ok gate-checks: user-worktree-red has no disposition; a baseline run again is read by its last classification');

// 5. C1, C2, C4, C5: the refusals that need no candidate.
preflight('- **Classification**: clean');
check(['unticked: 3 task item(s) of change d1', 'no verdict on record for change d1'], refusals(), 'an unticked item and no verdict');
tick('1.1');
check(['unticked: 2 task item(s) of change d1', 'no implementer dispatch on record for task group(s) 1', 'no verdict on record for change d1'], refusals(), 'a ticked task group without its implementer row');
// A row written before the work item was required cannot be paired: said,
// not refused. It is a dispatch not reconciled all the same.
record('dispatch', '--change', 'd1', '--package', 'd1@111111111111.1', '--role', 'reviewer', '--agent', 'rev', '--status', 'sent');
oldRow();
check(['unticked: 2 task item(s) of change d1', 'no verdict on record for change d1'], refusals(), 'a row without a work item is no refusal');
check(['implementer rows: 1 implementer row(s) without a work item, so task group(s) 1 cannot be told'], checks.wouldRefuse(repo, 'd1', facts()).unchecked, 'a row without a work item is said');
record('dispatch', '--change', 'd1', '--package', 'd1@111111111111.1', '--role', 'reviewer', '--agent', 'rev', '--status', 'returned');
check(['unticked: 2 task item(s) of change d1', 'no verdict on record for change d1', '1 dispatch not reconciled while the row says clear'],
  checks.wouldRefuse(repo, 'd1', facts(), true).refusals, 'a dispatch not reconciled while the row says clear');
tick('1.2');
tick('2.1');
record('dispatch', '--change', 'd1', '--package', 'd1@111111111111.1', '--role', 'implementer', '--agent', 'imp', '--status', 'sent', '--work', '1', '--worktree', repo);
record('dispatch', '--change', 'd1', '--package', 'd1@111111111111.1', '--role', 'implementer', '--agent', 'controller', '--status', 'sent', '--work', '2', '--worktree', repo);
check(['no verdict on record for change d1'], refusals(), 'every ticked task group has its implementer row');
check({ ticked: 2, covered: 2, missing: [], bare: 1, controller: 1 }, facts().implementers, 'the implementer rows as read');
// C4: a joint review judged the packages, not the candidate.
record('dispatch', '--change', 'd1', '--package', 'd1@ready.111111111111.222', '--role', 'reviewer', '--agent', 'rev', '--status', 'sent');
record('verdict', '--change', 'd1', '--package', 'd1@ready.111111111111.222', '--reviewer', 'rev', '--role', 'reviewer', '--scenarios', 'S-1', '--verdict', 'ACCEPT');
check(['no verdict on record for change d1'], refusals(), 'a joint review is no candidate verdict');
// A task package without a group heading cannot be paired, and one without a
// checkbox says nothing of what is done: both said. A change without a task
// package is not checked.
fs.writeFileSync(tasks, '1.1 no checkbox and no heading\n');
check(['task items: no checkbox of tasks.md can be read', 'implementer rows: no task group heading of tasks.md can be read'], checks.wouldRefuse(repo, 'd1', facts()).unchecked, 'no checkbox and no group heading');
fs.mkdirSync(path.join(repo, 'openspec', 'changes', 'bare'));
fs.writeFileSync(path.join(repo, 'openspec', 'changes', 'bare', 'proposal.md'), '## Why\n');
check([], checks.wouldRefuse(repo, 'bare', checks.facts(repo, 'bare')).refusals, 'no task package');
console.log('ok gate-checks: C1, C2, C4 and C5 refuse what needs no candidate; what cannot be paired is unchecked; a change without a task package is not checked');

// 6. The repair limit, apart from `rework`.
const verdictRow = (time, pkg, value, role = 'reviewer', name = 'rev') => ({ Time: time, Package: pkg, Reviewer: name, Role: role, Verdict: value });
const dispatchRow = (time, pkg, role, agent, status = 'sent') => ({ Time: time, Package: pkg, Role: role, Agent: agent, Status: status, Reason: '' });
const round = (time, progress, note = 'change: d1') => ({ Time: time, Progress: progress, Note: note });
const line = (verdicts, dispatches = [], budget = []) => repairLine(repairLimit(verdicts, dispatches, budget));
const first = verdictRow('2026-12-01T00:00:01+0000', 'd1@aaaaaaaaaaaa.1', 'REVISE');
const second = verdictRow('2026-12-01T00:00:02+0000', 'd1@bbbbbbbbbbbb.1', 'REVISE');
const third = verdictRow('2026-12-01T00:00:03+0000', 'd1@cccccccccccc.1', 'REVISE');
const joint = verdictRow('2026-12-01T00:00:04+0000', 'd1@ready.111111111111.222', 'REVISE');
check('repair limit: 2 of 3 packages revised, none accepted', line([first, second]), 'two packages revised');
check('repair limit: reached 2026-12-01T00:00:03+0000, not released (3 packages revised, none accepted)', line([first, second, third]), 'three packages revised');
// One package, several roles: one. A joint review's REVISE is not among them.
check('repair limit: 2 of 3 packages revised, none accepted', line([first, verdictRow('2026-12-01T00:00:03+0000', 'd1@aaaaaaaaaaaa.1', 'REVISE', 'verifier', 'ver'), second, joint]), 'several roles on one package, and a joint review');
// A verifier's REVISE counts; the limit is reached by the third row of a
// distinct package, in the order the rows stand.
check('repair limit: reached 2026-12-01T00:00:02+0000, not released (3 packages revised, none accepted)', line([first, verdictRow('2026-12-01T00:00:03+0000', 'd1@cccccccccccc.1', 'REVISE', 'verifier', 'ver'), second]), "a verifier's REVISE");
// A REVISE that a `failed` dispatch row of the same package, role and name
// follows was refuted by evidence: it does not stand.
check('repair limit: 2 of 3 packages revised, none accepted', line([first, second, third], [dispatchRow('2026-12-01T00:00:04+0000', 'd1@cccccccccccc.1', 'reviewer', 'rev', 'failed')]), 'a refuted REVISE');
check('repair limit: reached 2026-12-01T00:00:03+0000, not released (3 packages revised, none accepted)', line([first, second, third], [dispatchRow('2026-12-01T00:00:04+0000', 'd1@cccccccccccc.1', 'verifier', 'rev', 'failed')]), 'a failed row of another role refutes nothing');
check('repair limit: reached 2026-12-01T00:00:03+0000, not released (3 packages revised, none accepted)', line([first, second, third], [dispatchRow('2026-12-01T00:00:00+0000', 'd1@cccccccccccc.1', 'reviewer', 'rev', 'failed')]), 'a failed row recorded before the verdict refutes nothing');
// An acceptance of the package ends its count.
check('repair limit: 2 of 3 packages revised, none accepted', line([first, second, third, verdictRow('2026-12-01T00:00:05+0000', 'd1@aaaaaaaaaaaa.1', 'ACCEPT')]), 'an accepted package');
// Three rounds in a row without progress, not three lately.
check('repair limit: reached 2026-12-01T00:00:04+0000, not released (3 repair rounds in a row without progress)',
  line([], [], [round('2026-12-01T00:00:01+0000', 'yes'), round('2026-12-01T00:00:02+0000', 'no'), round('2026-12-01T00:00:03+0000', 'no'), round('2026-12-01T00:00:04+0000', 'no')]), 'three in a row');
check('repair limit: 0 of 3 packages revised, none accepted',
  line([], [], [round('2026-12-01T00:00:01+0000', 'yes'), round('2026-12-01T00:00:02+0000', 'no'), round('2026-12-01T00:00:03+0000', 'yes'), round('2026-12-01T00:00:04+0000', 'no'), round('2026-12-01T00:00:05+0000', 'no')]), 'no three in a row');
// A release is a repair round recorded after the limit, with `released by`.
const release = round('2026-12-01T00:00:06+0000', 'yes', 'change: d1; released by mandate d1-delivery-2; widened');
check('repair limit: reached 2026-12-01T00:00:03+0000, released by mandate d1-delivery-2 (3 packages revised, none accepted)', line([first, second, third], [], [release]), 'released');
check({ reached: true, released: 'mandate d1-delivery-2', releasedAt: release.Time }, (({ reached, released, releasedAt }) => ({ reached, released, releasedAt }))(repairLimit([first, second, third], [], [release])), 'a release is read');
// Neither reading changes the other: `rework` counts a joint review, the
// limit does not.
check([3, true], (({ revisedPackages, signal }) => [revisedPackages, signal])(rework([first, second, joint], [])), 'rework counts a joint review');
check(2, repairLimit([first, second, joint], [], []).revised, 'the limit does not');
console.log('ok gate-checks: the repair limit counts distinct packages with a REVISE that stands and no ACCEPT, or three rounds in a row without progress; a release is recorded with the round');

// 7. The command: one fact per line, for the recorder to read.
fs.rmSync(ledger);
preflight('- **Classification**: clean');
fs.writeFileSync(tasks, originalTasks);
const command = (...args) => spawnSync('node', [path.join(scripts, 'gate-checks.mjs'), ...args], { encoding: 'utf8' });
const rows = (...args) => command(...args).stdout.split('\n').filter(Boolean).map(line => line.split('\t'));
check([['would', 'unticked: 3 task item(s) of change d1'], ['would', 'no verdict on record for change d1']], rows('gate', repo, 'd1'), 'what a completion would be refused for');
check('', command('limit', repo, 'd1').stdout, 'the limit of a change that did not reach it');
for (const [name, pkg] of [['rev-a', 'd1@aaaaaaaaaaaa.1'], ['rev-b', 'd1@bbbbbbbbbbbb.1'], ['rev-c', 'd1@cccccccccccc.1']]) {
  record('dispatch', '--change', 'd1', '--package', pkg, '--role', 'reviewer', '--agent', name, '--status', 'sent');
  const written = spawnSync('bash', [path.join(scripts, 'firefly-record.sh'), 'verdict', '--change', 'd1', '--package', pkg, '--reviewer', name, '--role', 'reviewer', '--scenarios', 'S-1', '--verdict', 'REVISE'], { cwd: repo, encoding: 'utf8' });
  if (written.status !== 0) { console.error(`FAIL: verdict on ${pkg} exited ${written.status}: ${written.stderr}`); process.exit(1); }
  // The verdict that reached the limit says so beside its row, and only that one.
  check(name === 'rev-c', written.stderr.includes('repair limit: reached'), `the standard error of the ${name} verdict`);
}
check(true, /^limit\trepair limit: reached \S+, not released \(3 packages revised, none accepted\)\n$/.test(command('limit', repo, 'd1').stdout), 'the limit as printed');
// The verdicts are on record now: what a completion would be refused for is
// the unticked items, and the limit has its own line.
check([['would', 'unticked: 3 task item(s) of change d1'], ['limit', rows('gate', repo, 'd1')[1][1]]], rows('gate', repo, 'd1'), 'a gate row of another decision carries the limit line');
check(true, rows('gate', repo, 'd1')[1][1].startsWith('repair limit: reached '), 'the limit line reads as open prints it');
check(2, command('bogus', repo, 'd1').status, 'an unknown mode');

// 8. A table that cannot be read is said, and is all: never a refusal.
const verification = path.join(repo, 'openspec', 'changes', 'd1', 'verification.md');
fs.writeFileSync(verification, '## Observations\n\n| Time | Scenario | Check | Cand | Spec | Observer | Implemented by observer | Conditions | Status | Evidence | Rule |\n|---|---|---|---|---|---|---|---|---|---|---|---|\n| t | S-1 | T1 | x | y | verifier:amy | no | c | pass | e | |\n');
check(['coverage: the observation table of verification.md cannot be read: its header lacks column(s): Candidate'],
  checks.unreadable(repo, 'd1'), 'an observation table whose header lost a column');
fs.rmSync(verification);
fs.writeFileSync(tasks, originalTasks.replace('| Candidate | Expected |', '| Cand | Expected |'));
check(['coverage: the scenario map of tasks.md cannot be read: its header lacks column(s): Candidate'],
  checks.unreadable(repo, 'd1'), 'a scenario map whose header lost a column');
fs.writeFileSync(tasks, '## Scenario map\n\nThe table is not written yet.\n');
check(['coverage: the scenario map of tasks.md cannot be read: it has no table'], checks.unreadable(repo, 'd1'), 'no scenario map table');
fs.writeFileSync(tasks, originalTasks);
check([], checks.unreadable(repo, 'd1'), 'both tables as the planner and the recorder write them');
console.log('ok gate-checks: a table that cannot be read is said, and is never a refusal');

// 9. A table of the ledger that cannot be read: what it would say of a record
//    that seems missing is unchecked, never missed. The rows the tables hold
//    still refuse what they contradict.
tick('1.1');
record('dispatch', '--change', 'd1', '--package', 'd1@555555555555.1', '--role', 'implementer', '--agent', 'imp', '--status', 'sent', '--work', '1', '--worktree', repo);
const rename = (from, to) => fs.writeFileSync(ledger, fs.readFileSync(ledger, 'utf8').replace(from, to));
const whole = fs.readFileSync(ledger, 'utf8');
check(['unticked: 2 task item(s) of change d1', '4 dispatches not reconciled while the row says clear'], checks.wouldRefuse(repo, 'd1', facts(), true).refusals, 'every table as the recorder writes it');
rename('| Time | Package | Role | Agent | Status | Reason |', '| Time | Package | Role | Agent | State | Reason |');
check(['unticked: 2 task item(s) of change d1'], checks.wouldRefuse(repo, 'd1', facts(), true).refusals, 'dispatches that cannot be read refuse nothing');
check([
  'ledger: ## Review dispatches: its header has no Status column, so its 4 row(s) are read without it',
  'implementer rows: the dispatches of the ledger cannot be read, so task group(s) 1 cannot be told',
], checks.wouldRefuse(repo, 'd1', facts(), true).unchecked, 'and say what cannot be told');
rename('| Time | Package | Reviewer | Role | Scenarios | Verdict | Reservations |', '| Time | Package | Reviewer | Role | Scenarios | Decision | Reservations |');
check(['unticked: 2 task item(s) of change d1'], checks.wouldRefuse(repo, 'd1', facts(), true).refusals, 'a verdict whose value cannot be read is still a verdict on record');
check(true, checks.wouldRefuse(repo, 'd1', facts(), true).unchecked.includes('ledger: ## Review verdicts: its header has no Verdict column, so its 3 row(s) are read without it'), 'and the table is said');
// The value of the latest verdict cannot be read: it is not read as a
// rejection either.
const unread = checks.deliveryChecks(repo, 'd1', {});
check(true, !unread.refusals.some(reason => reason.startsWith('latest verdict is')), 'a verdict value that cannot be read rejects nothing');
check(true, unread.unchecked.includes('verdict: the verdicts of the ledger cannot be read, so whether cccccccccccc.1 is accepted cannot be told'), 'and says so');
check([
  'the repair limit cannot be read: ## Review dispatches: its header has no Status column, so its 4 row(s) are read without it',
  'the repair limit cannot be read: ## Review verdicts: its header has no Verdict column, so its 3 row(s) are read without it',
], run('limit', repo, 'd1'), 'a limit that cannot be read');
// Without the Package column no verdict can be told to be the change's.
rename('| Time | Package | Reviewer | Role | Scenarios | Decision | Reservations |', '| Time | Reviewer | Role | Scenarios | Decision | Reservations |');
check(['unticked: 2 task item(s) of change d1'], checks.wouldRefuse(repo, 'd1', facts(), true).refusals, 'verdicts that cannot be told to be the change’s are no missing verdict');
check(true, checks.wouldRefuse(repo, 'd1', facts(), true).unchecked.includes('verdict: the verdicts of the ledger cannot be read, so whether one is on record cannot be told'), 'and say so');
fs.writeFileSync(ledger, whole);
check([], checks.facts(repo, 'd1').unreadableLedger, 'the ledger as it was');
console.log('ok gate-checks: a table of the ledger that cannot be read makes no record missing; what cannot be told is unchecked');
EOF

echo "gate checks test passed"

rm -rf "$FIREFLY_TMP_DIR"
