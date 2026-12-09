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
# 签名身份要固定：临时签名（-）每次打包都变，钥匙串会把新包当成另一个应用，每次启动都弹授权框。
# 默认取本机第一个 Apple Development 证书；可用 LABS_SIGN_IDENTITY 指定，设为 - 则退回临时签名。
IDENTITY="${LABS_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)}"
IDENTITY="${IDENTITY:--}"
codesign --force --deep --sign "$IDENTITY" "$APP"
if [ "$IDENTITY" = "-" ]; then echo "签名：临时签名（每次打包钥匙串都会重新询问）"; else echo "签名：$IDENTITY"; fi
echo "built: $APP"
