#!/bin/bash
set -eu
./swift-build.sh Sources/{Archive,Backup,Keychain,Model,Panels,Views}.swift Tests/Window.swift -o .build/check-ui
.build/check-ui
