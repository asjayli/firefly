# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

- **Breaking:** OpenSpec 2.2.0 随技能包一起分发，不再要求用户单独安装：`firefly/vendor/openspec/` 是受控副本，由 `scripts/vendor-openspec.mjs` 从上游 `v2.2.0` 的 `firefly` 分支生成，去掉了命令遥测、匿名 ID、更新检查、自升级、独立二进制安装与 `skills` 包依赖，`feedback` 不再代为提交 issue，生产依赖一并入库。Node.js 的要求因此统一为 22.20 或更新版本。所有后端调用经 `scripts/openspec-env.mjs`，默认运行包内副本，`FIREFLY_OPENSPEC` 可指向另一个可执行文件；脚本目录经符号链接重定位时，后端仍从技能包根目录查找。删除无人引用的 `assets/openspec/`。
- 零遥测：firefly 承诺自身与依赖方都不收集、不上报、不联网。新增 `test-no-telemetry.sh`：拦截器注入每个 Node 进程并记录对外连接，包内 OpenSpec 在不设任何关闭变量的情况下跑完命令面零联网，firefly 传给后端的每条命令零联网，仓库内不得出现遥测端点或 SDK。`openspec-env.mjs` 仍给每次后端调用带上 `OPENSPEC_TELEMETRY=0`、`DO_NOT_TRACK=1`、`OPENSPEC_NO_UPDATE_CHECK=1`，作为替换后端时的第二道防线。README 的安装命令关闭 `skills` 命令行工具自带的遥测。superpowers 的对照副本 `vendor/superpowers/` 去掉了可视化页面的远程 logo 信标。两条上游分支的改动各存为源码补丁 `vendor/patches/`，检出上游标签后 `git am` 即得本仓库所用的源码；来源与升级步骤见 `docs/upstream-sync.md`。
- 状态提问按逆向回答：先对账并重跑核验命令，回答以计数行开头，未完成条件与未勾选项逐条列在已核验项之前；交付最终报告与实现者回复同样未完成在前。`continuation.mjs` 新增 `status` 检查，输出未完成清单、在途派发与回答骨架，要求受阻条件带解锁选项，并拒绝可能把一行回答变成多行的文本。环境性阻塞在确立时上报并带解锁选项，缩小目标须请求人批准；完成的定义统一为结果可用，验收标准未对齐时取最严读法；抽样结论须声明样本量。新增 27 号验收用例。
- **Breaking:** 记录器收紧：`observe` 的证据必须是非空的常规文件（设备、目录与空文件被拒，位于变更证据目录之外时警告并照记），`--scenario` 必须是规格中存在的 `S-数字`，`--note` 必填；`started`、`returned`、`obsolete` 派发行与裁决行必须跟在同一包、角色、名字的 `sent` 行之后，`failed` 可独立存在。新增 `firefly record gate`，把一次结束门禁的输入摘要写入账本的 `## Finish gates`。载体为 CRLF 行尾时不再重复建表，替换保留原文件权限。进度账本每次写入后在 Git 对象库保留一份副本，`ledger-keep.sh --list` 列出、`--restore <n>` 恢复。
- 新增只读的 `firefly coverage <变更ID>`：逐行对账 `## Scenario map` 与 `## Observations`，报告每行在当前候选与规格版本上的观察状态（pass、fail、unverified、not-applicable、MISSING、STALE），并检查映射结构（未知场景、空单元格、Verifier 取值、规格版本、任务组双向映射、占位符）。它不裁决，裁决仍归独立评审。
- **Breaking:** `firefly validate` 增加规格 lint：变更的 delta 规格中，每个场景须以 `(S-数字)` 结尾且在变更内唯一，须恰有一条指向现有文件的 `Source:` 行，缺失即失败；弱化词与不可验证的 `THEN` 断言作为警告输出，不影响退出码。
- 评审包开头报告自身规模（文件数、增删行数、二进制文件）与正文 SHA-256，超过 3000 行时在标准错误上提示；`firefly snapshot worktree --ignored` 按需报告被 Git 忽略的未跟踪文件数。
- **Breaking:** `bootstrap` 发现受管运行时与技能包不一致时报告 `STALE` 并以非零退出，`--sync` 从技能包更新并保留旧副本；`doctor` 指定目标时比较该副本与当前运行时，无收据的副本回退为结构检查并注明，并核对本机 OpenSpec 版本与上游基线（`OK`、`DRIFT`、`MISS`）。
- **Breaking:** 「活跃变更」在 `list`、`status`、`show`、`validate`、`tasks` 中收敛为唯一定义：含 `proposal.md` 或 `.openspec.yaml`、非 `archive` 且不以点开头的目录，草稿目录被跳过并提示。`firefly list` 只列活跃变更。
- 测试套件自验证：契约 lint 末尾对每个锚点文件做负向自检；记录器的每条拒绝分支、评审包规模、账本保留、覆盖对账与规格 lint 各有用例；真实 OpenSpec 缺失时相关测试以 77 退出而非静默通过；发布元数据测试改在副本上篡改。新增 `tests/mutation/run.sh`，对 13 处关键控制逐个注入缺陷并要求测试套件失败，CI 仅在 main 推送或手动触发时运行；本版 13/13 检出，其中 5 处在实施前移除后测试仍全绿。
- 文档一致性：`firefly review <change> --panel` 进入注册表并归入评审指南的适用场景；修复指南中残留的 OpenSpec overrides、契约中不写也不查的「content digest」、dispatch 签名缺 `--work`/`--worktree`、评审指南两处相互矛盾的表述；`CLAUDE.md` 与 `AGENTS.md` 同步；README 的技能数与注册表一致（24）。
- 串行记录同目录观察事实，按固定候选检查差异，归档保留共享树引用。中文校验支持单变更并在同一输入副本中执行，损坏的安装基线可从源包重建。
- 实现和验证派发记录工作项、工作树及宿主句柄。等待超时继续查询原派发，账本丢失或重试预算耗尽时自动推进仍可执行的工作。
- 明确连续执行期间的派发恢复、评审作废收尾和跨代际复验去重，保留原有进度账本格式。
- 新增可选独立评审小组、形式化验证、项目模型偏好与 playbook 锚点检查，并统一子代理的证据规则。
- 新增上游适配清单和 `firefly doctor --upstreams`，独立技能包检查宿主专属占位符。
- 将 OpenSpec 验证基线升级至 2.2.0，并吸收 Superpowers 7.0.2 的澄清与任务简报改进。
- Firefly 改为单一技能包，自带运行时、安装和修复入口。
- 移除旧平台发行副本和迁移入口。OpenSpec 作为独立依赖，项目初始化使用 `--tools none`。
- **Breaking:** `firefly validate` 改用位置参数的变更 ID，整项目校验必须显式写 `all`；`firefly tasks` 同样要求显式范围。`firefly snapshot worktree` 必须带 `worktree` 参数。不受限的后端操作统一走 `firefly spec raw`。
- 安装记录受管链接目标，保留用户目录布局。安装和修复提前验证并准备替换内容，提交失败时恢复原状。
- OpenSpec 初始化在隔离目录运行。包内提案按阶段生成制品，并统一使用 Firefly 中文严格校验。

