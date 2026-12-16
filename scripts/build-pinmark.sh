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
<key>CFBundleShortVersionString</key><string>0.6.2</string>
<key>CFBundleVersion</key><string>8</string>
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
# Preserve the local development identity across upgrades. A fresh ad hoc
# signature is tied to a single binary and invalidates the previous TCC grant.
identity="${PINMARK_SIGN_IDENTITY:-}"
previous=""
for installed in /Applications/PinMark.app "$HOME/Applications/PinMark.app"; do
  [[ -d "$installed" ]] || continue
  if [[ "$(plutil -extract CFBundleIdentifier raw "$installed/Contents/Info.plist" 2>/dev/null || true)" == local.dingwawa.PinMark ]]; then
    previous="$installed"
    break
  fi
done
if [[ -n "$previous" ]]; then
  signing_info=$(codesign -dv --verbose=4 "$previous" 2>&1)
  prior_identity=$(printf '%s\n' "$signing_info" | sed -n 's/^Authority=\(Apple Development: .*\)$/\1/p')
  if [[ -n "$prior_identity" && -z "$identity" ]]; then
    identity="$prior_identity"
  fi
fi
codesign --force --sign "${identity:--}" "$APP"
if [[ -n "${prior_identity:-}" ]]; then
  requirement=$(codesign -d -r- "$previous" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$requirement" ]] || { echo 'Could not verify existing signing identity.' >&2; exit 1; }
  codesign --verify --strict -R="$requirement" "$APP" || {
    echo "Refusing to replace PinMark with a different signing identity." >&2
    exit 1
  }
fi
codesign --verify --strict "$APP"
echo "Built $APP"
