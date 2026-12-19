#!/bin/bash
# Install, upgrade, record through, remove and reinstall the real package.
# This changes the system it runs on and restarts its audio, so it only runs
# on a disposable Mac with passwordless sudo, such as a CI runner.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ ${CI:-} == true ]] || { echo "This test installs and removes system drivers. It only runs in CI." >&2; exit 1; }
pkg=${1:?new package} old=${2:?older package} old_channels=${3:-22}
version=$(plutil -extract CFBundleShortVersionString raw -o - mac/Info.plist)
installed() { plutil -extract CFBundleShortVersionString raw -o - "$1/Contents/Info.plist"; }
hal=/Library/Audio/Plug-Ins/HAL
rx=out/DriftNet.app/Contents/MacOS/driftnet-rx

devices() { "$rx" --list-devices --device-table; }
# Wait for coreaudiod to come back and offer (or drop) the device.
wait_for() { # expected "channels" or "none"
    local found=
    for _ in $(seq 60); do
        found=$(devices 2>/dev/null | awk -F'\t' '$3=="DriftNet SP-16"{print $1}' | tr '\n' ' ' | sed 's/ $//')
        [[ ${found:-none} == "$1" ]] && return 0
        sleep 0.5
    done
    echo "FAIL  expected DriftNet SP-16: $1, found: ${found:-none}"; devices; ls -la "$hal"; exit 1
}
# DriftNet's drivers, under the current file name or the one before 0.5.1.
ours() { ls "$hal" | grep -icE '^(driftnet|spante16).*[.]driver$' || true; }

make -C protocol/tx >/dev/null
clang++ -std=c++20 -Wall -Wextra -Werror -O2 mac/driver/Listen.cpp -framework CoreAudio -framework CoreFoundation -o out/driver-listen

echo "== $(basename "$old") as users have it now"
sudo installer -pkg "$old" -target /
sudo killall coreaudiod || true
wait_for "$old_channels"
# Leftovers: a Finder copy of the older release's driver, the app name used up to 0.3.3, and
# another vendor's driver that must survive.
sudo ditto /Applications/DriftNet.app /Applications/Spante.app
sudo ditto /Applications/DriftNet.app "/Applications/DriftNet previous.app"
if [[ -d "$hal/DriftNet.driver" ]]; then
    sudo ditto "$hal/DriftNet.driver" "$hal/DriftNet 2.driver"
    # The current app has the new ID. Give the fixture the legacy app's ID.
    sudo plutil -replace CFBundleIdentifier -string com.hdslave.Spante /Applications/Spante.app/Contents/Info.plist
    sudo touch "$hal/DriftNet.driver/Contents/obsolete-file"
else
    sudo ditto "$hal/Spante16.driver" "$hal/Spante16 2.driver"
fi
sudo touch /Applications/DriftNet.app/Contents/obsolete-file
sudo mkdir -p "$hal/OtherVendor.driver/Contents"
sudo plutil -create xml1 "$hal/OtherVendor.driver/Contents/Info.plist"
sudo plutil -insert CFBundleIdentifier -string com.example.audio "$hal/OtherVendor.driver/Contents/Info.plist"

echo "== upgrade, without a restart"
sudo installer -pkg "$pkg" -target /
wait_for 40
[[ $(ours) == 1 && -d "$hal/OtherVendor.driver" && ! -e /Applications/Spante.app && -d /Applications/DriftNet.app ]]
[[ ! -e "/Applications/DriftNet previous.app" ]]
[[ $(installed "$hal/DriftNet.driver") == "$version" && $(installed /Applications/DriftNet.app) == "$version" ]]
# Nothing of the older release's names is left: its helper and its install record.
[[ ! -e /Applications/DriftNet.app/Contents/MacOS/spante-rx ]]
! pkgutil --pkg-info com.hdslave.Spante.package >/dev/null 2>&1
# The installed bundle contents must exactly match this build.
diff -qr out/DriftNet.app /Applications/DriftNet.app
diff -qr out/DriftNet.driver "$hal/DriftNet.driver"
app_complete() {
    [[ -x /Applications/DriftNet.app/Contents/Resources/remove-driver.sh && -x /Applications/DriftNet.app/Contents/MacOS/driftnet-rx ]] && return
    echo "FAIL  $1: the installed app is incomplete" >&2
    ls -laR /Applications/DriftNet.app/Contents >&2 || true
    pkgutil --files com.hdslave.DriftNet.package >&2 || true
    return 1
}
echo "app $(plutil -extract CFBundleIdentifier raw -o - /Applications/DriftNet.app/Contents/Info.plist) $(installed /Applications/DriftNet.app)"
app_complete "after the upgrade"
echo "PASS  upgrade loaded the 40-channel driver, removed old copies and kept other drivers"

echo "== record through the installed driver"
# A long reserve rides out the stalls of a shared virtual machine.
"$rx" --split --live --multichannel --buses --stereo --device-exact --device "DriftNet SP-16" \
    --group 127.0.0.1 --latency-ms 100 --seconds 20 2> out/lifecycle-rx.log &
receiver=$!
sleep 2
protocol/tx/driftnet-tx -R -g 127.0.0.1 -p 5004 -s -B -N -d 18 2> out/lifecycle-tx.log &
sender=$!
sleep 5
out/driver-listen 5 || { cat out/lifecycle-rx.log out/lifecycle-tx.log; exit 1; }
wait "$sender" || true
wait "$receiver" || true
tail -4 out/lifecycle-rx.log | cut -c1-220

app_complete "after recording"
echo "== remove"
sudo /Applications/DriftNet.app/Contents/Resources/remove-driver.sh --all
wait_for none
[[ $(ours) == 0 && -d "$hal/OtherVendor.driver" && -d /Applications/DriftNet.app ]]
echo "PASS  removal unloaded the driver and kept other drivers"

echo "== install again"
sudo installer -pkg "$pkg" -target /
wait_for 40
[[ $(ours) == 1 ]]
codesign --verify --deep --strict /Applications/DriftNet.app
echo "PASS  reinstall restored the driver"
