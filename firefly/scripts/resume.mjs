#!/usr/bin/env node
// firefly resume — what a controller has to rebuild after a compaction, read
// from the carriers in one call.
//
// Usage: node resume.mjs [change-id] [--root <dir>] [--json]
//
// One call prints what the resumption steps of firefly-implement and
// firefly-context used to read carrier by carrier: the mandate, the ready
// decision, the candidate state with the records it is read from, the
// candidate present against the candidates the records name, what is open,
// what a `complete` decision would be refused for now, and the capability and
// the section the next step is in. The state is read from the records; where
// they do not settle it, the line says `undetermined` and what is missing,
// and nothing is guessed. What follows a completion (`rolling-out`, `live`,
// `archived`) is read by firefly-archive, not here.
//
// The task groups and their dependencies are not parsed again: the next line
// names `firefly tasks`, and the controller reads the task record.
//
// The command judges no candidate and writes no row. As `firefly open` does,
// it takes the worktree snapshot and the package versions through
// firefly-snapshot.sh: a ref under refs/firefly/snapshots/ and loose objects,
// nothing in the index or the worktree.
//
// Exit codes, as `firefly open`:
//   0  the change is closed and nothing of it has lapsed or cannot be read
//   1  something is open, has lapsed or cannot be read, or the environment
//      does not hold
//   2  an invalid call, a change that is not active, or a project that
//      cannot be read

import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { parseArgs } from 'node:util';
import { isMain } from './main-entry.mjs';
import { isFile, read, snapshot, version } from './coverage.mjs';
import { table } from './markdown.mjs';
import { changeRows, epoch, ledger } from './ledger-summary.mjs';
import { accepted } from './lapse.mjs';
import { deliveryChecks, facts as deliveryFacts, preflightRefusals } from './gate-checks.mjs';
import { findProjectRoot } from './project-paths.mjs';
import { escalationText, sweep } from './open.mjs';

const LEDGER = ['.superpowers', 'sdd', 'progress.md'];
const HELP = `用法：firefly resume [变更ID] [--root 目录] [--json]
  变更ID  可选。省略时取唯一未关闭的变更；没有或有多个时说明并退出。
  --root  可选。指定项目根，默认从当前目录向上查找本地项目。
  --json  可选。输出 JSON，供脚本和 Agent 读取。
只读。模型压缩后要重新推导的内容一次从载体读出：委托、就绪决定、候选状态及其依据、
在场候选与记录所指候选的比较（Preflight 快照、观察行、包标识、提交）、未关闭项、
现在记录 complete 会被拒绝的原因，以及下一步所在的能力与章节。状态由记录推导，
推不出时写 undetermined 并说明缺什么，不猜。交付后的状态（rolling-out、live、
archived）由 firefly-archive 读取。任务组与依赖不另解析，下一步指向 firefly tasks。
写入与 firefly open 相同：只留一个快照引用，不动索引与工作树。
退出码：0 变更已关闭且环境成立；1 有未关闭项、失效项、读不出的记录或环境不符；
2 用法或环境错误。
示例：firefly resume、firefly resume <变更ID>`;

const last = rows => rows.at(-1) ?? null;
const short = sha => String(sha ?? '').slice(0, 12);
const generation = identity => /\.(\d+)$/.exec(identity ?? '')?.[1] ?? 'unparsed';
const candidateOf = identity => /^.+@([0-9a-f]{12})\.\d+$/.exec(identity ?? '')?.[1] ?? '';
// text <project> <file relative to the project> — its text, '' when absent.
const text = (project, file) => (isFile(project, path.join(project, file)) ? read(project, path.join(project, file)) : '');

