# Firefly 对 OpenSpec 的改造记录

本分支（`firefly`）是 [firefly](https://github.com/asjayli/firefly) 随技能包分发的规格后端。它以标签 `v2.2.0`（提交 `f1cd852f`）为基线，只做一类改动：**让这个构建不收集、不上报、不联网**。firefly 承诺零遥测，自身与依赖方都不许有，所以后端不能带着遥测和用不到的联网入口进来。

上游的文档（`docs/`、`README.md`）没有同步改写，仍在描述这里已经去掉的东西；以本文件为准。

## 一、基线上有哪些外发

| 来源 | 位置 | 行为 | 处置 |
|---|---|---|---|
| 命令遥测 | `src/telemetry/`（PostHog） | 每条命令向 `edge.openspec.dev/batch/` POST 命令名、版本与持久化的匿名 ID；默认开启 | 删除 |
| 更新检查 | `src/core/version-check.ts` | `version --check` 与 `update` 向 `registry.npmjs.org` 查新版本，`update` 会提示并用 `npx` 自升级 | 删除检查与自升级 |
| 独立二进制安装 | `src/commands/install-standalone.ts` | `openspec install` 从 GitHub 下载可执行文件 | 删除 |
| `skills` 包 1.8.1 | `package.json` 依赖 | OpenSpec 调用时已传 `telemetry: false`，安装用的是包内自带的技能文件，不联网；但包里有向 `skills.sh` 上报、从 GitHub 取技能的代码 | 不再依赖 |
| 反馈提交 | `src/commands/feedback.ts` | `openspec feedback` 用 `gh issue create` 向上游仓库提 issue | 改为只整理、只给地址 |

## 二、改了什么

### 遥测（全部删除）

- `src/telemetry/` 整个目录删除；`src/cli/index.ts` 的 `preAction` 钩子只处理 `NO_COLOR`，`postAction` 钩子只负责首次运行的补全提示。
- 全局配置不再有 `telemetry` 一节。用户机器上由旧版写下的配置照样可读：`telemetry` 键作为不认识的数据原样保留，既不读也不写。`openspec config set telemetry.enabled …` 被拒绝，并说明原因：`This build has no telemetry: there is nothing to turn on or off`。
- 不再生成、不再写入匿名 ID。旧配置里已有的 `anonymousId` 原样留着，不替用户删。
- `DO_NOT_TRACK`、`OPENSPEC_TELEMETRY` 两个变量不再起作用，设与不设都一样。

### 更新检查与自升级（删除）

- `src/core/version-check.ts` 只剩「这份 CLI 装在哪、归谁管」的本地判断。
- `openspec version` 报告本地版本与安装位置。`--check` 保留为兼容标志，固定回答「本构建不检查更新」，JSON 输出为 `update: { status: "disabled", latest: null }`，不向任何 registry 发请求。
- `openspec update` 保留，但只做项目刷新（把已生成的技能与命令文件更新到当前版本）；去掉了查新版本、提示升级、`npx` 重跑、独立二进制提示这几段。
- `openspec install` 命令与 `src/commands/install-standalone.ts`、`src/core/standalone-tip.ts` 删除。

### `skills` 包依赖（去掉，功能保留）

OpenSpec 的技能安装原先交给 `skills` 包完成。现在换成仓库自己的实现，包及其独有依赖（`nostics`、`tar` 等 7 个）从 `package.json` 与 `pnpm-lock.yaml` 移除。

- `src/core/agent-registry.ts`：各代理把技能放在哪（79 个代理的项目目录与机器目录）。这是纯数据，由 `scripts/generate-agent-registry.mjs` 从 `skills@1.8.1` 的注册表导出，导出时逐项比对过与原包一致。需要重新生成时按脚本头部的说明临时装回该包。
- `src/core/skill-installer.ts`：安装与移除改为本地文件操作，布局沿用原包的做法——所有读共享目录的代理共用 `.agents/skills/` 里的一份，其余代理的目录是指向它的相对符号链接；目标目录都相同时直接复制；Eve 永远拿到自己的一份副本，因为它的 `SKILL.md` 去掉了别的字段。安装与移除都不再经过 `skills` 包，也就不再有它那些诊断与联网路径。
- `src/core/init.ts`：交互式选择工具时不再调用 `skills` 包的 `detectAgents`，预选只依据 OpenSpec 自己的检测。
- 写给 `npx skills` 看的锁文件（`~/.agents/.skill-lock.json` 或 `$XDG_STATE_HOME/skills/.skill-lock.json`）照旧记录与清理，与那个工具的互操作不变。

### 反馈（不再代为提交）

`openspec feedback` 只把反馈整理好、给出预填的 issue 地址，由用户自己在浏览器里提交。不再查找 `gh`、不再检查登录、不再创建 issue，进程不启动任何外部程序。

### 保留未动

- `@inquirer`、`ora`：纯本地的终端界面库，没有联网能力。去掉它们要改动 firefly 在用的五个工作流命令的交互分支，收益只有体积，所以保留。
- `store/git.ts`：只做本地 git 操作（init、commit、读 remote 地址），没有 clone、fetch、push。
- `view`、`workset` 等其它命令未改。

## 三、怎么证明

在本检出上做过、可重做的验证：

| 验证 | 做法 | 结果 |
|---|---|---|
| 构建 | `pnpm build` | 通过 |
| 静态检查 | `pnpm lint` | 通过 |
| 上游测试 | `pnpm test`（vitest） | 245 个文件通过、1 个跳过；6293 条通过、20 条跳过。删掉的测试文件 4 个：`test/telemetry/`（2 个）、`test/commands/install-standalone.test.ts`、`test/core/standalone-tip.test.ts`，都是已删除功能的测试；其余改写后全部保留 |
| 源码与产物 | 在 `src/`、`dist/` 搜索 `fetch(`、`node:http`、`node:https`、`node:net`、`node:dns`、`registry.npmjs.org`、`edge.openspec.dev`、`posthog` | 只剩说明文字，没有调用 |
| 生产依赖 | 按锁文件算出生产依赖闭包（60 个包），逐个搜索联网原语 | 0 个命中 |
| 运行时，Node 层 | firefly 的 `tests/fixtures/deny-network.mjs`（`node --import` 注入，拦截 fetch、http、https、net.connect、dns.lookup 并记录），不设任何关闭变量，跑完 firefly 的全部命令面，外加技能安装、`update`、`feedback`、`config` | 日志为空 |
| 运行时，系统调用层 | `strace -f -e trace=connect` 跟踪同一组命令 | 0 次 `connect()` |
| 对照 | 同样两道拦截跑上游原版 `openspec list --json` | 拦截器抓到 `fetch https://edge.openspec.dev/batch/`；strace 抓到 11 次对外 `connect()` |

上游测试里留下了三道长期的守卫：

- `test/cli-e2e/startup-modules.test.ts`：任何命令加载的模块里不得有遥测，不得加载 `skills` 包。
- `test/core/version-check.test.ts`：起一个本地 registry 计数，`version` 的四种写法请求数都必须是 0。
- `test/commands/feedback.test.ts`：`feedback` 不启动任何程序。

## 四、跟随上游升级时

1. 从新的标签重建 `firefly` 分支，按上面的清单重新应用；冲突集中在 `src/cli/index.ts`、`src/core/version-check.ts`、`src/core/skill-installer.ts`、`src/core/config-schema.ts`。
2. 上游若改了技能安装逻辑，对照 `skill-installer.ts` 的本地实现核对布局是否仍然一致。
3. 代理注册表有增减时，按 `scripts/generate-agent-registry.mjs` 头部的说明重新导出。
4. 重跑第三节。
