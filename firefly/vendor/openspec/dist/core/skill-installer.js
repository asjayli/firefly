import { getSupportedAgents } from './agent-registry.js';
import { parse, stringify } from 'yaml';
import { createHash } from 'node:crypto';
import { promises as fs } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { transformToSharedSkillReferences } from '../utils/command-references.js';
import { generateSkillFiles, getSkillTemplates, stripVolatileFrontmatter } from './shared/skill-generation.js';
const allFiles = new Map();
/** Every file of each skill this release installs, by skill and then by path inside the skill's folder. */
export function expectedSkillFiles(version, workflows) {
    if (!workflows && allFiles.has(version))
        return allFiles.get(version);
    const files = new Map(getSkillTemplates(workflows).map(({ template, dirName }) => [
        dirName,
        new Map([...generateSkillFiles(template, version, transformToSharedSkillReferences)]
            .map(([file, text]) => [file, stripVolatileFrontmatter(text)])),
    ]));
    if (!workflows)
        allFiles.set(version, files);
    return files;
}
/** Each skill's SKILL.md: what an install is compared with to tell whether it is current. */
export function expectedSkillContents(version, workflows) {
    return new Map([...expectedSkillFiles(version, workflows)].map(([name, files]) => [name, files.get('SKILL.md')]));
}
/** Vercel writes Eve a copy with only the frontmatter its agent reads. */
export function projectSkillText(toolId, shared) {
    if (toolId !== 'eve')
        return shared;
    const header = shared.match(/^---\n([\s\S]*?)\n---\n\n?/);
    if (!header)
        return shared;
    const fields = parse(header[1]);
    delete fields['allowed-tools'];
    return `---\n${stringify(fields)}---\n${shared.slice(header[0].length)}`;
}
/** The hash GitHub reports for a skill folder holding these files (paths inside the folder). */
function skillFolderHash(files) {
    const gitObject = (type, body) => createHash('sha1').update(`${type} ${body.length}\0`).update(body).digest();
    const tree = (entries) => {
        const blobs = new Map();
        const dirs = new Map();
        for (const [file, text] of entries) {
            const [head, ...rest] = file.split('/');
            if (rest.length)
                dirs.set(head, [...(dirs.get(head) ?? []), [rest.join('/'), text]]);
            else
                blobs.set(head, gitObject('blob', Buffer.from(text)));
        }
        // Git sorts a folder as if its name ended in `/`.
        const rows = [
            ...[...blobs].map(([name, sha]) => ({ key: name, row: Buffer.concat([Buffer.from(`100644 ${name}\0`), sha]) })),
            ...[...dirs].map(([name, sub]) => ({ key: `${name}/`, row: Buffer.concat([Buffer.from(`40000 ${name}\0`), tree(sub)]) })),
        ].sort((x, y) => (x.key < y.key ? -1 : x.key > y.key ? 1 : 0));
        return gitObject('tree', Buffer.concat(rows.map(r => r.row)));
    };
    return tree([...files]).toString('hex');
}
/**
 * The lock file the `skills` command keeps for this machine, and what it
 * holds. That command starts over from a lock file it can't read or an older
 * version of it; so does this.
 */
async function globalSkillLock() {
    const stateHome = process.env.XDG_STATE_HOME;
    const lockPath = stateHome
        ? path.join(stateHome, 'skills', '.skill-lock.json')
        : path.join(os.homedir(), '.agents', '.skill-lock.json');
    let lock = { version: 3, skills: {}, dismissed: {} };
    try {
        const saved = JSON.parse(await fs.readFile(lockPath, 'utf8'));
        if (typeof saved.version === 'number' && saved.version >= 3 && saved.skills)
            lock = saved;
    }
    catch {
        // Nothing usable there yet.
    }
    return { lockPath, lock };
}
async function saveGlobalSkillLock(lockPath, lock) {
    await fs.mkdir(path.dirname(lockPath), { recursive: true });
    await fs.writeFile(lockPath, JSON.stringify(lock, null, 2));
}
/**
 * Records global skills in the `skills` command's lock file as coming from this
 * release's GitHub tag, which holds the same text, so `npx skills update -g`,
 * `list` and `remove` treat them like any skill installed from GitHub.
 */