// preflightRecord <progress record> — the Worktree snapshot the Preflight
// section records, '' when the section is missing or records none. A section
// written twice holds the last one in force.
function preflightRecord(progress) {
  const lines = progress.replace(/^\uFEFF/, '').split(/\r?\n/);
  const snapshots = [];
  let inside = false;
  for (const line of lines) {
    if (/^##\s+Preflight\b/i.test(line)) inside = true;
    else if (/^##\s/.test(line)) inside = false;
    else if (inside && /Worktree snapshot/i.test(line)) {
      const sha = /[0-9a-f]{40}(?:[0-9a-f]{24})?/.exec(line)?.[0];
      if (sha) snapshots.push(sha);
    }
  }
  return snapshots.at(-1) ?? '';
}

// commitsNaming <project> <candidate> — the commits, newest first, whose tree
// is the candidate, among the last 200; null when Git cannot answer.
function commitsNaming(project, candidate) {
  const result = spawnSync('git', ['-C', project, 'log', '-n', '200', '--format=%H %T'], { encoding: 'utf8' });
  if (result.status !== 0) return null;
  return result.stdout.split('\n').map(line => line.trim().split(/\s+/)).filter(([, tree]) => tree === candidate).map(([commit]) => commit);
}

// recorded <project> <id> <rows> <candidate> <progress> — the candidates the
// records name, each against the one present. A record that names none says
// so: nothing is filled in from another.
function recorded(project, id, rows, candidate, progress) {
  const observation = last(table(text(project, `openspec/changes/${id}/verification.md`), 'Observations')?.rows ?? []);
  const verdict = last(rows.verdicts.filter(row => !row.Package.includes('@ready.')));
  const preflight = preflightRecord(progress);
  const observed = observation?.Candidate.trim() ?? '';
  const packaged = candidateOf(verdict?.Package);
  const commits = commitsNaming(project, candidate);
  const against = sha => (!sha ? 'none' : short(sha) === short(candidate) ? `${short(sha)} (same)` : `${short(sha)} (another candidate)`);
  const packageState = !verdict ? 'none' : !packaged ? `unparsed.${generation(verdict.Package)}`
    : `${short(packaged)}.${generation(verdict.Package)} (${packaged === short(candidate) ? 'same' : 'another candidate'})`;
  return {
    preflight, observation: observed, package: packaged, commits,
    line: `recorded: preflight ${against(preflight)}, observations ${against(observed)}, package ${packageState}, commits ${commits === null ? 'unreadable' : commits.length ? `${commits.length} of the last 200 name it, newest ${short(commits[0])}` : 'none of the last 200 names it'}`,
  };
}

// stateOf <facts> — the candidate state, the records it is read from, and the
// next step. Read in the order of the contract's candidate states; what the
// records do not settle is `undetermined`, with what is missing.
function stateOf(ctx) {
  const { id, item, rows, f, verdict, limit, candidate, spec, tasks } = ctx;
  const packageLine = `${candidateOf(verdict?.Package) || 'unparsed'}.${generation(verdict?.Package)} (${verdict?.Verdict ?? 'unreadable'})`;
  if (!ctx.mandate) return { state: 'undetermined', why: 'no mandate row is on record', next: 'firefly-implement, "## Stop and escalate": owner, the requirement owner' };
  if (!f.hasTasks) return { state: 'undetermined', why: 'the change has no task package', next: 'firefly-propose, for the task package and its joint review' };
  if (item.gate === 'complete') {
    // A completion is on record. What follows it is firefly-archive's to
    // read; but one that would be refused now holds nothing, and the
    // controller is told so before it acts on the record. One after which
    // something was recorded again is no end: the records decide from there.
    const after = 'what follows a completion is commissioned separately: firefly-pr, firefly-docs, firefly-archive';
    if (item.deliveryChecks === 'off' && !item.open) return { state: 'undetermined', why: 'the last finish gate completed with the delivery checks off; rolling-out, live and archived are read by firefly-archive', next: after };
    if (ctx.checks.refusals.length) {
      return { state: 'undetermined', why: 'the last finish gate completed, but a completion recorded now would be refused: the completion on record does not hold',
        next: 'firefly-implement, "## Stop and escalate": the completion on record would be refused now, for the reason(s) on the complete line' };
    }
    if (!item.open) return { state: 'undetermined', why: 'the last finish gate completed and its checks pass now; rolling-out, live and archived are read by firefly-archive', next: after };
  }
  if (verdict?.Verdict === 'INSUFFICIENT_EVIDENCE') {
    return { state: 'pending-verdict', why: `INSUFFICIENT_EVIDENCE@${packageLine} on record: stopping changes no state, the verdict escalates`, next: 'firefly-implement, "## Stop and escalate": the required evidence cannot be obtained under the existing authority, tools or environment' };
  }
  if (verdict?.Verdict === 'RECHECK') {
    return { state: 'pending-verdict', why: `RECHECK@${packageLine} on record: the candidate is the one the package fixed, the agreed check is to be rerun`,
      next: 'firefly-implement: the designated verifier reruns the agreed check on the unchanged candidate under the continuation rules; then firefly-review' };
  }
  if (verdict?.Verdict === 'REVISE') {
    const rounds = rows.budget.filter(row => epoch(row.Time) >= epoch(verdict.Time)).length;
    const blocked = limit.reached && !limit.released;
    return { state: 'in-progress', why: `REVISE@${packageLine} on record, ${rounds ? `${rounds} repair round(s) after it` : 'no repair round after it'}`,
      next: blocked ? 'firefly-implement, "### Repair rounds and the repair budget" step 5 and "## Stop and escalate": the repair limit is reached and not released'
        : 'firefly-implement, "### Repair rounds and the repair budget" step 5' };
  }
  if (verdict?.Verdict === 'ACCEPT') {
    const acceptance = accepted(ctx.project, id, verdict, { candidate, spec, tasks });
    if (acceptance?.state === 'holds') return { state: 'accepted', why: `ACCEPT@${packageLine} holds on ${short(candidate)}`, next: 'the finish gate under firefly-implement' };
    if (acceptance?.state === 'lapsed') {
      const moved = acceptance.lapsed.some(why => /candidate/.test(why));
      return { state: moved ? 'in-progress' : 'pending-verdict', why: `the ${acceptance.package} acceptance no longer holds: ${acceptance.lapsed.join('; ')}`,
        next: moved ? 'firefly-implement: the candidate changed after its acceptance; the affected behavior is verified again on the candidate' : 'firefly-review: the package is rebuilt for the unchanged candidate' };
    }
    return { state: 'undetermined', why: `the ${verdict.Package} acceptance cannot be checked: ${acceptance?.why ?? 'its verdict row cannot be read'}`, next: 'firefly-implement, "### Resume: three things first"' };
  }
  if (item.ready !== 'accept') {
    return { state: 'unready', why: item.ready === 'none' ? 'no ready decision on record' : 'the newest ready decision is historical: it cites other package versions than the current ones',
      next: 'firefly-propose: implementation is not cleared to start (firefly-implement returns there)' };
  }
  const sent = f.rows.dispatches.filter(row => row.Role === 'implementer' && row.Status === 'sent');
  const refusals = preflightRefusals(ctx.project, id, f.pre, f.groups);
  let next = `firefly-implement: continue from the first task group that is incomplete and whose dependencies are satisfied; firefly tasks ${id} lists the unfinished items`;
  if (item.dispatchesOpen) next = `recover the ${item.dispatchesOpen} dispatch(es) not reconciled under the continuation rules before choosing a retry`;
  else if (refusals.length && !sent.length) next = `firefly-implement, "### Preflight" and "## Stop and escalate": ${refusals[0]}`;
  const started = sent.length || item.unticked < f.items;
  return { state: started ? 'in-progress' : 'ready',
    why: started ? `${sent.length} implementer dispatch(es) on record, ${f.items - item.unticked} of ${f.items} task item(s) ticked, no verdict of a candidate review`
      : `the start is cleared and nothing is dispatched: 0 implementer dispatches, 0 of ${f.items} task item(s) ticked`,
    next };
}

// resumeChange <project> <id> <candidate> [report] — the reading of one
// change; `report` is the sweep a caller that chose the change already made.
function resumeChange(project, id, candidate, known) {
  const report = known ?? sweep(project, {}, candidate);
  const item = report.changes.find(change => change.id === id);
  if (!item) throw new Error(`${id} 不是活跃变更（用 firefly list 查询）。`);
  const dir = `openspec/changes/${id}`;
  const progress = text(project, path.join(...LEDGER));
  const tables = ledger(progress).tables;
  const rows = changeRows(tables, id);
  const f = deliveryFacts(project, id, tables);
  const mandate = last(table(text(project, `${dir}/proposal.md`), 'Mandate')?.rows ?? []);
  let spec = '';
  let tasks = '';
  if (f.hasTasks) {
    try {
      spec = version(snapshot(project, ['--spec', id], '规格包版本'));
      tasks = version(snapshot(project, ['--tasks', id], '任务包版本'));
    } catch (error) {
      // A version that cannot be taken is left out, and the ready decision
      // then reads as what it is: not one in force.
      spec = '';
      tasks = '';
    }
  }
  const verdict = last(rows.verdicts.filter(row => !row.Package.includes('@ready.')));
  const checks = deliveryChecks(project, id, { dispatchesClear: true, candidate });
  const ctx = { project, id, item, rows, f, verdict, limit: f.limit, candidate, spec, tasks, mandate, checks };
  const state = stateOf(ctx);
  const joint = rows.dispatches.filter(row => row.Package === `${id}@ready.${spec}.${tasks}`);
  const ready = item.ready === 'accept' ? `ACCEPT in force (spec ${spec}, tasks ${tasks}); the joint review ${joint.length ? 'was sent' : 'has no dispatch row on record'}`
    : item.ready === 'historical' ? 'historical: the newest row cites other package versions than the current ones; implementation is not cleared to start'
      : 'none: no ready decision on record; implementation is not cleared to start';
  const coverage = item.coverage ? `pass ${item.coverage.pass}/${item.coverage.rows}, missing ${item.coverage.missing}, stale ${item.coverage.stale}, fail ${item.coverage.fail}, unverified ${item.coverage.unverified}` : 'unreadable';
  const lapsed = item.stale.length ? `; ${item.stale.length} lapsed record(s): ${item.stale.join('; ')}` : '';
  const named = recorded(project, id, rows, candidate, progress);
  const result = {
    change: id, environment: report.environment,
    mandate: { id: mandate?.['Mandate id'] ?? '', objective: mandate?.Objective ?? '' },
    ready: { state: item.ready, spec, tasks, jointReviewSent: joint.length > 0, text: ready },
    state,
    candidate: { sha: candidate, preflight: named.preflight, observation: named.observation, package: named.package, commits: named.commits, text: named.line },
    open: { unticked: item.unticked, dispatchesOpen: item.dispatchesOpen, repairLimit: item.repairLimit, preflight: item.preflight, coverage: item.coverage,
      finishGate: item.gate, stale: item.stale, reworkSignal: item.rework.signal, deliveryChecks: item.deliveryChecks, escalationPassed: item.escalation },
    complete: { refused: checks.refusals, unchecked: checks.unchecked, receipt: checks.receipt },
  };  const lines = [
    `resume: change ${id} — mandate ${result.mandate.id || 'none'}${result.mandate.objective ? `, ${result.mandate.objective}` : ''}`,
    `ready: ${ready}`,
    `state: ${state.state} — ${state.why}`,
    `candidate: ${short(candidate)} is the worktree; ${result.candidate.text}`,
    `open: unticked ${item.unticked}; dispatches not reconciled ${item.dispatchesOpen}; repair limit ${item.repairLimit}; preflight ${item.preflight}; coverage ${coverage}; finish gate ${item.gate}${lapsed}${escalationText(item.escalation)}`,
    checks.refusals.length ? `complete would be refused: ${checks.refusals.join('; ')}`
      : checks.unchecked.length ? `complete: unchecked — ${checks.unchecked.join('; ')}` : `complete would be checked: nothing refuses it now (${checks.receipt})`,
    `next: ${state.next}`,
  ];
  return { item, report, result, lines };
}

function main() {
  const shape = { help: { type: 'boolean', short: 'h' }, root: { type: 'string' }, json: { type: 'boolean' } };
  let parsed;
  try {
    parsed = parseArgs({ args: process.argv.slice(2), options: shape, allowPositionals: true });
  } catch (error) {
    throw new Error(`无效参数：${error.message.split('\n')[0]}。请运行 firefly resume --help 查看用法。`);
  }
  const { values, positionals } = parsed;
  if (values.help) {
    console.log(HELP);
    return 0;
  }
  if (values.root === '') throw new Error('--root 需要项目根目录。');
  const project = findProjectRoot(values.root);
  if (positionals.length > 1 || (positionals.length === 1 && !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(positionals[0]))) {
    throw new Error(`无效参数：${positionals.join(' ')}。请运行 firefly resume --help 查看用法。`);
  }
  if (project === null) {
    console.log("resume: no OpenSpec project here; firefly init needs the user's request; the workflow does not run it on its own");
    return 1;
  }
  // The snapshot is taken once: the report and the comparison read the same candidate.
  const candidate = snapshot(project, ['worktree'], '当前候选');
  if (!positionals.length) {
    const report = sweep(project, {}, candidate);
    const open = report.changes.filter(change => change.open).map(change => change.id);
    if (!open.length) {
      console.log('resume: nothing is open; firefly open lists what is closed');
      return report.holds ? 0 : 1;
    }
    if (open.length > 1) throw new Error(`有 ${open.length} 个未关闭的变更，请点名一个：${open.join(', ')}。`);
    const read = resumeChange(project, open[0], candidate, report);
    return emit(read, values);
  }
  return emit(resumeChange(project, positionals[0], candidate), values);
}

// emit <reading> <options> — the reading as lines or as JSON; the exit code
// is that of `firefly open`.
function emit({ item, report, result, lines }, values) {
  const exit = report.holds && !item.open ? 0 : 1;
  if (values.json) console.log(JSON.stringify({ ...result, exit }, null, 2));
  else {
    if (!report.holds) lines.unshift(`env: backend=${report.environment.backend} openspec=${report.environment.openspec} config=${report.environment.config}${report.environment.configError ? ` (${report.environment.configError})` : ''} — the environment does not hold; firefly open says what`);
    console.log(lines.join('\n'));
  }
  return exit;
}

if (isMain(import.meta.url)) {
  try {
    process.exitCode = main();
  } catch (error) {
    console.error(`firefly resume: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 2;
  }
}
