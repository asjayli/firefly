import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

// Whether a command script is the one Node was asked to run. A script that
// other scripts import as a module — coverage, ledger-summary, open — runs
// its command only when it is the entry. Node spells the entry two ways:
// import.meta.url is the file after its symbolic links are resolved, and
// process.argv[1] is the path as it was given. Through a scripts folder a
// user keeps behind a symbolic link (see bundle.mjs) the two differ, so both
// are resolved before they are compared.

export function isMain(url) {
  try {
    return Boolean(process.argv[1]) && fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(url));
  } catch {
    return false;
  }
}
