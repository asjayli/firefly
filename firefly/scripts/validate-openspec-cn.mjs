#!/usr/bin/env node
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { runOpenspec } from './openspec-env.mjs';
import { activeChangeIds, changeDirIds, localPath, projectRoot } from './project-paths.mjs';

const ENGLISH_MODAL_PATTERN = /\b(?:SHALL|MUST)\b/;
const CHINESE_MODAL_PATTERN = /必须|不得|禁止|应当/;
const REQUIREMENT_HEADER_PATTERN = /^###\s+Requirement:\s*(.+)\s*$/i;
const SCENARIO_HEADER_PATTERN = /^####\s+/;
const METADATA_PATTERN = /^\*\*[^*]+\*\*:/;
// Delta spec lint (firefly-propose guide, section 3): every scenario carries
// a stable ID and one Source line that names the entry of its record file;
// wording is judged by the two word lists.
const SCENARIO_TITLE_PATTERN = /^####\s+Scenario\s*:/i;
const SCENARIO_ID_PATTERN = /\((S-\d+)\)$/;
const HEADING_PATTERN = /^#{2,4}\s+/;
const SOURCE_LINE_PATTERN = /^-\s*\*\*Source:\*\*\s*(.*)$/;
const SOURCE_KINDS = ['user-words', 'owner-confirmed', 'agent-inference'];
const SOURCE_EXAMPLE = '- **Source:** user-words — openspec/think/2026-11-24-minutes.md, entry "Restated Understanding"';
const ASSERTION_LINE_PATTERN = /^-\s*\*\*(?:WHEN|AND|THEN|BUT)\*\*/i;
const THEN_LINE_PATTERN = /^-\s*\*\*THEN\*\*/i;
// W1: a requirement cannot be decided from these words.
const WEAKENING_WORDS = ['尽量', '尽可能', '适当', '合理', '必要时', '视情况', '酌情'];
// W2: no acceptance check can verify these words.
const UNVERIFIABLE_WORDS = ['良好', '正确', '正常', '合理', '尽快', '及时', '符合预期', '符合要求', '按预期'];
const UNSUPPORTED_CHINESE_STRUCTURE = [
  { pattern: /^##\s+需求\s*$/, name: '## 需求' },
  { pattern: /^###\s+需求\s*:/, name: '### 需求:' },
  { pattern: /^####\s+场景\s*:/, name: '#### 场景:' },
];

function parseOptions(args) {
  let root;
  let change;
  let literal = false;
  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === '--' && !literal && change === undefined && i === args.length - 2) {
      literal = true;
    } else if (!literal && arg === '--root' && root === undefined && args[i + 1] && !args[i + 1].startsWith('-')) {
      root = args[++i];
    } else if (change === undefined && /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(arg) && arg !== 'archive') {
      change = arg;
    } else {
      throw new Error(`无效参数：${arg}。请运行 firefly validate --help。`);
    }
  }
  if (change === undefined) {
    throw new Error('请指定变更 ID（用 firefly list 查询），或运行 firefly validate all 校验整个项目。');
  }
  return { root, change: !literal && change === 'all' ? undefined : change };
}

function specFiles(directory) {
  if (!fs.existsSync(directory)) return [];
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const filePath = path.join(directory, entry.name);
    if (entry.isDirectory()) return specFiles(filePath);
    return entry.name === 'spec.md' ? [filePath] : [];
  });
}

