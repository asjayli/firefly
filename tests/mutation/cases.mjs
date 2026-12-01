// Mutations of the runtime controls and of the sentences that carry the
// workflow's safety rules, for tests/mutation/run.sh. Each entry removes or
// loosens one control; the test suite must fail on every one of them. A
// mutation that survives means the control can be removed unnoticed.
//
// Usage: node cases.mjs <id> <tree> — apply mutation <id> to the copy of the
//        repository at <tree>. The original must occur exactly once, or
//        nothing is changed and the exit is 1.
//        node cases.mjs --list — the ids, one per line.

import fs from 'node:fs';
import path from 'node:path';

const [id, root] = process.argv.slice(2);

// [file, original, replacement, what it takes away]
const mutations = {
  M01: ['firefly/scripts/firefly-record.sh',
    '[[ -f "$evidence" && -s "$evidence" ]]',
    'true',
    'record: pass and fail no longer need a non-empty regular file as evidence'],
  M02: ['firefly/scripts/firefly-record.sh',
    '"$(git -C "$repo_root" cat-file -t "$candidate" 2>/dev/null)" == tree',
    'true',
    'record: the candidate is no longer checked to be a real git tree'],
  M03: ['firefly/scripts/firefly-record.sh',
    'if [[ "$verdict" == ACCEPT && "$touches" == yes ]]; then',
    'if false; then',
    'record: an ACCEPT that touches required behavior is no longer refused'],
  M04: ['firefly/scripts/continuation.mjs',
    "  if (statuses.size !== requiredIds.size) return 'reconcile-conditions';\n",
    '',
    'finish gate: a missing required condition no longer holds the mandate open'],
  M06: ['firefly/scripts/firefly-snapshot.sh',
    'keep_reachable "$tree"',
    'true',
    'snapshot: candidate snapshots are no longer kept reachable'],
  M08: ['firefly/scripts/record-markdown.sh',
    'flock -x 9 || refuse "cannot lock carrier directory: $dir"',
    'true',
    'record: carriers are appended to without a lock'],
  M10: ['firefly/scripts/manage.mjs',
    "    if (!committed) {\n      for (const step of [...staged].reverse()) {",
    "    if (false) {\n      for (const step of [...staged].reverse()) {",
    'install and repair: a failed commit no longer rolls back'],
  M14: ['firefly/SKILL.md',
    ' The independent reviewer must use a fresh context and must not have produced the candidate.',
    '',
    'entry: the reviewer no longer has to be someone who did not produce the candidate'],
  M16: ['firefly/references/handoff-contract.md',
    '- **Append only.** Never write back to an old observation. Never rewrite an old verdict.\n',
    '',
    'contract: observations and verdicts may be rewritten'],
  M17: ['firefly/references/abilities/firefly-implement/guide.md',
    '**Stop automatic repair** at three consecutive rounds with `--progress no`, or when three distinct candidate packages',
    '**Stop automatic repair** at thirty consecutive rounds with `--progress no`, or when thirty distinct candidate packages',
    'implement: the repair budget grows from three to thirty'],
  M18: ['firefly/references/abilities/firefly-review/guide.md',
    '- One valid `REVISE` blocks the package, whatever the other roles return. One reproducible counterexample is enough to block it.\n',
    '',
    'review: one REVISE no longer blocks the package'],
  M19: ['firefly/references/abilities/firefly-tdd/guide.md',
    " Run the test on the unchanged baseline, before any file of the task group's implementation is modified.",
    '',
    'tdd: the failing run no longer has to come before the implementation'],
  M20: ['firefly/references/abilities/firefly-review/references/reviewer-brief.md',
    '- One reproducible counterexample blocks. Say how to reproduce it.\n',
    '',
    'reviewer brief: a counterexample no longer blocks'],
  M22: ['firefly/references/abilities/firefly-implement/guide.md',
    " Never repair it inside a task group. `ESCALATE` for the requester's choice among stopping, widening the scope under its own authorization, and accepting the baseline as known-red",
    ' Repair it inside the current task group as an extra repair.',
    'implement: an unrelated red baseline is repaired inside a task group'],
};

if (id === '--list') {
  console.log(Object.keys(mutations).join('\n'));
  process.exit(0);
}
const entry = mutations[id];
if (!entry) {
  console.error(`unknown mutation ${id}; known: ${Object.keys(mutations).join(' ')}`);
  process.exit(2);
}
const [file, from, to, note] = entry;
const full = path.join(root, file);
if (!fs.existsSync(full)) {
  console.error(`mutation ${id}: no file ${file} in ${root}`);
  process.exit(1);
}
const text = fs.readFileSync(full, 'utf8');
const hits = text.split(from).length - 1;
if (hits !== 1) {
  console.error(`mutation ${id}: expected exactly one occurrence in ${file}, found ${hits}; update the entry to the current wording`);
  process.exit(1);
}
fs.writeFileSync(full, text.replace(from, () => to));
console.log(`${id}\t${note}`);
