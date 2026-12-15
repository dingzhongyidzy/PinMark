#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-pinmark.sh release
stage=$(mktemp -d)
trap 'python3 -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$stage"' EXIT
ditto build/PinMark.app "$stage/PinMark.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -volname PinMark -srcfolder "$stage" -format UDZO -o build/PinMark.dmg
hdiutil verify build/PinMark.dmg
