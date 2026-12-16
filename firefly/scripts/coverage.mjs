#!/usr/bin/env node
// firefly coverage — read the scenario map of a change against its observation
// records and say, for every row of the map, whether the check it names was
// observed on the current candidate under the current spec version.
//
// Usage: node coverage.mjs <change-id> [--root <dir>] [--json]
//
// The command writes nothing. The candidate and the spec version are what
// firefly-snapshot.sh prints (its ref under refs/firefly/snapshots/ is the
// snapshot's own write); the map is the table under `## Scenario map` of
// tasks.md; the observations are the table under `## Observations` of
// verification.md. A table is read through its own header, so a column is
// found by name, whatever its order, and CRLF line endings are tolerated.
//
// A row of the map is
//   pass | fail | unverified | not-applicable
//       the status of the last observation of that scenario × check made on
//       the current candidate under the current spec version (a status outside
//       these four is shown as it reads and counted as unverified);
//   missing   no observation of it at all;
//   stale     observations exist, but none on the current candidate and spec
//       version, or the row cites a spec version that is no longer current.
//
// Exit codes:
//   0  no structural error and every row is pass
//   1  a structural error (E1..E7), or a row that is not pass
//   2  usage or environment error

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { isMain } from './main-entry.mjs';
import { parseArgs } from 'node:util';
import { cells, table } from './markdown.mjs';
import { activeChangeIds, localPath, projectRoot } from './project-paths.mjs';

const SNAPSHOT = fileURLToPath(new URL('./firefly-snapshot.sh', import.meta.url));
const STATUSES = ['pass', 'fail', 'unverified', 'not-applicable'];
const VERIFIERS = ['implementer', 'verifier'];
export const MAP_COLUMNS = ['Scenario', 'Check', 'Task', 'Verifier', 'Expected', 'Observed at', 'Candidate', 'Spec version'];
export const OBSERVATION_COLUMNS = ['Scenario', 'Check', 'Candidate', 'Spec', 'Observer', 'Status'];
// `TBD`, `TODO`, `xxx`, or a `<placeholder>` in angle brackets.
const PLACEHOLDER = /\b(?:TBD|TODO|xxx)\b|<[A-Za-z][^<>]*>/;
const HELP = `用法：firefly coverage <变更ID> [--root 目录] [--json]
  变更ID  必填。要检查的活跃变更。用 firefly list 查询 ID。
  --root  可选。指定项目根，默认从当前目录向上查找本地项目。
  --json  可选。输出 JSON，供脚本和 Agent 读取。
逐行比对 tasks.md 的 ## Scenario map 与 verification.md 的 ## Observations：
每行给出 pass / fail / unverified / not-applicable、MISSING（从未观察）或
STALE（只在旧候选或旧规格版本上观察过）。结构错误以 E 开头，警告以 W 开头。
退出码：0 无错误且每行都是 pass；1 有错误或任一行不是 pass；2 用法或环境错误。
示例：firefly coverage export（export 是示例变更 ID）`;

// filled <columns> <rows> — the rows with every column of the list present:
// a table whose header lacks one is read, and its lack reported, not crashed on.
const filled = (columns, rows) => rows.map(row =>
  Object.fromEntries([...columns.map(name => [name, '']), ...Object.entries(row)]));

// The stable ID inside a Scenario cell: `S-003 (retrieval)` is S-003.
const scenarioId = cell => /\bS-\d+\b/.exec(cell)?.[0] ?? '';
// A Check cell without its `non-replayable` marker.
const checkName = cell => cell.replace(/\s+non-replayable\s*$/i, '').trim();
// A spec version without the `spec:` the recorder writes before it and the
// `wt:` that marks uncommitted files: versions are compared without them. A
// cell a table does not hold reads as no version, which equals none.
export const version = cell => String(cell ?? '').trim().replace(/^(?:spec:)?(?:wt:)?/, '');
const role = observer => /^[a-z]+:/.exec(observer)?.[0].slice(0, -1) ?? '';
const key = (scenario, check) => `${scenario || '(no S-id)'} / ${check || '(no check)'}`;
const short = sha => sha.slice(0, 12);

