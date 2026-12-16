#!/usr/bin/env node
// firefly open — what is not closed in this project, read from its carriers.
//
// Usage: node open.mjs [all] [--root <dir>] [--json] [--brief]
//
// One call lists every open item: the environment the workflow stands on,
// every open change with its mandate, its task items, its ready decision,
// its coverage, its dispatches, its latest verdict and finish gate, every
// open mandate without a change, what was recorded and no longer holds or
// cannot be read, the changes that came back more than once, and the rules a
// retro activated. A change that is closed is named by its id at the end;
// with `all` it gets its line like an open one. This is the executable form
// of the entry rule "check the open mandates first": a controller runs it at
// an entry, on resumption and before a progress report.
//
// The line of a change ends with what the records hold of its delivery, read
// and not judged (gate-checks.mjs): its implementer rows against its task
// groups, how many of them were the controller's own implementation, its
// verifier rows against the observations on the candidate, the Preflight
// section, and its repair limit. A completion recorded with the delivery
// checks off is closed, and says so. An escalation on record that rows of the
// change followed with no decision on record is said as passed.
//
// The command judges no candidate and writes no row. It takes the worktree
// snapshot and the package versions through firefly-snapshot.sh, which is
// the write coverage makes as well: a ref under refs/firefly/snapshots/ and
// loose objects, nothing in the index or the worktree.
//
// --hook <name> is the same reading in a few lines, for the commands every
// entry goes through (firefly-record.sh and firefly-snapshot.sh print it on
// standard error): the check then happens because the command ran. A hook
// that cannot be computed says so in one line and never fails its command.
//
// Exit codes:
//   0  nothing is open, nothing has lapsed and nothing is unreadable
//   1  something is open or has lapsed, a record cannot be read, or the
//      backend, the initialization or the configuration does not hold
//   2  an invalid call, or a project that cannot be read

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { isMain } from './main-entry.mjs';
import { assess, isFile, snapshot, structure, version } from './coverage.mjs';
import { backendStatus } from './upstream-check.mjs';
import { readConfig } from './project-config.mjs';
import { binding, changeRows as rowsOf, epoch, ledger, openDispatches, rework } from './ledger-summary.mjs';
import { accepted, drills, rules } from './lapse.mjs';
import { table } from './markdown.mjs';
import { facts as deliveryFacts, limitText, preflightText, verifiers } from './gate-checks.mjs';
import { activeChangeIds, findProjectRoot, localPath, unfinishedTasks } from './project-paths.mjs';

const SCRIPTS = path.dirname(fileURLToPath(import.meta.url));
// The package the command was started from — where it was invoked, as
// firefly.sh resolves itself — so a scripts folder kept behind a symbolic
// link still finds the references beside the link.
const SKILL_ROOT = path.resolve(path.dirname(process.argv[1] ?? fileURLToPath(import.meta.url)), '..');
const LEDGER = ['.superpowers', 'sdd', 'progress.md'];
const COVERAGE = ['pass', 'fail', 'unverified', 'not-applicable', 'missing', 'stale'];
const HOOKS = ['mandate', 'ready', 'gate', 'snapshot'];
const HELP = `用法：firefly open [all] [--root 目录] [--json] [--brief]
  all     可选。每个活跃变更一行，已关闭的也在内；默认已关闭的只在末尾列出 ID。
  --root  可选。指定项目根，默认从当前目录向上查找本地项目。
  --json  可选。输出 JSON，供脚本和 Agent 读取。
  --brief 可选。不超过 5 行：环境一行、未关闭计数一行、最前面的未关闭项。
只读。列出本项目里尚未关闭的委托与已失效的记录：每个未关闭的变更一行、每条
未闭环的无变更委托一行、失效项、读不出的记录与已激活的复盘规则各一行。变更行的
行尾是记录里的交付事实：实施派发行、控制器自实施数、验证者派发行、Preflight 分类、
修复上限；带 --delivery-checks off 记下的完成显示为 closed with the delivery checks
off。它不裁决任何候选。
退出码：0 无未关闭项、失效项与读不出的记录；1 有未关闭项、失效项、读不出的记录
或环境不符；2 用法或环境错误。
示例：firefly open --root .`;

