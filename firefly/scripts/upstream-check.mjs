import fs from 'node:fs';
import path from 'node:path';
import { runOpenspec } from './openspec-env.mjs';

// Compare the OpenSpec backend bundled with the skill package against the
// baseline recorded in references/upstreams.json. Usage:
// node upstream-check.mjs <skill-root>. Exit 1 on DRIFT or MISS: validation
// then means something other than what was tested, or nothing can run.
const skillRoot = process.argv[2];
if (!skillRoot) {
  console.error('usage: node upstream-check.mjs <skill-root>');
  process.exit(2);
}
const upstreams = JSON.parse(fs.readFileSync(path.join(skillRoot, 'references', 'upstreams.json'), 'utf8'));
const baseline = String(upstreams.openspec?.ref ?? '').replace(/^[^0-9]*/, '');

const result = runOpenspec(['--version'], { encoding: 'utf8' });
if (result.error?.code === 'ENOENT') {
  console.log(`MISS openspec: the backend bundled with the skill package is missing (${result.error.message}); firefly init, validate and list need it (baseline ${baseline})`);
  process.exitCode = 1;
} else if (result.error || result.status !== 0) {
  console.log(`MISS openspec --version failed (${result.error?.message ?? `exit ${result.status}`}); baseline ${baseline}`);
  process.exitCode = 1;
} else {
  const actual = `${result.stdout ?? ''}${result.stderr ?? ''}`.match(/\d+\.\d+\.\d+/)?.[0];
  if (!baseline) {
    console.log(`OK openspec ${actual ?? 'unknown version'} (no baseline in upstreams.json)`);
  } else if (actual === baseline) {
    console.log(`OK openspec ${actual} (bundled, baseline ${baseline})`);
  } else {
    console.log(`DRIFT openspec ${actual ?? 'unknown version'}: the backend bundled with the skill package is not the one recorded as verified, ${baseline}; reinstall from the complete package`);
    process.exitCode = 1;
  }
}
