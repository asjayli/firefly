# Third-Party Notices

The Firefly skill is distributed under the MIT license included in the skill directory.
The following notices record upstream dependencies and derivations.

## OpenSpec

[OpenSpec](https://github.com/Fission-AI/OpenSpec) 2.2.0 (tag `v2.2.0`) is
MIT-licensed and ships inside the skill package as a controlled copy under
`firefly/vendor/openspec/`: telemetry, the update check, the self-upgrade, the
standalone install and the `skills` package dependency are removed, so the
backend never reaches the network. `firefly/vendor/openspec/UPSTREAM.md`
records the commit it was built from and `FIREFLY-PATCHES.md` beside it lists
every change; `scripts/vendor-openspec.mjs` rebuilds the copy. The Firefly
proposal guide and the spec-sync reference draw on OpenSpec workflow material.

The copy carries OpenSpec's production dependencies, 56 packages pinned by
`firefly/vendor/openspec/package-lock.json`, under their own licenses: MIT
(`@inquirer/*`, `chalk`, `commander`, `ora`, `zod`, `picomatch`, `tinyglobby`
and the rest), ISC (`cli-width`, `isexe`, `mute-stream`, `signal-exit`,
`which`, `yaml`) and BSD-3-Clause (`diff`). Each package keeps its license
file in place. The agent folder table in `src/core/agent-registry.ts` of the
patched source is data taken from the MIT-licensed
[skills](https://github.com/vercel-labs/skills) package at 1.8.1.

## superpowers

The draw, tasks, implement, context, TDD, and review guides evolved from
workflows in [superpowers](https://github.com/obra/superpowers), which is
MIT-licensed. The clarification and task-brief behavior was reviewed against
[Superpowers 7.0.2](https://github.com/obra/superpowers/releases/tag/v7.0.2).

## Optional runtime tools

- [mermaid-cli](https://github.com/mermaid-js/mermaid-cli), MIT, renders diagrams.
- [ripgrep](https://github.com/BurntSushi/ripgrep), MIT or Unlicense, accelerates task scanning.
