#!/bin/bash
set -euo pipefail
./swift-build.sh Sources/{Archive,Backup,Keychain,Model,Panels,Views}.swift Tests/Integration.swift -o .build/integration
.build/integration
