import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';

// What an installation holds. vendor/ is the bundled OpenSpec backend with
// its dependencies; it is copied and checked like any other entry.
export const entries = ['SKILL.md', 'LICENSE', 'references', 'scripts', 'vendor'];
// The entries a user may relocate behind a symbolic link.
export const directories = ['references', 'scripts'];
// Where the bundled backend starts.
export const backendEntry = ['vendor', 'openspec', 'bin', 'openspec.js'];

export function stat(file) {
  return fs.lstatSync(file, { throwIfNoEntry: false });
}

export function within(parent, child) {
  const relative = path.relative(parent, child);
  return relative === '' || (!path.isAbsolute(relative) && relative !== '..' && !relative.startsWith('../'));
}

// The digests of one process. A file is read and hashed once however many
// inventories name it: an installation compares the source, the installed
// copy and the baseline, and the vendor tree alone holds about two thousand
// files. The key is what identifies the content: a replaced file has another
// inode, an edited one another size or time.
const digests = new Map();

function digest(file, info) {
  const key = `${info.dev}:${info.ino}:${info.size}:${info.mtimeMs}`;
  const known = digests.get(file);
  if (known?.key === key) return known.value;
  const value = `${info.mode & 0o777}:${createHash('sha256').update(fs.readFileSync(file)).digest('hex')}`;
  digests.set(file, { key, value });
  return value;
}

export function inventory(root, directory, label = directory) {
  const result = Object.create(null);
  function visit(file, relative) {
    const info = fs.lstatSync(file);
    if (info.isDirectory()) {
      result[relative] = 'directory';
      for (const child of fs.readdirSync(file).sort()) visit(path.join(file, child), path.join(relative, child));
    } else if (info.isFile()) {
      result[relative] = digest(file, info);
    } else {
      throw new Error(`Unsupported bundle asset: ${file}`);
    }
  }
  visit(path.join(root, directory), label);
  return { ...result };
}

export function verifyBundle(root, entrypoint = 'SKILL.md') {
  const scripts = ['bootstrap-project.sh', 'firefly-diagram.sh', 'firefly-record.sh',
    'firefly-snapshot.sh', 'firefly.sh', 'list-change-tasks.sh', 'manage.sh', 'review-package',
    'sdd-workspace', 'task-brief'];
  function requireFile(file, executable = false) {
    if (!within(root, file) || !stat(file)?.isFile()) {
      throw new Error(`Missing or invalid bundle file: ${file}`);
    }
    if (executable) fs.accessSync(file, fs.constants.X_OK);
    return file;
  }

  const first = requireFile(path.join(root, entrypoint));
  requireFile(path.join(root, 'LICENSE'));
  requireFile(path.join(root, 'references', 'upstreams.json'));
  // The bundled backend and the record of where it came from.
  requireFile(path.join(root, ...backendEntry));
  requireFile(path.join(root, 'vendor', 'openspec', 'LICENSE'));
  requireFile(path.join(root, 'vendor', 'openspec', 'UPSTREAM.md'));
  for (const script of ['record-markdown.sh', 'record-ledger.sh', 'record-report.sh', 'record-usage.sh', 'record-gate.sh', 'record-observe.sh', 'ledger-keep.sh']) {
    requireFile(path.join(root, 'scripts', script));
  }
  for (const script of scripts) requireFile(path.join(root, 'scripts', script), true);
  for (const script of ['manage.mjs', 'bundle.mjs', 'main-entry.mjs', 'continuation.mjs', 'project-config.mjs', 'project-paths.mjs', 'spec-commands.mjs', 'openspec-env.mjs', 'upstream-check.mjs', 'ledger-summary.mjs', 'coverage.mjs', 'markdown.mjs', 'lapse.mjs', 'open.mjs', 'resume.mjs', 'gate-checks.mjs', 'validate-openspec-cn.mjs']) {
    requireFile(path.join(root, 'scripts', script));
  }
  for (const directory of directories) {
    if (!stat(path.join(root, directory))?.isDirectory()) throw new Error(`Invalid bundle directory: ${directory}`);
  }
  const references = Object.keys(inventory(root, 'references')).filter(file => file.endsWith('.md'));
  const skill = fs.readFileSync(first, 'utf8');
  const commands = skill.split('### Skill subcommands')[1]?.split(/^## /m)[0] ?? '';
  const abilities = [...commands.matchAll(/^- `firefly ([\w-]+)`/gm)].map(match => match[1]);
  for (const ability of new Set([...abilities, 'init', 'repair'])) {
    if (ability !== 'next') requireFile(path.join(root, 'references', 'abilities', `firefly-${ability}`, 'guide.md'));
  }
  for (const file of [first, ...references.map(relative => path.join(root, relative))]) {
    const contents = fs.readFileSync(file, 'utf8');
    if (/\{\{PLATFORM_[A-Z_]+\}\}|\b(?:CLAUDE_HOME|CODEX_HOME|AskUserQuestion|TodoWrite|spawn_agent|wait_agent)\b/.test(contents)) {
      throw new Error(`Host-specific placeholder or tool in bundle guide: ${file}`);
    }
    const links = contents.matchAll(/\]\(([.\w/-]+\.(?:md|json))(?:#[^)]+)?\)|`((?:\.\.\/|references\/)[\w./-]+\.md)`|<skill-root>\/([\w./-]+\.(?:md|sh)|scripts\/(?:review-package|task-brief))/g);
    for (const [, link, code, fromRoot] of links) {
      requireFile(path.resolve(fromRoot ? root : path.dirname(file), fromRoot ?? link ?? code));
    }
  }
}
