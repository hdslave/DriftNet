#!/bin/bash
# Remove DriftNet's CoreAudio drivers and reload the audio system.
#
#   remove-driver.sh --all [ROOT]   every DriftNet driver (used by the app)
#   remove-driver.sh --old [ROOT]   remove older and duplicate installations
#                                  while keeping the newly installed bundles
#
# A bundle is removed only if it identifies itself as DriftNet's own device.
# Other vendors' drivers are never touched. With a ROOT other than / the
# script works on that folder and leaves the running audio system alone.
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin

mode=${1:-}
root=${2:-/}
root=${root%/}
[[ $mode == --all || $mode == --old ]] || { echo "usage: remove-driver.sh --all|--old [ROOT]" >&2; exit 2; }
if [[ -z $root && $(id -u) -ne 0 ]]; then
    echo "Run this as an administrator: sudo $0 $mode" >&2
    exit 1
fi

hal="$root/Library/Audio/Plug-Ins/HAL"
driver="$hal/DriftNet.driver"
app="$root/Applications/DriftNet.app"

# The lower-case bundle identifier, or nothing if the bundle has none.
# Some macOS versions print plutil's errors as normal output, so go by its status.
identifier() {
    local id
    id=$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null) || return 0
    tr '[:upper:]' '[:lower:]' <<< "$id"
}

# One copy that cannot be removed must not keep the others, or stop the reload.
failed=0
remove() {
    chflags -R nouchg "$1" 2>/dev/null || true # locked in Finder
    if rm -rf "$1"; then
        echo "Removed $1"
    else
        echo "Could not remove $1" >&2
        failed=1
    fi
}

shopt -s nullglob nocaseglob
for bundle in "$hal"/*.driver; do
    [[ -d $bundle && ! -L $bundle ]] || continue
    id=$(identifier "$bundle")
    name=$(basename "$bundle" | tr '[:upper:]' '[:lower:]')
    # The current identifier, or the one releases before 0.5.1 used. A
    # damaged copy can lose its Info.plist: then go by those file names,
    # with Finder's copies ("DriftNet 2.driver"), and nothing longer.
    if [[ -n $id ]]; then
        [[ $id == com.hdslave.driftnet.driver || $id == com.hdslave.spante16 ]] || continue
    else
        [[ $name == driftnet.driver || $name == "driftnet "*.driver || $name == spante16*.driver ]] || continue
    fi
    # -ef also matches the same folder under another spelling.
    [[ $mode == --old && $bundle -ef $driver ]] && continue
    remove "$bundle"
done

# The package replaces the canonical app. Remove other installed copies by
# their bundle ID, so both old names and Finder-renamed copies are covered.
if [[ $mode == --old ]]; then
    for bundle in "$root/Applications"/*.app; do
        [[ -d $bundle && ! -L $bundle && ! $bundle -ef $app ]] || continue
        case $(identifier "$bundle") in
            com.hdslave.driftnet|com.hdslave.spante) remove "$bundle" ;;
        esac
    done
fi

# Releases before 0.5.1 recorded the install under an older package ID.
if [[ $mode == --old && -z $root && $(id -u) -eq 0 ]]; then
    pkgutil --forget com.hdslave.Spante.package >/dev/null 2>&1 || true
fi

# coreaudiod keeps a driver loaded until it restarts. launchd starts it again
# at once. If this fails, restarting the Mac has the same effect.
if [[ -z $root ]]; then
    killall coreaudiod 2>/dev/null || echo "Restart the Mac to finish."
fi
exit "$failed"
