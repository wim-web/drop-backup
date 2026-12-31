#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ulimit -c 0
mkdir -p .build
./swift-build.sh Sources/Archive.swift Sources/Backup.swift Tests/Engine.swift -o .build/engine-test
.build/engine-test "$@"
image="$PWD/.build/TestDisk.sparseimage"
mount="$PWD/.build/TestMount"
[[ ! -e "$image" && ! -e "$mount" ]] || { echo "Test disk path already in use"; exit 1; }
hdiutil create -size 192m -fs ExFAT -volname DropTest -layout GPTSPUD -type SPARSE -o "$image"
mkdir "$mount"
hdiutil attach -nobrowse -mountpoint "$mount" "$image"
cleanup() {
  hdiutil detach "$mount" && rmdir "$mount" && rm "$image"
}
trap cleanup EXIT
.build/engine-test --exfat
./Tests/integration.sh
