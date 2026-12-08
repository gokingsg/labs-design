#!/bin/zsh
# 离屏渲染各页面,用于视觉回归(docs/evidence/<任务>/)
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift build -c release
BIN=./.build/release/LabsDesign
OUT=${1:-../../docs/evidence/E1-shell}
mkdir -p "$OUT"
shoot() { local route="$1" name="$2" size="${3:-1280 840}"; rm -f "$OUT/$name.png"; "$BIN" --snapshot "$OUT/$name.png" $size --route "$route" >/dev/null 2>&1 & sleep 3.4; wait $! 2>/dev/null || true; }
shoot projects projects
PID=$(python3 - <<'PY'
import json,os
p=os.path.expanduser('~/Library/Application Support/Labs Design Browser/workspace.json')
try:
    d=json.load(open(p)); print(d['projects'][0]['id'])
except Exception: print('')
PY
)
[ -n "$PID" ] && shoot "project:$PID" project
shoot styleguide styleguide
shoot calendar calendar
shoot tasks tasks
shoot settings settings "620 500"
echo "snapshots: $OUT"