async function recordGlobalSkills(names, expected, version) {
    if (!names.length)
        return;
    const { lockPath, lock } = await globalSkillLock();
    const now = new Date().toISOString();
    for (const name of names) {
        lock.skills[name] = {
            source: 'Fission-AI/OpenSpec',
            sourceType: 'github',
            sourceUrl: 'https://github.com/Fission-AI/OpenSpec.git',
            ref: `v${version}`,
            skillPath: `skills/${name}/SKILL.md`,
            skillFolderHash: skillFolderHash(expected.get(name)),
            installedAt: lock.skills[name]?.installedAt ?? now,
            updatedAt: now,
        };
    }
    await saveGlobalSkillLock(lockPath, lock);
}
/** Takes skills out of that lock file: they are no longer installed for this machine. */
async function forgetGlobalSkills(names) {
    if (!names.length)
        return;
    const { lockPath, lock } = await globalSkillLock();
    if (!names.some(name => Object.hasOwn(lock.skills, name)))
        return;
    for (const name of names)
        delete lock.skills[name];
    await saveGlobalSkillLock(lockPath, lock);
}
/** The one folder every agent that reads shared skills reads them from, in a project and on a machine. */
function releaseSkillsDir(scope, cwd) {
    return path.join(scope === 'global' ? os.homedir() : cwd, '.agents', 'skills');
}
// The two agents that read the shared folder in a project but a folder of their own on a machine.
const OWN_MACHINE_SKILLS_DIR = new Set(['antigravity', 'antigravity-cli']);
/**
 * Where an agent reads the skills of a release at a scope, or null when it
 * cannot hold them there. The agents that read the shared folder read one copy.
 */
function agentSkillsDir(agent, scope, cwd) {
    if (agent.universal && (scope === 'project' || !OWN_MACHINE_SKILLS_DIR.has(agent.id))) {
        return releaseSkillsDir(scope, cwd);
    }
    return scope === 'global' ? agent.globalSkillsDir : path.join(cwd, agent.projectSkillsDir);
}
/**
 * Eve's SKILL.md: it rejects every frontmatter field but these, so the rest
 * is left out and the body follows the header after a single blank line.
 */
