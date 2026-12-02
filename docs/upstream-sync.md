# 上游同步

firefly 带着两份上游副本，各自的做法不同：

| 副本 | 位置 | 是否随技能分发 | 来源 |
|---|---|---|---|
| OpenSpec 2.2.0 | `firefly/vendor/openspec/` | 是，作为规格后端随技能包安装 | `/code/ai/OpenSpec` 的 `firefly` 分支，提交 `0b9d8c82`，基于标签 `v2.2.0` |
| superpowers 7.0.2 | `vendor/superpowers/` | 否，只作对照与再吸收的来源 | `/code/ai/superpowers` 的 `firefly` 分支，提交 `0c0f2b6`，基于标签 `v7.0.2` |

两条分支的改动各存成一份源码补丁：`vendor/patches/openspec-v2.2.0-firefly.patch` 与 `vendor/patches/superpowers-v7.0.2-firefly.patch`。检出对应的标签后 `git am` 这份补丁，得到的树与分支提交逐字节相同（用树哈希核对过）。两条分支只存在于本机，没有推送到上游，所以这两份补丁是本仓库自己重建源码的依据。

两处副本都不得手工改写。要改内容，改上游检出里的 `firefly` 分支，再按下面的步骤重新生成。

## 一、两个上游检出

都是上游仓库的本地克隆，各有一条 `firefly` 分支：

- `main` 跟进上游，不做任何改动。
- `firefly` 分支从某个发布标签切出，只做一类改动：去掉遥测与联网入口。改动清单与证明写在各自的 `FIREFLY-PATCHES.md` 或 `UPSTREAM.md` 里。
- 两条分支都不推送到上游。

## 二、OpenSpec：从检出生成包内副本

前提：检出在 `firefly` 分支上、工作树干净、已经 `pnpm build`，本机能访问 npm 仓库（安装生产依赖时要用一次；这是开发机的操作，不是用户机器上的事）。

```sh
node scripts/vendor-openspec.mjs /code/ai/OpenSpec
```

目标目录不存在，或是这个脚本上一次写出的副本时才动手，别的东西挡在那里就拒绝运行。脚本会拒绝不是 `firefly` 分支的检出、带有未提交改动的检出、仍然依赖 `skills` 包的构建，以及 `dist/` 里仍有联网调用的构建。它替换上一次的副本，复制 `bin/`、`dist/`（只含 `*.js`）、`schemas/`、`LICENSE`，写一份只含运行所需字段的 `package.json`，用 npm 安装生产依赖（扁平布局，没有符号链接；依赖清单没变时沿用上一次的 `package-lock.json`，重新解析出来的版本不会悄悄变），剔除类型声明、source map、说明文档和 `.bin`，写 `UPSTREAM.md`，最后把检出上的提交写成源码补丁 `vendor/patches/openspec-<标签>-firefly.patch`。

生成后要做的核对：

1. `node firefly/vendor/openspec/bin/openspec.js --version` 输出 `references/upstreams.json` 里记录的版本。
2. `bash tests/test-no-telemetry.sh`：包内后端在不设关闭变量时不联网，firefly 传给它的每条命令都不联网。
3. `bash tests/test-standalone-install.sh` 与 `bash tests/test-chinese-openspec-workflow.sh`：安装、诊断、真实规格流程。
4. `git status` 里 `firefly/vendor/openspec/` 的变化与上游改动对得上：除 `node_modules/` 与 `package-lock.json` 外，不应有别的文件变化。

## 三、OpenSpec：跟随上游升级

1. 在 `/code/ai/OpenSpec` 的 `main` 上跟进上游，确认新的发布标签。
2. 从新标签重建 `firefly` 分支，重新应用 `FIREFLY-PATCHES.md` 列出的改造。冲突集中在 `src/cli/index.ts`、`src/core/version-check.ts`、`src/core/skill-installer.ts`、`src/core/config-schema.ts`。
3. 上游若改了技能安装逻辑，对照 `skill-installer.ts` 的本地实现核对布局是否仍然一致；代理注册表有增减时，按 `scripts/generate-agent-registry.mjs` 头部的说明重新导出。
4. 在检出上做完 `FIREFLY-PATCHES.md` 第三节的验证：`pnpm build`、`pnpm lint`、`pnpm test`，源码、产物与生产依赖里没有联网原语，`strace -f -e trace=connect` 下命令面零连接。
5. 提交到 `firefly` 分支，回到第二节重新生成包内副本（源码补丁随之更新），再更新 `firefly/references/upstreams.json` 里的提交号与 `THIRD_PARTY_NOTICES.md` 里的依赖许可清单。

## 四、superpowers：导出对照副本

先删掉旧目录（`srm -rf -- /code/asjayli/firefly/vendor/superpowers`，预览后用确认行执行），免得上一版遗留的文件混进来，再导出并写补丁：

```sh
mkdir vendor/superpowers
git -C /code/ai/superpowers archive <新提交> skills LICENSE | tar -x -C vendor/superpowers
git -C /code/ai/superpowers format-patch <新标签>..firefly --stdout > vendor/patches/superpowers-<新标签>-firefly.patch
```

`vendor/superpowers/UPSTREAM.md` 记录上游、版本、本地改造提交与用途。升级时从新标签重建 `firefly` 分支、重新应用去掉远程 logo 的改造（`skills/brainstorming/scripts/server.cjs` 与 `frame-template.html`），运行 `node tests/brainstorm-server/branding.test.js`，再重新导出并更新 `UPSTREAM.md` 与 `firefly/references/upstreams.json`。