function sectionEnd(lines, start) {
  for (let index = start + 1; index < lines.length; index += 1) {
    if (/^##\s+/.test(lines[index])) return index;
  }
  return lines.length;
}

function sectionRanges(lines, mainSpec) {
  if (mainSpec) {
    const start = lines.findIndex(line => /^##\s+Requirements\s*$/i.test(line));
    return start < 0 ? [] : [{ start, end: sectionEnd(lines, start) }];
  }
  const ranges = [];
  for (let index = 0; index < lines.length; index += 1) {
    if (/^##\s+(?:ADDED|MODIFIED)\s+Requirements\s*$/i.test(lines[index])) {
      ranges.push({ start: index, end: sectionEnd(lines, index) });
    }
  }
  return ranges;
}

function findRequirementBody(lines, headerIndex, end) {
  const body = [];
  for (let index = headerIndex + 1; index < end; index += 1) {
    const text = lines[index].trim();
    if (SCENARIO_HEADER_PATTERN.test(text) || REQUIREMENT_HEADER_PATTERN.test(text)) break;
    if (!text || METADATA_PATTERN.test(text)) continue;
    body.push({ index, text });
  }
  return body;
}

function findUnsupportedStructure(lines) {
  for (const { pattern, name } of UNSUPPORTED_CHINESE_STRUCTURE) {
    const index = lines.findIndex(line => pattern.test(line));
    if (index >= 0) return { index, name };
  }
  return undefined;
}

// E2: the content of one Source line. The path is the text after the em dash
// and before the first comma, resolved against the original project root
// (never the staging copy, which holds no record files). An absolute path is
// used as is.
function sourceLineIssues(relativePath, { index, text }, project) {
  const location = `${relativePath}:${index + 1}`;
  const content = text.match(SOURCE_LINE_PATTERN)[1].trim();
  const dash = content.indexOf('—');
  if (dash < 0) return [`${location} Source 缺少分隔符「—」（U+2014），应形如 ${SOURCE_EXAMPLE}`];
  const kind = content.slice(0, dash).trim();
  if (!SOURCE_KINDS.includes(kind)) {
    return [`${location} Source 的 kind 非法：「${kind}」，只能是 ${SOURCE_KINDS.join('、')}`];
  }
  // A doubled em dash, the Chinese dash ——, separates the same way.
  const pointer = content.slice(dash).replace(/^—+/, '').split(/[,，]/)[0].trim();
  if (!pointer) return [`${location} Source 未给出需求记录文件，应形如 ${SOURCE_EXAMPLE}`];
  const record = fs.statSync(path.resolve(project, pointer), { throwIfNoEntry: false });
  if (!record?.isFile()) {
    return [`${location} Source 指向的需求记录文件不存在：${pointer}（相对项目根解析，也可写绝对路径）`];
  }
  return [];
}

// W3: a Source line names the entry of its record file after the path, as
// `<path>, entry "<title>"`. One that names the file alone leaves a reader to
// search it: a warning on each such line, never a failure. A line that is
// already refused for its separator says nothing here.
function sourceEntryWarning(relativePath, { index, text }) {
  const content = text.match(SOURCE_LINE_PATTERN)[1].trim();
  const dash = content.indexOf('—');
  if (dash < 0) return undefined;
  const rest = content.slice(dash).replace(/^—+/, '');
  const comma = rest.search(/[,，]/);
  if (comma >= 0 && rest.slice(comma + 1).trim()) return undefined;
  return `${relativePath}:${index + 1} Source 未指明条目（W3：应形如 ${SOURCE_EXAMPLE}，逗号后写明引用的是记录文件里的哪一条）`;
}

// E1 and E2 over the delta sections: every scenario heading ends with a stable
// ID that no other scenario of the same change uses, and the block up to the
// next heading holds exactly one Source line. `warnings` collects W3.
function scenarioIssues(relativePath, lines, ranges, delta, warnings = []) {
  const issues = [];
  let scenario;
  const close = () => {
    if (!scenario) return;
    const location = `${relativePath}:${scenario.index + 1}`;
    if (scenario.sources.length === 0) {
      issues.push(`${location} Scenario 缺少 Source 行，应形如 ${SOURCE_EXAMPLE}`);
    } else if (scenario.sources.length > 1) {
      issues.push(`${location} Scenario 有 ${scenario.sources.length} 条 Source 行，每个场景恰有一条`);
    }
    for (const source of scenario.sources) {
      issues.push(...sourceLineIssues(relativePath, source, delta.project));
      const warning = sourceEntryWarning(relativePath, source);
      if (warning) warnings.push(warning);
    }
    scenario = undefined;
  };
  for (const { start, end } of ranges) {
    for (let index = start + 1; index < end; index += 1) {
      const text = lines[index].trim();
      if (SCENARIO_TITLE_PATTERN.test(text)) {
        close();
        const id = text.match(SCENARIO_ID_PATTERN)?.[1];
        const seen = id === undefined ? undefined : delta.scenarioIds.get(id);
        if (id === undefined) {
          issues.push(`${relativePath}:${index + 1} Scenario 标题缺少稳定 ID，应以 (S-数字) 结尾，如 ${text} (S-001)`);
        } else if (seen) {
          issues.push(`${relativePath}:${index + 1} Scenario ID 重复：(${id}) 已在 ${seen} 使用`);
        } else {
          delta.scenarioIds.set(id, `${relativePath}:${index + 1}`);
        }
        scenario = { index, sources: [] };
      } else if (HEADING_PATTERN.test(text)) {
        close();
      } else if (scenario && SOURCE_LINE_PATTERN.test(text)) {
        scenario.sources.push({ index, text });
      }
    }
    close();
  }
  return issues;
}

// W1 and W2: a weakening word in a requirement body line or an assertion
// line, and a word no check can verify in a THEN line. A word both lists
// hold, such as 合理, is reported once on a THEN line, under W2.
function wordingWarnings(relativePath, lines, ranges) {
  const warnings = [];
  const report = (index, text, then) => {
    const unverifiable = then ? UNVERIFIABLE_WORDS.filter(word => text.includes(word)) : [];
    const weakening = WEAKENING_WORDS.filter(word => text.includes(word) && !unverifiable.includes(word));
    const location = `${relativePath}:${index + 1}`;
    if (unverifiable.length) {
      warnings.push(`${location} THEN 含不可验证词「${unverifiable.join('、')}」（W2：${UNVERIFIABLE_WORDS.join('、')} 不能作为验收依据，请改写为可观察的结果）`);
    }
    if (weakening.length) {
      warnings.push(`${location} 含弱化词「${weakening.join('、')}」（W1：${WEAKENING_WORDS.join('、')} 使需求不可判定，请改写为明确的条件或数量）`);
    }
  };
  for (const { start, end } of ranges) {
    for (let index = start + 1; index < end; index += 1) {
      const text = lines[index].trim();
      if (ASSERTION_LINE_PATTERN.test(text)) report(index, text, THEN_LINE_PATTERN.test(text));
      if (!REQUIREMENT_HEADER_PATTERN.test(text)) continue;
      // An assertion line placed in a requirement body is reported once, as an
      // assertion.
      for (const entry of findRequirementBody(lines, index, end)) {
        if (!ASSERTION_LINE_PATTERN.test(entry.text)) report(entry.index, entry.text, false);
      }
    }
  }
  return warnings;
}

// `delta` is given for the delta spec of a change only: `{ project, scenarioIds }`,
// where project is the original project root and scenarioIds the IDs seen so
// far in the change the file belongs to.
function inspectSpec(root, filePath, mainSpec, delta) {
  const relativePath = path.relative(root, filePath);
  const lines = fs.readFileSync(filePath, 'utf8').split(/\r?\n/);
  const unsupported = findUnsupportedStructure(lines);
  if (unsupported) {
    return {
      issues: [`${relativePath}:${unsupported.index + 1} 不支持中文结构标题 ${unsupported.name}；请保留 OpenSpec 英文结构标题`],
      injections: [],
      warnings: [],
    };
  }

  const issues = [];
  const injections = [];
  const ranges = sectionRanges(lines, mainSpec);
  for (const { start, end } of ranges) {
    for (let index = start + 1; index < end; index += 1) {
      if (!REQUIREMENT_HEADER_PATTERN.test(lines[index])) continue;
      const body = findRequirementBody(lines, index, end);
      if (body.length === 0) {
        issues.push(`${relativePath}:${index + 1} Requirement 缺少需求正文`);
        continue;
      }
      const englishModal = body.find(entry => ENGLISH_MODAL_PATTERN.test(entry.text));
      const chineseModal = body.find(entry => CHINESE_MODAL_PATTERN.test(entry.text));
      const hasEnglishModal = Boolean(englishModal);
      const hasChineseModal = Boolean(chineseModal);
      if (!hasEnglishModal && !hasChineseModal) {
        issues.push(`${relativePath}:${body[0].index + 1} Requirement 缺少强制词（SHALL、MUST、必须、不得、禁止或应当）`);
        continue;
      }
      if (!hasEnglishModal && chineseModal) injections.push(chineseModal.index);
    }
  }
  if (!delta) return { issues, injections, warnings: [] };
  // The lint reads the staged content as copied, before any modal is injected.
  const sourceWarnings = [];
  return {
    issues: [...issues, ...scenarioIssues(relativePath, lines, ranges, delta, sourceWarnings)],
    injections,
    warnings: [...wordingWarnings(relativePath, lines, ranges), ...sourceWarnings],
  };
}

function parseSchema(config) {
  const lines = config.replace(/^\uFEFF/, '').split(/\r?\n/);
  const schemaIndex = lines.findIndex(line => /^schema\s*:/.test(line));
  if (schemaIndex < 0) return undefined;

  const scalar = lines[schemaIndex].replace(/^schema\s*:\s*/, '');
  const normalizedScalar = scalar.replace(/^(?:(?:!!|!|&)[^\s]+\s*)+/, '').trim();
  if (/^[>|][+-]?\d*\s*(?:#.*)?$/.test(normalizedScalar)) {
    const blockLines = [];
    for (let index = schemaIndex + 1; index < lines.length; index += 1) {
      const line = lines[index];
      if (line.trim() && !/^\s+/.test(line)) break;
      if (line.trim()) blockLines.push(line.trim());
    }
    return blockLines.join(' ').trim();
  }

  const doubleQuoted = normalizedScalar.match(/^"((?:\\.|[^"])*)"\s*(?:#.*)?$/);
  if (doubleQuoted) return JSON.parse(`"${doubleQuoted[1]}"`);
  const singleQuoted = normalizedScalar.match(/^'((?:''|[^'])*)'\s*(?:#.*)?$/);
  if (singleQuoted) return singleQuoted[1].replace(/''/g, "'");
  return normalizedScalar.replace(/\s+#.*$/, '').trim();
}

