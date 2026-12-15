#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG"
BIN=$(swift build -c "$CONFIG" --show-bin-path)
APP="build/PinMark.app"
OUT="$APP/Contents"
mkdir -p "$OUT/MacOS" "$OUT/Resources"
cp "$BIN/PinMark" "$OUT/MacOS/"
cp LICENSE "$OUT/Resources/"
for lang in en zh-Hans; do
  dir=Sources/Tendedero/Resources/$lang.lproj
  mkdir -p "$OUT/Resources/$lang.lproj"
  rm -f "$OUT/Resources/$lang.lproj/ServicesMenu.strings"
  cp "$dir/Localizable.strings" "$OUT/Resources/$lang.lproj/"
done
cat > "$OUT/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>PinMark</string>
<key>CFBundleIdentifier</key><string>local.dingwawa.PinMark</string>
<key>CFBundleExecutable</key><string>PinMark</string>
<key>CFBundleIconFile</key><string>PinMark</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.4.0</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>读取桌面上的新截图，打开浮窗供你标注和复制。</string>
<key>NSDocumentsFolderUsageDescription</key><string>读取你选择的截图文件夹里的新截图。</string>
<key>NSDownloadsFolderUsageDescription</key><string>读取你选择的截图文件夹里的新截图。</string>
<key>NSHumanReadableCopyright</key><string>PinMark · Based on Tendedero, © 2026 Alejandro Buján, MIT. See Resources/LICENSE.</string>
</dict></plist>
PLIST
swift scripts/pinmark-icon.swift build/PinMark.iconset
iconutil -c icns build/PinMark.iconset -o "$OUT/Resources/PinMark.icns"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
