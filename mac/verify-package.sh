#!/bin/bash
# Inspect the finished installer without installing it or loading a system plug-in.
set -euo pipefail
cd "$(dirname "$0")/.."
pkg=${1:-out/DriftNet-$(uname -m).pkg}
stage=$(mktemp -d "$PWD/out/verify.XXXXXX")
trap 'rm -rf "$stage"' EXIT
pkgutil --expand-full "$pkg" "$stage/extracted"
component="$stage/extracted/DriftNet-component.pkg"
base="$component/Payload"
app="$base/Applications/DriftNet.app"
driver="$base/Library/Audio/Plug-Ins/HAL/Spante16.driver"
python3 - "$stage/extracted" "$(uname -m)" <<'PY'
import plistlib,sys,xml.etree.ElementTree as ET
from pathlib import Path
product=Path(sys.argv[1])
unpacked=product/'DriftNet-component.pkg'
root=unpacked/'Payload'
info=ET.parse(unpacked/'PackageInfo').getroot()
expected=plistlib.loads(Path("mac/Info.plist").read_bytes())
assert info.get('version')==expected['CFBundleShortVersionString']
assert info.get('install-location')=='/' and info.get('identifier')=='com.hdslave.Spante.package'
# The installer runs one script, which clears old drivers and loads the new one.
scripts=unpacked/'Scripts'
assert {f.name for f in scripts.iterdir()}=={'postinstall','remove-driver.sh'}
for script in scripts.iterdir():
    assert script.read_bytes()==(Path('mac/package/scripts')/script.name).read_bytes()
    assert script.stat().st_mode & 0o111
assert [e.tag for e in info.find('scripts')]==['postinstall']
gui=ET.parse(product/'Distribution').getroot()
options=gui.find('options').attrib
assert options['hostArchitectures']==sys.argv[2] and options['rootVolumeOnly']=='true'
assert gui.find('volume-check/allowed-os-versions/os-version').get('min')==expected['LSMinimumSystemVersion']
assert [a.get('id') for a in gui.iter('app')]==[expected['CFBundleIdentifier']]
for page in 'welcome','conclusion':
    assert (product/'Resources'/gui.find(page).get('file')).read_bytes()==(Path('mac/package/resources')/(page+'.html')).read_bytes()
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
for name in 'Credits.rtf', 'ThirdPartyNotices.txt', 'DriftNet.icns', 'LICENSE-APACHE', 'LICENSE-MIT', 'remove-driver.sh':
    allowed.add(app+'Resources/'+name)
actual=set()
for item in root.rglob('*'):
    assert not item.is_symlink()
    if not item.is_dir():
        assert item.is_file()
        actual.add(str(item.relative_to(root)))
        assert str(Path.home()).encode() not in item.read_bytes(), item.name
assert actual==allowed, actual ^ allowed
print('PASS  installer',info.get('version'),len(actual),'files, two bundles, one cleanup script')
PY
codesign --verify --deep --strict "$app"
codesign --verify --strict "$driver"
cmp mac/Credits.rtf "$app/Contents/Resources/Credits.rtf"
cmp mac/package/scripts/remove-driver.sh "$app/Contents/Resources/remove-driver.sh"
test -x "$app/Contents/Resources/remove-driver.sh"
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
