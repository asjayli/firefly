# tests

每个 `test-*.sh` 一行：守什么、需要什么桩、大约耗时。全部可直接 `bash tests/<name>.sh` 运行。

| 文件 | 守什么 | 外部桩 | 耗时 |
|---|---|---|---|
| `test-acceptance-cases.sh` | 验收用例的形状：数量、位置、值集合与 `must_not` 动词 | 无桩 | ~1s |
| `test-autonomous-workflow.sh` | 主控与各技能的自治契约（总控 v2、think/verify-web/archive 段） | 无桩 | ~4s |
| `test-behavior.sh` | 行为重放断言的自检（`tests/behavior/`）：未运行的夹具上该场景要求留下的东西必缺失、真实记录器按规定留下的副作用必通过、每条断言都有一个违规副作用必失败并点名的夹具 | 临时 git 仓库 | ~110s |
| `test-bootstrap-project.sh` | bootstrap-project.sh 行为 | 桩 OpenSpec；另有一段用包内后端 | ~1s |
| `test-chinese-openspec-workflow.sh` | 中文 OpenSpec 流程 | 包内 OpenSpec | ~8s |
| `test-continuation.sh` | 结束门禁、派发恢复与状态回答的决定脚本；记录器的派发行 | 临时 git 仓库 | ~3s |
| `test-draw-helper.sh` | firefly diagram 脚本行为 | 无桩 | ~1s |
| `test-draw-skills.sh` | firefly-draw/mermaid 技能文本契约 | 无桩 | ~1s |
| `test-coverage.sh` | coverage 对账：scenario map 每行在当前候选与规格版本上的观察状态、结构检查、只读 | 临时 git 仓库 | ~8s |
| `test-firefly-command.sh` | firefly CLI 子命令与 doctor 分发 | 桩 doctor、桩 OpenSpec | ~1s |
| `test-gate-checks.sh` | gate-checks.mjs：完成门的七项核对（任务项、实施派发、覆盖、裁决成立、未对账派发、Preflight 处置、验证者派发）、修复上限、读不出时的 `unchecked` 与回执 | 临时 git 仓库 | ~6s |
| `test-handoff-contract.sh` | 共享交接契约 168 项 | 无桩 | ~1s |
| `test-ledger-summary.sh` | 账本汇总脚本：派发、重试、裁决、修复轮次与结束门禁的计数 | 临时 git 仓库 | ~2s |
| `test-no-telemetry.sh` | 零遥测：拦截器抓到各类对外连接；包内 OpenSpec 在不设关闭变量时不联网；firefly 传给 OpenSpec 的每条命令都不联网；凡是会运行的东西与 agent 可读的文本（含未提交的文件）都不出现遥测端点 | 包内 OpenSpec | ~7s |
| `test-open.sh` | firefly open：未关闭与失效项的只读清单、三个退出码、只读断言；记录器与快照命令顺带对账的四类输出；被越过的升级读作 `escalation_passed`（钩子段在 `tests/cases/open-hooks.sh`，升级在 `tests/cases/open-escalation.sh`） | 临时 git 仓库 | ~25s |
| `test-list-change-tasks.sh` | list-change-tasks.sh | 无桩 | ~1s |
| `test-planning-contract.sh` | think/propose/openspec-propose 规划契约 | 无桩 | ~1s |
| `test-portable-shell-scripts.sh` | 安装器/库禁用非可移植 find | 无桩 | ~1s |
| `test-preflight-contract.sh` | 实现能力的 Preflight 契约 | 无桩 | ~1s |
| `test-project-config.sh` | 模型档位、playbook 锚点、上游适配清单与 OpenSpec 版本核对 | 包内 OpenSpec；漂移用例用桩 | ~2s |
| `test-readme-workflow.sh` | README 工作流描述 | 无桩 | ~1s |
| `test-release-metadata.sh` | 发布版本与技能包许可（在副本上篡改） | 无桩 | ~1s |
| `test-resume.sh` | firefly resume：一个变更走完 unready、ready、in-progress、修复、上限到点、accepted、完成之后的各状态与下一步；无委托行、无任务包时 `undetermined`；不点名、非活跃变更、`--json` 与 `--help`；被越过的升级；只读 | 临时 git 仓库 | ~12s |
| `test-runtime-scripts.sh` | snapshot/record/task-brief/review-package 行为；记录器的每条拒绝、CRLF 与权限、账本在 Git 中的保留与恢复；评审包规模报告；完成门、修复上限、实施派发前核对、修复轮次连续、备注不得带绑定前缀 | 临时 git 仓库 | ~14s |
| `test-script-size.sh` | 脚本行数上限 | 无桩 | ~1s |
| `test-skill-contracts.sh` | 独立入口、能力文档结构与契约锚点；末尾对每个锚点文件做负向自检 | 无桩 | ~14s |
| `test-standalone-install.sh` | 无宿主安装、首次引导与 `--sync`、副本一致性、符号链接、诊断、修复和基线损坏 | 包内 OpenSpec；漂移与缺失用例用桩 | ~12s |
| `test-validate-openspec-cn.sh` | 中文严格校验适配器；delta 规格的场景 ID、Source 行（含条目定位的警告）与措辞警告 | 临时项目 | ~2s |

- `tests/mutation/run.sh`：变异检查，不在 `test-*.sh` 循环内。对每个变异在副本里移除一处控制，全量测试必须失败；现为 64 个，每个要跑一遍全量测试（2026-12-17 实测：分四个分片并行，墙钟约 2 小时，每个 7 到 11 分钟），CI 仅在 main 推送或手动触发时运行。
- `tests/fixtures/deny-network.mjs`：用 `node --import` 注入每个 Node 进程，对外连接被记录到 `FIREFLY_NETWORK_LOG` 并拒绝，回环放行。
- 锚点格式见 `tests/contracts/README.md`；`tests/cases/` 下是被 source 的用例体（`moved-scripts.sh`、`snapshot-retention.sh`、`boundary-cases.sh`、`recorder*.sh`、`review-package-size.sh`、`ledger-keep.sh`、`open-hooks.sh`、`open-carriers.sh`、`open-escalation.sh`、`gate-guards.sh`），不单独运行。
- `tests/acceptance/`（阶段 14 建；28 号为 2026-12 新增）：56 条桌面重放用例。
- `tests/behavior/`：无提示行为重放。`replay.sh prepare` 用真实运行时搭夹具项目，新上下文的代理拿到夹具与用户原话（不含点名检查的字眼），`replay.sh assert` 只读运行留在载体与 Git 上的副作用。十个场景（entry、resume、finish、compaction、known-red、known-red-aside、unaccepted-red、repair-limit、compaction-stale、early-review）与做法见其中的 `README.md`；带代理的重放不在测试循环内，运行记录在 `docs/behavior-runs/`。
- `tests/lib.sh`：共享断言与临时目录清理。
- OpenSpec 后端是 `firefly/vendor/openspec/` 里的包内副本，测试默认用它；`FIREFLY_OPENSPEC` 指向一个可执行文件时取而代之，这是各测试接入桩的方式。包内副本缺失时测试直接失败，不再跳过。
