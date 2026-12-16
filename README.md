<div align="center">

# firefly

### 独立 Agent 技能

中文 | [English](README_EN.md)

</div>

**当前版本：0.2.0**（[CHANGELOG](CHANGELOG.md)）· 许可证：[MIT](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)

firefly 把用户的委托转成可验收的交付物：调查给出有依据的解释，提案说明准备实现什么，实现交付经过验证的改动，评审给出独立判断。并非每项委托都以修改代码结束。

## 职责范围

### firefly 做什么

- 把一次委托转成可验收的交付物：四个委托入口（查清原因 / 给出方案暂不实现 / 实现已获准方案 / 评审这个候选）各有明确的终点与证据要求。
- 以子命令为授权边界：`firefly think`、`firefly implement <change>` 这类命名入口直接进入对应技能；命令名固定终点，不附带无关效果，调查不会升级成改代码。
- 提供 24 个技能与一组运行时子命令（`init` / `doctor` / `repair` / `validate` / `coverage` / `tasks` / `diagram` / `snapshot` / `record`），并管理全局受管资源的安装、检查与修复。
- 按逆向回答状态提问：被问「都做完了吗」时先对账并重跑核验命令，回答以计数开头，未完成项与受阻项逐条列在已完成项之前；环境性阻塞一经确立即上报并附解锁选项。

### firefly 不做什么

- 不接管你的项目源文件：只在命令边界内写入规格、任务与验证记录，不静默覆盖项目内文件。
- 不替人做取舍：后果不同的选项交回用户与负责人；执行者不能扩大委托，也不能批准自己的候选。
- 不建第二个调度器：从中断恢复复用既有规格、`tasks.md`、Git 与验证记录，不新增状态内核或跨进程调度。
- 不自动触发：仅在用户显式要求使用 firefly 或点名某个子命令时工作，编码请求本身不构成触发。

## 安装

先安装技能，再在宿主中调用一次 Firefly。

```bash
DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 npx skills@latest add asjayli/firefly
```

firefly 零遥测：自身不收集任何使用数据，也不让所调用的依赖收集。`skills` 命令行工具默认上报安装来源与技能文件列表，上面的两个变量把它关掉；OpenSpec 2.2.0 随技能包一起分发，是去掉了遥测、更新检查与全部联网入口的受控副本，运行时不联网。不需要遥测开关的安装方式见下面的「手动受管安装」。

首次执行允许写入的工作流时，Agent 会从技能包安装 `~/.local/bin/firefly` 和修复基线，然后继续当前任务。受管运行时保存在 `${XDG_DATA_HOME:-$HOME/.local/share}/firefly/runtime/firefly`。已有健康的受管命令会直接复用；受管运行时落后于技能包时 bootstrap 报告 `STALE`，加 `--sync` 即更新并保留旧副本。帮助和只读查询直接使用技能包，不触发安装。如果宿主限制写入用户目录，可在终端手动执行 `bash <技能目录>/scripts/manage.sh bootstrap`。命令目录需要在 `PATH` 中，也可以直接执行 `~/.local/bin/firefly doctor`。

### 手动受管安装

需要指定技能和命令位置时，从独立源码副本运行：

```bash
bash firefly/scripts/manage.sh install --skills-dir /path/to/skills --bin-dir "$HOME/.local/bin"
```

`--skills-dir` 是宿主实际加载技能的父目录。`--bin-dir` 可省略，此时通过技能目录中的 `scripts/firefly.sh` 运行命令。命令安装后可执行 `firefly doctor` 检查资产，用 `firefly repair` 从安装基线恢复。替换的文件保存在目标旁的 `.firefly-backup.*/previous`。

技能发现路径可以是符号链接，CLI 会继续经由该路径定位技能。若将包内的 `references` 或 `scripts` 目录迁出并换成链接，请重新运行安装命令，用 `--references-dir` 或 `--scripts-dir` 登记对应目标。安装会保留链接，后续修复仅使用已登记的目录。

