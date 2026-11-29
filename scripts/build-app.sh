#!/bin/sh
set -eu

project_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$project_dir"
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
staging="$(mktemp -d "$project_dir/.build/package.XXXXXX")"
backup_dir=""
backup=""

cleanup() {
    trap - EXIT INT TERM
    rm -rf -- "$staging"
    if [ -n "$backup_dir" ] && [ -d "$backup_dir" ]; then
        if [ -n "$backup" ] && { [ -e "$backup" ] || [ -L "$backup" ]; }; then
            printf 'Preserved previous app bundle at: %s\n' "$backup" >&2
        else
            rmdir -- "$backup_dir" 2>/dev/null || true
        fi
    fi
}

trap 'cleanup' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

bundle="$staging/YUsage.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/YUsage" "$bundle/Contents/MacOS/YUsage"
install -m 644 "$project_dir/scripts/Info.plist" "$bundle/Contents/Info.plist"
cp -R "$binary_dir/YUsage_YUsage.bundle" "$bundle/Contents/Resources/"
install -m 644 "$project_dir/LICENSE" "$bundle/Contents/Resources/LICENSE.txt"
install -m 644 "$project_dir/scripts/licenses/zstd.txt" "$bundle/Contents/Resources/LICENSE-zstd.txt"
install -m 644 "$project_dir/scripts/licenses/xxhash.txt" "$bundle/Contents/Resources/LICENSE-xxhash.txt"
# The iconset PNGs are rendered by Artwork/make-icon.cjs (Chrome handles the SVG filters that sips cannot).
/usr/bin/iconutil --convert icns --output "$bundle/Contents/Resources/YUsage.icns" "$project_dir/Artwork/YUsage.iconset"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
result="$project_dir/.build/YUsage.app"
if [ -e "$result" ] || [ -L "$result" ]; then
    backup_dir="$(mktemp -d "$project_dir/.build/YUsage.backup.XXXXXX")"
    backup="$backup_dir/YUsage.app"
    mv -- "$result" "$backup"
fi
if ! mv -- "$bundle" "$result"; then
    if [ -n "$backup" ] && { [ -e "$backup" ] || [ -L "$backup" ]; }; then
        if mv -- "$backup" "$result"; then
            rmdir -- "$backup_dir" 2>/dev/null || true
            backup=""
            backup_dir=""
        else
            printf 'Rollback failed; previous app bundle kept at: %s\n' "$backup" >&2
            backup=""
            backup_dir=""
        fi
    fi
    exit 1
fi
if [ -n "$backup_dir" ]; then
    rm -rf -- "$backup_dir"
    backup=""
    backup_dir=""
fi
printf '%s\n' "$result"
