#!/bin/bash
set -eu
cd "$(dirname "$0")"
dest="${1:-$PWD}/Pulse.app"
tmp=$(mktemp -d)
app="$tmp/Pulse.app"
mkdir -p "$app/Contents/MacOS"
trap 'rm -rf "$tmp"' EXIT
swiftc DockAnchor.swift Badge.swift Favorites.swift Inbox.swift MenuItems.swift Board.swift Tests.swift -o "$tmp/tests"
"$tmp/tests"
swiftc -O DockAnchor.swift Badge.swift Favorites.swift Inbox.swift MenuItems.swift Board.swift Pulse.swift -o "$app/Contents/MacOS/Pulse"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.connectioncontrols.pulse</string>
<key>CFBundleName</key><string>Pulse</string>
<key>CFBundleDisplayName</key><string>Pulse</string>
<key>CFBundleExecutable</key><string>Pulse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.1.9</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign -fs - "$app"
codesign --verify --strict "$app"
ditto --norsrc --noextattr "$app" "$dest"
codesign --verify --strict "$dest"
