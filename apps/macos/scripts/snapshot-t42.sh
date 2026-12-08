#!/bin/zsh
# T42 静态视觉回归；不删除既有证据，不修改用户数据。
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift build -c release
BIN="$PWD/.build/release/LabsDesign"
OUT="$PWD/../../docs/evidence/T42"
mkdir -p "$OUT"
for route in projects documents assets styles inspiration calendar tasks account canvas apps website; do
  "$BIN" --snapshot "$OUT/$route.png" 1280 840 --route "$route"
done
for route in projects inspiration styleguide calendar tasks; do
  "$BIN" --snapshot "$OUT/$route-980.png" 980 700 --route "$route"
done
"$BIN" --snapshot "$OUT/settings.png" --route settings
"$BIN" --snapshot "$OUT/newproject.png" --route newproject
"$BIN" --snapshot "$OUT/motion.png" 1280 840 --route styleguide --tab 动效
printf 'T42 快照已生成：%s\n' "$OUT"
