#!/bin/zsh
# 原生端一键构建与测试（PC00）。各 agent 交付前必须本地跑通。
# 用法：apps/macos/scripts/test-all.sh [--filter <XCTest 过滤>]
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

echo '== swift build'
swift build

echo '== swift test'
if [[ "${1:-}" == "--filter" && -n "${2:-}" ]]; then
  swift test --filter "$2"
else
  swift test
fi

echo '== 依赖方向检查'
# LabsGraphCore 不得依赖 AppKit / SwiftUI / 网络；LabsGraphCanvas 不得依赖执行与网络。
fail=0
if grep -rnE '^import (AppKit|SwiftUI|LabsAlpha|LabsGraphRunner|LabsGraphCanvas)' Sources/LabsGraphCore; then fail=1; fi
if grep -rnE 'URLSession' Sources/LabsGraphCore Sources/LabsGraphCanvas; then fail=1; fi
if grep -rnE '^import (LabsAlpha|LabsGraphRunner)' Sources/LabsGraphCanvas; then fail=1; fi
if grep -rnE '^import (SwiftUI|AppKit|LabsGraphCanvas)' Sources/LabsAlpha; then fail=1; fi
# LabsGraphRunner 只允许 Local/ 为图像转换（NSImage 读 SVG）引用 AppKit，不得引用 SwiftUI 与画布。
if grep -rnE '^import (SwiftUI|LabsGraphCanvas)' Sources/LabsGraphRunner; then fail=1; fi
# 契约修订三：Executors/Presentation/WebRender/ 允许 AppKit 与 WebKit（WKWebView 离屏快照），其它目录禁止 WebKit。
if grep -rnE '^import AppKit' Sources/LabsGraphRunner --exclude-dir=Local --exclude-dir=WebRender; then fail=1; fi
if grep -rnE '^import WebKit' Sources/LabsGraphRunner --exclude-dir=WebRender; then fail=1; fi
# LabsProjectStore（docs/20）只用 Foundation：不得引用界面、画布、执行与网络。
if grep -rnE '^import (AppKit|SwiftUI|LabsGraphCanvas|LabsGraphRunner|LabsAlpha|WebKit)' Sources/LabsProjectStore; then fail=1; fi
if grep -rnE 'URLSession' Sources/LabsProjectStore; then fail=1; fi
# LabsCalendarCore（docs/21）只用 Foundation：不得引用界面、其它 Labs 模块与网络。
if grep -rnE '^import (AppKit|SwiftUI|WebKit|Labs[A-Za-z]+)' Sources/LabsCalendarCore; then fail=1; fi
if grep -rnE 'URLSession' Sources/LabsCalendarCore; then fail=1; fi
# LabsWebCapture（docs/23）：只用 Foundation、WebKit、Network、ImageIO 等系统框架，不得引用界面与其它 Labs 模块。
if grep -rnE '^import (SwiftUI|Labs[A-Za-z]+)' Sources/LabsWebCapture; then fail=1; fi
(( fail == 0 )) || { echo '依赖方向违规（见上）' >&2; exit 1; }
echo '全部通过'