const last = rows => rows.at(-1) ?? null;
const short = sha => (sha ?? '').slice(0, 12);
// afterGate <row time> <gate row> — whether a row recorded at <row time> is
// read as recorded after the finish gate <gate row>: the change, or the
// mandate, is open again then. The rows carry the second, not the order
// within it: a row recorded in the second of the gate is read as after it,
// because a mandate recorded and closed within one second is the rarer case
// than two rows a fast run wrote in one.
const afterGate = (recorded, gate) => Boolean(gate && epoch(recorded) >= epoch(gate.Time));
const generation = identity => /\.(\d+)$/.exec(identity)?.[1] ?? 'unparsed';

// text <project> <file> — the file's text, '' when there is no such file. A
// path that leaves the project is refused, as everywhere in the runtime.
function text(project, file) {
  if (!fs.existsSync(file)) return '';
  const resolved = localPath(project, file);
  return fs.statSync(resolved).isFile() ? fs.readFileSync(resolved, 'utf8') : '';
}

const ledgerText = project => text(project, path.join(project, ...LEDGER));

function options(args) {
  const shape = { help: { type: 'boolean', short: 'h' }, root: { type: 'string' }, json: { type: 'boolean' }, brief: { type: 'boolean' },
    hook: { type: 'string' }, change: { type: 'string' }, mandate: { type: 'string' }, spec: { type: 'string' },
    tasks: { type: 'string' }, candidate: { type: 'string' }, decision: { type: 'string' } };
  try {
    return parseArgs({ args, options: shape, allowPositionals: true });
  } catch (error) {
    throw new Error(`无效参数：${error.message.split('\n')[0]}。请运行 firefly open --help 查看用法。`);
  }
}

// environment <project|null> — what the workflow stands on: the backend, the
// project's initialization, its configuration and its kept ledger copies.
function environment(project) {
  const backend = backendStatus(SKILL_ROOT);
  const facts = { backend: backend.state === 'OK' ? 'ok' : backend.state.toLowerCase(), backendLine: backend.line,
    openspec: project ? 'initialized' : 'uninitialized', config: 'absent', configError: '', keeps: 0 };
  if (!project) return facts;
  if (fs.existsSync(path.join(project, '.firefly'))) {
    try {
      readConfig(project, path.join(SKILL_ROOT, 'references'));
      facts.config = 'ok';
    } catch (error) {
      facts.config = 'invalid';
      facts.configError = error.message;
    }
  }
  const kept = spawnSync('bash', [path.join(SCRIPTS, 'ledger-keep.sh'), '--list', path.join(project, ...LEDGER)], { cwd: project, encoding: 'utf8' });
  facts.keeps = kept.status === 0 ? kept.stdout.split('\n').filter(line => /^\s+\d+ [0-9a-f]{40,64} /.test(line)).length : 0;
  return facts;
}

// waiting <gate row> — the conditions a gate that decided `wait` waits for,
// each with the evidence its row names.
const waiting = gate => (gate?.Decision === 'wait' ? [...gate.Conditions.matchAll(/([A-Za-z0-9][\w.-]*)=waiting \(evidence: ([^)]*)\)/g)] : [])
  .map(([, id, evidence]) => `${id} (${evidence})`);

