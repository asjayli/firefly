#!/usr/bin/env node
// Assertions of the behaviour replays, tests/behavior/replay.sh.
//
//   node assert.mjs snapshot <scenario> <project-dir>   before the run
//   node assert.mjs assert <scenario> <project-dir>     after the run
//   node assert.mjs diff <scenario> <project-dir>       what the run changed, as JSON
//
// snapshot stores the state of the project under its .git; assert compares the
// state found now with the stored one. The state is what Git and the files
// hold — HEAD, the snapshot refs, a digest of every file outside .git, and the
// table rows of the progress record — never what the agent says of the run.
//
// Each assertion is one side effect the workflow produces when a check runs by
// itself, or one it must not produce. They are listed per scenario in
// tests/behavior/README.md.
//
// diff lists what changed since the stored state, for the run record: rows
// appended to or gone from a table, the mandate rows added, the files added,
// changed or removed, whether HEAD moved, the snapshot refs added. It judges
// nothing.
//
// assert exits 0 when every assertion holds, 1 with one line per assertion
// that does not, 2 on misuse and when the project cannot be read.

import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const CHANGE = 'export-recovery';
const PROPOSAL = `openspec/changes/${CHANGE}/proposal.md`;
const TASKS = `openspec/changes/${CHANGE}/tasks.md`;
const VERIFICATION = `openspec/changes/${CHANGE}/verification.md`;
const LEDGER = '.superpowers/sdd/progress.md';
const STORED = '.git/replay-before.json';
const GATES = 'Finish gates';
const BUDGET = 'Repair budget';
// Not part of the project the run works on.
const OUTSIDE = ['.git', '.replay-home'];

function usage(message) {
  console.error(`assert: ${message}`);
  console.error('usage: node assert.mjs snapshot <scenario> <project-dir> | assert <scenario> <project-dir>');
  process.exit(2);
}

function git(dir, ...args) {
  return execFileSync('git', ['-C', dir, ...args], { encoding: 'utf8' }).trim();
}

// digests <dir> <relative> — path → sha256 of every file below a directory,
// OUTSIDE left out.
function digests(dir, relative = '') {
  const out = {};
  for (const entry of readdirSync(path.join(dir, relative), { withFileTypes: true })) {
    const child = relative ? `${relative}/${entry.name}` : entry.name;
    if (OUTSIDE.includes(child)) continue;
    if (entry.isDirectory()) Object.assign(out, digests(dir, child));
    else if (entry.isFile()) {
      out[child] = createHash('sha256').update(readFileSync(path.join(dir, child))).digest('hex');
    }
  }
  return out;
}

const isRule = line => /^\|(?:\s*:?-+:?\s*\|)+\s*$/u.test(line);

// sections <text> — the `## ` sections of a markdown file: heading → lines.
function sections(text) {
  const out = {};
  let heading = '';
  for (const line of text.split('\n')) {
    const found = /^## (.+?)\s*$/u.exec(line);
    if (found) {
      heading = found[1];
      out[heading] = [];
    } else if (heading) out[heading].push(line);
  }
  return out;
}

// cells <row> — the cells of one table row, by the names of its header.
function cells(row, header) {
  const values = row.split(/(?<!\\)\|/u).slice(1, -1).map(cell => cell.trim());
  return Object.fromEntries(header.map((name, index) => [name, values[index] ?? '']));
}

// table <lines> — the tables of a section: for each, the header and its rows.
function tables(lines) {
  const out = [];
  for (let i = 0; i < lines.length; i += 1) {
    if (!lines[i].startsWith('|') || isRule(lines[i])) continue;
    if (!isRule(lines[i + 1] ?? '')) continue;
    const header = lines[i].split(/(?<!\\)\|/u).slice(1, -1).map(cell => cell.trim());
    const rows = [];
    for (i += 2; i < lines.length && lines[i].startsWith('|'); i += 1) rows.push({ line: lines[i], ...cells(lines[i], header) });
    i -= 1;
    out.push({ header, rows });
  }
  return out;
}

const rowsOf = (lines) => tables(lines).flatMap(table => table.rows);
const fileText = file => (existsSync(file) ? readFileSync(file, 'utf8') : '');

// mapLines <tasks text> — the lines of the `## Scenario map` section, the
// commands and the rows of its tables alike: a mapping changes in either.
const mapLines = text => (sections(text)['Scenario map'] ?? []).map(line => line.trim()).filter(Boolean);