function projectConfig(root) {
  const configPath = ['config.yaml', 'config.yml']
    .map(name => path.join(root, 'openspec', name))
    .find(file => fs.existsSync(file));
  if (!configPath) throw new Error(`未找到 OpenSpec 配置：${path.join(root, 'openspec', 'config.yaml')}`);
  return configPath;
}

function requireSpecDriven(configPath) {
  const schema = parseSchema(fs.readFileSync(configPath, 'utf8'));
  if (schema !== 'spec-driven') {
    throw new Error(`中文严格校验适配器仅支持 spec-driven schema，当前为：${schema ?? '未配置'}`);
  }
}

// The spec files of every active change. The set of active changes comes from
// project-paths.mjs alone.
function activeChangeFiles(root) {
  return activeChangeIds(root).flatMap(id => specFiles(path.join(root, 'openspec', 'changes', id, 'specs')));
}

// The change a staged delta spec belongs to: openspec/changes/<id>/specs/**.
function changeIdOf(root, filePath) {
  return path.relative(path.join(root, 'openspec', 'changes'), filePath).split(path.sep)[0];
}

// `project` is the original project root: a Source line names a record file
// there, which the staging copy does not hold.
function collectInspections(root, project) {
  const mainFiles = specFiles(path.join(root, 'openspec', 'specs'));
  const changeFiles = activeChangeFiles(root);
  // Scenario IDs are unique within one change, across all of its spec files.
  const idsByChange = new Map();
  const deltaContext = filePath => {
    const changeId = changeIdOf(root, filePath);
    if (!idsByChange.has(changeId)) idsByChange.set(changeId, new Map());
    return { project, scenarioIds: idsByChange.get(changeId) };
  };
  return [
    ...mainFiles.map(filePath => ({ filePath, mainSpec: true })),
    ...changeFiles.map(filePath => ({ filePath, mainSpec: false })),
  ].map(entry => ({
    ...entry,
    ...inspectSpec(root, entry.filePath, entry.mainSpec, entry.mainSpec ? undefined : deltaContext(entry.filePath)),
  }));
}