// escalation <rows of a change> <mandate row> — an escalation on record that
// the run then passed: its last `escalate` gate row, the rows of the change
// written after it, and no decision on record after it. A decision is a
// mandate row recorded again, a release of the repair limit or a completion.
// The rows carry the second: one written in the second of the gate is not
// read as after it.
function escalation(rows, mandate) {
  const gate = last(rows.gates.filter(row => row.Decision === 'escalate'));
  if (!gate) return null;
  const after = row => epoch(row.Time) > epoch(gate.Time);
  const passed = [...rows.dispatches, ...rows.verdicts, ...rows.budget, ...rows.gates].filter(after);
  const decided = rows.budget.some(row => after(row) && /(?:^|; )released by /.test(row.Note ?? ''))
    || rows.gates.some(row => after(row) && row.Decision === 'complete')
    || (Boolean(mandate) && after(mandate));
  // Nothing followed the escalation: nothing was passed.
  return !passed.length || decided ? null : { at: gate.Time, rows: passed.length };
}

export const escalationText = fact => (fact ? ` escalation_passed: yes — escalate at ${fact.at}, ${fact.rows} row(s) after it, no decision on record` : '');

// change <project> <ledger tables> <drill records> <id> <candidate> — what
// the carriers say about one active change.
export function change(project, ledger, records, id, candidate) {
  const dir = path.join(project, 'openspec', 'changes', id);
  const tasks = text(project, path.join(dir, 'tasks.md'));
  const mandates = table(text(project, path.join(dir, 'proposal.md')), 'Mandate')?.rows ?? [];
  const rows = rowsOf(ledger, id);
  const unticked = tasks ? unfinishedTasks(tasks).length : 0;
  const dispatchesOpen = openDispatches(rows.dispatches).length;
  let coverage = null;
  let coverageNote = '';
  let spec = '';
  let tasksVersion = '';
  if (tasks) {
    try {
      coverage = assess(project, id, candidate);
      spec = coverage.spec;
      tasksVersion = version(snapshot(project, ['--tasks', id], '任务包版本'));
    } catch (error) {
      coverageNote = error.message;
    }
  }
  const newest = last(table(tasks, 'Ready decision')?.rows ?? []);
  const ready = !newest ? 'none'
    : newest.Verdict === 'ACCEPT' && version(newest['Spec version']) === spec && version(newest['Tasks version']) === tasksVersion ? 'accept' : 'historical';
  const verdict = last(rows.verdicts);
  const gate = last(rows.gates);
  const mandate = last(mandates);
  const again = rework(rows.verdicts, rows.budget);
  // What the records hold about the delivery, read and not judged
  // (gate-checks.mjs): the implementer rows against the task groups, the
  // verifier rows against the observations on the candidate, the Preflight
  // section and the repair limit. A completion recorded with its checks off
  // is closed, and says so.
  const delivery = deliveryFacts(project, id, ledger);
  const seen = verifiers(project, id, candidate, rows.dispatches);
  const unchecked = Boolean(gate) && gate.Decision === 'complete' && /(?:^|; )delivery checks off(?:;|$)/.test(gate.Note);
  const drill = last(records.filter(record => record.change === id));
  const stale = [];
  // A record that is there and cannot be compared is said so; one that is
  // compared and differs is said with what it cites.
  if (drill && (!drill.candidate || (spec && !drill.spec))) {
    const unnamed = [!drill.candidate && 'candidate', spec && !drill.spec && 'spec version'].filter(Boolean);
    stale.push(`the drill record names no ${unnamed.join(' and ')}: it cannot be compared with the current ${short(candidate)} and ${spec}`);
  } else if (drill && ((drill.candidate && drill.candidate !== candidate) || (drill.spec && spec && version(drill.spec) !== spec))) {
    stale.push(`the drill record cites candidate ${short(drill.candidate)} and spec version ${version(drill.spec)}, not the current ${short(candidate)} and ${spec}`);
  }
  const acceptance = accepted(project, id, verdict, { candidate, spec, tasks: tasksVersion });
  if (acceptance?.state === 'lapsed') for (const why of acceptance.lapsed) stale.push(`the ${acceptance.package} acceptance no longer holds: ${why}`);
  else if (acceptance?.state === 'unreadable') stale.push(`the ${acceptance.package} acceptance cannot be checked: ${acceptance.why}`);
  // A completion on record for a task package that is gone establishes nothing.
  if (!tasks && rows.gates.length) stale.push('tasks.md is missing: its task items cannot be counted');
  // The change is closed when its last finish gate completed and nothing was
  // recorded after it or left beside it.
  const reopened = Boolean(mandate) && afterGate(mandate.Time, gate);
  const closedByGate = gate?.Decision === 'complete' && !reopened;
  const open = !closedByGate || unticked > 0 || dispatchesOpen > 0 || stale.length > 0;
  const reasons = [];
  if (!mandate) reasons.push('no mandate row');
  else if (reopened) reasons.push(epoch(mandate.Time) === epoch(gate.Time) ? 'a mandate row is as old as the last finish gate, recorded in its second, and is read as newer' : 'a mandate row is newer than the last finish gate');
  else if (!gate) reasons.push('no finish gate on record');
  else if (gate.Decision !== 'complete') reasons.push(`finish gate: ${gate.Decision}`);
  if (unticked) reasons.push(`${unticked} task item(s) unticked`);
  if (ready === 'historical') reasons.push('ready decision historical');
  if (coverage) {
    const left = ['fail', 'unverified', 'not-applicable', 'missing', 'stale'].filter(name => coverage.summary[name]).map(name => `${name} ${coverage.summary[name]}`);
    if (left.length || coverage.errors.length) {
      reasons.push(`coverage: ${[...left, coverage.errors.length ? `${coverage.errors.length} structural error(s)` : ''].filter(Boolean).join(', ')}`);
    }
  } else if (tasks) reasons.push(`coverage: ${coverageNote}`);
  if (dispatchesOpen) reasons.push(`${dispatchesOpen} dispatch(es) not reconciled`);
  // What lapsed is said once, on its own line that follows.
  if (stale.length) reasons.push(`${stale.length} lapsed record(s)`);
  return {
    id, open, mandate: !mandate ? 'none' : closedByGate ? 'closed' : 'open', unticked, ready,
    coverage: coverage?.summary ?? null, dispatchesOpen, verdict: verdict ? `${verdict.Verdict}@${generation(verdict.Package)}` : 'none',
    gate: gate?.Decision ?? 'none', waiting: waiting(gate), rework: again, acceptance: acceptance?.state ?? 'none', stale, reasons,
    retroSignal: again.signal && !isFile(project, path.join(dir, 'retro.md')),
    deliveryChecks: unchecked ? 'off' : 'on',
    implementerRows: `${delivery.implementers.covered}/${delivery.implementers.ticked}`,
    controllerImplemented: delivery.implementers.controller,
    verifierDispatches: `${seen.dispatched}/${seen.observed}`,
    preflight: preflightText(delivery.pre).replace(/^preflight /, ''),
    repairLimit: limitText(delivery.limit),
    escalation: escalation(rows, mandate),
  };
}

