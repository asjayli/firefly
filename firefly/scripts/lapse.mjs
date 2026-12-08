// Lapse: a record whose inputs have changed establishes nothing (contract,
// Lapse rule). What a change's records fixed is read here from the carriers
// and compared with what is current: a drill record against the current
// candidate and spec version, an acceptance against the candidate snapshot,
// spec version and task package version its review fixed in the brief.md of
// its generation. The rules a retro recorded are read beside them. Nothing
// here judges a candidate, and a record that cannot be read is reported as
// that, never guessed from.

import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { isFile, read, version } from './coverage.mjs';
import { section } from './markdown.mjs';

// What firefly-archive (the spec sync) and firefly-docs (the decision records
// and the glossary) may write after a candidate is accepted, at the paths
// their guides name. A candidate that differs from the accepted one only
// under these is still the accepted one. A project that keeps its decision
// records or its glossary elsewhere has the difference reported: no command
// knows that convention.
const POST_ACCEPTANCE = ['openspec/specs/', 'docs/adr/', 'docs/glossary.md'];

// drills <ledger text> — the drill records under ## Drill records, in file
// order, each as its block last states it (drill-record.md). A line the block
// does not carry is ''.
export function drills(text) {
  const records = [];
  for (const line of section(text, 'Drill records')) {
    const head = /^- \*\*\d{4}-\d{2}-\d{2} — (.+?)\*\*\s*$/.exec(line);
    if (head) records.push({ change: head[1].trim(), candidate: '', spec: '' });
    const field = /^\s+- (Candidate|Spec version): (\S+)/.exec(line);
    if (field && records.length) records.at(-1)[field[1] === 'Candidate' ? 'candidate' : 'spec'] = field[2];
  }
  return records;
}

// rules <ledger text> — the rules under ## Retro rules that stand activated:
// a line opening with `activated <id>` activates one, `withdrawn <id>`
// withdraws it, `recorded <id>` only records an approved proposal, and a
// later line wins (rule-candidate.md). A line that opens with none of them is
// counted unreadable; nothing is guessed from it.
export function rules(text) {
  const state = new Map();
  const lineOf = new Map();
  let unreadable = 0;
  for (const line of section(text, 'Retro rules')) {
    if (!line.trim() || /^\|[\s:|-]+\|$/.test(line)) continue;
    const start = /^\W*?(activated|withdrawn|recorded)\s+([A-Za-z0-9][\w.:@+-]*)/i.exec(line);
    if (!start) {
      unreadable += 1;
      continue;
    }
    state.set(start[2], start[1].toLowerCase());
    lineOf.set(start[2], line.trim().replace(/^\W+/, ''));
  }
  return { active: [...state].filter(([, standing]) => standing === 'activated').map(([id]) => ({ id, line: lineOf.get(id) })), unreadable };
}

// moved <project> <accepted tree> <current tree> — null when the accepted
// tree cannot be read from the object store; else the paths that differ and
// are not one a post-acceptance write may touch.
function moved(project, acceptedTree, currentTree) {
  if (!/^[0-9a-f]{40}(?:[0-9a-f]{24})?$/.test(acceptedTree)) return null;
  const result = spawnSync('git', ['-C', project, 'diff', '--name-only', '-z', `${acceptedTree}^{tree}`, `${currentTree}^{tree}`], { encoding: 'utf8' });
  if (result.status !== 0) return null;
  return result.stdout.split('\0').filter(Boolean).filter(file => !POST_ACCEPTANCE.some(prefix => file.startsWith(prefix)));
}

// accepted <project> <id> <latest verdict> <current> — the generation the
// change's latest verdict accepted and whether what it fixed still holds;
// null unless that verdict is an ACCEPT. `state` is `holds`, `lapsed` (a
// fixed fact is not the current one; `lapsed` says which) or `unreadable`
// (`why`: the record that would be compared cannot be read). The standards
// sources the brief names are compared by no command: a reviewer reads them.
export function accepted(project, id, verdict, current) {
  if (!verdict || verdict.Verdict !== 'ACCEPT') return null;
  const facts = { package: verdict.Package };
  const identity = /^(.+)@([0-9a-f]{12})\.(\d+)$/.exec(verdict.Package);
  if (!identity || identity[1] !== id) return { ...facts, state: 'unreadable', why: 'its package identity names neither the snapshot nor the generation of a brief' };
  const file = path.join('openspec', 'changes', id, 'evidence', identity[2], identity[3], 'brief.md');
  if (!isFile(project, path.join(project, file))) return { ...facts, state: 'unreadable', why: `its brief is missing (${file})` };
  const pinned = {};
  for (const line of read(project, path.join(project, file)).split(/\r?\n/)) {
    const field = /^- (Candidate snapshot|Spec version|Task package version): (\S+)/.exec(line);
    if (field) pinned[field[1]] = field[2];
  }
  const unnamed = ['Spec version', 'Task package version', 'Candidate snapshot'].filter(field => !pinned[field]);
  if (unnamed.length) return { ...facts, state: 'unreadable', why: `its brief names no ${unnamed.join(', no ')}` };
  const lapsed = [];
  if (current.spec && version(pinned['Spec version']) !== current.spec) lapsed.push(`its spec version ${version(pinned['Spec version'])} is not the current ${current.spec}`);
  if (current.tasks && version(pinned['Task package version']) !== current.tasks) lapsed.push(`its task package version ${version(pinned['Task package version'])} is not the current ${current.tasks}`);
  if (pinned['Candidate snapshot'] !== current.candidate) {
    const changed = moved(project, pinned['Candidate snapshot'], current.candidate);
    if (changed === null) lapsed.push(`its candidate snapshot ${pinned['Candidate snapshot'].slice(0, 12)} is not in the object store`);
    else if (changed.length) lapsed.push(`the candidate changed since (${changed.length} path(s): ${changed.slice(0, 3).join(', ')}${changed.length > 3 ? ', …' : ''})`);
  }
  return lapsed.length ? { ...facts, state: 'lapsed', lapsed } : { ...facts, state: 'holds' };
}
