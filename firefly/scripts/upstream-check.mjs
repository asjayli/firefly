import fs from 'node:fs';
import path from 'node:path';
import { isMain } from './main-entry.mjs';
import { runOpenspec } from './openspec-env.mjs';

// Compare the OpenSpec backend bundled with the skill package against the
// baseline recorded in references/upstreams.json. Usage:
// node upstream-check.mjs <skill-root>. Exit 1 on DRIFT or MISS: validation
// then means something other than what was tested, or nothing can run.

// backendStatus <skill-root> — { state, line }: state is OK, DRIFT or MISS
// and line is what the command prints for it.
export function backendStatus(skillRoot) {
  const upstreams = JSON.parse(fs.readFileSync(path.join(skillRoot, 'references', 'upstreams.json'), 'utf8'));
  const baseline = String(upstreams.openspec?.ref ?? '').replace(/^[^0-9]*/, '');

  const result = runOpenspec(['--version'], { encoding: 'utf8' });
  if (result.error?.code === 'ENOENT') {
    return { state: 'MISS', line: `MISS openspec: the backend bundled with the skill package is missing (${result.error.message}); firefly init, validate and list need it (baseline ${baseline})` };
  }
  if (result.error || result.status !== 0) {
    return { state: 'MISS', line: `MISS openspec --version failed (${result.error?.message ?? `exit ${result.status}`}); baseline ${baseline}` };
  }
  const actual = `${result.stdout ?? ''}${result.stderr ?? ''}`.match(/\d+\.\d+\.\d+/)?.[0];
  if (!baseline) return { state: 'OK', line: `OK openspec ${actual ?? 'unknown version'} (no baseline in upstreams.json)` };
  if (actual === baseline) return { state: 'OK', line: `OK openspec ${actual} (bundled, baseline ${baseline})` };
  return { state: 'DRIFT', line: `DRIFT openspec ${actual ?? 'unknown version'}: the backend bundled with the skill package is not the one recorded as verified, ${baseline}; reinstall from the complete package` };
}

if (isMain(import.meta.url)) {
  const skillRoot = process.argv[2];
  if (!skillRoot) {
    console.error('usage: node upstream-check.mjs <skill-root>');
    process.exit(2);
  }
  const status = backendStatus(skillRoot);
  console.log(status.line);
  if (status.state !== 'OK') process.exitCode = 1;
}