// taskGroups <tasks.md> — each `## N. <Name>` heading with the S-ids on the
// group's `Scenarios:` line, in file order.
function taskGroups(text) {
  const groups = [];
  let group = null;
  for (const line of text.split(/\r?\n/)) {
    const heading = /^##\s+(\d+)\.\s*\S/.exec(line);
    if (heading) {
      group = { number: String(Number(heading[1])), scenarios: [] };
      groups.push(group);
    } else if (/^##\s/.test(line)) group = null;
    else if (group) {
      const field = /^Scenarios:[ \t]*(.*)$/.exec(line);
      if (field) group.scenarios = [...field[1].matchAll(/\bS-\d+\b/g)].map(match => match[0]);
    }
  }
  return groups;
}

// Every spec.md below <directory>, at any depth.
function specFiles(directory) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const file = path.join(directory, entry.name);
    return entry.isDirectory() ? specFiles(file) : entry.name === 'spec.md' ? [file] : [];
  });
}

// The project's files are read through localPath: a path that leaves the
// project is refused, as every command of the runtime refuses it.
function entry(project, file) {
  return fs.existsSync(file) ? localPath(project, file) : '';
}
export const read = (project, file) => fs.readFileSync(entry(project, file), 'utf8');
export const isFile = (project, file) => Boolean(entry(project, file)) && fs.statSync(entry(project, file)).isFile();
const isDirectory = (project, file) => Boolean(entry(project, file)) && fs.statSync(entry(project, file)).isDirectory();

// scenarioIds <project> <specs directory> — the S-id of every `#### Scenario:`
// heading of the spec package.
function scenarioIds(project, directory) {
  const ids = new Set();
  for (const file of specFiles(directory)) {
    for (const line of read(project, file).split(/\r?\n/)) {
      const id = /^####\s+Scenario:.*\((S-\d+)\)/.exec(line)?.[1];
      if (id) ids.add(id);
    }
  }
  return ids;
}

// snapshot <project> <args> <what> — the one line firefly-snapshot.sh prints,
// or an error that names what could not be taken. A worktree snapshot taken
// here is one step of a command that reports the same comparison in its own
// lines (stale rows, stale items): the lines the snapshot would print beside
// itself are turned off, since they would go where nobody reads them.
export function snapshot(project, args, what) {
  const env = args[0] === 'worktree' ? { ...process.env, FIREFLY_SNAPSHOT_HOOK: 'off' } : process.env;
  const result = spawnSync('bash', [SNAPSHOT, ...args], { cwd: project, encoding: 'utf8', env });
  if (result.error) throw new Error(`取不到${what}：无法运行 firefly-snapshot.sh（${result.error.message}）`);
  if (result.status !== 0) throw new Error(`取不到${what}：${(result.stderr || result.stdout).trim()}`);
  return result.stdout.trim();
}

