#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
driver=out/DriftNet.driver
mkdir -p "$driver/Contents/MacOS"
cp mac/driver/Info.plist "$driver/Contents/"
plutil -lint "$driver/Contents/Info.plist"
clang++ -std=c++20 -Wall -Wextra -Werror -mmacosx-version-min=14.0 -fvisibility=hidden -bundle -O3 \
  mac/driver/DriftNetSP16.cpp -framework CoreAudio -framework CoreFoundation -o "$driver/Contents/MacOS/DriftNet"
codesign --force --sign - "$driver"
codesign --verify --strict "$driver"
clang++ -std=c++20 -Wall -Wextra -Werror -O2 mac/driver/Probe.cpp -framework CoreAudio -framework CoreFoundation -o out/driver-probe
out/driver-probe "$driver"