## [0.2.0] - 2026-11-25

0.2.0 以 firefly 自有的技能面重写了工作流：裁决扩为四值，总控成为单源注册表，superpowers 不再是依赖。

### Added

- 共享交接契约：安装到 `firefly/references/handoff-contract.md`，各技能引用而不复述；委托、观察、裁决与升级共用一套载体与记录规则。
- 14 个新技能子命令：`firefly next`、`firefly-bounds`、`firefly-source`、`firefly-doubt`、`firefly-arch`、`firefly-ui`、`firefly-tdd`、`firefly-debug`、`firefly-guard`、`firefly-perf`、`firefly-trace`、`firefly-context`、`firefly-pr`、`firefly-retro`。
- 运行时子命令 `firefly diagram`（原 `draw` 的新名）与 `firefly next`（只读下一步建议）。
- 运行时子命令 `firefly snapshot`（候选快照与两包版本）与 `firefly record`（向交接载体追加经校验的记录行）。
- 渲染器完整性断言：平台资产同步的漂移门禁同时校验渲染输出的完整性。
- 技能结构 lint 与契约锚点（`tests/test-skill-contracts.sh` 与 `tests/contracts/`）：小节顺序、词汇、退役名、平台中立、行数上限与逐技能锚点。
- 验收用例与夹具项目：26 个用例 × accept/reject 的桌面重放集。
- 升级路径：manifest 新增 `retiredAssets`，安装器与 `firefly repair` 按哈希把旧资产移入备份（`retired/<时间戳>/`），绝不删除。