运行时脚本缺失时，从完整的 Firefly 源包运行恢复命令：

```bash
bash firefly/scripts/manage.sh repair --skills-dir /path/to/skills
```

通过 `npx skills` 更新或卸载时，操作的是宿主技能目录。已安装的全局运行时会继续保留。要更新首次调用生成的全局运行时，从新版技能目录运行 `bash <技能目录>/scripts/manage.sh bootstrap --sync`，旧副本保留为备份。要卸载这份运行时，移除它的命令链接和受管运行时目录。对于自行指定位置的原生安装，使用原来的对应目录。

## 技能能力

下表列出 Firefly 的技能子命令。「设计位置」沿用设计稿编号，形式化验证是新增能力。

| 子命令 | 设计位置 | 一句话职责 | 进入条件 |
|---|---|---|---|
| `firefly next` | 01 总控 | 只读提出接下来 3–5 步建议，各带证据来源与完成标准 | 想知道下一步做什么时 |
| `firefly think` | 02 澄清 | 开发前一次一问澄清需求，纪要落在 `openspec/think/` | 用户须在后果不同的方案间取舍 |
| `firefly draw` | 03 概念 | 用一页对照、时序图或可丢弃原型选定首个用户行为 | 提问说不清，或请求/任务/文件生命周期不明 |
| `firefly propose` | 04 规格 | 把需求转成 OpenSpec 变更并带两包过联合开工裁决 | 完整交付路径的一环 |
| `firefly bounds` | 05 质量线 | 实现前约定场景之外的质量约束，评审派发时运行受影响检查 | 变更触及服务目标、兼容或数据边界 |
| `firefly tasks` | 06 任务 | 把就绪规格拆成可独立验证的任务并写双向场景映射；查询入口只读列未完成任务 | 完整交付路径的一环 |
| `firefly implement` | 07 实现 | 交付已过开工裁决的一个变更：每组一执行者、候选快照固定、集成后交付 | 完整交付路径的一环 |
| `firefly source` | 08 来源 | 把第三方依赖在已装版本下的承诺与环境实际记成两项结论 | 不确定依赖在所用版本与配置下承诺什么 |
| `firefly doubt` | 09 反证 | 在全新上下文对一项要紧假设做一次独立反证调查 | 高代价决定依赖未经验证的假设 |
| `firefly context` | 10 上下文 | 按需重建工作上下文、为继任者压缩交接 | 中断恢复或会话交接时 |
| `firefly ui` | 11 界面 | 实现前规定 UI 状态并在真实页面观察 | 改动涉及页面状态与交互 |
| `firefly arch` | 12 契约 | 公共接口变更前定契约并回写规格场景 | 场景改公共接口，或两方需独立开发 |
| `firefly tdd` | 13 测试 | 承担测试纪律：值得先写的测试须在未改基线上看它失败 | 实现中每个派遣测试组 |
| `firefly verify-web` | 14 浏览器 | 在全新隔离会话验证浏览器可见行为，每条检查一行观察 | 改动涉及页面、交互或视觉效果 |
| `firefly verify-formal` | 27 形式化验证 | 用适合的工具检验固定候选的指定不变量，记录假设和范围 | 显式委托，或场景要求形式化证据 |
| `firefly debug` | 15 调试 | 先取得能区分故障与正常的反馈，再定位一次失败 | 失败不可稳定复现，或一轮修复未改变症状 |
| `firefly review` | 16 裁决 | 未参与生成的评审者裁决固定候选，返回四种裁决之一 | 完整交付路径的一环；可单独委托 |
| `firefly guard` | 18 安全 | 只读检查指定范围的信任边界，并可把门禁挂载进 CI | 权限边界变化，或要把质量线挂成流水线检查 |
| `firefly perf` | 19 性能 | 对照记录条件下的基线，测量变更是否缩短用户实际等待 | 需要性能证据支撑决定 |
| `firefly pr` | 20 交付 | 把已接受候选写成面向合入决策者的 PR 描述并执行获准动作 | 候选已接受且需要 PR |
| `firefly docs` | 23 记录 | 维护团队词汇、决策记录与主规格这类维护者载体 | 需要保留下一位维护者无法从代码还原的信息 |
| `firefly trace` | 24 信号 | 与规格约定运行信号要求，并在发布前于测试环境演练 | 场景承诺用户取得结果，或服务有值班承诺 |
| `firefly archive` | 25 归档 | ACCEPT 后的三个独立端点：只读就绪评估、本地归档、另行委托的上线 | 交付被接受之后 |
| `firefly retro` | 26 复盘 | 复盘一次实际失败或反复返工，把原因定位到一层并提出可撤回的改进 | 交付后发生失败或重复返工 |

