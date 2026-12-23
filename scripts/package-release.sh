#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"
identity="${YUSAGE_DEVELOPER_ID:-}"
profile="${YUSAGE_NOTARY_PROFILE:-}"
if [ -n "$identity$profile" ]; then
    case "$identity" in
        "Developer ID Application: "*) ;;
        *) echo "Set YUSAGE_DEVELOPER_ID to the full Developer ID Application identity." >&2; exit 1 ;;
    esac
    if [ -z "$profile" ]; then echo "Set YUSAGE_NOTARY_PROFILE to a notarytool Keychain profile." >&2; exit 1; fi
else
    echo "Ad-hoc build. No Developer ID signing or notarization." >&2
fi
sh "$project_dir/scripts/build-app.sh" --arch arm64 --arch x86_64

bundle="$project_dir/.build/YUsage.app"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$bundle/Contents/Info.plist")"
architectures="$(/usr/bin/lipo -archs "$bundle/Contents/MacOS/YUsage")"
case "$architectures" in
    'arm64 x86_64'|'x86_64 arm64') ;;
    *) printf 'Expected arm64 and x86_64 in YUsage, got %s\n' "$architectures" >&2; exit 1 ;;
esac
if [ -n "$identity" ]; then
    /usr/bin/codesign --force --timestamp --options runtime --sign "$identity" "$bundle"
fi
/usr/bin/codesign --verify --deep --strict "$bundle"

mkdir -p -- "$project_dir/dist"
release="$(mktemp -d "$project_dir/dist/v$version.XXXXXX")"
volume="$release/.volume"
image="YUsage-v$version-macOS.dmg"
extension="YUsage-Chrome-v$(/usr/bin/plutil -extract version raw ChromeExtension/manifest.json).zip"
ready=0

cleanup() {
    if [ "$ready" -eq 1 ]; then
        rm -rf -- "$volume"
    else
        rm -rf -- "$release"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

mkdir -- "$volume"
/usr/bin/ditto "$bundle" "$volume/YUsage.app"
ln -s /Applications "$volume/Applications"
/usr/bin/hdiutil create -quiet -fs HFS+ -format UDZO \
    -srcfolder "$volume" -volname "YUsage $version" "$release/$image"
if [ -n "$identity" ]; then
    /usr/bin/codesign --timestamp --sign "$identity" "$release/$image"
    /usr/bin/xcrun notarytool submit "$release/$image" --keychain-profile "$profile" --wait
    /usr/bin/xcrun stapler staple "$release/$image"
    /usr/bin/xcrun stapler validate "$release/$image"
fi
/usr/bin/hdiutil verify -quiet "$release/$image"
/usr/bin/zip -q -X "$release/$extension" ChromeExtension/*.js ChromeExtension/*.html ChromeExtension/*.png \
    ChromeExtension/manifest.json ChromeExtension/_locales/*/messages.json \
    scripts/install-chrome.sh docs/chrome.md docs/chrome.en.md docs/screenshots/chrome-*.png
(
    cd "$release"
    /usr/bin/shasum -a 256 "$image" "$extension" > "YUsage-v$version-SHA256SUMS.txt"
)
ready=1
printf '%s\n' "$release/$image"
