#!/bin/zsh
# 构建并打包原生壳为 .app(ad-hoc 签名,用于本机 demo)
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift build -c release
APP="$PWD/build/Labs Design.app"
EXPECTED="$(pwd -P)/build/Labs Design.app"
[[ "$APP" == "$EXPECTED" && "$EXPECTED" == */apps/macos/build/"Labs Design.app" ]] || { echo '打包目标校验失败' >&2; exit 1; }
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/LabsDesign "$APP/Contents/MacOS/LabsDesign"
# SwiftPM 资源包（如 LabsDesign_LabsGraphRunner.bundle）放进 Contents/Resources，不放 .app 根目录（会破坏签名）。
for bundle in .build/release/*.bundle(N); do cp -R "$bundle" "$APP/Contents/Resources/"; done
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleExecutable</key><string>LabsDesign</string>
  <key>CFBundleIdentifier</key><string>io.insea.labs-design</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Labs Design</string>
  <key>CFBundleDisplayName</key><string>Labs Design</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "built: $APP"