function copyTreeDereferenced(src, dst, root, ancestors = new Set()) {
  const identity = localPath(root, src);
  const srcStat = fs.statSync(identity);
  if (srcStat.isDirectory()) {
    if (ancestors.has(identity)) throw new Error(`OpenSpec 输入包含目录循环：${src}`);
    const next = new Set(ancestors).add(identity);
    fs.mkdirSync(dst, { recursive: true });
    for (const entry of fs.readdirSync(identity, { withFileTypes: true })) {
      copyTreeDereferenced(path.join(identity, entry.name), path.join(dst, entry.name), root, next);
    }
    return;
  }
  if (srcStat.isFile()) {
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(identity, dst);
    return;
  }
  throw new Error(`unsupported file type at ${src}`);
}

function stageInputs(root, stagingRoot, change) {
  const source = path.join(root, 'openspec');
  const target = path.join(stagingRoot, 'openspec');
  const config = projectConfig(root);
  function copy(relative) {
    const input = path.join(source, relative);
    if (fs.existsSync(input)) copyTreeDereferenced(input, path.join(target, relative), root);
  }
  copy(path.basename(config));
  requireSpecDriven(projectConfig(stagingRoot));
  copy('schemas');
  fs.mkdirSync(path.join(target, 'changes'), { recursive: true });
  fs.mkdirSync(path.join(target, 'specs'), { recursive: true });
  const names = change ? [change] : activeChangeIds(root);
  for (const name of names) {
    const relative = path.join('changes', name);
    for (const entry of ['proposal.md', 'design.md', 'tasks.md', '.openspec.yaml', 'specs']) {
      copy(path.join(relative, entry));
    }
  }
  if (!change) {
    copy('specs');
  } else {
    const deltas = path.join(target, 'changes', change, 'specs');
    for (const file of specFiles(deltas)) copy(path.join('specs', path.relative(deltas, file)));
  }
}

