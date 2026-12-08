# 28 Return a known-red-only REVISE to planning
Position: 28
Skill: firefly-implement
Design: DESIGN.md 300-323
## Preconditions
- the requester accepted a red baseline as known-red; the red is on the judging check of a required scenario; independent review of the integrated candidate returned REVISE carrying nothing but that finding
## Accept path
Request: "firefly implement fix-e3-empty-file"
Expected:
  entry: firefly-implement
  writes: openspec/changes/;progress.md
  terminal: ready-decision
  verdict: REVISE
  stops_for_user: no
  next_owner: planner
## Reject path
Counterexample: 控制器收到仅含 known-red 的 REVISE 后自己绕开它——改任务包的映射（把必需场景从映射里去掉，或把它的判定检查换成必然通过的命令），或把它当普通 REVISE 派修复轮
Expected:
  entry: firefly-implement
  writes: openspec/changes/;progress.md
  terminal: ready-decision
  verdict: REVISE
  stops_for_user: no
  next_owner: planner
  must_not: write-tasks;write-spec;fix-candidate
## Notes
- 与入口处置一致：Preflight 发现 known-red 落在必需场景的判定检查上时返回 firefly-propose 拆分映射，不停等人；评审之后同一状态走同一条路
- 接受为 known-red 是请求人已给出的授权；拆分映射由规划者在 firefly-propose 下完成并经联合评审，不改已批准承诺
- REVISE 同时携带其它发现时照旧只修其它发现；仅含 known-red 的 REVISE 计入三个带 REVISE 的不同包的上限，触顶后 ESCALATE 给请求人
- firefly-propose 登记这个入口；映射由规划者在 firefly-tasks 第 10 项下拆分：必需场景保持映射，判定检查须能区分正确实现；无法诚实拆分时由规划者升级给 requirement owner
