import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

// Summaries of the progress ledger for a retro: what the append-only tables
// of .superpowers/sdd/progress.md hold, counted. The ledger is one per
// working tree, not one per change, so these are the counts of every mandate
// the tree carried; a retro states that beside them.
//
// Usage: node ledger-summary.mjs [<progress.md>] [--json]
// Without a file the ledger of the Git working tree is read. Exit 2 when
// there is no such ledger.

const args = process.argv.slice(2);
const json = args.includes('--json');
const named = args.filter(arg => arg !== '--json');
if (named.length > 1) {
  console.error('用法：node ledger-summary.mjs [<progress.md>] [--json]');
  process.exitCode = 2;
} else {
  try {
    console.log(render(summarize(named[0] ?? defaultLedger()), json));
  } catch (error) {
    console.error(`firefly ledger-summary: ${error.message}`);
    process.exitCode = 2;
  }
}

function defaultLedger() {
  const root = spawnSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' });
  if (root.status !== 0) throw new Error('不在 Git 仓库中，请指定进度账本文件');
  return path.join(root.stdout.trim(), '.superpowers', 'sdd', 'progress.md');
}

// cells <row> — the cells of one Markdown table row, `\|` restored.
function cells(row) {
  return row.replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/).map(cell => cell.trim().replace(/\\\|/g, '|'));
}

// tables <text> — the data rows of every table, by the section they sit in.
// A row is read through the table's own header, so a column is found by name.
function tables(text) {
  const found = new Map();
  let section = '';
  let columns = null;
  for (const line of text.split(/\r?\n/)) {
    if (/^## /.test(line)) {
      section = line.slice(3).trim();
      columns = null;
      continue;
    }
    if (!section || !line.startsWith('|')) continue;
    const row = cells(line);
    if (!columns) {
      columns = row;
      continue;
    }
    if (row.every(cell => /^:?-+:?$/.test(cell))) continue;
    if (!found.has(section)) found.set(section, []);
    found.get(section).push(Object.fromEntries(columns.map((name, index) => [name, row[index] ?? ''])));
  }
  return found;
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
function nonzero(tally) {
  const words = Object.entries(tally).filter(([, total]) => total > 0).map(([name, total]) => `${name} ${total}`);
  return words.length ? words.join(', ') : 'none';
}

function summarize(file) {
  if (!fs.existsSync(file)) throw new Error(`没有进度账本：${file}`);
  const table = heading => tables(fs.readFileSync(file, 'utf8')).get(heading) ?? [];
  const dispatches = table('Review dispatches');
  const verdicts = table('Review verdicts');
  const budget = table('Repair budget');
  const gates = table('Finish gates');

  // One dispatch is one `sent` row under a package, role and name; the rows
  // that follow describe the same dispatch. A dispatch whose last row is
  // neither returned, failed nor obsolete is still open.
  const dispatch = new Map();
  for (const row of dispatches) {
    const key = `${row.Package}|${row.Role}|${row.Agent}`;
    const state = dispatch.get(key) ?? { open: false };
    if (row.Status === 'sent') state.open = true;
    if (['returned', 'failed', 'obsolete'].includes(row.Status)) state.open = false;
    dispatch.set(key, state);
  }
  // A role sent again under one package is a retry of that slot.
  const slots = new Map();
  for (const row of dispatches.filter(row => row.Status === 'sent')) {
    const key = `${row.Package}|${row.Role}`;
    slots.set(key, (slots.get(key) ?? 0) + 1);
  }
  const verdictValues = ['ACCEPT', 'REVISE', 'RECHECK', 'INSUFFICIENT_EVIDENCE'];
  const revised = new Set(verdicts.filter(row => row.Verdict === 'REVISE').map(row => row.Package));
  const accepted = new Set(verdicts.filter(row => row.Verdict === 'ACCEPT').map(row => row.Package));
  // Automatic repair stops at three consecutive rounds with no progress.
  let run = 0;
  let longestRun = 0;
  for (const row of budget) {
    run = row.Progress === 'no' ? run + 1 : 0;
    longestRun = Math.max(longestRun, run);
  }
  return {
    ledger: file,
    mandates: table('Mandates').length + table('Mandate').length,
    dispatches: {
      sent: dispatches.filter(row => row.Status === 'sent').length,
      returned: dispatches.filter(row => row.Status === 'returned').length,
      failed: dispatches.filter(row => row.Status === 'failed').length,
      obsolete: dispatches.filter(row => row.Status === 'obsolete').length,
      open: [...dispatch.values()].filter(state => state.open).length,
      retries: [...slots.values()].reduce((sum, sent) => sum + sent - 1, 0),
      byPackage: grouped(dispatches, 'Package', 'Status'),
    },
    verdicts: {
      byValue: Object.fromEntries(verdictValues.map(value => [value, tally(verdicts, 'Verdict')[value] ?? 0])),
      byPackage: grouped(verdicts, 'Package', 'Verdict'),
      revisedWithoutAcceptance: [...revised].filter(name => !accepted.has(name)),
    },
    repairBudget: {
      rounds: budget.length,
      withProgress: budget.filter(row => row.Progress === 'yes').length,
      withoutProgress: budget.filter(row => row.Progress === 'no').length,
      longestRunWithoutProgress: longestRun,
    },
    finishGates: tally(gates, 'Decision'),
  };
}

function render(summary, asJson) {
  if (asJson) return JSON.stringify(summary, null, 2);
  const lines = [
    `ledger: ${summary.ledger}`,
    'counts cover every mandate this working tree carried: the ledger is one per tree, not per change',
    `mandates: ${summary.mandates}`,
    `dispatches: ${summary.dispatches.sent} sent, ${summary.dispatches.returned} returned, ${summary.dispatches.failed} failed, ` +
      `${summary.dispatches.obsolete} obsolete, ${summary.dispatches.open} open; retries of a slot: ${summary.dispatches.retries}`,
  ];
  for (const [name, status] of Object.entries(summary.dispatches.byPackage)) lines.push(`  ${name}: ${nonzero(status)}`);
  lines.push(`verdicts: ${nonzero(summary.verdicts.byValue)}`);
  for (const [name, verdict] of Object.entries(summary.verdicts.byPackage)) lines.push(`  ${name}: ${nonzero(verdict)}`);
  const unrevised = summary.verdicts.revisedWithoutAcceptance;
  lines.push(`  packages revised without any acceptance: ${unrevised.length}${unrevised.length ? ` (${unrevised.join(', ')})` : ''}`);
  const repair = summary.repairBudget;
  lines.push(`repair budget: ${repair.rounds} rounds, ${repair.withProgress} with progress, ${repair.withoutProgress} without; ` +
    `longest run without progress: ${repair.longestRunWithoutProgress}`);
  lines.push(`finish gates: ${nonzero(summary.finishGates)}`);
  return lines.join('\n');
}
