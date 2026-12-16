#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$PWD/out/target"
if [[ ! -f SPante/rx/Cargo.toml ]]; then
    echo "Missing SPante receiver. Run git submodule update --init --recursive from the DriftNet checkout." >&2
    exit 1
fi
version=$(plutil -extract CFBundleShortVersionString raw -o - mac/Info.plist)
test "$version" = "$(plutil -extract CFBundleShortVersionString raw -o - mac/driver/Info.plist)"
test "$(plutil -extract CFBundleVersion raw -o - mac/Info.plist)" = "$(plutil -extract CFBundleVersion raw -o - mac/driver/Info.plist)"
# Keep build-machine paths out of the release binaries, including Rust panics.
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/build"
cargo build --manifest-path SPante/rx/Cargo.toml --locked --release --features live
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
cp "$CARGO_TARGET_DIR/release/spante-rx" "$bin/spante-rx"
test "$("$bin/spante-rx" --version)" = "spante-rx $receiver_version"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -parse-as-library -O -whole-module-optimization \
    mac/Discovery.swift mac/Bridge.swift mac/WebDisplay.swift mac/Driver.swift mac/DriftNet.swift -o "$bin/DriftNet"
codesign --force --sign - "$bin/spante-rx"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
mac/driver/build.sh
SPANTE_DRIVER_OUT="$PWD/out" cargo test --manifest-path SPante/rx/Cargo.toml --locked --release --features live \
  paired_network_to_driver -- --ignored --nocapture
# An isolated staging root keeps logs, tests and other artifacts out of the package.
stage=$(mktemp -d "$PWD/out/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
root="$stage/root"
mkdir -p "$root/Applications" "$root/Library/Audio/Plug-Ins/HAL"
ditto "$app" "$root/Applications/DriftNet.app"
ditto out/Spante16.driver "$root/Library/Audio/Plug-Ins/HAL/Spante16.driver"
pkgbuild --analyze --root "$root" "$stage/bundles.plist"
python3 - "$stage/bundles.plist" <<'PY'
import plistlib,sys
from pathlib import Path
p = Path(sys.argv[1])
items = plistlib.loads(p.read_bytes())
assert {b["RootRelativeBundlePath"] for b in items} == {"Applications/DriftNet.app", "Library/Audio/Plug-Ins/HAL/Spante16.driver"}
for item in items:
    item["BundleIsRelocatable"] = False
    item["BundleOverwriteAction"] = "upgrade"
    # Installing an older DriftNet must replace a newer one, not skip it.
    item["BundleIsVersionChecked"] = False
p.write_bytes(plistlib.dumps(items))
PY
installer="out/DriftNet-$(uname -m).pkg"
# Keep the installer receipt stable across upgrades.
pkgbuild --root "$root" --identifier com.hdslave.Spante.package --version "$version" \
  --ownership recommended --install-location / --component-plist "$stage/bundles.plist" \
  --scripts mac/package/scripts "$stage/DriftNet-component.pkg"
# The outer package checks the Mac, asks to quit DriftNet and explains the install.
sed -e "s/@VERSION@/$version/g" -e "s/@ARCH@/$(uname -m)/g" mac/package/distribution.xml > "$stage/distribution.xml"
productbuild --distribution "$stage/distribution.xml" --resources mac/package/resources \
  --package-path "$stage" "$installer"
pkgutil --payload-files "$installer" | grep -E '/MacOS/(DriftNet|Spante16|spante-rx)$'
mac/package/test.sh
mac/verify-package.sh "$installer"
echo "$PWD/$installer"
