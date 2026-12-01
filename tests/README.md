# tests

每个 `test-*.sh` 一行：守什么、需要什么桩、大约耗时。全部可直接 `bash tests/<name>.sh` 运行。

| 文件 | 守什么 | 外部桩 | 耗时 |
|---|---|---|---|
| `test-acceptance-cases.sh` | 验收用例的形状：数量、位置、值集合与 `must_not` 动词 | 无桩 | ~1s |
| `test-autonomous-workflow.sh` | 主控与各技能的自治契约（总控 v2、think/verify-web/archive 段） | 无桩 | ~4s |
| `test-bootstrap-project.sh` | bootstrap-project.sh 行为 | 假 OpenSpec；真实 OpenSpec 可选 | ~1s |
| `test-chinese-openspec-workflow.sh` | 中文 OpenSpec 流程 | 真实 OpenSpec；缺失时以 77 退出 | ~8s |
| `test-continuation.sh` | 结束门禁、派发恢复与状态回答的决定脚本；记录器的派发行 | 临时 git 仓库 | ~3s |
| `test-draw-helper.sh` | firefly diagram 脚本行为 | 无桩 | ~1s |
| `test-draw-skills.sh` | firefly-draw/mermaid 技能文本契约 | 无桩 | ~1s |
| `test-coverage.sh` | coverage 对账：scenario map 每行在当前候选与规格版本上的观察状态、结构检查、只读 | 临时 git 仓库 | ~8s |
| `test-firefly-command.sh` | firefly CLI 子命令与 doctor 分发 | 桩 doctor | ~1s |
| `test-handoff-contract.sh` | 共享交接契约 151 项 | 无桩 | ~1s |
| `test-ledger-summary.sh` | 账本汇总脚本：派发、重试、裁决、修复轮次与结束门禁的计数 | 临时 git 仓库 | ~2s |
| `test-list-change-tasks.sh` | list-change-tasks.sh | 无桩 | ~1s |
| `test-planning-contract.sh` | think/propose/openspec-propose 规划契约 | 无桩 | ~1s |
| `test-portable-shell-scripts.sh` | 安装器/库禁用非可移植 find | 无桩 | ~1s |
| `test-preflight-contract.sh` | 实现能力的 Preflight 契约 | 无桩 | ~1s |
| `test-project-config.sh` | 模型档位、playbook 锚点、上游适配清单与 OpenSpec 版本核对 | 桩 openspec | ~2s |
| `test-readme-workflow.sh` | README 工作流描述 | 无桩 | ~1s |
| `test-release-metadata.sh` | 发布版本与技能包许可（在副本上篡改） | 无桩 | ~1s |
| `test-runtime-scripts.sh` | snapshot/record/task-brief/review-package 行为；记录器的每条拒绝、CRLF 与权限、账本在 Git 中的保留与恢复；评审包规模报告 | 临时 git 仓库 | ~14s |
| `test-script-size.sh` | 脚本行数上限 | 无桩 | ~1s |
| `test-skill-contracts.sh` | 独立入口、能力文档结构与契约锚点；末尾对每个锚点文件做负向自检 | 无桩 | ~14s |
| `test-standalone-install.sh` | 无宿主安装、首次引导与 `--sync`、副本一致性、符号链接、诊断、修复和基线损坏 | 桩 openspec | ~12s |
| `test-validate-openspec-cn.sh` | 中文严格校验适配器；delta 规格的场景 ID、Source 行与措辞警告 | 临时项目 | ~2s |

- `tests/mutation/run.sh`：变异检查，不在 `test-*.sh` 循环内。对每个变异在副本里移除一处控制，全量测试必须失败；约十分钟，CI 仅在 main 推送或手动触发时运行。
- 锚点格式见 `tests/contracts/README.md`；`tests/cases/` 下是被 source 的用例体（`moved-scripts.sh`、`snapshot-retention.sh`、`boundary-cases.sh`），不单独运行。
- `tests/acceptance/`（阶段 14 建）：54 条桌面重放用例。
- `tests/lib.sh`：共享断言与临时目录清理。
- 退出码 77 表示跳过：该测试的真实 OpenSpec 段没有运行，不算通过。
