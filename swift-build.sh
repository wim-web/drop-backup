#!/bin/bash
set -euo pipefail
if [[ ! -f .build/zip/lib/libzip.a ]]; then ./build-lib.sh; fi
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -O -I .build/libzip-1.12.1/lib -I .build/zip -import-objc-header Sources/Bridge.h "$@" .build/zip/lib/libzip.a -lz
