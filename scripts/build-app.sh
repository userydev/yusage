#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
staging="$(mktemp -d "$project_dir/.build/package.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT INT TERM
bundle="$staging/YUsage.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/YUsage" "$bundle/Contents/MacOS/YUsage"
install -m 644 "$project_dir/scripts/Info.plist" "$bundle/Contents/Info.plist"
cp -R "$binary_dir/YUsage_YUsage.bundle" "$bundle/Contents/Resources/"
install -m 644 "$project_dir/scripts/licenses/zstd.txt" "$bundle/Contents/Resources/LICENSE-zstd.txt"
# The iconset PNGs are rendered by Artwork/make-icon.cjs (Chrome handles the SVG filters that sips cannot).
/usr/bin/iconutil --convert icns --output "$bundle/Contents/Resources/YUsage.icns" "$project_dir/Artwork/YUsage.iconset"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
result="$project_dir/.build/YUsage.app"
if [ -e "$result" ]; then mv -- "$result" "$staging/previous.app"; fi
if ! mv -- "$bundle" "$result"; then
    if [ -e "$staging/previous.app" ]; then mv -- "$staging/previous.app" "$result"; fi
    exit 1
fi
printf '%s\n' "$result"
