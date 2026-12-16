import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { isMain } from './main-entry.mjs';
import { table, tables } from './markdown.mjs';

// Summaries of the progress ledger for a retro: what the append-only tables
// of .superpowers/sdd/progress.md hold, counted. The ledger is one per
// working tree, not one per change, so these are the counts of every mandate
// the tree carried; a retro states that beside them. With --change the counts
// are one change's own.
//
// Usage: node ledger-summary.mjs [<progress.md>] [--json] [--change <id>]
// Without a file the ledger of the Git working tree is read. Exit 2 when
// there is no such ledger.

const HELP = '用法：node ledger-summary.mjs [<progress.md>] [--json] [--change <变更ID>]';

function options(args) {
  const values = { json: false, change: '' };
  const named = [];
  for (let index = 0; index < args.length; index += 1) {
    if (args[index] === '--json') values.json = true;
    else if (args[index] === '--change') {
      if (!args[index + 1]) throw new Error(`--change 需要一个变更 ID。${HELP}`);
      values.change = args[++index];
    } else if (args[index].startsWith('--')) throw new Error(`未知参数：${args[index]}。${HELP}`);
    else named.push(args[index]);
  }
  if (named.length > 1) throw new Error(HELP);
  return { ...values, file: named[0] };
}

// A row is bound to a change or a mandate by the first words of its note,
// which the recorder writes (bind_mandate in record-ledger.sh). A note a
// caller wrote by hand with the same first words is read the same way: the
// note is all a reader has.
//
// binding <note> — { kind, id }, or null for a row written before the
// recorder bound rows, or for a note that carries no binding.
export function binding(note) {
  const match = /^(change|mandate): ([^;]*?)(?:;|$)/.exec(note.trim());
  return match ? { kind: match[1], id: match[2].trim() } : null;
}

// packageChange <package identity> — the change a dispatch or verdict row
// belongs to: the package identity opens with `<change>@`. Empty for a
// package name that does not.
const packageChange = identity => (/^[^@/\s]+@/.test(identity) ? identity.split('@')[0] : '');

// The columns each table of the progress record is read by.
export const COLUMNS = {
  Mandates: ['Time', 'Mandate id', 'Objective'],
  'Review dispatches': ['Time', 'Package', 'Role', 'Agent', 'Status', 'Reason'],
  'Review verdicts': ['Time', 'Package', 'Reviewer', 'Role', 'Verdict'],
  'Repair budget': ['Progress', 'Note'],
  'Finish gates': ['Time', 'Decision', 'Conditions', 'Note'],
};

// ledger <text> — the data rows of every table of the progress record, each
// with every column it is read by present, and what cannot be read: a header
// that lacks a column leaves its rows read without it, and is said so. One
// reading for every command that decides on the ledger: what `firefly open`
// prints and what the recorder checks a row against.
export function ledger(text) {
  const unreadable = [];
  const found = new Map([...tables(text)].map(([heading, rows]) => {
    const missing = (COLUMNS[heading] ?? []).filter(name => rows.length && !(name in rows[0]));
    if (missing.length) unreadable.push(`## ${heading}: its header has no ${missing.join(' and ')} column, so its ${rows.length} row(s) are read without ${missing.length > 1 ? 'them' : 'it'}`);
    return [heading, rows.map(row => ({ ...Object.fromEntries(missing.map(name => [name, ''])), ...row }))];
  }));
  return { tables: found, unreadable };
}

// openDispatches <dispatch rows> — the dispatches still open: one dispatch is
// one `sent` row under a package, role and name; the rows that follow
// describe the same dispatch, and it is open until a `returned`, `failed`
// or `obsolete` row closes it.
export function openDispatches(dispatches) {
  const dispatch = new Map();
  for (const row of dispatches) {
    const key = `${row.Package}|${row.Role}|${row.Agent}`;
    const state = dispatch.get(key) ?? { open: false, row };
    if (row.Status === 'sent') { state.open = true; state.row = row; }
    if (['returned', 'failed', 'obsolete'].includes(row.Status)) state.open = false;
    dispatch.set(key, state);
  }
  return [...dispatch.values()].filter(state => state.open).map(state => state.row);
}

