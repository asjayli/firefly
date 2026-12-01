#!/usr/bin/env node
// Builds firefly/vendor/openspec from a checkout of OpenSpec's `firefly`
// branch: the files the backend runs, its production dependencies, and the
// record of where both came from. The skill package carries the result, so
// the backend never goes looking for a registry on a user's machine.
//
//   node scripts/vendor-openspec.mjs <openspec-checkout>
//
// The checkout must be built (`pnpm build`) and must be the patched branch:
// the script refuses a build that still carries telemetry, the update check
// or the `skills` package. The target may be absent, or a copy this script
// wrote before: that one is replaced, and its lockfile is kept while the
// dependencies are the same, so a rebuild resolves nothing anew. The source
// of what was built is kept beside the copy as a patch on the release, so
// the repository alone can rebuild it. See docs/upstream-sync.md.
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TARGET = path.join(ROOT, 'firefly', 'vendor', 'openspec');
const PATCHES = 'FIREFLY-PATCHES.md';

const source = process.argv[2] ? path.resolve(process.argv[2]) : null;
if (!source) fail('usage: node scripts/vendor-openspec.mjs <openspec-checkout>');
// A previous generation hands over its lockfile; anything else at the target
// is not this script's to remove.
let previousLock = null;
if (fs.existsSync(TARGET)) {
  const ours = fs.existsSync(path.join(TARGET, 'UPSTREAM.md')) && fs.readFileSync(path.join(TARGET, 'UPSTREAM.md'), 'utf8').startsWith('# OpenSpec 受控副本\n');
  if (!ours) fail(`${TARGET} already exists and was not written by this script: remove it first if you mean to replace it`);
  previousLock = JSON.parse(fs.readFileSync(path.join(TARGET, 'package-lock.json'), 'utf8'));
}

function fail(message) {
  console.error(`vendor-openspec: ${message}`);
  process.exit(1);
}

function run(command, args, options = {}) {
  const result = spawnSync(command, args, { encoding: 'utf8', ...options });
  if (result.status !== 0) fail(`${command} ${args.join(' ')} failed:\n${result.stderr ?? result.error}`);
  return result.stdout?.trim() ?? '';
}

// --- What the checkout is -------------------------------------------------------------------

const git = (...args) => run('git', ['-C', source, ...args]);
// Output as it came, byte for byte: a patch cannot be trimmed.
const gitBytes = (...args) => {
  const result = spawnSync('git', ['-C', source, ...args]);
  if (result.status !== 0) fail(`git ${args.join(' ')} failed:\n${result.stderr}`);
  return result.stdout;
};
const head = git('rev-parse', 'HEAD');
const shortHead = git('rev-parse', '--short', 'HEAD');
const branch = git('rev-parse', '--abbrev-ref', 'HEAD');
const status = git('status', '--porcelain');
if (status) fail(`the checkout has uncommitted changes:\n${status}`);
if (branch !== 'firefly') fail(`the checkout is on branch "${branch}", not "firefly"`);

const pkg = JSON.parse(fs.readFileSync(path.join(source, 'package.json'), 'utf8'));
if (pkg.dependencies?.skills) fail('the checkout still depends on the `skills` package: not the patched build');
for (const file of ['bin/openspec.js', 'dist/cli/index.js', 'schemas', 'LICENSE', PATCHES]) {
  if (!fs.existsSync(path.join(source, file))) fail(`${file} is missing from the checkout: build it first`);
}
// The nearest release the branch is built on. OpenSpec puts two tags on a
// release (`v2.2.0` and the package name); the plain one is what firefly records.
const nearest = git('describe', '--tags', '--abbrev=0', 'HEAD');
const base = git('tag', '--points-at', `${nearest}^{commit}`).split('\n').find(tag => tag.startsWith('v')) ?? nearest;

// --- It is the build this script was written for -------------------------------------------

