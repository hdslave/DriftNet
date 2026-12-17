#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
make -C protocol/tx
swiftc -g -swift-version 5 -target "$(uname -m)-apple-macos14.0" -D SMOKE -parse-as-library \
  mac/Discovery.swift mac/Bridge.swift mac/WebDisplay.swift mac/Driver.swift mac/DriftNet.swift mac/Smoke.swift -o out/DriftNet-smoke
out/DriftNet-smoke "$@"
