import fs from 'node:fs';
import path from 'node:path';
import { isMain } from './main-entry.mjs';
import { stat, within } from './bundle.mjs';

export function localPath(root, file) {
  const resolved = fs.realpathSync(file);
  if (!within(root, resolved)) throw new Error(`路径超出项目范围：${file}`);
  return resolved;
}

// findProjectRoot <explicit> — the root of the local spec project, starting
// from <explicit> or the working directory and walking up; null when there is
// none. projectRoot is this with the "not found" case turned into its error.
export function findProjectRoot(explicit) {
  let root = fs.realpathSync(explicit ?? process.cwd());
  for (;;) {
    const planning = path.join(root, 'openspec');
    if (stat(planning)) {
      localPath(root, planning);
      if (!fs.statSync(planning).isDirectory()) throw new Error(`规格路径不是目录：${planning}`);
      const present = ['changes', 'specs'].map(name => path.join(planning, name)).filter(file => stat(file));
      const configs = ['config.yaml', 'config.yml'].map(name => path.join(planning, name)).filter(file => stat(file));
      for (const file of [...present, ...configs]) localPath(root, file);
      if (present.some(file => fs.statSync(file).isDirectory())) return root;
      if (configs.length || present.length) {
        throw new Error(`项目没有本地规格目录：${planning}。外部 store 请从其根目录显式操作。`);
      }
    }
    const parent = path.dirname(root);
    if (explicit !== undefined || parent === root || stat(path.join(root, '.git'))) return null;
    root = parent;
  }
}

export function projectRoot(explicit) {
  const root = findProjectRoot(explicit);
  if (root === null) throw new Error('未找到本地规格项目。请使用 --root 指定项目根目录，或先运行 firefly init。');
  return root;
}

// A change directory is neither `archive` nor hidden. An active one also
// holds a proposal.md or the .openspec.yaml its scaffold wrote: a directory
// with neither is a draft and no command lists, validates or reads it. Every
// command takes both sets from here and nowhere else.
export function changeDirIds(root) {
  const changes = path.join(root, 'openspec', 'changes');
  if (!fs.existsSync(changes)) return [];
  return fs.readdirSync(localPath(root, changes), { withFileTypes: true })
    .filter(entry => entry.isDirectory() && entry.name !== 'archive' && !entry.name.startsWith('.'))
    .map(entry => entry.name).sort();
}

export function activeChangeIds(root) {
  const changes = path.join(root, 'openspec', 'changes');
  return changeDirIds(root).filter(id => ['proposal.md', '.openspec.yaml']
    .some(marker => fs.existsSync(path.join(changes, id, marker))));
}

// unfinishedTasks <text> — the task lines of a tasks.md that are not done, in
// file order: the OpenSpec checkbox grammar, nested and ordered items
// included. Only x/X marks completion. A single-character Markdown link
// (`- [x](url)`) is not a task. `firefly tasks` lists these lines and
// `firefly open` counts them. Whitespace here is what [[:space:]] is to the
// shell, which did the counting before — space, tab, vertical tab, form feed
// and carriage return — and not all a Unicode \s matches.
const SPACE = '[ \\t\\n\\v\\f\\r]';
const ITEM = new RegExp(`^${SPACE}*(?:[-*+]|\\d+[.)])${SPACE}*\\[([^\\]]*)\\]([^\\n]*)$`);
// taskItem <line> — null for a line that is no task item; else { done },
// read by the same grammar as unfinishedTasks. gate-checks.mjs counts the
// items of one task group by it.
export function taskItem(line) {
  const item = ITEM.exec(line);
  if (!item) return null;
  const [, raw, rest] = item;
  const marker = raw.replace(new RegExp(`${SPACE}`, 'g'), '');
  if (marker.length > 1 || /^[xX]$/.test(marker)) return { done: true };
  const following = rest[0] ?? '';
  if ((following === '(' || following === '[') && !new RegExp(`^${SPACE}+$`).test(raw)) return null;
  return { done: false };
}
export function unfinishedTasks(text) {
  const unfinished = [];
  for (const line of text.split(/\r?\n/)) {
    if (taskItem(line)?.done === false) unfinished.push(line);
  }
  return unfinished;
}

if (isMain(import.meta.url)) {
  try {
    const [mode, ...args] = process.argv.slice(2);
    if (mode === 'root') console.log(projectRoot(args[0]));
    else if (mode === 'changes') console.log(activeChangeIds(projectRoot(args[0])).join('\n'));
    else if (mode === 'unfinished') console.log(unfinishedTasks(fs.readFileSync(args[0], 'utf8')).join('\n'));
    else if (mode === 'within') for (const file of args.slice(1)) localPath(args[0], file);
    else throw new Error('未知路径检查操作。');
  } catch (error) {
    console.error(`firefly: ${error.message}`);
    process.exitCode = 1;
  }
}