function filesUnder(dir) {
  const out = [];
  const visit = current => {
    for (const entry of fs.readdirSync(current, { withFileTypes: true })) {
      const full = path.join(current, entry.name);
      if (entry.isDirectory()) visit(full);
      else out.push(full);
    }
  };
  visit(dir);
  return out;
}

const NETWORK = /\bfetch\(|from ['"]node:https?['"]|from ['"]node:(?:net|dns)['"]|https\.request|https\.get|http\.request|http\.get|net\.connect|net\.createConnection|dns\.(?:lookup|resolve)|registry\.npmjs\.org|edge\.openspec\.dev|posthog|skills\.sh|api\.github\.com|from ['"]skills['"]/;
// A hit that is only prose — a comment or a message to the user — is named
// here, so the gate keeps its teeth without tripping on words.
const PROSE = /telemetry|This build|skills\.sh distribution/;
function networkCode(file, text) {
  return text.split('\n').some(line => NETWORK.test(line) && !PROSE.test(line));
}
const distJs = filesUnder(path.join(source, 'dist')).filter(file => file.endsWith('.js'));
for (const file of distJs) {
  const text = fs.readFileSync(file, 'utf8');
  if (networkCode(file, text)) fail(`${path.relative(source, file)} reaches for the network:\n${text.split('\n').find(line => NETWORK.test(line) && !PROSE.test(line))}`);
}

// --- Copy ----------------------------------------------------------------------------------

fs.rmSync(TARGET, { recursive: true, force: true });
fs.mkdirSync(TARGET, { recursive: true });
const keep = [];
for (const file of distJs) {
  const to = path.join(TARGET, 'dist', path.relative(path.join(source, 'dist'), file));
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.copyFileSync(file, to);
  keep.push(to);
}
fs.cpSync(path.join(source, 'schemas'), path.join(TARGET, 'schemas'), { recursive: true });
fs.cpSync(path.join(source, 'bin'), path.join(TARGET, 'bin'), { recursive: true });
fs.copyFileSync(path.join(source, 'LICENSE'), path.join(TARGET, 'LICENSE'));
fs.copyFileSync(path.join(source, PATCHES), path.join(TARGET, PATCHES));

// The published manifest names the package; the rest of it is about building
// and publishing, which nobody does from here.
fs.writeFileSync(path.join(TARGET, 'package.json'), `${JSON.stringify({
  name: pkg.name,
  version: pkg.version,
  description: pkg.description,
  license: pkg.license,
  type: pkg.type,
  bin: pkg.bin,
  engines: pkg.engines,
  dependencies: pkg.dependencies,
}, null, 2)}\n`);

// --- Dependencies ---------------------------------------------------------------------------

// Production only, with no install script: nothing in the tree runs code while
// it is being put in place. npm's default layout is flat, with a nested copy
// only where two versions are needed, and holds no symbolic links, which is
// what an installation check can hash and Git can carry.
const npm = process.platform === 'win32' ? 'npm.cmd' : 'npm';
const sortedEntries = value => JSON.stringify(Object.entries(value ?? {}).sort());
const sameDependencies = previousLock !== null
  && sortedEntries(previousLock.packages?.['']?.dependencies) === sortedEntries(pkg.dependencies);
if (sameDependencies) {
  // The dependencies did not change: the versions resolved before are the
  // ones to get again, whatever the registry has published since.
  fs.writeFileSync(path.join(TARGET, 'package-lock.json'), JSON.stringify(previousLock, null, 2) + '\n');
}
run(npm, [sameDependencies ? 'ci' : 'install', '--omit=dev', '--ignore-scripts', '--no-audit', '--no-fund'], { cwd: TARGET, stdio: 'inherit' });

const modules = path.join(TARGET, 'node_modules');
const PRUNABLE = /\.(?:d\.ts|d\.mts|d\.cts|map|md)$/i;
let pruned = 0;
for (const file of filesUnder(modules)) {
  const base = path.basename(file);
  const license = /^licen[cs]e/i.test(base);
  if (file.includes(`${path.sep}.bin${path.sep}`) || base === '.package-lock.json' || (PRUNABLE.test(base) && !license)) {
    fs.rmSync(file);
    pruned += 1;
  }
}
// Types and maps leave empty folders behind; a folder with nothing in it is not a dependency.
for (;;) {
  const empty = [];
  const visit = dir => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.isDirectory()) visit(path.join(dir, entry.name));
    }
    if (dir !== modules && fs.readdirSync(dir).length === 0) empty.push(dir);
  };
  visit(modules);
  if (!empty.length) break;
  for (const dir of empty) fs.rmdirSync(dir);
}
if (fs.lstatSync(modules).isSymbolicLink()) fail('node_modules is a symbolic link');
const links = run('find', [modules, '-type', 'l']);
if (links) fail(`node_modules holds symbolic links:\n${links}`);

