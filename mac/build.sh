#!/bin/bash
set -euo pipefail
job_hook="${SP16_JOB_HOOK:-${HOME:-}/Library/Application Support/hdslave-development/test-job.sh}"
if [ -r "$job_hook" ]; then
    . "$job_hook"
    sp16_test_job "$(cd "$(dirname "$0")/.." && pwd -P)"  -- "$(cd "$(dirname "$0")" && pwd -P)/${0##*/}" "$@"
fi
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$PWD/out/target"
if [[ ! -f protocol/rx/Cargo.toml ]]; then
    echo "Missing DriftNet protocol receiver. Run git submodule update --init --recursive from the DriftNet checkout." >&2
    exit 1
fi
version=$(plutil -extract CFBundleShortVersionString raw -o - mac/Info.plist)
test "$version" = "$(plutil -extract CFBundleShortVersionString raw -o - mac/driver/Info.plist)"
test "$(plutil -extract CFBundleVersion raw -o - mac/Info.plist)" = "$(plutil -extract CFBundleVersion raw -o - mac/driver/Info.plist)"
# Keep build-machine paths out of the release binaries, including Rust panics.
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/build"
cargo build --manifest-path protocol/rx/Cargo.toml --locked --release --features live
app=out/DriftNet.app
bin=$app/Contents/MacOS
res=$app/Contents/Resources
mkdir -p "$bin" "$res" out/DriftNet.iconset
swift mac/Icon.swift out/DriftNet.iconset
iconutil -c icns out/DriftNet.iconset -o "$res/DriftNet.icns"
cp mac/Info.plist "$app/Contents/Info.plist"
cp mac/Credits.rtf "$res/"
cp LICENSE-MIT LICENSE-APACHE "$res/"
# DriftNet removes its driver with the same script the installer uses.
cp mac/package/scripts/remove-driver.sh "$res/"
receiver_version=$(python3 mac/notices.py "$res/ThirdPartyNotices.txt")
plutil -lint "$app/Contents/Info.plist"
cp "$CARGO_TARGET_DIR/release/driftnet-rx" "$bin/driftnet-rx"
test "$("$bin/driftnet-rx" --version)" = "driftnet-rx $receiver_version"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -parse-as-library -O -whole-module-optimization \
    mac/Discovery.swift mac/Lease.swift mac/Bridge.swift mac/WebDisplay.swift mac/Driver.swift mac/DriftNet.swift -o "$bin/DriftNet"
codesign --force --sign - "$bin/driftnet-rx"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
mac/driver/build.sh
DRIFTNET_DRIVER_OUT="$PWD/out" cargo test --manifest-path protocol/rx/Cargo.toml --locked --release --features live \
  paired_network_to_driver -- --ignored --nocapture
# An isolated staging root keeps logs, tests and other artifacts out of the package.
stage=$(mktemp -d "$PWD/out/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
root="$stage/root"
mkdir -p "$root/Applications" "$root/Library/Audio/Plug-Ins/HAL"
ditto "$app" "$root/Applications/DriftNet.app"
ditto out/DriftNet.driver "$root/Library/Audio/Plug-Ins/HAL/DriftNet.driver"
pkgbuild --analyze --root "$root" "$stage/bundles.plist"
python3 - "$stage/bundles.plist" <<'PY'
import plistlib,sys
from pathlib import Path
p = Path(sys.argv[1])
items = plistlib.loads(p.read_bytes())
assert {b["RootRelativeBundlePath"] for b in items} == {"Applications/DriftNet.app", "Library/Audio/Plug-Ins/HAL/DriftNet.driver"}
for item in items:
    item["BundleIsRelocatable"] = False
    item["BundleOverwriteAction"] = "upgrade"
    # Installing an older DriftNet must replace a newer one, not skip it.
    item["BundleIsVersionChecked"] = False
    # The app's identifier changed in 0.5.1. With a strict identifier the
    # installer leaves an earlier DriftNet.app in place and the new one never
    # lands there.
    item["BundleHasStrictIdentifier"] = False
p.write_bytes(plistlib.dumps(items))
PY
installer="out/DriftNet-$(uname -m).pkg"
# Keep the installer receipt stable across upgrades.
pkgbuild --root "$root" --identifier com.hdslave.DriftNet.package --version "$version" \
  --ownership recommended --install-location / --component-plist "$stage/bundles.plist" \
  --scripts mac/package/scripts "$stage/DriftNet-component.pkg"
# The outer package checks the Mac, asks to quit DriftNet and explains the install.
sed -e "s/@VERSION@/$version/g" -e "s/@ARCH@/$(uname -m)/g" mac/package/distribution.xml > "$stage/distribution.xml"
productbuild --distribution "$stage/distribution.xml" --resources mac/package/resources \
  --package-path "$stage" "$installer"
pkgutil --payload-files "$installer" | grep -E '/MacOS/(DriftNet|driftnet-rx)$'
mac/package/test.sh
mac/verify-package.sh "$installer"
echo "$PWD/$installer"