// inspect <map table> <spec ids> <task groups> <spec> — the structural
// findings of the map: E1..E7 and W1.
function inspect(map, specIds, groups, spec) {
  const errors = [];
  const warnings = [];
  const finding = (list, code, message) => list.push({ code, source: 'map', message });
  const rows = map?.rows ?? [];
  if (!map) {
    finding(errors, 'E3', 'tasks.md has no table under ## Scenario map');
  } else {
    const lacking = MAP_COLUMNS.filter(name => !map.columns.includes(name));
    if (lacking.length) finding(errors, 'E3', `the header of the map lacks column(s): ${lacking.join(', ')}`);
  }

  const mapped = new Set(rows.map(row => scenarioId(row.Scenario)));
  for (const id of specIds) {
    if (!mapped.has(id)) finding(errors, 'E1', `${id}: the specs carry this scenario but the map has no row for it`);
  }
  for (const row of rows) {
    const name = key(scenarioId(row.Scenario), checkName(row.Check));
    const scenario = scenarioId(row.Scenario);
    if (!specIds.has(scenario)) {
      finding(errors, 'E2', scenario ? `${name}: scenario ${scenario} is not in the specs`
        : `${name}: the Scenario cell carries no S-id`);
    }
    const empty = MAP_COLUMNS.slice(1).filter(column => !row[column].trim());
    if (empty.length) finding(errors, 'E3', `${name}: empty cell(s): ${empty.join(', ')}`);
    const verifier = row.Verifier.trim();
    if (verifier && !VERIFIERS.includes(verifier)) {
      finding(errors, 'E4', `${name}: Verifier "${verifier}" is neither implementer nor verifier`);
    }
    const observedAt = row['Observed at'].trim();
    if (observedAt && !/\bintegrated\b/i.test(observedAt)) {
      finding(errors, 'E5', `${name}: Observed at "${observedAt}" lacks integrated`);
    }
    if (row['Spec version'].trim() && version(row['Spec version']) !== spec) {
      finding(errors, 'E6', `${name}: Spec version ${row['Spec version'].trim()} is not the current ${spec}`);
    }
    for (const column of MAP_COLUMNS) {
      const placeholder = PLACEHOLDER.exec(row[column]);
      if (placeholder) finding(warnings, 'W1', `${name}: placeholder in ${column}: "${placeholder[0]}"`);
    }
  }

  const numbers = new Set(groups.map(group => group.number));
  const taskNumber = cell => (/^\d+$/.test(cell.trim()) ? String(Number(cell.trim())) : '');
  for (const row of rows) {
    // An empty Task cell is E3 already.
    if (row.Task.trim() && !numbers.has(taskNumber(row.Task))) {
      const name = key(scenarioId(row.Scenario), checkName(row.Check));
      finding(errors, 'E7', `${name}: Task "${row.Task.trim()}" is not a task group of tasks.md`);
    }
  }
  // Both directions: what a group lists under `Scenarios:` against the rows
  // of the map that name it.
  for (const group of groups) {
    const listed = new Set(group.scenarios);
    const named = new Set(rows.filter(row => taskNumber(row.Task) === group.number).map(row => scenarioId(row.Scenario)));
    const except = (one, other) => [...one].filter(id => !other.has(id));
    const unmapped = except(listed, named);
    const unlisted = except(named, listed);
    if (unmapped.length) {
      finding(errors, 'E7', `task ${group.number}: Scenarios: lists ${unmapped.join(', ')} but no row of the map names task ${group.number}`);
    }
    if (unlisted.length) {
      finding(errors, 'E7', `task ${group.number}: rows of the map name ${unlisted.join(', ')} but Scenarios: does not list ${unlisted.length > 1 ? 'them' : 'it'}`);
    }
  }
  return { errors, warnings };
}

// norm <cell> — a Scenario cell as two of them are compared: the ends trimmed
// and runs of whitespace collapsed.
const norm = cell => String(cell ?? '').replace(/\s+/g, ' ').trim();

