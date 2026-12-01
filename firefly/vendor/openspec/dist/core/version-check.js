// Where this CLI was installed from and how it was installed. This build
// carries no update check: it never asks a registry or a release feed for a
// newer version, so nothing here opens a connection. What remains describes
// the local install, for `openspec version`.
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import { FileSystemUtils } from '../utils/file-system.js';
/**
 * Directory the running CLI was loaded from, or null when it cannot be
 * resolved. Reported by `openspec version`, so anyone who upgraded but still
 * runs an old binary — a stale pnpm/volta/npx shim, or two installs on PATH —
 * can see which copy is actually answering.
 */
export function getInstallDir() {
    // The binary is not a package install, so no package-manager logic applies.
    // Resolved at runtime from this module's own (symlink-resolved) location.
    // require.resolve would be resolved by the binary's bundler at build time,
    // baking the build machine's path into it.
    const packageJson = fileURLToPath(new URL('../../package.json', import.meta.url));
    return fs.existsSync(packageJson) ? path.dirname(packageJson) : null;
}
/**
 * True when the running CLI resolves from a `node_modules` belonging to the
 * project being updated or any ancestor of it — the hoisted-root layout npm and
 * pnpm workspaces produce. Anchored on the target path rather than the working
 * directory, since `openspec update <path>` and running from a sub-package are
 * both normal. Never throws: process.cwd() fails when the directory has been
 * deleted, and a wrong report must not take down a successful command.
 */
export function isProjectLocalInstall(installDir, projectPath = '.') {
    if (!installDir)
        return false;
    // Windows paths differ in case and drive-letter casing between sources.
    const normalize = (value) => process.platform === 'win32' ? value.toLowerCase() : value;
    try {
        let dir = FileSystemUtils.canonicalizeExistingPath(projectPath);
        const target = normalize(FileSystemUtils.canonicalizeExistingPath(installDir));
        for (;;) {
            if (target.startsWith(normalize(path.join(dir, 'node_modules') + path.sep))) {
                return true;
            }
            const parent = path.dirname(dir);
            if (parent === dir)
                return false;
            dir = parent;
        }
    }
    catch {
        return false;
    }
}
/**
 * True for the throwaway caches npx/pnpm dlx/bunx unpack into. Telling those
 * users to install globally would create the second copy on PATH they were
 * deliberately avoiding.
 */
export function isEphemeralRunnerInstall(installDir) {
    if (!installDir)
        return false;
    const segments = installDir.split(/[\\/]/).map((segment) => segment.toLowerCase());
    return segments.some((segment, i) => segment === '_npx' ||
        segment === '_bunx' ||
        // Only a package manager's own cache, never a user directory that
        // happens to be called "dlx". Windows uses pnpm-cache for the same job.
        (segment === 'dlx' &&
            ['pnpm', 'bun', '.pnpm', 'pnpm-cache', 'bun-cache'].includes(segments[i - 1] ?? '')));
}
/**
 * Directories npm installs global packages into. Derived from the running node
 * rather than by shelling out to `npm prefix -g`, which would cost more than
 * the version check itself. Only a hint: `process.execPath` is realpath'd, so
 * on Homebrew it lands in the Cellar rather than the brew prefix — which is
 * why the install's own layout is the primary signal below.
 */
export function npmGlobalRoots() {
    const roots = [];
    const nodeDir = path.dirname(process.execPath);
    if (process.platform === 'win32') {
        roots.push(path.join(nodeDir, 'node_modules'));
        if (process.env.APPDATA) {
            roots.push(path.join(process.env.APPDATA, 'npm', 'node_modules'));
        }
    }
    else {
        roots.push(path.resolve(nodeDir, '..', 'lib', 'node_modules'));
    }
    const prefix = process.env.npm_config_prefix;
    if (prefix) {
        roots.push(process.platform === 'win32'
            ? path.join(prefix, 'node_modules')
            : path.join(prefix, 'lib', 'node_modules'));
    }
    return roots;
}
/**
 * The prefix of an npm global install, read from the install's own shape:
 * `<prefix>/lib/node_modules/<pkg>` on POSIX, `<prefix>/node_modules/<pkg>` on
 * Windows. Self-describing, so it holds for Homebrew, nvm, Debian and anywhere
 * else npm's prefix is not derivable from the node binary. Null when the
 * layout does not match.
 */
export function npmPrefixFromInstallDir(installDir) {
    if (!installDir)
        return null;
    let dir = installDir;
    for (;;) {
        const parent = path.dirname(dir);
        if (parent === dir)
            return null;
        if (path.basename(dir).toLowerCase() === 'node_modules')
            break;
        dir = parent;
    }
    const container = path.dirname(dir);
    if (process.platform === 'win32')
        return container;
    // POSIX npm always nests the root under lib/.
    return path.basename(container).toLowerCase() === 'lib' ? path.dirname(container) : null;
}
/**
 * True only when npm itself owns this copy. Everything else — a pnpm, bun,
 * yarn or volta global — would be made worse by `npm install -g`, which adds a
 * second copy that may not even be the one on PATH.
 */