## 如何使用

### 四个委托入口

用户决定交付什么、允许改变什么；firefly 据此选择入口和下一步。同一个「月末导出刷新后要重来」的问题，四种委托各走各的终点：

- **「查清为什么刷新后导出又要重来。」** 进入调查：区分请求断开终止计算，还是页面丢失了仍在运行的任务标识。交回观察、原因或仍缺的证据；即使已经知道怎么修，也不改产品。
- **「给出恢复方案，暂不实现。」** 进入规格与规划：只有目标含混时才澄清，只有关键事实不明时才做概念验证。交付能区分正确与错误实现的场景、任务依赖与验证方法；方案可开工即停。
- **「实现已获准开工的恢复方案。」** 从第一个依赖已满足的任务开始，不重走访谈。执行者提交候选，验证者检查受影响行为，独立评审裁决集成候选；交付经验证的改动或有依据的阻塞说明，不包含推送、归档或上线。
- **「评审这个候选。」** 把固定候选、规格和证据直接交独立评审。终点是四种裁决之一，不是修复。

### 常用运行时子命令

```bash
firefly init                  # 检查全局环境；项目缺 OpenSpec 初始化时才执行 openspec init
firefly tasks all             # 列出所有活跃变更的未完成任务
firefly validate all          # 显式校验整个项目，可能耗时较长
firefly list --json           # 列出变更
firefly status                # 查看唯一活跃变更的制品状态
firefly status --help         # 查看变更 ID 的含义、来源和省略规则
firefly spec --help           # 查看规格后端的命令和参数
firefly diagram <功能> <目录>   # 生成带时间戳的 .mmd 与渲染 .svg
firefly doctor                # 检查当前平台受管资产（OK/MISS/DRIFT），不改文件；指定 --skills-dir 时另比较该副本与当前运行时，并核对技能包自带的 OpenSpec 版本
firefly repair                # 修复缺失或漂移的受管资产，替换前保留备份
firefly snapshot worktree     # 固定工作树候选快照；--spec/--tasks 查两包版本；--ignored 报告被忽略的文件数
firefly record <子命令>        # 向交接载体追加一条经校验的记录行
firefly coverage <变更ID>      # 只读对账 scenario map 与观察记录（缺失、过期、非 pass 的行）
firefly open                  # 只读列出未关闭的委托与变更、未对账派发、已失效与读不出的记录；--brief 不超过 5 行
firefly resume [变更ID]        # 只读：压缩后从载体重建委托、就绪决定、候选状态、未关闭项与下一步；推不出写 undetermined
```

`firefly next` 是技能侧的只读入口：从会话与项目中提取已完成、未兑现与待展开的信号，按风险清障、兑现承诺、续作、推进、清债的次序提出 3–5 项建议，每项带证据来源、完成标准与对应的 firefly 入口；无信号时如实报告，不编造条目。

用 `firefly --help` 查看入口，`firefly <命令> --help` 查看参数。变更 ID 是一项变更的标识，可从 `firefly list` 获取。用 `firefly new <变更ID>` 创建变更骨架。`firefly status` 和 `firefly show` 自动选中唯一活跃变更，有多个时会列出候选。Agent 已知委托的变更 ID 时显式传入。