### Changed

- **Breaking:** 独立评审的裁决从三值改为四值：`ACCEPT`（接受）、`REVISE`（退修）、`RECHECK`（待复验）、`INSUFFICIENT_EVIDENCE`（证据不足）；升级 `ESCALATE` 固定返回当前结论、缺失的证据或授权、能补齐它的负责人。
- 总控 `firefly` 成为单源技能与注册表：技能清单与运行时子命令清单只在总控的 `## Commands` 维护，结构 lint 校验路由覆盖。
- OpenSpec 底层技能不再自带评审协议，评审统一走 `firefly-review` 的四值裁决。
- 安装器与 doctor 去重：共享安装/doctor 库（`firefly-install.sh` / `firefly-doctor.sh`）由两平台复用。
- doctor 按平台分发：`doctor-codex.sh` / `doctor-claude.sh` 各自检查所属平台。
- `check-release-metadata.sh` 不再写死平台名：平台清单由 `manifests/*.json` 枚举得出。

### Removed

- **Breaking:** superpowers 不再是安装前提：六个覆盖层（`brainstorming`、`writing-plans`、`executing-plans`、`test-driven-development`、`subagent-driven-development`、`requesting-code-review`）退役，按哈希移入 `retired/<时间戳>/` 备份；恢复上游技能需重装或更新 superpowers。
- **Breaking:** 移除 `firefly-doctor` 技能：职责并入总控的 `firefly doctor` 运行时命令。
- **Breaking:** 移除 `openspec-sync-specs` 覆盖：规格同步由 `firefly-docs` 技能取代。
- **Breaking:** 移除 CLI 子命令 `draw`：改名为 `firefly diagram`。

### 验证

- 桌面重放：52/52 通过（26 个用例 × accept/reject，由未参与编写的子代理在假 HOME 安装上重放并机械比对；运行记录未入库）。
- 端到端试点：一次全链路通过（propose → 开工裁决 → 坏候选实现 → 验证 → REVISE 与修复预算 → 真修复 → 复验 → 二轮 ACCEPT → 恢复演练 → 归档），载体检查 C1–C11 全 PASS（运行记录未入库）。
- 标 `trial` 的设计位置，其收益对照验证尚未进行。

## [0.1.0] - 2026-08-07

First formal release of firefly as a versioned, licensed distribution.

### Added

- Release metadata: `VERSION`, `CHANGELOG.md`, `LICENSE` (MIT), and
  `THIRD_PARTY_NOTICES.md`, plus `fireflyVersion` in both platform manifests
  and `scripts/check-release-metadata.sh` to keep them consistent.
- Portable SHA-256 resolution across installers and doctor scripts
  (`sha256sum` or `shasum -a 256`, no weak-hash fallback).
- Shared platform asset sources (`assets/shared/`) rendered to both platforms
  by `scripts/sync-platform-assets.mjs`, with a drift gate (`--check`) and
  byte-identical superpowers overlays.
- Requirement completeness checks and memory provenance records in planning.
- Pre-flight self-critique and a Verification Contract (baseline, targeted,
  and final commands) for `tasks.md`.
- Baseline pre-flight classification during implementation
  (clean / in-scope-red / unrelated-red / user-worktree-red).
- Evidence-backed verification coverage ledger with a hard gate on
  `unverified = 0` for final reports.
- Automated complete-delivery routing and a global `firefly` command.
- Bootstrap hardening for project paths and init output pre-flight.

### Changed

- Review strategy: development is separated from review; independent review
  runs once at the complete-branch final stage with severity-gated rounds
  (Critical + Important cleared, then at most 3 closing rounds; remaining
  Minor findings are recorded in the coverage ledger).
- Renamed the project and assets to firefly and restored executable bits.
- Installers pin the verified OpenSpec `1.6.0` installation and protectively
  skip overrides on version mismatch.

### Fixed

- Enforced continuous child-agent control and reviewer lifecycle in the
  autonomous workflow.
- Hardened managed asset paths, preserved user-managed symlinks, separated
  client state from the distribution, and aligned the Codex source mirror.

[0.1.0]: https://github.com/asjayli/forgevia
