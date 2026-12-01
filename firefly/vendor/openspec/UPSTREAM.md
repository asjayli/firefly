# OpenSpec 受控副本

| 项 | 内容 |
|---|---|
| 上游 | <https://github.com/Fission-AI/OpenSpec>，MIT，见 `LICENSE` |
| 版本 | 标签 `v2.2.0` |
| 改造 | 提交 `0b9d8c82`（`0b9d8c82d62fc29c79de99b86378ac76564c09be`），分支 `firefly`（本地检出 `/code/ai/OpenSpec`）；改造内容见 `FIREFLY-PATCHES.md` |
| 源码 | 仓库的 `vendor/patches/openspec-v2.2.0-firefly.patch` 是这个提交相对标签的补丁，检出标签后 `git am` 即得本副本的源码 |
| 内容 | `bin/`、`dist/`（只含 `*.js`）、`schemas/`、`LICENSE`，加上生产依赖 `node_modules/`（57 份包目录，由 `package-lock.json` 钉住；类型声明、source map 与说明文档已剔除，只留各包的许可文件） |

## 用途

firefly 的规格后端。`firefly/scripts/openspec-env.mjs` 默认运行 `bin/openspec.js`；安装器把它当作技能包的一部分复制并校验。

## 保证

这个构建没有遥测、不检查更新、不依赖 `skills` 包，运行时不联网。证明与做法见 `FIREFLY-PATCHES.md`，以及 firefly 的 `tests/test-no-telemetry.sh`。

## 更新

见仓库的 `docs/upstream-sync.md`。
