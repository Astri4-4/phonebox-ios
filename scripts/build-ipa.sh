#!/usr/bin/env bash
# Builds PhoneBox for iOS devices without signing and packages dist/PhoneBox-unsigned.ipa.
# Needs macOS with Xcode 27 (iOS 27 SDK) and XcodeGen. CI runs exactly this; it works the same on a Mac:
#
#   scripts/build-ipa.sh [marketing-version] [build-number]
set -euo pipefail

cd "$(dirname "$0")/.."
version="${1:-$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)}"
build="${2:-1}"
app=build/device/Build/Products/Release-iphoneos/PhoneBox.app
mkdir -p build dist

# Quiet xcodebuild: the whole log on failure, its warnings otherwise.
xcb() {
  if ! xcodebuild "$@" > build/xcodebuild.log 2>&1; then
    grep -E 'error:' build/xcodebuild.log | sort -u || true
    tail -n 60 build/xcodebuild.log
    exit 1
  fi
  grep -E 'warning:' build/xcodebuild.log | sort -u | head -n 100 || true
}

xcodegen generate --quiet
xcb -project PhoneBox.xcodeproj -scheme PhoneBox -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/device \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  build

# The bundle must carry the panel, the shim and the icon, target iOS 27 and register the pairing scheme.
for f in Info.plist PanelShim.js PanelIOS.css Assets.car www/index.html www/main.js www/style.css www/widgets/basic.js www/widgets/dictate.js; do
  test -f "$app/$f" || { echo "error: $f is missing from the app bundle" >&2; exit 1; }
done
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
test "$(plist MinimumOSVersion)" = "27.0" || { echo "error: MinimumOSVersion is not 27.0" >&2; exit 1; }
test "$(plist CFBundleURLTypes:0:CFBundleURLSchemes:0)" = "phonebox" || { echo "error: phonebox:// is not registered" >&2; exit 1; }
test "$(plist CFBundleShortVersionString)" = "$version" || { echo "error: version is not $version" >&2; exit 1; }
lipo -archs "$app/PhoneBox" | grep -q arm64

rm -rf build/ipa dist/PhoneBox-unsigned.ipa
mkdir -p build/ipa/Payload
cp -R "$app" build/ipa/Payload/
(cd build/ipa && zip -qry ../../dist/PhoneBox-unsigned.ipa Payload)
echo "dist/PhoneBox-unsigned.ipa ($version build $build)"
