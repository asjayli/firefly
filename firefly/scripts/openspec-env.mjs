import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// How firefly runs the OpenSpec backend. The backend is the copy vendored in
// the skill package, vendor/openspec: a build without telemetry, update check
// or any other way to reach the network, so nothing firefly runs does. The
// switches below stay as a second line of defence, and they hold for whatever
// backend FIREFLY_OPENSPEC names, which is how the tests point firefly at a
// stub.

// The roots the bundled backend is looked up under: where the running script
// was invoked, then where Node resolved it. A user may keep the scripts folder
// behind a symbolic link (see bundle.mjs); the backend sits beside the
// package, not beside the link's target, so the invoked path answers first.
// A module imported from elsewhere has an entry of its own, so the real
// location is the fallback.
function packageRoots() {
  const roots = [];
  if (process.argv[1]) roots.push(path.resolve(path.dirname(process.argv[1]), '..'));
  roots.push(path.join(path.dirname(fileURLToPath(import.meta.url)), '..'));
  return roots;
}

const BACKEND = ['vendor', 'openspec', 'bin', 'openspec.js'];

// backendPath — the bundled backend under the first root that holds it, or
// null when no root does.
export function backendPath() {
  return packageRoots().map(root => path.join(root, ...BACKEND)).find(file => fs.existsSync(file)) ?? null;
}

export const QUIET_BACKEND = Object.freeze({
  // OpenSpec's own switch: telemetry is off when this is anything but an on-value.
  OPENSPEC_TELEMETRY: '0',
  // The standard it honours as well.
  DO_NOT_TRACK: '1',
  // No request to the npm registry for a newer version.
  OPENSPEC_NO_UPDATE_CHECK: '1',
});

// backendEnvironment <extra> — the environment of a backend call: the
// caller's, with the quiet switches applied over it.
export function backendEnvironment(extra = {}) {
  return { ...process.env, ...QUIET_BACKEND, ...extra };
}

// backendCommand — the executable and its prefix arguments, or null when
// there is no backend to start.
export function backendCommand() {
  const named = process.env.FIREFLY_OPENSPEC;
  if (named) return fs.existsSync(named) ? [named] : null;
  const bundled = backendPath();
  return bundled ? [process.execPath, bundled] : null;
}

// runOpenspec <args> <options> — spawnSync of the backend, with the quiet
// switches applied over the environment the caller passes. A backend that is
// not there answers the way a missing executable does.
export function runOpenspec(args, options = {}) {
  const command = backendCommand();
  const { env, ...rest } = options;
  if (!command) {
    const missing = process.env.FIREFLY_OPENSPEC ?? [...new Set(packageRoots().map(root => path.join(root, ...BACKEND)))].join(', ');
    return { status: 127, error: Object.assign(new Error(`no OpenSpec backend at ${missing}`), { code: 'ENOENT' }) };
  }
  return spawnSync(command[0], [...command.slice(1), ...args], { ...rest, env: backendEnvironment(env) });
}
