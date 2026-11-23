#!/bin/sh
set -eu

location_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
vpn_root=$(CDPATH= cd -- "${AURORA_VPN_SOURCE:-"$location_root/../Aurora-VPN"}" && pwd)
output=${1:?Usage: sh scripts/build-integrated-release.sh /absolute/output/directory}
case "$output" in /*) ;; *) printf '%s\n' "Use an absolute output directory." >&2; exit 2 ;; esac
test ! -e "$output" || { printf '%s\n' "Output directory already exists." >&2; exit 2; }
test "$(git -C "$vpn_root" rev-parse --short=7 HEAD)" = 59ab33c
test -f "$vpn_root/Hako.xcframework/Info.plist"
test -f "$vpn_root/apple/HakoClient/HakoClient.xcodeproj/project.pbxproj"
test -z "$(git -C "$vpn_root" status --porcelain --untracked-files=no)"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

mkdir -p "$output"
mkdir -p "$output/source"
rsync -a --exclude=xcuserdata "$vpn_root/apple" "$vpn_root/Vendor" "$output/source/"
ln -s "$vpn_root/Hako.xcframework" "$output/source/Hako.xcframework"

# Build the same provider as the standalone VPN, with a separate runtime/configuration directory.
python3 - "$output/source" "$location_root" "$output" <<'PY'
import plistlib
from pathlib import Path
import re
import sys

source, location, output = map(Path, sys.argv[1:])
app = source / "apple" / "HakoClient"
container = app / "Shared" / "HakoAppGroupContainer.swift"
text = container.read_text()
old = "        return root?\n#endif"
if old not in text:
    old = "        return root\n#endif"
assert text.count(old) == 1
container.write_text(text.replace(old, '        return root?.appendingPathComponent("AuroraLocationProxy", isDirectory: true)\n#endif'))
info = app / "Extension" / "Info.plist"
metadata = plistlib.loads(info.read_bytes())
metadata.update(CFBundleDisplayName="Aurora Location Proxy")
info.write_bytes(plistlib.dumps(metadata))
entitlement = plistlib.loads((location / "AuroraLocation/Resources/AuroraLocation.entitlements").read_bytes())
entitlement["com.apple.security.application-groups"] = ["group.com.auroraleelabs.AuroraVPN"]
(output / "Integrated.entitlements").write_bytes(plistlib.dumps(entitlement))
project = app / "HakoClient.xcodeproj" / "project.pbxproj"
text = project.read_text()
original = 'PRODUCT_BUNDLE_IDENTIFIER = "$(HAKO_BUNDLE_BASE).extension";'
assert text.count(original) == 2
text = text.replace(original, 'PRODUCT_BUNDLE_IDENTIFIER = com.auroraleelabs.AuroraLocation.IKEv2Lab.AuroraProxy;')
# Xcode 27.2 rejects file references repeated by XcodeGen in virtual groups.
# Build-file references remain unchanged.
start = text.index("/* Begin PBXGroup section */")
end = text.index("/* End PBXGroup section */", start)
seen = set()
duplicates = set()
group_lines = []
for line in text[start:end].splitlines(keepends=True):
    item = re.fullmatch(r"\t{4}([A-F0-9]{24}) /\* .+ \*/,\n", line)
    if item:
        if item[1] in seen:
            duplicates.add(item[1])
            continue
        seen.add(item[1])
    group_lines.append(line)
text = text[:start] + "".join(group_lines) + text[end:]
for identifier in duplicates:
    pattern = rf"^\t\t{identifier} /\* (\S+\.swift) \*/ = .*? path = (\S+); sourceTree = \"<group>\"; \}};$"
    reference = re.search(pattern, text, re.MULTILINE)
    assert reference is not None
    shared_path = app / "Shared" / reference[1]
    path = f"Shared/{reference[1]}" if shared_path.is_file() else reference[2]
    replacement = reference[0].replace(f"path = {reference[2]};", f"path = {path};")
    text = text.replace(reference[0], replacement.replace('sourceTree = "<group>";', 'sourceTree = SOURCE_ROOT;'))
project.write_text(text)
PY

set -- -configuration Release -sdk iphoneos -allowProvisioningUpdates
xcodebuild -project "$output/source/apple/HakoClient/HakoClient.xcodeproj" -target HakoClientExtension "$@" \
    SYMROOT="$output/proxy-products" OBJROOT="$output/proxy-objects" \
    MARKETING_VERSION=0.1.0 CURRENT_PROJECT_VERSION=6 build

extension="$output/proxy-products/Release-iphoneos/HakoClientExtension.appex"
framework="$output/proxy-products/Release-iphoneos/Hako.framework"
test -d "$extension"
test -x "$framework/Hako"
codesign --verify --strict "$extension"
xcodebuild -project "$location_root/AuroraLocation.xcodeproj" -scheme AuroraLocation "$@" \
    -destination 'generic/platform=iOS' -derivedDataPath "$output/location" \
    AURORA_PROXY_EXTENSION="$extension" AURORA_PROXY_FRAMEWORK="$framework" \
    AURORA_APP_ENTITLEMENTS="$output/Integrated.entitlements" build

app="$output/location/Build/Products/Release-iphoneos/AuroraLocation.app"
test -d "$app/PlugIns/HakoClientExtension.appex"
test -x "$app/Frameworks/Hako.framework/Hako"
codesign --verify --deep --strict "$app"
printf '\nIntegrated app: %s\n' "$app"