export function isNpmGlobalInstall(installDir, roots = npmGlobalRoots()) {
    if (!installDir)
        return false;
    // Another manager's layout can still look like npm's (volta nests a whole
    // node install), so who owns it is decided before where it sits.
    if (detectPackageManager(installDir) !== 'npm')
        return false;
    const normalize = (value) => process.platform === 'win32' ? value.toLowerCase() : value;
    const target = normalize(installDir);
    if (roots.some((root) => target.startsWith(normalize(root + path.sep))))
        return true;
    // The derived roots miss any prefix that is not beside the node binary, so
    // fall back to the install's own shape plus the bin directory npm would
    // have written the shim into.
    const prefix = npmPrefixFromInstallDir(installDir);
    if (!prefix)
        return false;
    try {
        // Corroborate with something npm itself wrote: the bin dir on POSIX, the
        // .cmd shim on Windows. The prefix alone proves nothing — it is just the
        // parent of the node_modules dir the CLI resolved from, so a hand-copied
        // portable tree would pass and be offered an npm upgrade it never had.
        return fs.existsSync(process.platform === 'win32' ? path.join(prefix, 'openspec.cmd') : path.join(prefix, 'bin'));
    }
    catch {
        return false;
    }
}
/**
 * True when the CLI is running from a clone rather than an install. No package
 * manager owns it: the version is whatever the branch says.
 */
export function isSourceCheckout(installDir) {
    if (!installDir)
        return false;
    try {
        return fs.existsSync(path.join(installDir, '.git'));
    }
    catch {
        return false;
    }
}
function detectKnownPackageManager(installDir) {
    const segments = (installDir ?? '').split(/[\\/]/).map((segment) => segment.toLowerCase());
    const has = (...names) => names.some((name) => segments.includes(name));
    // Homebrew and Nix both build the package into npm's own layout
    // (`lib/node_modules/<pkg>` with `bin` beside it), so they are named before
    // anything reads that layout as an npm global (#2186).
    if (segments.some((segment, index) => segment === 'cellar' && segments[index + 1] === 'openspec')) {
        return 'homebrew';
    }
    if (segments[0] === '' && segments[1] === 'nix' && segments[2] === 'store')
        return 'nix';
    if (has('.volta') || (has('volta') && has('tools') && has('image')))
        return 'volta';
    if (has('.bun', '_bunx', 'bun-cache'))
        return 'bun';
    if (has('_npx'))
        return 'npm';
    if (has('.pnpm', '.pnpm-global', 'pnpm-cache'))
        return 'pnpm';
    if (has('pnpm') && has('global', 'dlx', 'store'))
        return 'pnpm';
    if (has('.yarn') || (has('yarn') && has('global')))
        return 'yarn';
    return null;
}
/**
 * The package manager that owns this copy, so the report names the one the
 * user's setup will actually answer to.
 */
export function detectPackageManager(installDir) {
    return detectKnownPackageManager(installDir) ?? 'npm';
}
function detectGlobalPackageManager(installDir) {
    const owner = detectKnownPackageManager(installDir);
    if (owner === 'homebrew' || owner === 'nix')
        return owner;
    if (isNpmGlobalInstall(installDir))
        return 'npm';
    if (!installDir)
        return null;
    const segments = installDir.split(/[\\/]/).map((segment) => segment.toLowerCase());
    const has = (...names) => names.some((name) => segments.includes(name));
    const hasSequence = (...names) => segments.some((_, index) => names.every((name, offset) => segments[index + offset] === name));
    if (hasSequence('.volta', 'tools', 'image') || hasSequence('volta', 'tools', 'image')) {
        return 'volta';
    }
    if (has('.pnpm-global') || hasSequence('pnpm', 'global'))
        return 'pnpm';
    if (hasSequence('yarn', 'global') || hasSequence('yarn', 'data', 'global'))
        return 'yarn';
    if (hasSequence('.bun', 'install', 'global'))
        return 'bun';
    return null;
}
/** Describes the running copy without guessing when its owner is ambiguous. */
export function getCliInstallInfo(installDir = getInstallDir(), projectPath = '.') {
    if (!installDir) {
        return { location: null, packageManager: null, scope: null };
    }
    if (isSourceCheckout(installDir)) {
        return { location: installDir, packageManager: null, scope: 'source' };
    }
    if (isEphemeralRunnerInstall(installDir)) {
        return {
            location: installDir,
            packageManager: detectKnownPackageManager(installDir),
            scope: 'temporary',
        };
    }
    if (isProjectLocalInstall(installDir, projectPath)) {
        return {
            location: installDir,
            packageManager: detectKnownPackageManager(installDir),
            scope: 'project',
        };
    }
    const packageManager = detectGlobalPackageManager(installDir);
    return {
        location: installDir,
        packageManager,
        scope: packageManager ? 'global' : null,
    };
}
/** Builds the concise human-readable form of the version report. */
export function buildVersionReportLines(version, install) {
    const details = [install.packageManager, install.scope].filter(Boolean).join(', ');
    return [`OpenSpec ${version}${details ? ` (${details})` : ''}`];
}
//# sourceMappingURL=version-check.js.map