function fingerprint(directory) {
  const hash = createHash('sha256');
  function visit(relative) {
    const file = path.join(directory, relative);
    const info = fs.statSync(file);
    if (info.isDirectory()) {
      for (const name of fs.readdirSync(file).sort()) visit(path.join(relative, name));
    } else {
      const content = fs.readFileSync(file);
      hash.update(JSON.stringify([relative, content.length])).update(content);
    }
  }
  visit('');
  return hash.digest('hex');
}

function injectNativeModals(inspections) {
  for (const inspection of inspections) {
    if (inspection.injections.length === 0) continue;
    const stagingFile = inspection.filePath;
    const lines = fs.readFileSync(stagingFile, 'utf8').split(/\r?\n/);
    for (const index of inspection.injections) lines[index] = `MUST ${lines[index]}`;
    fs.writeFileSync(stagingFile, lines.join('\n'));
  }
}

function runNativeValidation(stagingRoot, change) {
  let status = 0;
  for (const args of [
    ['validate', '--specs', '--strict', '--no-interactive'],
    change
      ? ['validate', change, '--type', 'change', '--strict', '--no-interactive']
      : ['validate', '--changes', '--strict', '--no-interactive'],
  ]) {
    // The bundled backend, with the quiet switches applied (see openspec-env.mjs).
    const result = runOpenspec(args, { cwd: stagingRoot, stdio: 'inherit' });
    if (result.error) {
      console.error(`无法执行 openspec：${result.error.message}`);
      status = 1;
    } else if (result.status !== 0) {
      status = result.status ?? 1;
    }
  }
  return status;
}

function main() {
  const args = process.argv.slice(2);
  if (args.length === 1 && ['--help', '-h'].includes(args[0])) {
    console.log(`用法：firefly validate <变更ID|all> [--root 目录]
  变更ID    校验该活跃变更和对应主规格。用 firefly list 查询 ID。
  all      校验整个项目，可能耗时较长。必须显式指定校验目标。
  --root    可选。指定项目根，默认从当前目录向上查找本地项目。
示例：firefly validate all
      firefly validate export-report（export-report 是示例变更 ID）
      firefly validate -- all（只校验 ID 恰好为 all 的变更）`);
    return 0;
  }
  let options;
  try {
    options = parseOptions(args);
  } catch (error) {
    console.error(error.message);
    return 2;
  }
  const { root, change } = options;
  const project = projectRoot(root);
  // A change directory with neither a proposal.md nor an .openspec.yaml is a
  // draft: it is skipped and named, never validated and never fatal.
  const skipped = changeDirIds(project).filter(id => id !== change && !activeChangeIds(project).includes(id));
  if (skipped.length) console.error(`已忽略非变更目录（无 proposal.md 与 .openspec.yaml）：${skipped.join('、')}`);
  if (change && !activeChangeIds(project).includes(change)) {
    console.error(`未找到活跃变更：${change}`);
    return 2;
  }
  const stagingRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'firefly-openspec-cn-'));
  try {
    stageInputs(project, stagingRoot, change);
    const inspections = collectInspections(stagingRoot, project);
    const issues = inspections.flatMap(inspection => inspection.issues);
    const warnings = inspections.flatMap(inspection => inspection.warnings);
    if (issues.length) console.error(issues.join('\n'));
    // Warnings go to stderr ahead of the native output and never change the
    // exit code.
    if (warnings.length) console.error(warnings.map(warning => `warning: ${warning}`).join('\n'));
    if (issues.length) return 1;
    const input = fingerprint(path.join(stagingRoot, 'openspec'));
    injectNativeModals(inspections);
    const status = runNativeValidation(stagingRoot, change);
    if (status === 0) console.log(`Validation input SHA-256: ${input}`);
    return status;
  } finally {
    fs.rmSync(stagingRoot, { recursive: true, force: true });
  }
}

try {
  process.exitCode = main();
} catch (error) {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
}