`firefly init` 初始化项目。`validate` 和 `tasks` 必须指定变更 ID 或 `all`。对已有的同名变更，使用 `firefly validate -- all` 或 `firefly tasks -- all`。同步规格和归档走 Agent 的 `firefly docs`、`firefly archive`。从子目录调用时，变更命令向上查找本地项目，也可用 `--root` 明确指定。用 `firefly spec instructions`、`templates` 或 `schemas` 查询本地规格。显式选择 `firefly spec raw <命令>` 可使用独立后端的原生语义。新项目的制品正文默认用简体中文，明确的项目语言要求优先。

### 裁决与升级

独立评审的裁决取值只有四种：

- `ACCEPT`（接受）：包不变且全部必需角色有效接受，可附保留项清单。
- `REVISE`（退修）：实现或测试本身有缺陷，候选必须修改，计入修复预算。
- `RECHECK`（待复验）：约定的检查可在当前候选上补跑，候选不变，不计修复轮次。
- `INSUFFICIENT_EVIDENCE`（证据不足）：所需证据在现有授权、工具或环境下取不到，直接升级。

需要新授权、证据不可得、重复修复无进展或承诺必须改变时，`ESCALATE` 返回三件套：当前结论、缺失的证据或授权、能补齐它的负责人。升级后自动执行停止，不代 owner 作出裁决或批准。

### 候选状态

候选从在制到上线按同一张状态表交接与恢复：**在制 → 待集成 → 待裁决 → 已接受 → 发布中 → 已上线**（获归档授权后转 **已归档**）。验证通过转待集成；集成并固定评审包后转待裁决；接受转已接受；发布授权后按预案推进；末段按原场景复验通过转已上线。规格、标准或候选变化会使受影响的观察与裁决降为历史，不能用旧裁决放行新候选。

## 中文 OpenSpec 严格校验

firefly 通过 `firefly validate` 提供中文 OpenSpec 严格校验，用于在不修改源规格的前提下支持需求正文中的“必须、不得、禁止、应当”。它先校验中文强制词，再在临时副本中注入 `MUST` 并运行原生严格校验：

```bash
firefly validate all --root <项目根目录>
```

适配器同时校验主规格和活跃变更，且只支持 `spec-driven` schema；不支持中文章节或标题，必须继续使用 `## Requirements`、`### Requirement:` 和 `#### Scenario:` 等 OpenSpec 结构关键字。

用 `firefly validate <变更ID>` 只校验该活跃变更和对应主规格。校验在同一临时副本中完成，成功时输出注入前的输入 SHA-256。校验同时检查变更规格：每个场景带稳定 ID `(S-数字)` 与一条指向现有记录的 `Source` 行，缺失即失败；弱化词与不可验证的断言作为警告输出。受管基线损坏时，从完整源包重新运行安装命令即可重建。记录命令使用 `flock` 串行更新同一目录中的账本。

## 运行依赖

用 `firefly review <change> --panel` 启动独立评审小组。项目可在 `.firefly/models.json` 设置模型档位偏好，并在 `.firefly/playbooks/` 增补项目检查。运行 `firefly config` 校验配置，运行 `firefly doctor --upstreams` 查看上游版本和适配依据。 [项目配置](firefly/references/project-configuration.md)

安装、健康检查和修复需要 Node.js 22.20 或更新版本，这是技能包自带的 OpenSpec 2.2.0 的要求。Git 用于候选与评审。OpenSpec 不需要单独安装：`firefly/vendor/openspec/` 是它的受控副本，去掉了遥测、更新检查与全部联网入口，生产依赖一并入库，来源与改造记录见其中的 `UPSTREAM.md` 与 `FIREFLY-PATCHES.md`。`firefly init` 在隔离目录运行 `openspec init --tools none`，然后导入 OpenSpec 项目配置。浏览器验收使用宿主可用的隔离浏览器工具，Mermaid 渲染使用 `mmdc`，任务扫描可选 `rg`。 [第三方声明](THIRD_PARTY_NOTICES.md)
