# 派发给外部 agent 的任务提示词

每个文件是一份可直接交给 agent 的完整提示词（自包含，不依赖本会话上下文）。来源：docs/19 §4 任务卡 + §7 模板 + PC00 落地修订（§3.6）。

## 第 1 批（并行，均基于 `main` 上的 PC00）

| 任务 | 提示词 | 分支 | 建议模型（按规格推测，可调整） |
|---|---|---|---|
| PC01 GraphCore | [PC01.md](PC01.md) | `pc01-agent` | `ais-switch` / `llm-gateway--gpt-6.2-sol` |
| PC02 画布视口与绘制 | [PC02.md](PC02.md) | `pc02-agent` | `ais-switch` / `llm-gateway--gpt-6.2-sol`（需能看图） |
| PC04 LabsAlpha | [PC04.md](PC04.md) | `pc04-agent` | `ais-switch` / `llm-gateway--kimi-k3` |
| PC09 本地资源与本地节点 | [PC09.md](PC09.md) | `pc09-agent` | `ais-switch` / `llm-gateway--gpt-6.1-terra`（试跑） |

不建议用于写代码：`spark/*`（纯文本、输出上限 16k）、`seawork/flash`（上下文 200k）。

## 运行方式

```bash
scripts/dispatch-pi.sh PC09 llm-gateway--gpt-6.1-terra
```

- worktree：`~/Codex/LabsDesign-worktrees/<任务号小写>`，分支 `<任务号小写>-agent`，从 `main` 切出。
- 日志：`~/Codex/LabsDesign-worktrees/logs/<任务号>.log`；完整会话：`…/sessions/<任务号>/`。
- `pi` 没有沙箱，约束全靠提示词；合并前集成负责人必须审查 diff、跑 `apps/macos/scripts/test-all.sh`、核对写作用域。

## 合并规则

1. agent 只在自己的分支提交，不推送、不合并。
2. 集成负责人逐个审查：写作用域、契约是否被改、mock 标注、证据是否属实、测试是否真实跑过。
3. 通过后合入 `main`；`docs/STATUS.md` 冲突以各任务自己的行为准。
4. 试跑结论（PC09）记录在本文件末尾，决定其余任务是否沿用同一路线。

## 试跑记录

（待 PC09 完成后填写）
