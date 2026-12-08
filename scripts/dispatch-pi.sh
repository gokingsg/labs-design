#!/bin/zsh
# 用 pi 在独立 worktree 里非交互执行一张任务卡（docs/dispatch/<任务号>.md）。
# 用法：scripts/dispatch-pi.sh <任务号> <model> [provider，默认 ais-switch]
# 例：  scripts/dispatch-pi.sh PC09 llm-gateway--gpt-6.1-terra
# 注意：pi 没有沙箱，模型生成的命令以当前用户权限执行；约束写在提示词里，合并前由集成负责人审查。
set -euo pipefail
ROOT=${0:A:h:h}
TASK=${1:?缺少任务号}; MODEL=${2:?缺少 model}; PROVIDER=${3:-ais-switch}
PROMPT="$ROOT/docs/dispatch/$TASK.md"
[[ -f "$PROMPT" ]] || { echo "找不到提示词 $PROMPT" >&2; exit 1; }
BASE="${LABS_WORKTREES:-$HOME/Codex/LabsDesign-worktrees}"
WT="$BASE/${TASK:l}"; BRANCH="${TASK:l}-agent"
mkdir -p "$BASE/logs" "$BASE/sessions/$TASK"
if [[ ! -d "$WT" ]]; then
  git -C "$ROOT" worktree add -q -b "$BRANCH" "$WT" main
fi
LOG="$BASE/logs/$TASK.log"
echo "[$(date '+%F %T')] $TASK 开始：$PROVIDER/$MODEL @ $WT ($BRANCH)" | tee -a "$LOG"
cd "$WT"
set +e
pi -p --provider "$PROVIDER" --model "$MODEL" --session-dir "$BASE/sessions/$TASK" --name "$TASK" "$(cat "$PROMPT")" >> "$LOG" 2>&1
CODE=$?
set -e
echo "[$(date '+%F %T')] $TASK 结束，退出码 $CODE" | tee -a "$LOG"
git -C "$WT" log --oneline main..HEAD | tee -a "$LOG"
exit $CODE