// mandateFacts <ledger tables> <finish gates> — every mandate without a change: open until a finish gate bound to it completes, and open again when the mandate is recorded in the second of that gate or after it.
function mandateFacts(ledger, gates) {
  const rows = (ledger.get('Mandates') ?? []).filter(row => row['Mandate id'].trim());
  return [...new Set(rows.map(row => row['Mandate id'].trim()))].map(id => {
    const row = last(rows.filter(item => item['Mandate id'].trim() === id));
    const gate = last(gates.filter(item => binding(item.Note)?.kind === 'mandate' && binding(item.Note).id === id));
    const reopened = afterGate(row.Time, gate);
    return { id, objective: row.Objective, recorded: row.Time, reopened, state: gate?.Decision === 'complete' && !reopened ? 'closed' : 'open', gate: gate?.Decision ?? 'none' };
  });
}

// sweep <project> [without] [candidate] — the open items of the project, from
// its carriers. `without` leaves out the change or the mandate a row is being
// recorded for: a hook lists what else is open. `candidate` is the worktree
// snapshot taken by a caller that has it (firefly resume compares the same
// one with what the records cite).
export function sweep(project, without = {}, candidate = snapshot(project, ['worktree'], '当前候选')) {
  const env = environment(project);
  const progress = ledgerText(project);
  const found = ledger(progress);
  const records = drills(progress);
  const retro = rules(progress);
  const gates = found.tables.get('Finish gates') ?? [];
  const changes = activeChangeIds(project).filter(id => id !== without.change).map(id => change(project, found.tables, records, id, candidate));
  const mandates = mandateFacts(found.tables, gates).filter(item => item.id !== without.mandate);
  const stale = changes.flatMap(item => item.stale.map(what => ({ change: item.id, what })));
  const counts = {
    changes: changes.length,
    open: changes.filter(item => item.open).length,
    dispatchesOpen: changes.reduce((sum, item) => sum + item.dispatchesOpen, 0),
    globalOpen: mandates.filter(item => item.state === 'open').length,
    stale: stale.length,
    rulesActive: retro.active.length,
    unreadableRules: retro.unreadable,
    unreadableTables: found.unreadable.length,
    // Rows written before the recorder bound rows to a change or to a mandate: read, but not told apart.
    unbound: [...gates, ...(found.tables.get('Repair budget') ?? [])].filter(row => !binding(row.Note)).length,
  };
  counts.unreadable = counts.unreadableRules + counts.unreadableTables;
  return { environment: env, counts, changes, mandates, stale, unreadable: found.unreadable, rules: retro,
    holds: env.backend === 'ok' && env.openspec === 'initialized' && env.config !== 'invalid' };
}

