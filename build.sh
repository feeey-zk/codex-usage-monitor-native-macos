#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/CodexGlass.XXXXXXXX")"
app="${1:-$tmp/Codex Glass.app}"
if [[ -e "$app" ]]; then
  printf '路径已存在，请为新构建指定其他路径：%s\n' "$app" >&2
  exit 1
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
swift Tools/MakeIcon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
sources=(Sources/*.swift)
options=(-O)
if [[ "${CHECK_WINDOW:-}" == 1 ]]; then
  options=(-D CHECK_WINDOW)
  sources+=(Tests/WindowCheck.swift)
  plutil -replace CFBundleIdentifier -string io.github.feeey-zk.CodexGlass.Check "$app/Contents/Info.plist"
fi
swiftc -swift-version 5 -target arm64-apple-macos26.0 "${options[@]}" "${sources[@]}" -o "$app/Contents/MacOS/CodexGlass"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
printf '%s\n' "$app"
