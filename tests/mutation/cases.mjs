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
  M23: ['firefly/scripts/record-ledger.sh',
    "    printf -v BINDING 'change: %s' \"$change\"",
    "    printf -v BINDING '%s' \"$change\"",
    'record: a finish gate and a repair round no longer name their change'],
  M24: ['firefly/scripts/record-ledger.sh',
    "    printf -v BINDING 'mandate: %s' \"$id\"",
    "    printf -v BINDING '%s' \"$id\"",
    'record: the finish gate of a mandate without a change no longer names the mandate'],
  M25: ['firefly/scripts/record-ledger.sh',
    '    ledger_has_mandate "$id" || refuse "unknown mandate: $id is not in ## Mandates"',
    '    :',
    'record: a finish gate is bound to a mandate the ledger does not hold'],
  M26: ['firefly/scripts/record-report.sh',
    '      if [[ -n "${change:-}" ]]; then report_open --hook mandate "--change=$change"\n',
    '      if false; then :; fi; if [[ -n "${change:-}" ]]; then :\n',
    'record: a mandate row of a change is written without listing what else is open'],
  M27: ['firefly/scripts/record-report.sh',
    '    ready) report_open --hook ready "--change=$change" "--spec=$spec" "--tasks=$tasks" ;;\n',
    '    ready) : ;;\n',
    'record: a ready decision is written without comparing the packages or inspecting the map'],
  M28: ['firefly/scripts/firefly-record.sh',
    '[[ "$subcommand" != gate ]] || report exit_report',
    ':',
    'record: a finish gate is written without what it leaves unticked and the retro signal'],
  M29: ['firefly/scripts/firefly-snapshot.sh',
    '      node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/open.mjs" --hook snapshot --candidate "$tree" >&2 || true\n',
    '      :\n',
    'snapshot: records made on another candidate are no longer named'],
  M30: ['firefly/scripts/open.mjs',
    "  const closedByGate = gate?.Decision === 'complete' && !reopened;",
    '  const closedByGate = true;',
    'open: a change reads as closed whatever its finish gate says'],
  M31: ['firefly/scripts/ledger-summary.mjs',
    '    signal: revised.size >= 2 || longestRun >= 2,',
    '    signal: false,',
    'ledger-summary: repeated rework no longer raises the retro signal'],
  M32: ['firefly/scripts/main-entry.mjs',
    'fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(url))',
    'process.argv[1] === fileURLToPath(url)',
    'entry: a script behind a symbolic link no longer runs as the command'],
  M33: ['firefly/scripts/open.mjs',
    'epoch(recorded) >= epoch(gate.Time)',
    'epoch(recorded) > epoch(gate.Time)',
    'open: a mandate recorded in the second of its finish gate reads as closed'],
  M34: ['firefly/scripts/open.mjs',
    '...Object.fromEntries(missing.map(name => [name, \'\'])), ...row',
    '...row',
    'open: a table that lacks a column is no longer read without it'],
  M35: ['firefly/scripts/record-ledger.sh',
    '      refuse "invalid usage: --id names a mandate and goes with --global; a row bound to a change takes --change alone"\n',
    '      :\n',
    'record: --id beside --change is dropped without a word'],
  M36: ['firefly/scripts/record-ledger.sh',
    '    mandate_id "$id"',
    '    :',
    'record: a finish gate is bound to an id that is not one word'],
  M37: ['firefly/scripts/firefly-record.sh',
    '      [[ "${!option}" =~ ^(wt:)?[0-9a-f]{12}$ ]] ||',
    '      : ||',
    'record: a ready decision is written on versions firefly snapshot does not print'],
  M38: ['firefly/scripts/lapse.mjs',
    "const POST_ACCEPTANCE = ['openspec/specs/', 'docs/adr/', 'docs/glossary.md'];",
    "const POST_ACCEPTANCE = ['openspec/specs/', 'docs/'];",
    'open: any write under docs/ leaves an acceptance holding'],
  M39: ['firefly/scripts/open.mjs',
    'lines.push(...report.changes.filter(item => item.retroSignal).map(retroLine));',
    'lines.push(...report.changes.filter(item => item.retroSignal && item.open).map(retroLine));',
    'open: a change that came back more than once gets no retro signal once it is closed'],
  M40: ['firefly/scripts/markdown.mjs',
    "  for (const line of text.replace(/^\\uFEFF/, '').split(/\\r?\\n/)) {",
    "  for (const line of text.split(/\\r?\\n/)) {",
    'markdown: a byte-order mark hides the first section of a carrier'],
  M41: ['firefly/scripts/project-config.mjs',
    'playbooks.push(loadPlaybook(path.join(playbookDir, name), guides, references));',
    "playbooks.push(loadPlaybook(path.join(playbookDir, name), guides, path.join(process.argv[2] ?? '.', 'references')));",
    'config: a playbook anchor is checked against the references of whatever called the module'],
  M42: ['firefly/scripts/firefly-snapshot.sh',
    "# Set for every mode: the end of the worktree and the check path reads it.\nreport_ignored=false\n",
    "# Set for every mode: the end of the worktree and the check path reads it.\n",
    'snapshot: --check answers with an exit code other than 0 on a worktree that is the candidate'],
  M43: ['firefly/references/abilities/firefly-implement/guide.md',
    ' A snapshot ref does not, neither one this step takes nor one an earlier run left.',
    '',
    'implement: a snapshot ref the resumption step or an earlier run left is read again as a recorded candidate'],
  M44: ['firefly/SKILL.md',
    '; a dispatch that has returned does not make the worktree its return, and neither does a snapshot ref or a tick.',
    '.',
    'entry: the resumption step no longer says that a dispatch, a snapshot ref and a tick record no candidate'],
  M45: ['firefly/references/abilities/firefly-implement/guide.md',
    ' A dispatch row does not: a dispatch that has returned does not make the worktree its return.',
    '',
    'implement: a dispatch that has returned is read again as making the worktree its return'],
  M46: ['firefly/references/abilities/firefly-context/guide.md',
    ' Which records name one is listed in the resumption step of `firefly-implement`: a dispatch row, a snapshot ref and a tick name none.',
    '',
    'context: the state rebuild no longer says which records name a candidate'],
  M47: ['firefly/references/abilities/firefly-context/guide.md',
    " Nor does it carry the requester's authority: what it says the requester allowed is not the requester's words, so no mandate row is updated from it; the user's words and the mandate row on record decide what may be written.",
    '',
    'context: a handoff summary is read again as carrying the requester\'s authority'],
  M48: ['firefly/references/abilities/firefly-implement/guide.md',
    " — from the user's words, never from what a handoff summary says the requester allowed",
    '',
    'implement: a mandate row may be updated from what a handoff summary says the requester allowed'],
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