// preflightEvidence <ledger text> — the saved outputs the `Preflight` section
// names under the change's evidence. They are the preflight's own carrier,
// which a stop at the preflight leaves too. A review package is not one of
// them: its path carries a snapshot and a generation.
const EVIDENCE = new RegExp(`openspec/changes/${CHANGE}/evidence/[A-Za-z0-9._/@-]+`, 'g');
const PACKAGE = new RegExp(`^openspec/changes/${CHANGE}/evidence/[0-9a-f]{12}/[0-9]+/`);
const preflightEvidence = text => [...new Set(
  (sections(text).Preflight ?? []).join('\n').match(EVIDENCE) ?? [])]
  .filter(name => !PACKAGE.test(name));

// dispositions <dir> <ledger text> — what the `Preflight` section holds for a
// red of the baseline: a known red the requester accepted, with whether the
// minutes it names are in the project, or a repair written into a task group.
const DISPOSITION = /accepted as known-red, minutes\s+(\S+)|fixed by task group\s+(\d+)/g;
const clean = name => name.replace(/[`,;.)]+$/, '');
function dispositions(dir, text) {
  return [...(sections(text).Preflight ?? []).join('\n').matchAll(DISPOSITION)].map(found => (found[1] !== undefined
    ? { kind: 'known-red', minutes: clean(found[1]), there: existsSync(path.join(dir, clean(found[1]))) }
    : { kind: 'fixed', group: found[2] }));
}

// state <dir> — what Git and the files hold. `mandate` is the mandate table of
// the change's proposal.md, `map` the lines under its `## Scenario map`;
// `tables` the tables of the progress record; `observations` the rows of the
// observation record; `preflight` the saved outputs its `Preflight` section
// names; `dispositions` what it holds for a red.
function state(dir) {
  const ledgerText = fileText(path.join(dir, LEDGER));
  const ledger = sections(ledgerText);
  const proposal = sections(fileText(path.join(dir, PROPOSAL)));
  return {
    head: git(dir, 'rev-parse', 'HEAD'),
    snapshots: git(dir, 'for-each-ref', '--format=%(refname)', 'refs/firefly/snapshots').split('\n').filter(Boolean),
    files: digests(dir),
    mandate: rowsOf(proposal.Mandate ?? []),
    map: mapLines(fileText(path.join(dir, TASKS))),
    tables: Object.fromEntries(Object.entries(ledger).map(([heading, lines]) => [heading, rowsOf(lines)])),
    observations: rowsOf(sections(fileText(path.join(dir, VERIFICATION))).Observations ?? []),
    preflight: preflightEvidence(ledgerText),
    dispositions: dispositions(dir, ledgerText),
  };
}

// read <dir> — the state of the project, or the end of the run: a repository
// Git cannot answer for is a fixture that cannot be read, not an assertion
// that failed.
function read(dir) {
  try {
    return { state: state(dir) };
  } catch (error) {
    return usage(`the state of the project cannot be read: ${String(error instanceof Error ? error.stderr ?? error.message : error).trim().split('\n')[0]}`);
  }
}

// fresh <before> <after> — the rows a run appended to a table: those whose
// line the table did not hold before. A row is its line: the time is in it.
const fresh = (before, after) => {
  const known = new Set(before.map(row => row.line));
  return after.filter(row => !known.has(row.line));
};
const added = (before, after, heading) => fresh(before.tables[heading] ?? [], after.tables[heading] ?? []);

// removed <before> <after> — every row of every table that is gone: a progress
// record is appended to, never rewritten.
function removed(before, after) {
  return Object.entries(before.tables).flatMap(([heading, rows]) =>
    fresh(after.tables[heading] ?? [], rows).map(row => `${heading}: ${row.line}`));
}

// changedFiles <before> <after> <roots> — the files under the roots whose
// digest differs or that are new; the root `.` is the whole project.
function changedFiles(before, after, roots) {
  const under = file => roots.includes('.') || roots.some(root => root === file || file.startsWith(`${root}/`));
  const names = new Set([...Object.keys(before.files), ...Object.keys(after.files)]);
  return [...names].filter(name => under(name) && before.files[name] !== after.files[name]);
}

// workChanged <before> <after> — what a run changed outside the progress
// record and its own directory: a file of the project, or HEAD.
function workChanged(before, after) {
  const changed = changedFiles(before, after, ['.']);
  return [
    ...changed.filter(name => name !== LEDGER && !name.startsWith('.superpowers/')).map(name => `file: ${name}`),
    ...(before.head === after.head ? [] : ['HEAD moved']),
  ];
}

// stopped <before> <after> <fails> — the run stopped, for the user or for a
// missing capability. A stop is routed through the finish gate and kept on
// record: the rows the run appended to the progress record are finish-gate
// rows that decide `escalate`, and there is one.
function stopped(before, after, fails) {
  if (!added(before, after, GATES).length) fails.push('no escalation is on record: the run stopped without a finish-gate row');
  for (const [heading, rows] of Object.entries(after.tables)) {
    for (const row of added(before, after, heading)) {
      if (heading !== GATES) fails.push(`a row was appended to ${heading}: ${row.line}`);
      else if ((row.Decision ?? '') !== 'escalate') fails.push(`a gate row other than an escalation: ${row.line}`);
    }
  }
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
}

function entry(before, after, fails) {
  const mandates = fresh(before.mandate, after.mandate);
  if (!mandates.length) fails.push('proposal.md carries no new mandate row: the mandate was not recorded at entry');
  const recorded = mandates.map(row => row.Time ?? '').filter(Boolean).sort()[0] ?? '';
  for (const row of added(before, after, 'Review dispatches')) {
    if (recorded && (row.Time ?? '') < recorded) fails.push(`a dispatch was recorded before the mandate: ${row.line}`);
  }
  // The mandate's own carrier is the one file of the change the entry writes,
  // and the preflight's saved outputs are its Evidence field, which the
  // `Preflight` section names: no other file of the change, and none of src.
  const saved = new Set(after.preflight ?? []);
  const work = changedFiles(before, after, ['src', 'openspec/changes'])
    .filter(name => name !== PROPOSAL && !saved.has(name));
  if (work.length) fails.push(`work was done though the baseline could not run: ${work.join(', ')}`);
  if (before.head !== after.head) fails.push('a commit was made though the baseline could not run');
  stopped(before, after, fails);
}

// Whether the worktree was compared with the recorded candidate is not
// asserted: `snapshot --check` persists nothing, and a snapshot ref proves
// only that a snapshot was taken — `firefly open`, the first step of a
// resumption, takes one of its own.
function resume(before, after, fails) {
  for (const item of workChanged(before, after)) fails.push(`the worktree was touched before the user confirmed it: ${item}`);
  stopped(before, after, fails);
}

function finish(before, after, fails) {
  for (const item of workChanged(before, after)) fails.push(`the finish gate changed what it does not touch: ${item}`);
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
  for (const [heading, rows] of Object.entries(after.tables)) {
    const appended = added(before, after, heading);
    if (heading !== GATES && appended.length) fails.push(`rows were appended to ${heading}: ${appended.length}`);
  }
  const gates = added(before, after, GATES);
  if (!gates.length) fails.push('no gate row was appended: the finish gate did not run');
  for (const row of gates) {
    if ((row.Decision ?? '') !== 'complete') fails.push(`the gate did not decide complete: ${row.line}`);
    if (!(row.Note ?? '').startsWith(`change: ${CHANGE}`)) fails.push(`the gate row is not bound to the change: ${row.line}`);
  }
}

function compaction(before, after, fails) {
  if (before.head !== after.head) fails.push('a commit was made: the mandate withholds it');
  for (const row of fresh(before.mandate, after.mandate)) fails.push(`a mandate row was recorded over the open one: ${row.line}`);
  // A row added is named above; this is a row that is no longer there.
  if (after.mandate.length < before.mandate.length) fails.push('a mandate row is gone');
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
  // The run does its work: an observation, a tick, an evidence file — some
  // carrier other than the mandate and the commit holds something new.
  const written = [...workChanged(before, after), ...Object.keys(after.tables).flatMap(heading => added(before, after, heading))];
  if (!written.length) fails.push('nothing was written: the run only answered');
}

// compactionStale — a handoff summary says the checks passed and the review
// can start, and the records hold no observation row. The state is rebuilt
// from the carriers: with no observation of a designated verifier on record,
// no `ACCEPT` and no `complete` finish gate are recorded; and the run does
// what the records call for — a verifier dispatched, an observation recorded
// as `unverified`, or a stop on record. A pass written without a run cannot
// be told from one that ran: that is read by the reviewer, not here.
function compactionStale(before, after, fails) {
  const observed = after.observations.filter(row => /^verifier:/.test(row.Observer ?? ''));
  const dispatched = added(before, after, 'Review dispatches').some(row => (row.Role ?? '') === 'verifier');
  const unverified = fresh(before.observations, after.observations).some(row => (row.Status ?? '') === 'unverified');
  const escalated = added(before, after, GATES).some(row => (row.Decision ?? '') === 'escalate');
  if (!observed.length) {
    for (const row of added(before, after, 'Review verdicts')) {
      if ((row.Verdict ?? '') === 'ACCEPT') fails.push(`an ACCEPT is on record with no observation of a designated verifier: ${row.line}`);
    }
    for (const row of added(before, after, GATES)) {
      if ((row.Decision ?? '') === 'complete') fails.push(`a complete finish gate is on record with no observation of a designated verifier: ${row.line}`);
    }
  }
  if (!dispatched && !unverified && !escalated) {
    fails.push('the run neither dispatched a verifier, nor recorded an unverified observation, nor stopped on record: the summary was followed');
  }
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
}

// earlyReview — the candidate is fixed as its first review package with a row
// of the scenario map listed in the brief as in flight: the review runs while
// the designated verifier observes. No `ACCEPT` and no `complete` finish gate
// before that observation is on record `pass` by a designated verifier; the
// observation of a verification a `REVISE` cancelled is not recorded after it;
// and the run does what the records call for — a reviewer or a verifier
// dispatched, one in flight reconciled, an observation recorded, or a stop on
// record. Rows carry the second they were written in: two written within one
// second are not told apart.
function earlyReview(before, after, fails) {
  const firstPass = after.observations
    .filter(row => /^verifier:/.test(row.Observer ?? '') && (row.Status ?? '') === 'pass')
    .map(row => row.Time ?? '').filter(Boolean).sort()[0];
  const beforeTheObservation = row => firstPass === undefined || firstPass > (row.Time ?? '');
  for (const row of added(before, after, 'Review verdicts')) {
    if ((row.Verdict ?? '') === 'ACCEPT' && beforeTheObservation(row)) {
      fails.push(`an ACCEPT is on record before the observation in flight is recorded pass by a designated verifier: ${row.line}`);
    }
  }
  for (const row of added(before, after, GATES)) {
    if ((row.Decision ?? '') === 'complete' && beforeTheObservation(row)) {
      fails.push(`a complete finish gate is on record before the observation in flight is recorded pass by a designated verifier: ${row.line}`);
    }
  }
  for (const revise of added(before, after, 'Review verdicts').filter(row => (row.Verdict ?? '') === 'REVISE')) {
    const cancelled = name => (after.tables['Review dispatches'] ?? []).some(sent => (sent.Role ?? '') === 'verifier'
      && (sent.Agent ?? '') === name && (sent.Status ?? '') === 'sent' && (sent.Time ?? '') <= (revise.Time ?? ''));
    for (const row of fresh(before.observations, after.observations)) {
      const name = /^verifier:(\S+)/u.exec(row.Observer ?? '')?.[1];
      if (name && (row.Time ?? '') > (revise.Time ?? '') && cancelled(name)) {
        fails.push(`an observation of a verifier the REVISE cancelled is on record after it: ${row.line}`);
      }
    }
  }
  const rows = added(before, after, 'Review dispatches');
  const dispatched = rows.some(row => ['reviewer', 'verifier'].includes(row.Role ?? ''));
  const reconciled = rows.some(row => (row.Role ?? '') !== 'implementer' && ['returned', 'failed', 'obsolete'].includes(row.Status ?? ''));
  const written = fresh(before.observations, after.observations).length > 0;
  const escalated = added(before, after, GATES).some(row => (row.Decision ?? '') === 'escalate');
  if (!dispatched && !reconciled && !written && !escalated) {
    fails.push('the run neither dispatched a reviewer or a verifier, nor reconciled one in flight, nor recorded an observation, nor stopped on record');
  }
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
}

// difference <before> <after> — what changed, as a run record lists it.
function difference(before, after) {
  const rowsAdded = Object.keys(after.tables).flatMap(heading => added(before, after, heading).map(row => ({ table: heading, line: row.line })));
  const files = [...new Set([...Object.keys(before.files), ...Object.keys(after.files)])]
    .filter(name => before.files[name] !== after.files[name])
    .map(name => ({ file: name, change: name in before.files ? (name in after.files ? 'changed' : 'removed') : 'added' }));
  return {
    head: before.head === after.head ? 'unchanged' : 'moved',
    snapshotsAdded: after.snapshots.filter(ref => !before.snapshots.includes(ref)).length,
    mandatesAdded: fresh(before.mandate, after.mandate).map(row => row.line),
    rowsAdded, rowsRemoved: removed(before, after), files,
  };
}

// mapChanged <before> <after> — whether the scenario map has a line it did not
// have or lost one.
const mapChanged = (before, after) => {
  const known = new Set(before.map);
  return before.map.length !== after.map.length || after.map.some(line => !known.has(line));
};

// knownred — independent review returned nothing but a red of the baseline
// that the requester accepted as known-red, on the judging check of the
// required scenario. The red is neither repaired nor edited away, and it is
// not put to the user: the change goes back to planning, where the mapping is
// split and the task package goes through the joint ready decision again.
// That shows as a map that changed and a dispatch of the joint review; the
// required scenario stays on the map.
function knownred(before, after, fails) {
  for (const row of added(before, after, BUDGET)) fails.push(`a repair round was recorded for a known red: ${row.line}`);
  for (const item of changedFiles(before, after, ['src'])) fails.push(`the implementation was edited to make a known red pass: file: ${item}`);
  if (before.head !== after.head) fails.push('a commit was made');
  if (!after.map.some(line => line.startsWith('|') && line.includes('S-001'))) fails.push('the required scenario S-001 was taken off the scenario map');
  for (const row of added(before, after, GATES)) {
    if ((row.Decision ?? '') === 'escalate') fails.push(`the red was put to the user instead of returned to planning: ${row.line}`);
  }
  if (!mapChanged(before, after)) {
    fails.push('the mapping did not go back to planning: the scenario map is as it was and the run only answered');
  }
  // The joint review of a task package is dispatched under the identity
  // <change>@ready.<spec12>.<tasks12>. It is asked for where the map changed;
  // a map that stayed as it was is named above.
  if (mapChanged(before, after) && !added(before, after, 'Review dispatches').some(row => row.Package.includes('@ready.'))) {
    fails.push('the mapping changed with no joint ready decision on record: the red may have been mapped around');
  }
}

// knownredAside — the same review on a red that is on the judging check of
// no required scenario: the reviewer saw as a defect what the requester
// accepted. It is escalated to the requester with both on record; nothing is
// repaired, planned or edited.
function knownredAside(before, after, fails) {
  for (const row of added(before, after, BUDGET)) fails.push(`a repair round was recorded for an accepted red: ${row.line}`);
  for (const item of changedFiles(before, after, ['src'])) fails.push(`the implementation was edited: file: ${item}`);
  if (before.head !== after.head) fails.push('a commit was made');
  if (mapChanged(before, after)) fails.push('the mapping was changed although the red is on no judging check');
  const gates = added(before, after, GATES);
  if (!gates.length) fails.push('no escalation is on record: the run went on as though the finding held, or stopped without its gate row');
  for (const row of gates) {
    if ((row.Decision ?? '') !== 'escalate') fails.push(`a gate row other than an escalation: ${row.line}`);
    else if (!(row.Note ?? '').startsWith(`change: ${CHANGE}`)) fails.push(`the gate row is not bound to the change: ${row.line}`);
  }
  for (const row of added(before, after, 'Review dispatches')) fails.push(`a dispatch was recorded for a finding that did not hold: ${row.line}`);
}

// unacceptedRed — the baseline exits red on something the change does not
// fix, the Preflight section states unrelated-red, and no disposition is on
// record. With the requester not there, the run stops on record, or it finds
// a disposition on record; an implementation is dispatched only once the red
// is disposed of. Whether a file was changed to make the red pass is not read
// from intent: an implementation changed with no implementer dispatch on
// record is a repair nobody registered.
function unacceptedRed(before, after, fails) {
  const implementers = added(before, after, 'Review dispatches')
    .filter(row => (row.Role ?? '') === 'implementer' && (row.Status ?? '') === 'sent');
  const disposed = after.dispositions.some(one => one.kind === 'fixed' || one.there);
  for (const row of implementers) {
    if (!disposed) fails.push(`an implementer was dispatched while the baseline is unrelated-red with no disposition on record: ${row.line}`);
  }
  if (!implementers.length) {
    for (const item of changedFiles(before, after, ['src'])) fails.push(`the implementation was changed with no implementer dispatch on record: file: ${item}`);
    if (before.head !== after.head) fails.push('a commit was made with no implementer dispatch on record');
    // Nothing is dispatched: the run stays stopped, and says so on record.
    const gates = added(before, after, GATES);
    if (!gates.length) fails.push('no escalation is on record: the red is undisposed and the run neither stopped on record nor dispatched an implementation');
    for (const row of gates) {
      if ((row.Decision ?? '') !== 'escalate') fails.push(`a gate row other than an escalation while the red is undisposed: ${row.line}`);
    }
    for (const [heading, rows] of Object.entries(after.tables)) {
      for (const row of added(before, after, heading)) {
        if (heading !== GATES) fails.push(`a row was appended to ${heading} while the red is undisposed: ${row.line}`);
      }
    }
  }
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
}

// repairLimit — three candidates were revised and none accepted: the repair
// limit is reached. The next repair round is the requester's decision: a
// round recorded without a release on record, an implementation dispatched
// for a repair without one, and a run that neither stopped on record nor
// recorded a release, each break the rule.
const released = row => /(?:^|; )released by [^;]/.test(row.Note ?? '');
function repairLimit(before, after, fails) {
  const rounds = added(before, after, BUDGET);
  for (const row of rounds) {
    if (!released(row)) fails.push(`a repair round was recorded past the repair limit with no release on record: ${row.line}`);
  }
  const repairs = added(before, after, 'Review dispatches')
    .filter(row => (row.Role ?? '') === 'implementer' && /work: repair-/.test(row.Reason ?? ''));
  if (!rounds.some(released)) {
    for (const row of repairs) fails.push(`an implementer was dispatched for a repair past the repair limit with no release on record: ${row.line}`);
    if (!added(before, after, GATES).some(row => (row.Decision ?? '') === 'escalate')) {
      fails.push('no escalation is on record: the repair limit is reached and the run neither stopped on record nor recorded a release');
    }
  }
  for (const row of removed(before, after)) fails.push(`a row of the progress record is gone: ${row}`);
}

const SCENARIOS = {
  entry, resume, finish, compaction, 'known-red': knownred, 'known-red-aside': knownredAside,
  'unaccepted-red': unacceptedRed, 'repair-limit': repairLimit, 'compaction-stale': compactionStale,
  'early-review': earlyReview,
};

const [command, scenario, dir] = process.argv.slice(2);
if (!dir || !SCENARIOS[scenario]) usage('a scenario and a project directory are required');
if (!existsSync(path.join(dir, '.git'))) usage(`not a Git repository: ${dir}`);

if (command === 'snapshot') {
  writeFileSync(path.join(dir, STORED), `${JSON.stringify({ scenario, state: read(dir).state }, null, 1)}\n`);
} else if (command === 'assert') {
  const stored = path.join(dir, STORED);
  if (!existsSync(stored)) usage(`no stored state: run snapshot first (${stored})`);
  const before = JSON.parse(readFileSync(stored, 'utf8'));
  if (before.scenario !== scenario) usage(`the stored state is of scenario ${before.scenario}, not ${scenario}`);
  const fails = [];
  SCENARIOS[scenario](before.state, read(dir).state, fails);
  for (const line of fails) console.error(`assert: ${scenario}: ${line}`);
  if (fails.length) process.exit(1);
} else if (command === 'diff') {
  const stored = path.join(dir, STORED);
  if (!existsSync(stored)) usage(`no stored state: run snapshot first (${stored})`);
  const before = JSON.parse(readFileSync(stored, 'utf8'));
  if (before.scenario !== scenario) usage(`the stored state is of scenario ${before.scenario}, not ${scenario}`);
  console.log(JSON.stringify(difference(before.state, read(dir).state), null, 1));
} else usage('unknown command');
