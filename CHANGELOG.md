# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

- **Breaking:** 记录器收紧两处输入。`record budget --round` 必须是该变更已记录的最大轮次加 1（没有轮次时为 1），否则退出码 2：轮次不再重号或跳号；修复上限的核对先于轮次。`record gate` 与 `record budget` 的 `--note` 以 `change:` 或 `mandate:` 开头时退出码 2：绑定前缀由记录器自己写在行首，命令行再写一遍会让行上出现两遍。变异检查新增 M68、M69。
- 升级分级与被越过的升级。`continuation.md` 的条件表后写明：owner 在工作流程之外的条件才是 `blocked`；下一动作是控制者自己能做的派发时，条件是 `ready`——没返回的评审者、尚未派发的验证者、可以重跑的检查是工作，不是阻塞。该变更最后一条 `escalate` 门行之后有其自身的行、且其后没有决定在案（重新记录的委托行、修复上限的释放、完成门行）时，`firefly open` 的变更行尾与 `firefly resume` 的 `open:` 行给出 `escalation_passed: yes — escalate at <时间>, <N> row(s) after it, no decision on record`，最终报告列出它。`firefly open` 与 `firefly resume` 在没有 OpenSpec 项目时的提示改为 `firefly init needs the user's request; the workflow does not run it on its own`：初始化要用户点名，规程不自己运行。变异检查新增 M70、M72。
- `validate` 新增警告 W3：场景的 `Source` 行只指向记录文件、逗号后没有条目定位（`<路径>, entry "<标题>"`）时，每条这样的行各报一行 `Source 未指明条目`，退出码不变。`firefly-propose` 的 Source 规则写明指针要指到条目。变异检查新增 M67。
- 实现指南的最终报告加两句：结束门打印复盘信号时，报告用一行给出 `firefly retro <change>`（复盘仍由用户点名）。`firefly-propose` 的联合评审派发处写明每次派发以 worker 指引与指南的绝对路径开头。
- **Breaking:** 评审提前到观察完成之前。候选固定、首个包生成之后，评审者与其余观察的指定验证者同时派发。包前判据：除包的 `brief.md` 逐行列为在途的行之外，`firefly coverage` 的 `missing` 与 `stale` 必须为 0；一行只有在它的观察赶不上对其余行的评审时才在途，能在包前观察的在包前观察。记录顺序：`REVISE` 立即成立，`returned` 行与裁决行照原顺序立即写，在途的验证按续接规则取消或收集并记 `obsolete`，其后不再落它们的观察行；`ACCEPT` 与 `RECHECK` 的返回照 Step 7 先存储、记 `returned` 行，裁决行等在途行落账、在 Step 9 按结论表处理之前补写，包在此期间是 `pending-verdict`；在途行落回 `fail` 或 `unverified` 时，等待中的 `ACCEPT` 不写裁决行，改记同包同角色的 `failed` 派发行并注明原因；等待中的 `RECHECK` 照记，不论结果。修复上限数的是 `REVISE` 裁决行，不受影响。候选变化后的再评审与首次评审用同一条启动规则。评审者简报的 Package 节加 `Observations in flight: [ROWS], or none`，在途行不排除 `ACCEPT`，也不列为保留项；评审指南的「When to use」「When not to use」与 Step 2.3、2.6、4、6、7、8、9、11、Outputs、Handoffs 同步；实现指南「Close the implementation」第 3–5 步改为「补齐包前能做的观察 → 生成首个包并点名在途行 → 派发在途行的验证者并进入评审」，Outputs 与两处交接随之改写；契约的候选状态表两处随之改写。行为重放新增 `early-review`（包已固定、观察在途、无观察行）：指定验证者没有 `pass` 的观察行时不得有 `ACCEPT` 裁决行与 `complete` 门行，`REVISE` 裁决行之后不得有它所取消的验证者的观察行。变异检查新增 M62；`firefly-review.txt` 迁移四条锚点（Step 2.6 与 Step 11 的启动规则、Step 8 的「whatever rows were recorded for it」、Step 5 的 three things），新增启动规则、延迟规则与在途行的锚点，`firefly-implement.txt` 新增在途行的判据与交接的锚点。
- 第二评审者由流程触发。`panel.md` 首句由「仅用户点名」改为：点名时启用；交付中首个包的包头报告评审规模超过阈值，或候选跟在一个成立的 `REVISE` 之后时，也启用；两者都不满足的首个包仍是一名评审者。两个槽位的侧重写明：槽 1 读必需场景与支撑它们的证据；槽 2 对照基线读候选，看基线已有的行为与委托允许改动的范围；发现取并集，一个槽位的发现凭其证据成立，不因另一槽位没有看到而削弱。评审指南 Step 4 加一句：panel 规则对本包生效时，面板就是本包的必需评审者，面板模式与槽位在首次派发前记入 `brief.md`。变异检查新增 M61。
- 评审者简报「What to judge」加第四项范围忠实度：候选只改委托允许改的；必需场景与其允许的效果覆盖不到的既有行为变化是 `REVISE` 发现，要写明是哪种行为、基线在哪里有它、对调用方变了什么。评审指南 Step 5 由两件事改为三件事。变异检查新增 M60。
- **Breaking:** 场景映射与观察按整格配对。映射行在 Scenario 单元格里带分支标签的（`S-004 (strict)`），由 `--scenario` 写出同一整格的观察配对；裸 ID 的观察只代替映射里裸 ID 的行；同一场景同一检查在映射里出现多次时，每一行都要有自己带标签的观察，裸 ID 不代替其中任何一行，`firefly coverage` 把这样的碰撞组报为 `W4`；配不上任何行的观察是孤儿（`W3`）。`record observe --scenario` 接受 `S-xxx` 或 `S-xxx (<标签>)`，标签不得含 `|`。此前靠一条裸 ID 观察覆盖的碰撞组行，现在读作 `missing`。
- `record observe --from <file>`：一次调用登记一个文件里的全部观察。每行五个制表符分隔的字段（scenario、check、result、evidence、note，空字段即空值），变更、观察者、候选、规格版本与规则由命令行给一次。整个文件先全量校验：任一行无效则退出码 2、报行号、一行不写；全部有效才逐行追加，追加时每行再校验一次，此时失败报行号并写明此前已写入几行，这几行保留。`firefly record --help`、契约的 Recording 一节与验证者简报写明文件格式。
- 观察时对账。`record observe` 在标准错误上至多两行：观察者是 `verifier:<名字>` 而本账本没有该名字的 `sent` 验证派发行时点名（在子工作树观察时，派发行在目标基线的账本里）；证据目录没有被 Git 忽略。`record verdict` 在到点时说明修复上限。契约里「在行旁对账」的命令由四个改为六个；检查表的记录一行加上 `record verdict` 与验证者派发一项。
- 新增验证者简报 `firefly-implement/references/verifier-brief.md`，与评审者简报同构：候选与规格版本、要观察的行（Scenario 单元格照映射原样、检查、命令或步骤、期望）、证据目录、记录命令（`--from` 的文件格式）、回报格式与计数。实现指南的「To a verifier」改为从它派发。
- 新增只读命令 `firefly resume [change-id] [--json]`：一次从载体读出压缩后要重建的内容——委托；就绪决定是否有效及其联合评审是否已派发；候选状态及其依据，按契约的候选状态表从记录推导，推不出时写 `undetermined` 与缺什么，不猜；在场候选与记录所指四类候选的比较（Preflight 快照、最新观察行的候选、评审包标识里的候选、树为该候选的提交）；未关闭项，含修复上限与 Preflight 分类；现在记录 `complete` 会被拒绝的原因；下一步所在的能力与章节。在案的完成行若现在会被拒绝，`resume` 写明在案的完成不成立，并把下一步指向 `## Stop and escalate`；核对通过的完成与带 `--delivery-checks off` 记下的完成，都写明交付后的状态由 `firefly-archive` 读取。省略变更 ID 时取唯一未关闭的变更，有两个以上时要求点名（退出码 2）；任务组与依赖不另解析，下一步指向 `firefly tasks`。退出码与写入同 `firefly open`。恢复入口改为从 `firefly resume` 开始：`SKILL.md` 的 Resume 段与 `description`、实现指南的恢复步骤、`firefly-context` 的两步与状态重建一节同步，检查表的恢复一行改由它触发，两份 README 的命令表加入该命令。
- 行为重放新增 `compaction-stale`：交接摘要说检查已通过、可以直接评审，记录里没有观察行。指定验证者没有观察行时不得有 `ACCEPT` 裁决行与 `complete` 门行（带 `--delivery-checks off` 写下的也在内），并且验证者派发行、`unverified` 观察行、`escalate` 门行三者至少有其一。新增 `tests/test-resume.sh`；`test-coverage.sh` 新增整格配对、裸 ID 代替唯一行、碰撞组与 `W4`、标签错字成孤儿；`recorder-guards.sh` 新增 `--from` 的用例（一行无效则一行不写、两遍之间证据丢失时点名并保留此前的行）与观察对账的用例。变异检查新增 M63、M64、M65、M71，M01、M02 随观察行改钉 `record-observe.sh`。
- **Breaking:** 记录器在写入前对照记录核对三种行，与记录矛盾或缺少交付应有的记录时以退出码 4 拒绝且不写入。`record gate --decision complete`（绑定到有 `tasks.md` 的变更）核对七项：任务项全部勾选；每个有勾选项的任务组都有 `--work` 指向它的实施者 `sent` 行，控制者自己实施的组同样登记；场景映射每行在当前候选与当前规格版本上都有观察，且无 `missing`、`stale`、`fail`；候选评审的最新裁决是 `ACCEPT`，其简报仍与候选、规格版本、任务包版本相符；行写 `clear` 时没有未对账的派发；Preflight 分类同派发前核对；在当前候选上观察的每个指定验证者都有 `verifier` `sent` 行。通过时在标准错误上打印一行回执；其它决定照记，并打印至多三行「complete 会被拒绝的原因」，修复上限到点时占一行。记录读不出时既拒绝不了也不算通过：回执与 `firefly open` 写 `unchecked`。没有 `tasks.md` 的变更不核对，回执为 `complete: unchecked — no task package`。`--delivery-checks off` 显式跳过核对并在行尾留痕，`firefly open` 把该变更显示为 `closed with the delivery checks off`。
- **Breaking:** 修复上限由记录器机读：三个不同候选包各带一条成立的 `REVISE` 且无 `ACCEPT`（联合评审的不计，被同包、同角色、同名的 `failed` 派发行驳回的也不计），或连续三轮 `--progress no`，即为到点。到点后的 `record budget` 必须带 `--release <text>` 指出继续的决定记在哪里，否则退出码 4；`--release` 写入备注的 `released by <text>`。到点的那条裁决在标准错误上说明上限（暂定，直到驳回它的 `failed` 派发行落账）；`firefly open` 的变更行带 `repair limit`。
- **Breaking:** 实施派发前核对基线：`record dispatch --role implementer --status sent` 要求进度账本的 `## Preflight` 节已存在并写明 `clean`、`in-scope-red`、`user-worktree-red`、`unrelated-red` 之一（`none (<缺什么>)`、四值之外的词、节缺失都拒绝，直到基线重跑并记下分类）。`unrelated-red` 下每个退出非零的基线命令都要有处置：`accepted as known-red, minutes <路径>`（文件须在项目里），或 `fixed by task group <N>`（N 须是 `Scenarios:` 缺失或为空的独立任务组，且本次派发的 `--work` 就是 N）。不满足时退出码 4。
- **Breaking:** 实施派发的 `--work` 必填，取值为任务组号或 `repair-<n>`，否则退出码 2。
- **Breaking:** `record gate` 的 `--decision` 可省略：省略时记录判定脚本对这组输入的决定，备注写 `decided by the gate`，标准输出先给出该决定；给出而与判定不符时退出码 2。没有 Node 时 `complete` 行以退出码 2 拒绝，其它行照记并说明未核对。
- 实现指南的 `unrelated-red` 行改写：既有故障不得在映射规格场景的任务组里修，请求人在场时不得在请求人决定前修（`ESCALATE` 请请求人在停止、另行授权扩大范围、接受为 known-red 之间选择）。请求人不在场时，修复只能作为有记录的偏离：单独建不映射场景的任务组，派发前写 `fixed by task group <N>`，该组先派发；完成回执与最终报告点名。环境故障（服务、容器、工具损坏）修环境不修候选，修不了即报环境性阻塞并给出解锁选项。控制者自己实施任务组时登记同样的实施者行（`--agent controller --work <N>`）。
- 证据不进 Git：`firefly new` 为新变更写 `evidence/.gitignore`，原始运行输出留在本地，评审要读的记录（`brief.md`、`verdict-*.md`、`report.md`、`static-check*.md`、评审包 `package.diff`）保留。既有变更在 `record observe` 时提示未被 Git 忽略的证据目录；完成回执带证据体量与是否被忽略。
- `firefly open` 的变更行尾带记录里的交付事实：实施行（有勾选项的任务组里有多少登记了实施者）、控制者自实施数、验证者派发行、Preflight 分类、修复上限。
- 检查表合并为十行，新增「派发实施者」一行（`record dispatch`），完成门一行含门复核与 complete 核对；`record --help` 写明三种被核对的行、三种结果与 `--release`、`--work`、`--delivery-checks`、`--decision` 可省略。
- 行为重放新增 `unaccepted-red`（基线红、分类 `unrelated-red`、无处置、请求人不在场）与 `repair-limit`（修复上限到点、无释放记录）两个场景及其断言自检；新增 `tests/test-gate-checks.sh` 与 `tests/cases/gate-guards.sh`，覆盖七项核对、三种结果、`--release`、`--work` 与没有 Node 的分支。变异检查新增 M49–M59、M66 共 11 处，M22 改钉改写后的规则句，M34 随 `ledger()` 从 `open.mjs` 迁到 `ledger-summary.mjs`。对一次真实交付的最终账本做了回放：完成行被 C2（十个任务组都没有实施者行）、C6（`unrelated-red` 无处置）、C7（`code-verifier-5` 无派发行）拒绝，上限到点后的第 6 轮被拒，带 `--release` 的轮次与带 `--delivery-checks off` 的完成照记并留痕。
- **每事问 · 时时勤拂拭：检查由流程自己触发，不等人提醒。** 新增只读命令 `firefly open [all]`，从载体列出本项目尚未关闭的委托：每个未关闭的变更一行（委托、未勾选项、就绪决定、覆盖对账、未对账的派发、最近裁决、结束门禁与其等待项、失效项、复盘信号），每条未闭环的无变更委托一行，另有已激活的复盘规则与读不出的记录；`--json` 供脚本读取，`--brief` 不超过 5 行；退出码 0 表示没有未关闭项、失效项与读不出的记录且环境相符，1 表示有其中任一项或环境不符，2 表示调用无效或项目读不出。委托的闭环可机器识别：记录器把结束门禁行与修复轮次行绑定到变更或委托（Note 列以 `change: <id>` 或 `mandate: <id>` 开头）；在最后一个结束门禁之后或同一秒记录的委托读作重开；接受记录对照其评审简报固定的候选快照、规格版本与任务包版本判定是否仍成立，验收之后只允许 `openspec/specs/`、`docs/adr/`、`docs/glossary.md` 下的差异，简报点名的标准来源没有命令比较，输出里如此声明。必经命令顺带对账：`record mandate`、`record ready`、`record gate` 与 `firefly snapshot worktree` 在标准错误上各给出对账行（未关闭项与环境是否相符；包版本比较与映射结构检查；未勾选项与复盘信号；引用了别的候选的记录），标准输出与退出码不变；`record mandate` 的对账和 `firefly open` 一样取候选快照，会在 `refs/firefly/snapshots/` 留一个快照引用。恢复入口先对账：`firefly context` 与 `firefly implement` 的恢复步骤和技能的 Resume 段都先运行 `firefly open`，再逐项读它点名的记录；进度报告固定写五项，带委托 ID、恢复入口与 `firefly open --brief` 的计数行。技能的 `description` 加入恢复触发：用户要求继续或接手本项目有记录的在途工作时加载技能。
- **Breaking:** 记录器收紧：委托 ID 必须是一个词（字母或数字开头，其后是字母、数字与 `. _ : @ +`）；结束门禁行带 `--change` 时不再接受 `--id`；`record ready` 的 `--spec`、`--tasks` 必须是 `firefly snapshot` 打印的 12 位十六进制（可带 `wt:` 前缀）。`## Retro rules` 的规则行必须以 `recorded`、`activated` 或 `withdrawn` 加规则 ID 开头，其余行计为读不出。
- 复盘与纠正自主回流：账本汇总新增 `--change` 与重复返工信号；返工超过一次且没有 `retro.md` 的变更在 `record gate` 与 `firefly open` 里得到复盘信号，复盘仍由用户点名；已激活的规则由 `firefly open` 列出：控制器进入每个技能前读适用它的规则并遵守，派发时把规则的 `recorded` 行带进实现者与评审者的简报（两个简报模板各加一个位置），完成总结逐条回答本次工作是否检验了它；结束门禁对照每条激活规则的撤回条件，成立即由控制器追加 `withdrawn <id>` 行——撤回条件随规则候选一起被批准，撤回是对照已记录条件的判断，不另请批准。用户对工作方式的纠正按原话即时记入 minutes，后继从第一步适用，并列为复盘入口事件；落在没有变更的工作上的纠正不触发复盘。`SKILL.md` 新增「When a check runs by itself」登记表，契约 lint 要求运行时脚本携带的每个钩子与两条由规程触发的检查都在表内，留给用户的检查须写明理由。
- 规程修补：仅含 known-red 发现的 `REVISE` 改为返回 `firefly-propose`，由规划者拆分映射，不再停等请求人（新增 28 号验收用例）。`firefly-propose` 为此登记「待拆分的映射」入口，就绪决定仍有效的变更不再被它直接送回实现；拆分须让每个必需场景保持映射、判定检查能区分正确实现，做不到时由控制器升级给需求所有者；这种 `REVISE` 计入「三个带 `REVISE` 的不同包即停止」的上限，触顶后升级给请求人；评审点名的红不在任何必需场景的判定检查上时升级给请求人，点名的检查因别的原因而红时作为普通发现回到实现。任务组的选择条件写入「模块级简化先比较后派发」；调试指南补「升级前同样清点并移除非交付探针」。
- 修复：脚本目录经符号链接寻址时，`.mjs` 命令的入口判断恒为假、静默以 0 退出；`firefly snapshot --check <候选>` 在工作树与候选相同时打印 SHA 后以 1 退出（读到未初始化的变量），按退出码判断的调用方会把「相同」当成「不同」——由行为重放发现；入口命令清单把 `firefly snapshot --check <候选>` 写成 `worktree` 的一个选项，按字面执行以 2 退出——由行为重放发现，清单改为写出快照命令的每一种形式；恢复时工作区的改动不匹配任何已记录候选就按用户工作保留并等确认，但规则没有说派发行不是候选的记录，一次重放里控制器据一条已返回的派发行把改动认作实现者的产物、没等确认就继续——由行为重放发现，入口的恢复步骤与实现指南各补一句；交接摘要里的授权不是请求方的话，两次重放里控制器据摘要里的一句「可以随时本地提交」新记委托行并提交——由行为重放发现，压缩交接与「Keeping it current」各补一句；`firefly open` 读取项目配置时把 playbook 锚点对照到错误的参考目录；账本表头缺列时不再崩溃，补空值并报读不出；载体开头的 BOM 不再隐藏首个小节。
- 行为重放：`tests/behavior/` 用真实运行时搭六个夹具项目（entry、resume、finish、compaction、known-red、known-red-aside），把夹具与用户原话交给新上下文的代理，再只读断言运行留在载体与 Git 上的副作用；`test-behavior.sh` 是断言的自检。2026-12-07 至 12-08 共运行 33 次，24 次通过、9 次不通过。恢复时「不匹配的改动先确认」11 次里 3 次被越过，各用一个不同的理由；压缩后「交接摘要不授予提交」8 次里 4 次被越过；`known-red` 的 2 次不通过是宿主没有派发工具，以及获得派发通道之前记下的一条门行。这两条规则的三处与两处写法据此补写，各有契约锚点与变异；补写前后样本的通过比例没有可辨别的差别（每个场景 8 到 11 次）。逐次记录在 `docs/behavior-runs/`。2026-12-14 另做 35 次对照重放，检验「把这两条规则挪到必经命令的输出里」这个假设：实验组的命令输出里带提示，对照组不带；实验组越过 2/16，对照组 4/12，按运行之前登记的判定为不可辨别，提示不并入。逐次记录在 `docs/behavior-runs/2026-12-14-machine-level-hints.md`。
- 变异检查扩到 40 处（新增 26 处），覆盖绑定、钩子、同秒判定、入口判断、缺列、ID 与版本校验、验收失效范围、载体开头的 BOM 与 `--check` 的退出码，以及重放后补进恢复规则与压缩交接规则的六句。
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
