#!/usr/bin/env node
// firefly gate checks — what the records hold about a delivery, read before
// the recorder writes the three rows that a contradiction or a gap must stop:
// a `complete` finish gate, a repair round past the repair limit, and an
// implementer dispatch before the failures of the baseline are sorted.
//
// Usage: node gate-checks.mjs <mode> <project> <change> [options]
//   preflight [--work <N>]                   before an implementer dispatch
//   gate [--complete] [--dispatches <word>]  before a finish-gate row
//   limit                                    the repair limit of the change
//
// A check has three outcomes. It passes. It is refused: the row contradicts a
// record, or a record that must be there is missing — a task group with a
// ticked item and no implementer dispatch, a verifier's observation with no
// verifier dispatch, a delivery with no verdict, no Preflight section, a
// Preflight section that states none of the four classifications. Or it
// cannot be read: the carrier that holds the record does not parse. That is
// `unchecked`: said in the receipt and in what `firefly open` prints, never a
// refusal — a format that drifted blocks nothing, a gap does. Nothing here
// judges a candidate.
//
// Output, one fact per line for the recorder to read, `kind<TAB>text`:
//   refuse      a reason the row is refused
//   would       a reason a complete decision would be refused now
//   unchecked   what could not be read
//   receipt     the one-line receipt of a complete decision that passed
//   limit       the repair limit line, when the limit is reached
// Exit 0 once the records were read, 2 on a call that cannot be made.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { isMain } from './main-entry.mjs';
import { table } from './markdown.mjs';
import { MAP_COLUMNS, OBSERVATION_COLUMNS, assess, isFile, read, snapshot, version } from './coverage.mjs';
import { changeRows, ledger, openDispatches, rework, repairLimit, repairLine } from './ledger-summary.mjs';
import { accepted } from './lapse.mjs';
import { taskItem, unfinishedTasks } from './project-paths.mjs';

const LEDGER = ['.superpowers', 'sdd', 'progress.md'];
// A baseline command is named as the task package names it: `B1`, `T1`, `I1`.
const COMMAND = /\b[A-Z][0-9]+\b/g;
const EXIT = /\bexit(?:\s+code)?\s*[:=]?\s+(\d+)/gi;
const KNOWN_RED = /accepted as known-red, minutes\s+(\S+)/g;
const FIXED_BY = /fixed by task group\s+(\d+)/g;

const count = (n, word) => `${n} ${word}${n === 1 ? '' : 's'}`;
// written <n> <word> — a count as the handoff contract writes it, `(s)` for
// one or for many.
const written = (n, word) => `${n} ${word}(s)`;
const short = sha => String(sha ?? '').slice(0, 12);
const cell = value => String(value).replace(/[\t\r\n]+/g, ' ');
// before <text> <pattern match> — the last command name the text names before
// the match, '' when it names none.
const commandBefore = value => [...value.matchAll(COMMAND)].at(-1)?.[0] ?? '';

// text <project> <file relative to the project> — its text, '' when absent.
// Every path is read through coverage.mjs: one that leaves the project is
// refused, as everywhere in the runtime.
const text = (project, file) => (isFile(project, path.join(project, file)) ? read(project, path.join(project, file)) : '');
const tasksFile = id => `openspec/changes/${id}/tasks.md`;
const exists = (project, file) => isFile(project, path.isAbsolute(file) ? file : path.join(project, file));

// ---- task groups and dispatches --------------------------------------------