// changeLine <change> — its line: why it is open or closed, then its facts.
function changeLine(item) {
  const coverage = item.coverage ? COVERAGE.map(name => `${name}:${item.coverage[name]}`).join(',') : 'unreadable';
  const waits = item.waiting.length ? ` waiting=${item.waiting.join('; ')}` : '';
  const state = item.open ? 'open' : item.deliveryChecks === 'off' ? 'closed with the delivery checks off' : 'closed';
  return `change ${item.id}: ${state} — ${item.reasons.join('; ') || 'nothing open'} | mandate=${item.mandate} unticked=${item.unticked} ready=${item.ready} coverage=${coverage} dispatches_open=${item.dispatchesOpen} verdict=${item.verdict} gate=${item.gate} retro_signal=${item.rework.signal ? 'yes' : 'no'}${waits} implementer_rows=${item.implementerRows} controller_implemented=${item.controllerImplemented} verifier_dispatches=${item.verifierDispatches} preflight=${item.preflight} repair_limit=${item.repairLimit}${escalationText(item.escalation)}`;
}

const retroLine = item => `retro signal: change ${item.id} came back more than once (${item.rework.revisedPackages} package(s) revised, ${item.rework.repairRounds} repair round(s), ${item.rework.roundsWithoutProgress} without progress) and no retro.md records a retro; firefly retro takes the user naming it`;

// itemLines <report> [every change] — one line per item: the changes, the
// open ones only unless `every`; then what lapsed, the open mandates without
// a change, the retro signals, the active rules and what cannot be read.
function itemLines(report, every = false) {
  const lines = report.changes.filter(item => every || item.open).map(changeLine);
  for (const item of report.stale) lines.push(`stale ${item.change}: ${item.what}`);
  for (const item of report.mandates.filter(mandate => mandate.state === 'open')) {
    const why = item.gate === 'none' ? 'no finish gate on record'
      : item.reopened ? 'a mandate row is not older than the last finish gate' : `last finish gate: ${item.gate}`;
    lines.push(`mandate ${item.id}: open — ${why}; recorded ${item.recorded}; ${item.objective}`);
  }
  // A retro is signalled for a change that came back more than once, delivered or not.
  lines.push(...report.changes.filter(item => item.retroSignal).map(retroLine));
  for (const rule of report.rules.active) lines.push(`rule ${rule.id}: active — ${rule.line}`);
  if (report.rules.unreadable) lines.push(`rules: ${report.rules.unreadable} line(s) under ## Retro rules state neither an activation nor a withdrawal`);
  lines.push(...report.unreadable.map(what => `unreadable: ${what}`));
  // What an acceptance was compared by, and what no command compares.
  if (report.changes.some(item => ['holds', 'lapsed'].includes(item.acceptance))) {
    lines.push('acceptances: compared by candidate snapshot, spec version and task package version; the standards sources the briefs name are compared by no command');
  }
  return lines;
}

