#!/bin/bash
set -euo pipefail
plutil -lint Info.plist
xcrun swift-format lint --strict *.swift Tests/*.swift
make test
make build
codesign --verify --strict .build/Evie.app