// cover <map rows> <observation rows> <candidate> <spec> — one result per map
// row in file order, and the warnings W2, W3 and W4. An observation pairs with
// the map row whose Scenario cell it repeats, as `S-004 (strict)` repeats
// `S-004 (strict)`. An observation written as the bare ID pairs with a row
// that has that scenario and check to itself in the map. Where rows share
// them — branches of one scenario on one check — a bare ID stands for none of
// them: each row is observed by its own cell, and W4 names the group.
function cover(map, observations, candidate, spec) {
  const warnings = [];
  const warn = (code, source, message) => warnings.push({ code, source, message });
  const observed = observations.map(row => ({
    cell: norm(row.Scenario), scenario: scenarioId(row.Scenario), check: checkName(row.Check), candidate: row.Candidate.trim(),
    spec: version(row.Spec), observer: row.Observer.trim(), status: row.Status.trim(),
  }));
  const base = (scenario, check) => `${scenario}|${check}`;
  const groups = new Map();
  for (const row of map) {
    const k = base(scenarioId(row.Scenario), checkName(row.Check));
    groups.set(k, (groups.get(k) ?? 0) + 1);
  }
  for (const [k, count] of groups) {
    if (count > 1) {
      const [scenario, check] = k.split('|');
      warn('W4', 'map', `${key(scenario, check)}: ${count} rows of the map share this scenario and check; each is observed by its own Scenario cell, and an observation written as the bare ID stands for none of them`);
    }
  }
  const paired = new Set();
  const rows = map.map(row => {
    const scenario = scenarioId(row.Scenario);
    const check = checkName(row.Check);
    const cell = norm(row.Scenario);
    const pairsWith = o => o.scenario === scenario && o.check === check
      && (o.cell === cell || (o.cell === scenario && groups.get(base(scenario, check)) === 1));
    const found = observed.filter(o => { if (pairsWith(o)) { paired.add(o); return true; } return false; });
    // A row that cites another spec version makes every observation of it
    // historical, whatever candidate it was made on.
    const current = version(row['Spec version']) === spec
      ? found.filter(o => o.candidate === candidate && o.spec === spec) : [];
    const latest = current.at(-1);
    const earlier = found.at(-1) ?? null;
    const status = !found.length ? 'missing' : !latest ? 'stale' : latest.status;
    const last = status === 'stale' && earlier
      ? { scenario: earlier.scenario, check: earlier.check, candidate: earlier.candidate, spec: earlier.spec, observer: earlier.observer, status: earlier.status }
      : null;
    if (latest && role(latest.observer) !== row.Verifier.trim()) {
      const named = row.Verifier.trim() || 'no';
      warn('W2', 'map', `${key(scenario, check)}: observed by ${latest.observer}, the map names ${named} verifier`);
    }
    return { scenario, check, cell, task: row.Task.trim(), verifier: row.Verifier.trim(), status,
      observer: latest?.observer ?? null, last };
  });
  // An observation that pairs with no row is an orphan: a check the map does
  // not name, a label spelled another way, or a bare ID where the rows branch.
  for (const o of observed) {
    if (!paired.has(o)) warn('W3', 'obs', `${key(o.cell || o.scenario, o.check)}: orphan, no row of the map names it (${o.status} by ${o.observer})`);
  }
  return { rows, warnings };
}

function render(report) {
  const lines = [`coverage: ${report.change}  candidate ${short(report.candidate)}  spec ${report.spec}`];
  for (const finding of [...report.errors, ...report.warnings]) {
    lines.push(`${finding.code[0]} ${finding.source}: ${finding.message}`);
  }
  // A column is padded to its width and always followed by two spaces, so a
  // value longer than its width still stands apart from the next.
  const column = (text, width) => (text.length < width ? text.padEnd(width) : text) + '  ';
  for (const row of report.rows) {
    const lead = column(`${row.cell || row.scenario} / ${row.check}`, 22) + column(`task ${row.task}`, 10) + column(row.verifier, 11);
    const tail = row.status === 'missing' ? 'MISSING'
      : row.status === 'stale' ? `STALE  (last: ${row.last.status} on candidate ${short(row.last.candidate)}, spec ${row.last.spec})`
      : `${row.status}   by ${row.observer}`;
    lines.push(lead + tail);
  }
  const s = report.summary;
  lines.push(`summary: rows=${s.rows} pass=${s.pass} fail=${s.fail} unverified=${s.unverified} not-applicable=${s['not-applicable']} ` +
    `missing=${s.missing} stale=${s.stale} errors=${s.errors} warnings=${s.warnings}`);
  return lines.join('\n');
}

function options(args) {
  const shape = { help: { type: 'boolean', short: 'h' }, root: { type: 'string' }, json: { type: 'boolean' } };
  try {
    return parseArgs({ args, options: shape, allowPositionals: true });
  } catch (error) {
    throw new Error(`无效参数：${error.message.split('\n')[0]}。请运行 firefly coverage --help 查看用法。`);
  }
}

// changeFiles <project> <change id> — the change's tasks.md and specs
// directory, each refused when the change does not carry it.
function changeFiles(project, id) {
  const tasksFile = path.join(project, 'openspec', 'changes', id, 'tasks.md');
  const specsDir = path.join(project, 'openspec', 'changes', id, 'specs');
  if (!isFile(project, tasksFile)) throw new Error(`变更 ${id} 缺少 tasks.md：${path.relative(project, tasksFile)}`);
  if (!isDirectory(project, specsDir)) throw new Error(`变更 ${id} 缺少 specs 目录：${path.relative(project, specsDir)}`);
  return { tasksFile, specsDir };
}