function eveSkillText(raw) {
    const match = raw.match(/^\uFEFF?---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
    if (!match)
        return raw;
    const data = (parse(match[1]) ?? {});
    const kept = {};
    if (typeof data.name === 'string')
        kept.name = data.name;
    if (typeof data.description === 'string')
        kept.description = data.description;
    if (typeof data.license === 'string')
        kept.license = data.license;
    if (data.compatibility !== undefined)
        kept.compatibility = data.compatibility;
    if (typeof data.version === 'string' || typeof data.version === 'number')
        kept.version = data.version;
    if (data.metadata && typeof data.metadata === 'object' && !Array.isArray(data.metadata))
        kept.metadata = data.metadata;
    const content = match[2].replace(/^\r?\n/, '');
    if (Object.keys(kept).length === 0)
        return content;
    return `---\n${stringify(kept).trimEnd()}\n---\n${content}`;
}
/** Writes a skill's files into a folder that holds nothing else, replacing what was there. */
async function writeSkillFiles(dir, files, agent) {
    await fs.rm(dir, { recursive: true, force: true });
    for (const [file, text] of files) {
        await fs.mkdir(path.dirname(path.join(dir, file)), { recursive: true });
        await fs.writeFile(path.join(dir, file), agent === 'eve' && file.toLowerCase() === 'skill.md' ? eveSkillText(text) : text);
    }
}
/**
 * Points `link` at `target` by a relative path, replacing what is at `link`.
 * False when the link cannot be made, as without the rights Windows asks for.
 */
async function linkSkillFolder(link, target) {
    try {
        await fs.rm(link, { recursive: true, force: true });
        await fs.mkdir(path.dirname(link), { recursive: true });
        await fs.symlink(path.relative(path.dirname(link), target), link, 'dir');
        return true;
    }
    catch {
        return false;
    }
}
export async function installReleaseSkills(targets, names, version) {
    const failures = new Map();
    if (!names.length)
        return failures;
    const expected = expectedSkillFiles(version);
    // The skills ship inside this package: installing them copies this
    // version's own text from folder to folder and needs no network.
    const scope = targets.scope;
    const cwd = path.resolve(targets.cwd ?? process.cwd());
    const registry = getSupportedAgents();
    const dirs = new Map();
    for (const id of new Set(targets.agents)) {
        const agent = registry.find(candidate => candidate.id === id);
        const dir = agent && agentSkillsDir(agent, scope, cwd);
        if (!agent)
            failures.set(id, new Error(`Unknown agent "${id}"`));
        else if (!dir)
            failures.set(id, new Error(`${agent.name} does not support global skill installation`));
        else
            dirs.set(id, dir);
    }
    // A copy in each agent's own folder when they all read the same one, and
    // always in a project on Windows, where a link cannot travel in a checkout.
    // Otherwise one copy in the shared folder and links to it. Eve is always
    // written its own copy: its SKILL.md is not the shared one.
    const copyOnly = (scope === 'project' && process.platform === 'win32') || new Set(dirs.values()).size <= 1;
    const installed = [];
    for (const name of names) {
        const files = expected.get(name);
        const sharedDir = path.join(releaseSkillsDir(scope, cwd), name);
        let shared = null;
        try {
            if (!copyOnly) {
                await writeSkillFiles(sharedDir, files, '');
                shared = sharedDir;
            }
        }
        catch (error) {
            for (const id of dirs.keys())
                failures.set(id, error);
            continue;
        }
        // Agents that read one folder get one copy between them.
        const written = new Set();
        for (const [id, dir] of dirs) {
            const agentDir = path.join(dir, name);
            try {
                if (!written.has(agentDir)) {
                    if (shared === null || id === 'eve')
                        await writeSkillFiles(agentDir, files, id);
                    else if (agentDir !== shared && !(await linkSkillFolder(agentDir, shared)))
                        await writeSkillFiles(agentDir, files, id);
                    written.add(agentDir);
                }
                installed.push({ agent: id, skill: name, dir: agentDir });
            }
            catch (error) {
                failures.set(id, error);
            }
        }
    }
    if (scope === 'global') {
        await recordGlobalSkills([...new Set(installed.map(entry => entry.skill))], expected, version);
    }
    const matches = async (dir, name) => {
        for (const [file, text] of expected.get(name) ?? []) {
            const found = await fs.readFile(path.join(dir, file), 'utf8').catch(() => undefined);
            if (found?.replaceAll('\r\n', '\n') !== text)
                return false;
        }
        return true;
    };
    for (const agent of targets.agents) {
        if (failures.has(agent))
            continue;
        for (const name of names) {
            const entry = installed.find(target => target.agent === agent && target.skill === name);
            if (entry && scope === 'project')
                continue;
            if (entry && await matches(entry.dir, name))
                continue;
            failures.set(agent, new Error(`${agent} did not install ${name}`));
            break;
        }
    }
    return failures;
}
/**
 * Takes skills out of every agent's folder. A folder that cannot be removed
 * is left for the caller to find: both callers look at what is still there
 * afterwards and name it, which is a better message than the error itself.
 * Only the lock file is this function's to report.
 */
export async function removeManagedSkills(targets, names) {
    if (!names.length)
        return;
    const scope = targets.scope;
    const cwd = path.resolve(targets.cwd ?? process.cwd());
    const registry = getSupportedAgents();
    for (const id of new Set(targets.agents)) {
        const agent = registry.find(candidate => candidate.id === id);
        const dir = agent && agentSkillsDir(agent, scope, cwd);
        if (!dir)
            continue;
        for (const name of names) {
            await fs.rm(path.join(dir, name), { recursive: true, force: true }).catch(() => undefined);
        }
    }
    if (scope === 'global')
        await forgetGlobalSkills(names);
}
//# sourceMappingURL=skill-installer.js.map