// changeRows <ledger tables> <change id> — the ledger rows that are the change's:
// dispatches and verdicts by the package identity, repair rounds and finish
// gates by the binding the recorder writes into the note.
export function changeRows(ledger, id) {
  const named = heading => (ledger.get(heading) ?? []).filter(row => row.Package.includes('@') && row.Package.split('@')[0] === id);
  const bound = heading => (ledger.get(heading) ?? []).filter(row => binding(row.Note)?.kind === 'change' && binding(row.Note).id === id);
  return { dispatches: named('Review dispatches'), verdicts: named('Review verdicts'), budget: bound('Repair budget'), gates: bound('Finish gates') };
}

// epoch <cell> — the cell's time in milliseconds; NaN for a cell that is no
// time, which compares with nothing.
export const epoch = cell => Date.parse(String(cell ?? '').trim().replace(/([+-]\d{2})(\d{2})$/, '$1:$2'));

// rework <verdicts> <budget rows> — what came back more than
// once, the entry condition of a retro that repeated rework meets: the
// packages that received a REVISE, the repair rounds and those without
// progress. `signal` holds when two packages or more were revised, or when
// two repair rounds in a row made no progress.
export function rework(verdicts, budget) {
  const revised = new Set(verdicts.filter(row => row.Verdict === 'REVISE').map(row => row.Package));
  let run = 0;
  let longestRun = 0;
  for (const row of budget) {
    run = row.Progress === 'no' ? run + 1 : 0;
    longestRun = Math.max(longestRun, run);
  }
  return {
    revisedPackages: revised.size,
    repairRounds: budget.length,
    roundsWithoutProgress: budget.filter(row => row.Progress === 'no').length,
    longestRunWithoutProgress: longestRun,
    signal: revised.size >= 2 || longestRun >= 2,
  };
}

// repairLimit <verdicts> <dispatches> <budget rows> — the repair limit of the
// implementation guide's step 5, read from the rows: reached when three
// distinct packages each carry a REVISE that stands and none an ACCEPT, or
// when three repair rounds in a row made no progress. A joint review
// (`@ready.`) judges the packages, not a candidate: it is left out. A REVISE
// that a `failed` dispatch row of the same package, role and name follows was
// refuted by evidence and does not stand. `at` is the time of the row that
// reached the limit; `released` is the `released by <text>` of a repair round
// recorded after it. This reading is apart from `rework`: that one counts a
// joint review, for the retro signal, and neither changes the other.
export function repairLimit(verdicts, dispatches, budget) {
  const candidate = verdicts.filter(row => !row.Package.includes('@ready.'));
  const refuted = candidate.filter(row => row.Verdict === 'REVISE' && dispatches.some(sent =>
    sent.Status === 'failed' && sent.Package === row.Package && sent.Role === row.Role && sent.Agent === row.Reviewer &&
    epoch(sent.Time) >= epoch(row.Time)));
  const stands = candidate.filter(row => row.Verdict === 'REVISE' && !refuted.includes(row));
  const accepted = new Set(candidate.filter(row => row.Verdict === 'ACCEPT').map(row => row.Package));
  const live = new Set(stands.map(row => row.Package).filter(name => !accepted.has(name)));
  const seen = new Set();
  let byPackages = '';
  for (const row of stands) {
    if (!live.has(row.Package)) continue;
    seen.add(row.Package);
    if (seen.size >= 3) { byPackages = row.Time; break; }
  }
  let run = 0;
  let longest = 0;
  let byProgress = '';
  for (const row of budget) {
    run = row.Progress === 'no' ? run + 1 : 0;
    longest = Math.max(longest, run);
    if (run >= 3 && !byProgress) byProgress = row.Time;
  }
  const at = [byPackages, byProgress].filter(Boolean).sort((one, other) => epoch(one) - epoch(other))[0] ?? '';
  const release = at ? budget.find(row => epoch(row.Time) >= epoch(at) && /released by [^;]/.test(row.Note)) : null;
  return {
    revised: live.size,
    refuted: refuted.length,
    run: longest,
    reached: Boolean(at),
    at,
    by: byPackages && (!byProgress || epoch(byPackages) <= epoch(byProgress)) ? 'packages' : 'progress',
    released: release ? /released by ([^;]+?)(?:;|$)/.exec(release.Note)[1].trim() : '',
    releasedAt: release?.Time ?? '',
  };
}

