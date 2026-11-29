#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
staging="$(mktemp -d "$project_dir/.build/package.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT INT TERM
bundle="$staging/YUsage.app"
iconset="$staging/YUsage.iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$iconset"
install -m 755 "$binary_dir/YUsage" "$bundle/Contents/MacOS/YUsage"
install -m 644 "$project_dir/scripts/Info.plist" "$bundle/Contents/Info.plist"
cp -R "$binary_dir/YUsage_YUsage.bundle" "$bundle/Contents/Resources/"
install -m 644 "$project_dir/scripts/licenses/zstd.txt" "$bundle/Contents/Resources/LICENSE-zstd.txt"
for size in 16 32 128 256 512; do
    retina=$((size * 2))
    /usr/bin/sips -s format png -z "$size" "$size" Artwork/YUsage.svg --out "$iconset/icon_${size}x${size}.png" >/dev/null
    /usr/bin/sips -s format png -z "$retina" "$retina" Artwork/YUsage.svg --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil --convert icns --output "$bundle/Contents/Resources/YUsage.icns" "$iconset"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
result="$project_dir/.build/YUsage.app"
if [ -e "$result" ]; then mv -- "$result" "$staging/previous.app"; fi
if ! mv -- "$bundle" "$result"; then
    if [ -e "$staging/previous.app" ]; then mv -- "$staging/previous.app" "$result"; fi
    exit 1
fi
printf '%s\n' "$result"
