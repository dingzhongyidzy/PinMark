#!/bin/bash
# Build locally, optionally preselect a workflow, then open the app.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=
if [[ $# != 0 ]]; then
  if [[ $# != 2 || "$1" != "--mode" || ! "$2" =~ ^(annotate|copy|text|pin|hang|find)$ ]]; then
    echo 'Usage: scripts/install.sh [--mode annotate|copy|text|pin|hang|find]' >&2
    exit 64
  fi
  mode="$2"
fi
[[ "$(uname -s)" == Darwin && "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]] || {
  echo 'PinMark requires macOS 14 or newer.' >&2
  exit 1
}
parent=/Applications
if [[ ! -e /Applications/PinMark.app && ( -e "$HOME/Applications/PinMark.app" || ! -w /Applications ) ]]; then
  parent="$HOME/Applications"
  mkdir -p "$parent"
fi
target="$parent/PinMark.app"
if [[ -L "$target" || ( -e "$target" && "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" != local.dingwawa.PinMark ) ]]; then
  echo "Unexpected app at $target. Left it untouched." >&2
  exit 1
fi
scripts/build-pinmark.sh release
stage=$(mktemp -d "$parent/.pinmark.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto build/PinMark.app "$stage/PinMark.app"
codesign --verify --strict "$stage/PinMark.app"
if [[ -d "$target" ]]; then
  backup="$PWD/build/PinMark-backup-$(date +%Y%m%d-%H%M%S).zip"
  ditto -c -k --keepParent "$target" "$backup"
  echo "Previous version saved to $backup"
  swift scripts/quit-for-upgrade.swift "$target"
  mv "$target" "$stage/previous.app"
fi
if ! mv "$stage/PinMark.app" "$target"; then
  if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
  exit 1
fi
tool="$target/Contents/MacOS/PinMark"
if [[ -n "$mode" ]]; then "$tool" --set-mode "$mode"; fi
"$tool" --mode
if [[ "${PINMARK_REQUEST_RECORDING_ACCESS:-0}" == 1 ]]; then
  open "$target" --args -request-recording-access
else
  open "$target"
fi
echo "Opened $target. Finish first-time setup if shown, then press ⇧⌘4."
