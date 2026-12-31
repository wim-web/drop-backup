#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app='Drop Backup.app/Contents'
mkdir -p "$app/MacOS" "$app/Resources" .build/AppIcon.iconset
./swift-build.sh Sources/*.swift -o .build/DropBackup
cp .build/DropBackup "$app/MacOS/DropBackup"
cp Resources/Info.plist "$app/"
cp .build/libzip-1.12.1/LICENSE "$app/Resources/libzip-LICENSE.txt"
xcrun swift Resources/Icon.swift
for dim in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale == 2 ]]; then suffix='@2x'; fi
        sips -z $((scale*dim)) $((scale*dim)) .build/icon.png --out ".build/AppIcon.iconset/icon_${dim}x${dim}${suffix}.png" >/dev/null
    done
done
iconutil -c icns .build/AppIcon.iconset -o "$app/Resources/AppIcon.icns"
plutil -lint "$app/Info.plist"
codesign --force -s - --options runtime 'Drop Backup.app'
codesign --verify --strict --verbose=2 'Drop Backup.app'