// structural <project> <change id> <tasks.md> <spec> — E1..E7 and W1 of the
// scenario map as it reads now.
function structural(project, id, tasks, spec) {
  const specsDir = path.join(project, 'openspec', 'changes', id, 'specs');
  const found = table(tasks, 'Scenario map');
  const map = found && { columns: found.columns, rows: filled(MAP_COLUMNS, found.rows) };
  return inspect(map, scenarioIds(project, specsDir), taskGroups(tasks), spec);
}

// structure <project> <change id> — the structural findings of the change's
// scenario map alone, against the current spec version: what a task package
// can be checked by before any observation exists.
export function structure(project, id) {
  const { tasksFile } = changeFiles(project, id);
  const spec = version(snapshot(project, ['--spec', id], '规格版本'));
  return { spec, ...structural(project, id, read(project, tasksFile), spec) };
}

// assess <project> <change id> [candidate] — the report of one change: the
// structural findings, one result per row of its scenario map and the
// summary. <candidate> is the worktree snapshot when the caller already has
// it; it is taken otherwise.
export function assess(project, id, candidate) {
  const { tasksFile, specsDir } = changeFiles(project, id);
  const tree = candidate ?? snapshot(project, ['worktree'], '当前候选');
  if (!/^[0-9a-f]{40}(?:[0-9a-f]{24})?$/.test(tree)) throw new Error(`取不到当前候选：firefly-snapshot.sh 输出 ${tree}`);
  const printed = snapshot(project, ['--spec', id], '规格版本');
  const spec = version(printed);
  if (!/^[0-9a-f]{12}$/.test(spec)) throw new Error(`取不到规格版本：firefly-snapshot.sh 输出 ${printed}`);

  const tasks = read(project, tasksFile);
  const verification = path.join(project, 'openspec', 'changes', id, 'verification.md');
  const recorded = isFile(project, verification) ? table(read(project, verification), 'Observations')?.rows ?? [] : [];
  const found = table(tasks, 'Scenario map');
  const map = found && { columns: found.columns, rows: filled(MAP_COLUMNS, found.rows) };
  const { errors, warnings: structuralWarnings } = structural(project, id, tasks, spec);
  const covered = cover(map?.rows ?? [], filled(OBSERVATION_COLUMNS, recorded), tree, spec);
  const warnings = [...structuralWarnings, ...covered.warnings];
  const rows = covered.rows;
  // A status outside the four of the contract counts as unverified.
  const counted = status => (STATUSES.concat(['missing', 'stale']).includes(status) ? status : 'unverified');
  const tally = status => rows.filter(row => counted(row.status) === status).length;
  return {
    change: id, candidate: tree, spec, errors, warnings, rows,
    summary: {
      rows: rows.length, pass: tally('pass'), fail: tally('fail'), unverified: tally('unverified'),
      'not-applicable': tally('not-applicable'), missing: tally('missing'), stale: tally('stale'),
      errors: errors.length, warnings: warnings.length,
    },
  };
}

function main() {
  const { values, positionals } = options(process.argv.slice(2));
  if (values.help) {
    console.log(HELP);
    return 0;
  }
  if (positionals.length !== 1) throw new Error('请指定一个变更 ID（用 firefly list 查询），或运行 firefly coverage --help 查看用法。');
  if (values.root === '') throw new Error('--root 需要项目根目录。');
  const [id] = positionals;
  if (!/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(id) || id === 'archive') throw new Error(`变更 ID 无效：${id}`);
  const project = projectRoot(values.root);
  if (!activeChangeIds(project).includes(id)) throw new Error(`未找到活跃变更：${id}`);
  const report = assess(project, id);
  console.log(values.json ? JSON.stringify(report, null, 2) : render(report));
  return report.errors.length || report.rows.some(row => row.status !== 'pass') ? 1 : 0;
}

if (isMain(import.meta.url)) {
  try {
    process.exitCode = main();
  } catch (error) {
    console.error(`firefly coverage: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 2;
  }
}
