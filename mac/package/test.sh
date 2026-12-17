#!/bin/bash
# Exercise the cleanup script on a throwaway folder. Nothing outside it is
# touched and the running audio system is left alone.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $(id -u) -ne 0 ]] || { echo "Run this test as an ordinary user." >&2; exit 1; }
root=$(mktemp -d "$PWD/out/cleanup.XXXXXX")
trap 'chflags -R nouchg "$root"; chmod -R u+w "$root"; rm -rf "$root"' EXIT
hal="$root/Library/Audio/Plug-Ins/HAL"

bundle() { # path, identifier (empty: no Info.plist)
    mkdir -p "$1/Contents/MacOS"
    touch "$1/Contents/MacOS/binary"
    [[ -z $2 ]] || plutil -create xml1 "$1/Contents/Info.plist"
    [[ -z $2 ]] || plutil -insert CFBundleIdentifier -string "$2" "$1/Contents/Info.plist"
}
populate() {
    rm -rf "${root:?}"/*
    bundle "$hal/DriftNet.driver" com.hdslave.DriftNet.driver
    bundle "$hal/DriftNet 2.driver" com.hdslave.DriftNet.driver   # Finder copy
    bundle "$hal/Spante16.driver" com.hdslave.Spante16            # a release before 0.5.1
    bundle "$hal/Old DriftNet.driver" com.hdslave.SPANTE16        # renamed, other spelling
    bundle "$hal/spante16-damaged.driver" ""                      # lost its Info.plist
    bundle "$hal/DriftNet copy.driver" ""                         # a damaged Finder copy
    bundle "$hal/DriftNetPro.driver" ""                           # someone else's, damaged
    bundle "$hal/OtherVendor.driver" com.example.Audio
    bundle "$hal/Unknown.driver" ""
    bundle "$hal/DriftNetTools.driver" com.example.DriftNetTools
    bundle "$root/elsewhere.driver" com.hdslave.DriftNet.driver
    ln -s "$root/elsewhere.driver" "$hal/Link.driver"
    bundle "$root/Applications/DriftNet.app" com.hdslave.DriftNet
    bundle "$root/Applications/Spante.app" com.hdslave.Spante     # the app up to 0.3.3
    bundle "$root/Applications/Other.app" com.example.Other
}
names() { (cd "$root" && ls "$hal" Applications) | sort | tr '\n' '|'; }
others='Link.driver|OtherVendor.driver|DriftNetPro.driver|DriftNetTools.driver|Unknown.driver'
expect() {
    local want got
    want=$(tr '|' '\n' <<< "$1" | sort | tr '\n' '|')
    got=$(names | tr '|' '\n' | /usr/bin/grep -v -e '^$' -e ':$' | sort | tr '\n' '|')
    [[ $got == "$want" ]] || { echo "FAIL  $2"; echo "expected $want"; echo "found    $got"; exit 1; }
    [[ -d $root/elsewhere.driver ]]
}

script=mac/package/scripts/remove-driver.sh
populate
chflags -R uchg "$hal/DriftNet 2.driver" # locked in Finder
"$script" --old "$root" > /dev/null
expect "DriftNet.driver|DriftNet.app|Other.app|$others" "installer cleanup"
"$script" --old "$root" | /usr/bin/grep . && { echo "FAIL  second cleanup changed something"; exit 1; }
populate
"$script" --all "$root" > /dev/null
expect "DriftNet.app|Spante.app|Other.app|$others" "driver removal"

populate
mac/package/scripts/postinstall DriftNet.pkg / "$root" / > /dev/null
expect "DriftNet.driver|DriftNet.app|Other.app|$others" "postinstall"
# A copy that cannot be removed is reported and does not keep the others.
populate
chmod u-w "$hal/Old DriftNet.driver"
if "$script" --old "$root" > /dev/null 2>&1; then echo "FAIL  hid a failed removal"; exit 1; fi
expect "DriftNet.driver|Old DriftNet.driver|DriftNet.app|Other.app|$others" "cleanup past a failure"
chmod u+w "$hal/Old DriftNet.driver"
# A folder without drivers, and an app of the old name from another developer.
rm -rf "${root:?}"/*
mac/package/scripts/remove-driver.sh --all "$root"
bundle "$root/Applications/Spante.app" com.example.Spante
mac/package/scripts/remove-driver.sh --old "$root"
[[ -d $root/Applications/Spante.app ]]
if mac/package/scripts/remove-driver.sh --none "$root" 2> /dev/null; then echo "FAIL  unknown mode accepted"; exit 1; fi
if mac/package/scripts/remove-driver.sh --all 2> /dev/null; then echo "FAIL  ran without an administrator"; exit 1; fi
echo "PASS  cleanup removes old DriftNet drivers and app, keeps every other driver"