// taskGroups <tasks.md> — each `## N. <Name>` heading with the S-ids of its
// `Scenarios:` line and its task items, in file order. A group whose line is
// missing or empty maps no scenario: a capture task group is one, and so is
// the group built to repair an existing failure of the baseline.
export function taskGroups(text) {
  const groups = [];
  let group = null;
  for (const line of text.split(/\r?\n/)) {
    const heading = /^##\s+(\d+)\.\s*\S/.exec(line);
    if (heading) {
      group = { number: String(Number(heading[1])), scenarios: [], items: 0, ticked: 0 };
      groups.push(group);
    } else if (/^##\s/.test(line)) group = null;
    else if (group) {
      const field = /^Scenarios:[ \t]*(.*)$/.exec(line);
      if (field) group.scenarios = [...field[1].matchAll(/\bS-\d+\b/g)].map(match => match[0]);
      const item = taskItem(line);
      if (item) {
        group.items += 1;
        if (item.done) group.ticked += 1;
      }
    }
  }
  return groups;
}

// implementers <dispatch rows> <groups> — C2, read: the task groups with a
// ticked item, which of them have an implementer `sent` row whose work item
// is the group, the rows written before the work item was required, and how
// many of the rows are the controller's own implementation.
function implementers(dispatches, groups) {
  const sent = dispatches.filter(row => row.Role === 'implementer' && row.Status === 'sent');
  const workOf = row => /^work: ([^;]+)(?:;|$)/.exec(row.Reason)?.[1] ?? '';
  const withWork = sent.filter(row => workOf(row));
  const ticked = groups.filter(group => group.ticked > 0);
  const missing = ticked.filter(group => !withWork.some(row => workOf(row) === group.number));
  return {
    ticked: ticked.length, covered: ticked.length - missing.length, missing: missing.map(group => group.number),
    bare: sent.length - withWork.length, controller: sent.filter(row => row.Agent.trim() === 'controller').length,
  };
}

// ---- the Preflight section ---------------------------------------------------

// preflightLines <progress record> — the lines under `## Preflight`, up to the
// next section; null when there is no such section. The section is
// hand-written, so its heading is read as written and not through the tables.
function preflightLines(progress) {
  const lines = progress.replace(/^\uFEFF/, '').split(/\r?\n/);
  const start = lines.findIndex(line => /^##\s+Preflight\b/i.test(line));
  if (start < 0) return null;
  const body = [];
  for (const line of lines.slice(start + 1)) {
    if (/^##\s/.test(line)) break;
    body.push(line);
  }
  return body;
}

// classification <line> — null for a line that states none; else what it
// states. Read as written: `- Classification:` or `- **Classification**:`, the
// word in backticks or not, a note in brackets behind it. `none` is the record
// of a baseline command that could not run at all.
function classification(line) {
  const match = /^\s*(?:[-*+]\s+)?\**\s*Classification\**\s*[:：]\s*(.*)$/i.exec(line);
  if (!match) return null;
  const lead = /^`?\s*(none|clean|in-scope-red|user-worktree-red|unrelated-red)\b/i.exec(match[1]);
  const word = lead?.[1] ?? [...match[1].matchAll(/clean|in-scope-red|user-worktree-red|unrelated-red/gi)][0]?.[0];
  return word ? word.toLowerCase() : 'unclassified';
}

// preflight <project> — the Preflight section as the recorder reads it:
//   state  sorted | red | none | unclassified | absent
//   classification  the last one stated (a baseline run again appends a second
//                   record, and the last classification is the one in force)
//   red  the baseline commands recorded as exiting non-zero
//   dispositions  per command: { knownRed: <path> } | { fixed: <task group> }
// A disposition is read from any line of the section: one of its own
// (`- B1: fixed by task group 3`) or beside the command's own exit.
export function preflight(project) {
  const lines = preflightLines(text(project, path.join(...LEDGER)));
  if (!lines) return { state: 'absent', classification: '', red: [], dispositions: {} };
  const stated = lines.map(classification).filter(Boolean);
  const word = stated.at(-1) ?? 'unclassified';
  const red = new Set();
  const dispositions = {};
  // A command is named before what is said of it, as the task package names
  // it; a disposition line may name it as its first word instead.
  const named = (line, at) => commandBefore(line.slice(0, at)) || /^\s*[-*+]\s+`?([A-Za-z][A-Za-z0-9_-]*)/.exec(line)?.[1];
  for (const line of lines) {
    for (const exit of line.matchAll(EXIT)) {
      const command = commandBefore(line.slice(0, exit.index));
      if (command && exit[1] !== '0') red.add(command);
    }
    for (const found of line.matchAll(KNOWN_RED)) {
      const command = named(line, found.index);
      if (command) dispositions[command] = { knownRed: found[1].replace(/[`,;.)]+$/, '') };
    }
    for (const found of line.matchAll(FIXED_BY)) {
      const command = named(line, found.index);
      if (command) dispositions[command] = { fixed: found[1] };
    }
  }
  const state = ['none', 'unclassified'].includes(word) ? word : ['clean', 'in-scope-red'].includes(word) ? 'sorted' : 'red';
  return { state, classification: word, red: [...red], dispositions };
}

// preflightRefusals <project> <id> <preflight> <groups> [work] — why the
// section refuses a row. One reading serves the dispatch before the repair
// and the completion: an `unrelated-red` needs a disposition for every red
// command, and `fixed by task group <N>` holds only for a task group that
// exists and maps no scenario — a repair mixed into a group that delivers a
// scenario is no disposition. With <work>, the dispatch has to be the one the
// note names: the note is recorded before the repair it permits.
export function preflightRefusals(project, id, pre, groups, work = '') {
  if (['absent', 'none', 'unclassified'].includes(pre.state)) return ['Preflight states no classification'];
  if (pre.state === 'sorted') return [];
  if (pre.classification === 'user-worktree-red') {
    return ["preflight: user-worktree-red on record: run the baseline again after the user's decision and record its classification"];
  }
  if (!pre.red.length) return ['preflight: unrelated-red on record and no baseline command recorded red'];
  const refusals = [];
  const missing = [];
  const repairs = new Set();
  for (const command of pre.red) {
    const note = pre.dispositions[command];
    if (!note || (note.knownRed && !exists(project, note.knownRed))) { missing.push(command); continue; }
    if (note.knownRed) continue;
    repairs.add(note.fixed);
    const group = groups.find(item => item.number === note.fixed);
    if (!group) refusals.push(`preflight: fixed by task group ${note.fixed} for ${command}: ${note.fixed} is not a task group of change ${id}`);
    else if (group.scenarios.length) refusals.push(`preflight: fixed by task group ${note.fixed} for ${command}: task group ${note.fixed} maps ${group.scenarios.join(', ')}`);
  }
  if (missing.length) refusals.unshift(`preflight: unrelated-red on record, no disposition for ${missing.join(', ')}`);
  // The dispatch the note permits is the repair it names, until the baseline
  // is run again and states a classification that sorts the red.
  if (work && repairs.size && !repairs.has(work) && !refusals.length) {
    refusals.push(`preflight: unrelated-red on record, fixed by task group ${[...repairs].join(', ')}: that task group is dispatched first, and this dispatch names ${work}`);
  }
  return refusals;
}

// preflightText <preflight> — the section as it reads on a line.
export function preflightText(pre) {
  if (pre.state !== 'red') return `preflight ${pre.classification || 'absent'}`;
  const notes = pre.red.map(command => {
    const note = pre.dispositions[command];
    return `${command} ${note?.fixed ? `fixed by task group ${note.fixed}` : note?.knownRed ? 'accepted as known-red' : 'no disposition'}`;
  });
  return `preflight ${pre.classification} — ${notes.join('; ')}`;
}

// verifiers <project> <id> <candidate> <dispatch rows> — C7, read: the
// verifiers whose observation stands on the candidate, and which of them have
// a verifier `sent` row. Observation rows and dispatch rows are written in the
// worktree of the target baseline, so both are read from here. `readable` is
// false when the observation table holds a row and cannot be read: the
// verifiers of the candidate cannot be told from it.
export function verifiers(project, id, candidate, dispatches) {
  const found = table(text(project, `openspec/changes/${id}/verification.md`), 'Observations');
  const observations = found?.rows ?? [];
  const readable = Boolean(found) && ['Candidate', 'Observer'].every(name => found.columns.includes(name));
  const names = new Set(readable ? observations.filter(row => row.Candidate.trim() === candidate && /^verifier:/.test(row.Observer.trim()))
    .map(row => row.Observer.trim().slice('verifier:'.length)) : []);
  const sent = new Set(dispatches.filter(row => row.Role === 'verifier' && row.Status === 'sent').map(row => row.Agent.trim()));
  const missing = [...names].filter(name => !sent.has(name));
  return { observed: names.size, dispatched: names.size - missing.length, missing, readable, rows: observations.length };
}

// limitText <limit> — the repair limit as it reads after `repair_limit=`.
export const limitText = limit => repairLine(limit).replace(/^repair limit: /, '');

// unreadable <project> <id> — what C3 reads and cannot. A table is read
// through its header: the scenario map of tasks.md, and the observation table
// of verification.md once it holds a row. One that is not there, or whose
// header lacks a column the check reads, says nothing of its rows.
export function unreadable(project, id) {
  const lacking = (found, columns) => !found ? 'it has no table'
    : (missing => (missing.length ? `its header lacks column(s): ${missing.join(', ')}` : ''))(columns.filter(name => !found.columns.includes(name)));
  const said = [];
  const map = lacking(table(text(project, tasksFile(id)), 'Scenario map'), MAP_COLUMNS);
  if (map) said.push(`coverage: the scenario map of tasks.md cannot be read: ${map}`);
  const verification = `openspec/changes/${id}/verification.md`;
  const observations = isFile(project, path.join(project, verification)) ? table(text(project, verification), 'Observations') : null;
  const tableState = observations?.rows.length ? lacking(observations, OBSERVATION_COLUMNS) : '';
  if (tableState) said.push(`coverage: the observation table of verification.md cannot be read: ${tableState}`);
  return said;
}

// ---- the checks --------------------------------------------------------------

// facts <project> <id> [ledger tables] — what the records hold about one
// change, read and not judged. `firefly open` prints them; the checks below
// decide on them. The tables of the progress record come as `firefly open`
// reads them (ledger-summary.mjs): a header that lacks a column leaves its
// rows read without it, and `unreadableLedger` says which.
export function facts(project, id, ledgerTables) {
  const tasks = text(project, tasksFile(id));
  const groups = taskGroups(tasks);
  const record = ledgerTables ? { tables: ledgerTables, unreadable: [] } : ledger(text(project, path.join(...LEDGER)));
  const rows = changeRows(record.tables, id);
  return {
    hasTasks: Boolean(tasks), groups, rows, unreadableLedger: record.unreadable,
    unticked: tasks ? unfinishedTasks(tasks).length : 0,
    items: groups.reduce((sum, group) => sum + group.items, 0),
    implementers: implementers(rows.dispatches, groups),
    pre: preflight(project),
    limit: repairLimit(rows.verdicts, rows.dispatches, rows.budget),
  };
}

// lackingColumn <unreadable messages of the ledger> <table> <column> —
// whether that table of the progress record cannot be read for want of that
// column.
const lackingColumn = (unreadable, table, column) => unreadable
  .filter(what => what.startsWith(`## ${table}:`))
  .some(what => /^(?:## .+?: its header has no )(.+?) column/.exec(what)?.[1].split(' and ').includes(column));

// wouldRefuse <project> <id> <facts> [dispatches clear] — the refusals that
// need no candidate (C1, C2, whether a verdict is on record, C5, C6) and what
// could not be read. A change without a task package is not checked. What the
// ledger holds cannot be told where one of its tables cannot be read: a record
// that seems missing is then unchecked, never missed.
export function wouldRefuse(project, id, f, dispatchesClear = false) {
  const refusals = [];
  const unchecked = f.unreadableLedger.map(what => `ledger: ${what}`);
  if (!f.hasTasks) return { refusals, unchecked };
  if (f.unticked) refusals.push(`unticked: ${written(f.unticked, 'task item')} of change ${id}`);
  // A task package without one checkbox that can be read says nothing of
  // what is done: read as nothing unticked, and said so.
  if (!f.items) unchecked.push('task items: no checkbox of tasks.md can be read');
  // A verdict row is the change's by its package, and accepted or not by its
  // verdict: the one is read when the Package column is, the other when the
  // Verdict column is.
  const dispatchesBlind = f.unreadableLedger.some(what => what.startsWith('## Review dispatches:'));
  const verdictsBlind = lackingColumn(f.unreadableLedger, 'Review verdicts', 'Package');
  const impl = f.implementers;
  if (!f.groups.length) unchecked.push('implementer rows: no task group heading of tasks.md can be read');
  else if (impl.missing.length && impl.bare) unchecked.push(`implementer rows: ${written(impl.bare, 'implementer row')} without a work item, so task group(s) ${impl.missing.join(', ')} cannot be told`);
  else if (impl.missing.length && dispatchesBlind) unchecked.push(`implementer rows: the dispatches of the ledger cannot be read, so task group(s) ${impl.missing.join(', ')} cannot be told`);
  else if (impl.missing.length) refusals.push(`no implementer dispatch on record for task group(s) ${impl.missing.join(', ')}`);
  // A joint review judged the packages, not the candidate: the verdict a
  // delivery owes is one of a candidate review.
  const judged = f.rows.verdicts.some(row => !row.Package.includes('@ready.'));
  if (!judged && verdictsBlind) unchecked.push('verdict: the verdicts of the ledger cannot be read, so whether one is on record cannot be told');
  else if (!judged) refusals.push(`no verdict on record for change ${id}`);
  if (dispatchesClear) {
    const open = openDispatches(f.rows.dispatches).length;
    if (open && dispatchesBlind) unchecked.push(`dispatches: the dispatches of the ledger cannot be read, so ${written(open, 'open dispatch')} cannot be told`);
    else if (open) refusals.push(`${open} dispatch${open === 1 ? '' : 'es'} not reconciled while the row says clear`);
  }
  refusals.push(...preflightRefusals(project, id, f.pre, f.groups));
  return { refusals, unchecked };
}

// size <bytes> — a size as it reads on a line.
const size = bytes => bytes < 1024 ? `${bytes} B`
  : bytes < 1024 ** 2 ? `${Math.round(bytes / 1024)} KB`
  : bytes < 1024 ** 3 ? `${(bytes / 1024 ** 2).toFixed(1)} MB` : `${(bytes / 1024 ** 3).toFixed(1)} GB`;

// evidence <project> <id> — the evidence directory of the change: its size,
// its file count and whether Git ignores it. Raw run output that Git does
// not ignore can be committed with the change.
export function evidence(project, id) {
  const dir = path.join(project, 'openspec', 'changes', id, 'evidence');
  let bytes = 0;
  let files = 0;
  const walk = directory => {
    for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
      const file = path.join(directory, entry.name);
      if (entry.isDirectory()) walk(file);
      else if (entry.isFile()) { files += 1; bytes += fs.statSync(file).size; }
    }
  };
  if (fs.existsSync(dir)) walk(dir);
  const ignored = spawnSync('git', ['-C', project, 'check-ignore', '-q', '--', `openspec/changes/${id}/evidence/.probe`]).status === 0;
  return { bytes, files, ignored, line: `${size(bytes)} in ${count(files, 'file')}, ignored by Git: ${ignored ? 'yes' : 'no'}` };
}

// deliveryChecks <project> <id> [dispatches clear] [candidate] — C1..C7 of a
// `complete` decision, and the receipt once every one passed.
export function deliveryChecks(project, id, { dispatchesClear = false, candidate } = {}) {
  const f = facts(project, id);
  const { refusals, unchecked } = wouldRefuse(project, id, f, dispatchesClear);
  // A change without a task package is checked against nothing: it owes no
  // task item, no coverage and no verdict. Said in the receipt, never a refusal.
  if (!f.hasTasks) {
    return { refusals, unchecked, receipt: 'complete: unchecked — no task package', facts: f, candidate: null, coverage: null, verifiers: { observed: 0, dispatched: 0, missing: [] } };
  }
  const { rows } = f;
  let tree = candidate;
  let coverage = null;
  let tasksVersion = '';
  try {
    tree ??= snapshot(project, ['worktree'], '当前候选');
    coverage = assess(project, id, tree);
    tasksVersion = version(snapshot(project, ['--tasks', id], '任务包版本'));
  } catch (error) {
    unchecked.push(`candidate: ${error.message}`);
  }
  // The latest verdict of a candidate review: a joint review judged the
  // packages, not the candidate.
  const verdict = rows.verdicts.filter(row => !row.Package.includes('@ready.')).at(-1) ?? null;
  const identity = verdict && /^(.+)@([0-9a-f]{12}\.\d+)$/.exec(verdict.Package)?.[2];
  // Whether that verdict accepted the candidate cannot be told without the
  // Verdict column: then it is not read as a rejection.
  const verdictValueBlind = lackingColumn(f.unreadableLedger, 'Review verdicts', 'Verdict');
  if (verdict && verdict.Verdict !== 'ACCEPT' && verdictValueBlind) {
    unchecked.push(`verdict: the verdicts of the ledger cannot be read, so whether ${identity ?? verdict.Package} is accepted cannot be told`);
  } else if (verdict && verdict.Verdict !== 'ACCEPT') refusals.push(`latest verdict is ${verdict.Verdict}@${identity ?? verdict.Package}: the integrated candidate is not accepted`);
  if (coverage) {
    // C3: every row of the map observed on the current candidate under the
    // current spec version, and no missing, stale or failed row.
    const { missing, stale, fail } = coverage.summary;
    // A table that cannot be read says nothing of its rows: none is counted
    // against the delivery, and that is said.
    const blind = unreadable(project, id);
    unchecked.push(...blind);
    if (!blind.length && (missing || stale || fail)) refusals.push(`coverage: missing ${missing}, stale ${stale}, fail ${fail}`);
  }
  if (verdict && tree && coverage) {
    // C4: the acceptance still holds on the current candidate.
    const acceptance = accepted(project, id, verdict, { candidate: tree, spec: coverage.spec, tasks: tasksVersion });
    if (acceptance?.state === 'unreadable') unchecked.push(`verdict: the ${acceptance.package} acceptance cannot be checked: ${acceptance.why}`);
    else if (acceptance?.state === 'lapsed') refusals.push(`verdict: the ${acceptance.package} acceptance no longer holds: ${acceptance.lapsed.join('; ')}`);
  }
  // C7: every verifier that observed the current candidate has its `sent` row.
  const named = verifiers(project, id, tree, rows.dispatches);
  if (named.missing.length && f.unreadableLedger.some(what => what.startsWith('## Review dispatches:'))) {
    unchecked.push(`verifier dispatches: the dispatches of the ledger cannot be read, so whether ${named.missing.join(', ')} ${named.missing.length === 1 ? 'was' : 'were'} dispatched cannot be told`);
  } else if (named.missing.length && !named.readable && named.rows) {
    unchecked.push('verifier dispatches: the observation table cannot be read, so the verifiers of the candidate cannot be told');
  } else if (named.missing.length) refusals.push(`no verifier dispatch on record for ${named.missing.join(', ')}`);
  const impl = f.implementers;
  const receipt = refusals.length ? '' : [
    `complete: checked — unticked ${f.unticked}`,
    `implementer rows ${impl.covered}/${impl.ticked} (by the controller ${impl.controller})`,
    coverage ? `coverage pass ${coverage.summary.pass}/${coverage.summary.rows} on ${short(tree)}` : 'coverage unchecked',
    `verdict ${verdict.Verdict || 'unreadable'}@${identity ?? verdict.Package}`,
    preflightText(f.pre), `evidence ${evidence(project, id).line}`,
    `retro-signal ${rework(rows.verdicts, rows.budget).signal ? 'yes' : 'no'}`,
    `unchecked: ${unchecked.length ? unchecked.join('; ') : 'none'}`,
  ].join('; ');
  return { refusals, unchecked, receipt, facts: f, candidate: tree, coverage, verifiers: named };
}

// ---- the command -------------------------------------------------------------

// option <args> <name> — the value of an option given as `--name value`.
const option = (args, name) => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);

function main(argv) {
  const [mode, project, id, ...rest] = argv;
  if (!project || !id || !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(id)) {
    throw new Error('usage: gate-checks.mjs <preflight|gate|limit> <project> <change> [--work <N>] [--complete] [--dispatches <word>]');
  }
  if (!fs.existsSync(project)) throw new Error(`项目目录不存在：${project}`);
  const say = (kind, value) => console.log(`${kind}\t${cell(value)}`);
  const complete = rest.includes('--complete');
  const dispatches = option(rest, '--dispatches');
  if (mode === 'limit') {
    const { limit, unreadableLedger } = facts(project, id);
    // A limit that is released stops nothing: nothing is said of it here. One
    // that cannot be read, from a table of the verdicts, the dispatches or the
    // repair rounds, stops nothing either: that is said.
    const blind = unreadableLedger.filter(what => /^## (Review (verdicts|dispatches)|Repair budget):/.test(what));
    if (blind.length) for (const what of blind) say('unchecked', `the repair limit cannot be read: ${what}`);
    else if (limit.reached && !limit.released) say('limit', repairLine(limit));
    return 0;
  }
  if (mode === 'preflight') {
    const groups = taskGroups(text(project, tasksFile(id)));
    const pre = preflight(project);
    if (pre.state === 'absent') say('refuse', 'record the Preflight section before an implementer is dispatched');
    else for (const reason of preflightRefusals(project, id, pre, groups, option(rest, '--work'))) say('refuse', reason);
    return 0;
  }
  if (mode === 'gate') {
    const result = complete
      ? deliveryChecks(project, id, { dispatchesClear: dispatches === 'clear' })
      : wouldRefuse(project, id, facts(project, id), dispatches === 'clear');
    for (const reason of result.refusals) say(complete ? 'refuse' : 'would', reason);
    for (const what of result.unchecked) say('unchecked', what);
    if (result.receipt) say('receipt', result.receipt);
    const { limit } = result.facts ?? facts(project, id);
    if (!complete && limit.reached && !limit.released) say('limit', repairLine(limit));
    return 0;
  }
  throw new Error(`未知模式：${mode}`);
}

if (isMain(import.meta.url)) {
  try {
    process.exitCode = main(process.argv.slice(2));
  } catch (error) {
    console.error(`firefly gate-checks: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 2;
  }
}
