import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

// Compare the OpenSpec on PATH with the baseline firefly was verified
// against. Usage: node upstream-check.mjs <skill-root>. Exit 1 on DRIFT or
// MISS: validation then means something other than what was tested.
const upstreams = JSON.parse(fs.readFileSync(path.join(process.argv[2], 'references', 'upstreams.json'), 'utf8'));
const baseline = String(upstreams.openspec?.ref ?? '').replace(/^[^0-9]*/, '');

const result = spawnSync('openspec', ['--version'], { encoding: 'utf8' });
if (result.error?.code === 'ENOENT') {
  console.log(`MISS openspec: not installed or not on PATH; firefly init, validate and list need it (baseline ${baseline})`);
  process.exitCode = 1;
} else if (result.error || result.status !== 0) {
  console.log(`MISS openspec --version failed (${result.error?.message ?? `exit ${result.status}`}); baseline ${baseline}`);
  process.exitCode = 1;
} else {
  const actual = `${result.stdout ?? ''}${result.stderr ?? ''}`.match(/\d+\.\d+\.\d+/)?.[0];
  if (!baseline) {
    console.log(`OK openspec ${actual ?? 'unknown version'} (no baseline in upstreams.json)`);
  } else if (actual === baseline) {
    console.log(`OK openspec ${actual} (baseline ${baseline})`);
  } else {
    console.log(`DRIFT openspec ${actual ?? 'unknown version'}; firefly was verified against ${baseline}: validate means there what was tested, and something else here`);
    process.exitCode = 1;
  }
}
