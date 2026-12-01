# superpowers 受控副本

| 项 | 内容 |
|---|---|
| 上游 | <https://github.com/obra/superpowers>，MIT，见 `LICENSE` |
| 版本 | 标签 `v7.0.2`（提交 `22f0b46`） |
| 本地改造 | 提交 `0c0f2b6`，分支 `firefly`，在本机 `/code/ai/superpowers` |
| 内容 | 上游的 `skills/` 与 `LICENSE`，由 `git archive 0c0f2b6` 导出 |
| 源码 | 仓库的 `vendor/patches/superpowers-v7.0.2-firefly.patch` 是这个提交相对标签的补丁，检出标签后 `git am` 即得 |

## 改造

上游的可视化伴侣页面默认从 `primeradiant.com` 加载一张带版本号的 logo，作为使用信标。本副本去掉了它：`skills/brainstorming/scripts/server.cjs` 的品牌改为纯文字，`frame-template.html` 去掉 logo 样式。上游的 `tests/brainstorm-server/branding.test.js` 改为断言「纯文字品牌、页面不加载任何远程资源」；该测试指向改造前的服务时 3 条全部失败。

## 用途

firefly 的 `firefly-implement`、`firefly-review`、`firefly-tdd`、`firefly-draw`、`firefly-context`、`firefly-tasks` 的指南从这里的技能演化而来（见 `firefly/references/upstreams.json`）。本副本是对照与再吸收的来源：firefly 不运行其中任何代码，不安装它的钩子，也不随技能包分发。这里的 `hooks/` 与各宿主的插件清单没有复制进来。

## 更新

1. 在 `/code/ai/superpowers` 的 `main` 上跟进上游，确认新标签。
2. 从新标签重建 `firefly` 分支，重新应用 `0c0f2b6` 的改造，运行 `node tests/brainstorm-server/branding.test.js`。
3. 用 `git archive <新提交> skills LICENSE` 重新导出到本目录，更新上表与 `firefly/references/upstreams.json`。