// --- Record ---------------------------------------------------------------------------------

// Every package npm placed, nested copies included.
const placed = Object.keys(JSON.parse(fs.readFileSync(path.join(TARGET, 'package-lock.json'), 'utf8')).packages)
  .filter(key => key && !key.endsWith('node_modules/'));
// What the branch adds to the release, as Git carries it: with the release
// checked out, `git am` on this file gives back the source of the copy.
const patchDir = path.join(ROOT, 'vendor', 'patches');
fs.mkdirSync(patchDir, { recursive: true });
const patch = path.join(patchDir, `openspec-${base}-firefly.patch`);
fs.writeFileSync(patch, gitBytes('format-patch', `${base}..HEAD`, '--stdout'));

fs.writeFileSync(path.join(TARGET, 'UPSTREAM.md'), `# OpenSpec 受控副本

| 项 | 内容 |
|---|---|
| 上游 | <https://github.com/Fission-AI/OpenSpec>，MIT，见 \`LICENSE\` |
| 版本 | 标签 \`${base}\` |
| 改造 | 提交 \`${shortHead}\`（\`${head}\`），分支 \`firefly\`（本地检出 \`/code/ai/OpenSpec\`）；改造内容见 \`FIREFLY-PATCHES.md\` |
| 源码 | 仓库的 \`vendor/patches/openspec-${base}-firefly.patch\` 是这个提交相对标签的补丁，检出标签后 \`git am\` 即得本副本的源码 |
| 内容 | \`bin/\`、\`dist/\`（只含 \`*.js\`）、\`schemas/\`、\`LICENSE\`，加上生产依赖 \`node_modules/\`（${placed.length} 份包目录，由 \`package-lock.json\` 钉住；类型声明、source map 与说明文档已剔除，只留各包的许可文件） |

## 用途

firefly 的规格后端。\`firefly/scripts/openspec-env.mjs\` 默认运行 \`bin/openspec.js\`；安装器把它当作技能包的一部分复制并校验。

## 保证

这个构建没有遥测、不检查更新、不依赖 \`skills\` 包，运行时不联网。证明与做法见 \`FIREFLY-PATCHES.md\`，以及 firefly 的 \`tests/test-no-telemetry.sh\`。

## 更新

见仓库的 \`docs/upstream-sync.md\`。
`);

const all = filesUnder(TARGET);
const bytes = all.reduce((sum, file) => sum + fs.statSync(file).size, 0);
console.log(`vendor-openspec: ${TARGET}`);
console.log(`  from ${base} + ${shortHead} (${branch})`);
console.log(`  dist: ${keep.length} files; dependencies: ${placed.length} package copies, ${pruned} type, map and document files pruned`);
console.log(`  total: ${all.length} files, ${(bytes / 1024 / 1024).toFixed(1)} MB${sameDependencies ? '; lockfile reused' : ''}`);
console.log(`  source patch: ${path.relative(ROOT, patch)}`);
