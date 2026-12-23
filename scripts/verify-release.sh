#!/bin/sh
# Verify the packaged app and extension from a tagged checkout without using account data.
set -eu
release="$(cd "${1:?Pass the release directory containing the DMG, ZIP and checksums}" && pwd)"
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
ext_version="$(plutil -extract version raw ChromeExtension/manifest.json)"
image="YUsage-v$version-macOS.dmg"
zip="YUsage-Chrome-v$ext_version.zip"
checksums="YUsage-v$version-SHA256SUMS.txt"
(
    cd "$release"
    shasum -a 256 "$image" "$zip" | cmp - "$checksums"
    hdiutil verify -quiet "$image"
)
temp="$(mktemp -d)"
mounted=0
cleanup() {
    if [ "$mounted" -eq 1 ]; then hdiutil detach -quiet "$temp/volume" || return 1; fi
    rm -rf -- "$temp"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
mkdir "$temp/volume"
hdiutil attach -readonly -quiet -nobrowse -noautoopen -mountpoint "$temp/volume" "$release/$image"
mounted=1
test "$(readlink "$temp/volume/Applications")" = /Applications
app="$temp/volume/YUsage.app"
bin="$app/Contents/MacOS/YUsage"
cmp "$app/Contents/Info.plist" scripts/Info.plist
codesign --verify --deep --strict "$app"
case "$(lipo -archs "$bin")" in
    'arm64 x86_64'|'x86_64 arm64') ;;
    *) echo "Missing universal binary" >&2; exit 1 ;;
esac
for arch in arm64 x86_64; do
    test "$(otool -arch "$arch" -l "$bin" | awk '/minos /{print $2}')" = "14.0"
done
if [ -n "${YUSAGE_NOTARY_PROFILE:-}" ]; then
    xcrun stapler validate "$release/$image"
fi
sh scripts/verify-claude-local.sh "$bin"
YUSAGE_TEST_BINARY="$bin" python3 Tests/Chrome/native.py
unzip -q "$release/$zip" -d "$temp/zip"
diff -r -x .DS_Store ChromeExtension "$temp/zip/ChromeExtension"
for file in docs/chrome.md docs/chrome.en.md docs/screenshots/chrome-*.png scripts/install-chrome.sh; do
    cmp "$file" "$temp/zip/$file"
done
if [ -x /Applications/YUsage.app/Contents/MacOS/YUsage ]; then
    folder="$(HOME="$temp/home" sh "$temp/zip/scripts/install-chrome.sh")"
    diff -r -x .DS_Store ChromeExtension "$folder"
else
    echo "Skipped installer smoke test. Install YUsage in /Applications to enable it." >&2
fi
printf 'Verified YUsage %s and Chrome extension %s\n' "$version" "$ext_version"