// render <report> [brief] [all] — the lines of the report; five at most when
// brief.
function render(report, brief = false, all = false) {
  const env = report.environment;
  const counts = report.counts;
  const head = [`env: backend=${env.backend} openspec=${env.openspec} config=${env.config}${env.configError ? ` (${env.configError})` : ''} keeps=${env.keeps}`];
  if (env.openspec === 'uninitialized') return [...head, "open: no OpenSpec project here; firefly init needs the user's request; the workflow does not run it on its own"];
  const summary = `open: changes=${counts.changes} open=${counts.open} dispatches_open=${counts.dispatchesOpen} global_open=${counts.globalOpen} stale=${counts.stale} rules_active=${counts.rulesActive} unreadable_rules=${counts.unreadableRules} unreadable_tables=${counts.unreadableTables} unbound_rows=${counts.unbound}`;
  const items = itemLines(report, all);
  if (brief) return [...head, summary, ...items.slice(0, 3)];
  const closedMandates = report.mandates.filter(item => item.state === 'closed').map(item => item.id);
  const closedChanges = all ? [] : report.changes.filter(item => !item.open).map(item => item.id);
  return [...head, ...(env.backend === 'ok' ? [] : [`env detail: ${env.backendLine}`]), summary, ...items,
    ...(closedMandates.length ? [`closed mandates: ${closedMandates.join(', ')}`] : []),
    ...(closedChanges.length ? [`closed changes: ${closedChanges.join(', ')}`] : [])];
}

// hookSnapshot <project> <candidate> — the active changes whose latest records cite another candidate than the one just taken; nothing when every active change cites this one, because this runs at every snapshot.
function hookSnapshot(project, candidate) {
  const ledgerTables = ledger(ledgerText(project)).tables;
  const drifts = [];
  for (const id of activeChangeIds(project)) {
    const observation = last(table(text(project, path.join(project, 'openspec', 'changes', id, 'verification.md')), 'Observations')?.rows ?? []);
    if (observation?.Candidate?.trim() && observation.Candidate.trim() !== candidate) {
      drifts.push(`drift: change ${id} — its latest observation was made on candidate ${short(observation.Candidate)}, not this one`);
    }
    const verdict = last(rowsOf(ledgerTables, id).verdicts);
    const identity = verdict && /^.+@([0-9a-f]{12})\.\d+$/.exec(verdict.Package);
    if (identity && identity[1] !== short(candidate)) drifts.push(`drift: change ${id} — the verdict ${verdict.Verdict} stands on candidate ${identity[1]}, not this one`);
  }
  return drifts.slice(0, 4);
}

// hookGate <project> <values> — beside a finish-gate row: the task items
// still unticked, and whether the change came back more than once.
function hookGate(project, values) {
  if (!values.change) return [`gate: mandate ${values.mandate} decision=${values.decision}`];
  const id = values.change;
  const tasks = text(project, path.join(project, 'openspec', 'changes', id, 'tasks.md'));
  const unticked = tasks ? unfinishedTasks(tasks).length : 0;
  const rows = rowsOf(ledger(ledgerText(project)).tables, id);
  const work = rework(rows.verdicts, rows.budget);
  const lines = [`gate: ${id} decision=${values.decision} unticked=${unticked}${values.decision === 'complete' && unticked ? ` — a completion with ${unticked} task item(s) unticked` : ''} retro-signal=${work.signal ? 'yes' : 'no'}`];
  if (work.signal) {
    const recorded = isFile(project, path.join(project, 'openspec', 'changes', id, 'retro.md'));
    lines.push(`retro: the change came back more than once (${work.revisedPackages} package(s) revised, ${work.repairRounds} repair round(s), ${work.roundsWithoutProgress} without progress)${recorded ? '; retro.md records a retro' : ' and no retro.md records a retro; firefly retro takes the user naming it'}`);
  }
  return lines;
}