// repairLine <limit> — the limit as one line says it.
export function repairLine(limit) {
  if (!limit.reached) return `repair limit: ${limit.revised} of 3 packages revised, none accepted`;
  const why = limit.by === 'packages' ? '3 packages revised, none accepted' : '3 repair rounds in a row without progress';
  return `repair limit: reached ${limit.at}${limit.released ? `, released by ${limit.released}` : `, not released`} (${why})`;
}

function defaultLedger() {
  const root = spawnSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' });
  if (root.status !== 0) throw new Error('不在 Git 仓库中，请指定进度账本文件');
  return path.join(root.stdout.trim(), '.superpowers', 'sdd', 'progress.md');
}

// grouped <rows> <key column> <value column> — for each key, a tally of values.
function grouped(rows, keyColumn, valueColumn) {
  const result = {};
  for (const row of rows) {
    result[row[keyColumn]] ??= {};
    result[row[keyColumn]][row[valueColumn]] = (result[row[keyColumn]][row[valueColumn]] ?? 0) + 1;
  }
  return result;
}

// tally <rows> <column> — how many rows carry each value of a column.
function tally(rows, column) {
  const result = {};
  for (const row of rows) result[row[column]] = (result[row[column]] ?? 0) + 1;
  return result;
}

// nonzero <object> — "ACCEPT 2, REVISE 1"; a zero is left out, none is "none".
function nonzero(counts) {
  const words = Object.entries(counts).filter(([, total]) => total > 0).map(([name, total]) => `${name} ${total}`);
  return words.length ? words.join(', ') : 'none';
}

// summarize <file> [change] — the counts of the ledger, over every row or
// over the rows bound to one change. A row of a dispatch, a verdict, a
// repair round or a finish gate is the change's when its package or its note
// names it. A row the recorder wrote before rows were bound names none: with
// --change it is left out of the counts and counted as unbound; without, it
// is in the counts, and still counted, so that no reading takes it for none.
export function summarize(file, change = '') {
  if (!fs.existsSync(file)) throw new Error(`没有进度账本：${file}`);
  const all = tables(fs.readFileSync(file, 'utf8'));
  const section = heading => all.get(heading) ?? [];
  const names = row => packageChange(row.Package) === change;
  const bound = row => binding(row.Note)?.kind === 'change' && binding(row.Note).id === change;
  const ofChange = (rows, belongs) => (change ? rows.filter(belongs) : rows);
  const unbound = rows => rows.filter(row => !binding(row.Note)).length;
  const dispatches = ofChange(section('Review dispatches'), names);
  const verdicts = ofChange(section('Review verdicts'), names);
  const budget = ofChange(section('Repair budget'), bound);
  const gates = ofChange(section('Finish gates'), bound);

  // A role sent again under one package is a retry of that slot.
  const slots = new Map();
  for (const row of dispatches.filter(row => row.Status === 'sent')) {
    const key = `${row.Package}|${row.Role}`;
    slots.set(key, (slots.get(key) ?? 0) + 1);
  }
  const revised = new Set(verdicts.filter(row => row.Verdict === 'REVISE').map(row => row.Package));
  const accepted = new Set(verdicts.filter(row => row.Verdict === 'ACCEPT').map(row => row.Package));
  // A change's mandates are in its proposal; a mandate without a change is in the ledger.
  const proposal = change ? path.join(path.resolve(file, '..', '..', '..'), 'openspec', 'changes', change, 'proposal.md') : '';
  const mandates = proposal
    ? (fs.existsSync(proposal) ? table(fs.readFileSync(proposal, 'utf8'), 'Mandate')?.rows ?? [] : [])
    : [...section('Mandates'), ...section('Mandate')];
  const again = rework(verdicts, budget);
  return {
    ...(change ? { change } : {}),
    ledger: file,
    mandates: mandates.length,
    unbound: { budget: unbound(section('Repair budget')), gates: unbound(section('Finish gates')) },
    dispatches: {
      sent: dispatches.filter(row => row.Status === 'sent').length,
      returned: dispatches.filter(row => row.Status === 'returned').length,
      failed: dispatches.filter(row => row.Status === 'failed').length,
      obsolete: dispatches.filter(row => row.Status === 'obsolete').length,
      open: openDispatches(dispatches).length,
      retries: [...slots.values()].reduce((sum, sent) => sum + sent - 1, 0),
      byPackage: grouped(dispatches, 'Package', 'Status'),
    },
    verdicts: {
      byValue: Object.fromEntries(['ACCEPT', 'REVISE', 'RECHECK', 'INSUFFICIENT_EVIDENCE']
        .map(value => [value, tally(verdicts, 'Verdict')[value] ?? 0])),
      byPackage: grouped(verdicts, 'Package', 'Verdict'),
      revisedWithoutAcceptance: [...revised].filter(name => !accepted.has(name)),
    },
    repairBudget: {
      rounds: again.repairRounds,
      withProgress: again.repairRounds - again.roundsWithoutProgress,
      withoutProgress: again.roundsWithoutProgress,
      longestRunWithoutProgress: again.longestRunWithoutProgress,
    },
    rework: { revisedPackages: again.revisedPackages, signal: again.signal },
    repairLimit: repairLimit(verdicts, dispatches, budget),
    finishGates: tally(gates, 'Decision'),
  };
}

