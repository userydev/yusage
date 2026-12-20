#!/bin/sh
# Register the per-user native messaging host and stage a stable unpacked extension directory.
set -eu
umask 077
root="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
app="/Applications/YUsage.app/Contents/MacOS/YUsage"
test -x "$app"
chrome="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
target="$HOME/Library/Application Support/YUsage/ChromeExtension"
manifest="$chrome/work.ydev.yusage.json"
mkdir -p "$chrome" "$target"
if [ -e "$manifest" ] && ! grep -q 'jfhnepkjllgdljgmbbbgfahnjgdjamlk' "$manifest"; then
    echo "Existing host registration belongs to another extension." >&2
    exit 1
fi
for file in gemini.js balances.js worker.js popup.js popup.html icon16.png icon32.png icon128.png manifest.json; do
    install -m 600 "$root/ChromeExtension/$file" "$target/$file"
done
temp="$(mktemp "$chrome/.yusage.XXXXXX")"
cat > "$temp" <<'JSON'
{
  "name": "work.ydev.yusage",
  "description": "YUsage Google usage snapshots",
  "path": "/Applications/YUsage.app/Contents/MacOS/YUsage",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://jfhnepkjllgdljgmbbbgfahnjgdjamlk/"]
}
JSON
mv "$temp" "$manifest"
printf '%s\n' "$target"
