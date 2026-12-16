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
    bundle "$hal/Spante16.driver" com.hdslave.Spante16
    bundle "$hal/Spante16 2.driver" com.hdslave.Spante16        # Finder copy
    bundle "$hal/Old DriftNet.driver" com.hdslave.SPANTE16      # renamed, other spelling
    bundle "$hal/spante16-damaged.driver" ""                    # lost its Info.plist
    bundle "$hal/OtherVendor.driver" com.example.Audio
    bundle "$hal/Unknown.driver" ""
    bundle "$hal/Spante16Tools.driver" com.example.Spante16Tools
    bundle "$root/elsewhere.driver" com.hdslave.Spante16
    ln -s "$root/elsewhere.driver" "$hal/Link.driver"
    bundle "$root/Applications/DriftNet.app" com.hdslave.Spante
    bundle "$root/Applications/Spante.app" com.hdslave.Spante
    bundle "$root/Applications/Other.app" com.example.Other
}
names() { (cd "$root" && ls "$hal" Applications) | sort | tr '\n' '|'; }
others='Link.driver|OtherVendor.driver|Spante16Tools.driver|Unknown.driver'
expect() {
    local want got
    want=$(tr '|' '\n' <<< "$1" | sort | tr '\n' '|')
    got=$(names | tr '|' '\n' | /usr/bin/grep -v -e '^$' -e ':$' | sort | tr '\n' '|')
    [[ $got == "$want" ]] || { echo "FAIL  $2"; echo "expected $want"; echo "found    $got"; exit 1; }
    [[ -d $root/elsewhere.driver ]]
}

script=mac/package/scripts/remove-driver.sh
populate
chflags -R uchg "$hal/Spante16 2.driver" # locked in Finder
"$script" --old "$root" > /dev/null
expect "Spante16.driver|DriftNet.app|Other.app|$others" "installer cleanup"
"$script" --old "$root" | /usr/bin/grep . && { echo "FAIL  second cleanup changed something"; exit 1; }
populate
"$script" --all "$root" > /dev/null
expect "DriftNet.app|Spante.app|Other.app|$others" "driver removal"

populate
mac/package/scripts/postinstall DriftNet.pkg / "$root" / > /dev/null
expect "Spante16.driver|DriftNet.app|Other.app|$others" "postinstall"
# A copy that cannot be removed is reported and does not keep the others.
populate
chmod u-w "$hal/Old DriftNet.driver"
if "$script" --old "$root" > /dev/null 2>&1; then echo "FAIL  hid a failed removal"; exit 1; fi
expect "Spante16.driver|Old DriftNet.driver|DriftNet.app|Other.app|$others" "cleanup past a failure"
chmod u+w "$hal/Old DriftNet.driver"
# A folder without drivers, and a Spante.app from another developer.
rm -rf "${root:?}"/*
mac/package/scripts/remove-driver.sh --all "$root"
bundle "$root/Applications/Spante.app" com.example.Spante
mac/package/scripts/remove-driver.sh --old "$root"
[[ -d $root/Applications/Spante.app ]]
if mac/package/scripts/remove-driver.sh --none "$root" 2> /dev/null; then echo "FAIL  unknown mode accepted"; exit 1; fi
if mac/package/scripts/remove-driver.sh --all 2> /dev/null; then echo "FAIL  ran without an administrator"; exit 1; fi
echo "PASS  cleanup removes old DriftNet drivers and app, keeps every other driver"