// hook <values> <project|null> — the few lines a mandatory command prints
// beside its own work. Never more than five.
function hook(values, project) {
  if (!project) return values.hook === 'snapshot' ? [] : ["open: no OpenSpec project here, so nothing is listed; firefly init needs the user's request; the workflow does not run it on its own"];
  if (values.hook === 'mandate') return render(sweep(project, { change: values.change, mandate: values.mandate }), true);
  if (values.hook === 'ready') {
    const { spec, errors, warnings } = structure(project, values.change);
    const tasks = version(snapshot(project, ['--tasks', values.change], '任务包版本'));
    const same = version(values.spec ?? '') === spec && version(values.tasks ?? '') === tasks;
    return [`package: recorded ${values.spec}/${values.tasks}; current ${spec}/${tasks} — ${same ? 'the same' : 'DIFFERENT: this decision is historical the moment it is written'}`,
      `structure: errors=${errors.length} warnings=${warnings.length}`,
      ...errors.slice(0, 3).map(finding => `structure ${finding.code} ${finding.source}: ${finding.message}`)];
  }
  if (values.hook === 'snapshot') {
    if (!values.candidate) throw new Error('--hook snapshot needs --candidate');
    return hookSnapshot(project, values.candidate);
  }
  return hookGate(project, values);
}

// nothing — the report of a directory that holds no OpenSpec project.
const nothing = () => ({ environment: environment(null), counts: {}, changes: [], mandates: [], stale: [], unreadable: [], rules: { active: [], unreadable: 0 } });

function main() {
  // positionals is parseArgs' own: what was given that is no option.
  const { values, positionals } = options(process.argv.slice(2));
  if (values.help) {
    console.log(HELP);
    return 0;
  }
  if (values.root === '') throw new Error('--root 需要项目根目录。');
  const project = findProjectRoot(values.root);
  if (values.hook !== undefined) {
    if (positionals.length) throw new Error('--hook 不接受位置参数。');
    if (!HOOKS.includes(values.hook)) throw new Error(`未知的 --hook：${values.hook}`);
    try {
      const lines = hook(values, project);
      if (lines.length) console.log(lines.join('\n'));
    } catch (error) {
      console.log(`open: unavailable: ${error instanceof Error ? error.message : String(error)}`);
    }
    return 0;
  }
  if (positionals.some(name => name !== 'all') || positionals.length > 1) {
    throw new Error(`无效参数：${positionals.join(' ')}。请运行 firefly open --help 查看用法。`);
  }
  if (project === null) {
    console.log(render(nothing()).join('\n'));
    return 1;
  }
  const report = sweep(project);
  const { environment: env, counts, holds } = report;
  const exit = holds && !counts.open && !counts.globalOpen && !counts.stale && !counts.unreadable ? 0 : 1;
  if (values.json) {
    console.log(JSON.stringify({ environment: env, counts, changes: report.changes, mandates: report.mandates, stale: report.stale,
      unreadable: report.unreadable, rules: report.rules, exit }, null, 2));
  } else {
    console.log(render(report, values.brief, positionals.includes('all')).join('\n'));
  }
  return exit;
}

if (isMain(import.meta.url)) {
  try {
    process.exitCode = main();
  } catch (error) {
    console.error(`firefly open: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 2;
  }
}
