#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
sh "$project_dir/scripts/build-app.sh" --arch arm64 --arch x86_64

bundle="$project_dir/.build/YUsage.app"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$bundle/Contents/Info.plist")"
architectures="$(/usr/bin/lipo -archs "$bundle/Contents/MacOS/YUsage")"
case "$architectures" in
    'arm64 x86_64'|'x86_64 arm64') ;;
    *) printf 'Expected arm64 and x86_64 in YUsage, got %s\n' "$architectures" >&2; exit 1 ;;
esac
/usr/bin/codesign --verify --strict "$bundle"

mkdir -p -- "$project_dir/dist"
release="$(mktemp -d "$project_dir/dist/v$version.XXXXXX")"
volume="$release/.volume"
image="YUsage-v$version-macOS.dmg"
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
/usr/bin/hdiutil verify -quiet "$release/$image"
(
    cd "$release"
    /usr/bin/shasum -a 256 "$image" > "YUsage-v$version-SHA256SUMS.txt"
)
ready=1
printf '%s\n' "$release/$image"