function render(summary, asJson) {
  if (asJson) return JSON.stringify(summary, null, 2);
  const lines = [`ledger: ${summary.ledger}`];
  if (summary.change) {
    lines.push(`change: ${summary.change}`);
    if (summary.unbound.budget || summary.unbound.gates) {
      lines.push(`outside these counts, written before rows were bound to a change: ${summary.unbound.budget} repair round(s), ${summary.unbound.gates} finish gate(s)`);
    }
  } else {
    lines.push('counts cover every mandate this working tree carried: the ledger is one per tree, not per change');
    if (summary.unbound.budget || summary.unbound.gates) {
      lines.push(`of them, written before rows were bound to a change: ${summary.unbound.budget} repair round(s), ${summary.unbound.gates} finish gate(s)`);
    }
  }
  lines.push(`mandates: ${summary.mandates}`);
  lines.push(`dispatches: ${summary.dispatches.sent} sent, ${summary.dispatches.returned} returned, ${summary.dispatches.failed} failed, ` +
    `${summary.dispatches.obsolete} obsolete, ${summary.dispatches.open} open; retries of a slot: ${summary.dispatches.retries}`);
  for (const [name, status] of Object.entries(summary.dispatches.byPackage)) lines.push(`  ${name}: ${nonzero(status)}`);
  lines.push(`verdicts: ${nonzero(summary.verdicts.byValue)}`);
  for (const [name, verdict] of Object.entries(summary.verdicts.byPackage)) lines.push(`  ${name}: ${nonzero(verdict)}`);
  const unrevised = summary.verdicts.revisedWithoutAcceptance;
  lines.push(`  packages revised without any acceptance: ${unrevised.length}${unrevised.length ? ` (${unrevised.join(', ')})` : ''}`);
  const repair = summary.repairBudget;
  const work = summary.rework;
  lines.push(`repair budget: ${repair.rounds} rounds, ${repair.withProgress} with progress, ${repair.withoutProgress} without; ` +
    `longest run without progress: ${repair.longestRunWithoutProgress}`);
  lines.push(repairLine(summary.repairLimit));
  lines.push(`finish gates: ${nonzero(summary.finishGates)}`);
  lines.push(`retro signal (repeated rework): ${work.signal ? 'yes' : 'no'}; packages revised: ${work.revisedPackages}`);
  return lines.join('\n');
}

if (isMain(import.meta.url)) {
  try {
    const { file, json, change } = options(process.argv.slice(2));
    console.log(render(summarize(file ?? defaultLedger(), change), json));
  } catch (error) {
    console.error(`firefly ledger-summary: ${error.message}`);
    process.exitCode = 2;
  }
}
