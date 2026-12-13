#!/bin/bash
# Inspect the finished installer without installing it or loading a system plug-in.
set -euo pipefail
cd "$(dirname "$0")/.."
pkg=${1:-out/DriftNet-$(uname -m).pkg}
stage=$(mktemp -d "$PWD/out/verify.XXXXXX")
trap 'rm -rf "$stage"' EXIT
pkgutil --expand-full "$pkg" "$stage/extracted"
base="$stage/extracted/Payload"
app="$base/Applications/DriftNet.app"
driver="$base/Library/Audio/Plug-Ins/HAL/Spante16.driver"
python3 - "$stage/extracted" <<'PY'
import plistlib,sys,xml.etree.ElementTree as ET
from pathlib import Path
unpacked=Path(sys.argv[1])
root=unpacked/'Payload'
info=ET.parse(unpacked/'PackageInfo').getroot()
expected=plistlib.loads(Path("mac/Info.plist").read_bytes())
assert info.get('version')==expected['CFBundleShortVersionString']
assert info.get('install-location')=='/' and info.get('identifier')=='com.hdslave.Spante.package'
assert info.find('scripts') is None and not (unpacked/'Scripts').exists()
app='Applications/DriftNet.app/Contents/'
driver='Library/Audio/Plug-Ins/HAL/Spante16.driver/Contents/'
# Preserve the defaults domain and driver identity while checking the new display names.
allowed={app+'MacOS/spante-rx'}
for prefix, name, executable, identifier in (
    (app, 'DriftNet', 'DriftNet', 'com.hdslave.Spante'),
    (driver, 'DriftNet SP-16', 'Spante16', 'com.hdslave.Spante16'),
):
    allowed.add(prefix+'MacOS/'+executable)
    allowed.update({prefix+'Info.plist',prefix+'_CodeSignature/CodeResources'})
    meta=plistlib.loads((root/prefix/'Info.plist').read_bytes())
    assert meta['CFBundleShortVersionString']==info.get('version')
    assert meta['CFBundleVersion']==expected['CFBundleVersion']
    assert meta['CFBundleIdentifier']==identifier
    assert meta['CFBundleExecutable']==executable and meta['CFBundleName']==name
    if prefix==app:
        assert meta['CFBundleDisplayName']==name and meta['CFBundleIconFile']=='DriftNet.icns'
for name in 'Credits.rtf', 'ThirdPartyNotices.txt', 'DriftNet.icns', 'LICENSE-APACHE', 'LICENSE-MIT':
    allowed.add(app+'Resources/'+name)
actual=set()
for item in root.rglob('*'):
    assert not item.is_symlink()
    if not item.is_dir():
        assert item.is_file()
        actual.add(str(item.relative_to(root)))
        assert str(Path.home()).encode() not in item.read_bytes(), item.name
assert actual==allowed, actual ^ allowed
print('PASS  installer',info.get('version'),len(actual),'files, two bundles, no install scripts')
PY
codesign --verify --deep --strict "$app"
codesign --verify --strict "$driver"
cmp mac/Credits.rtf "$app/Contents/Resources/Credits.rtf"
for name in DriftNet spante-rx; do
    cmp "out/DriftNet.app/Contents/MacOS/$name" "$app/Contents/MacOS/$name"
done
cmp out/Spante16.driver/Contents/MacOS/Spante16 "$driver/Contents/MacOS/Spante16"
for binary in "$app"/Contents/MacOS/* "$driver"/Contents/MacOS/*; do
    lipo "$binary" -verify_arch "$(uname -m)"
    otool -L "$binary" | awk 'NR>1 && $1 !~ /^(@rpath\/libswift|\/System\/Library\/|\/usr\/lib\/)/ {print "Unexpected dependency", $1; exit 1}'
done
out/driver-probe "$driver"
"$app/Contents/MacOS/spante-rx" --version
shasum -a 256 "$pkg"
