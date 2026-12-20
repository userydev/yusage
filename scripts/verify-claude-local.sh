#!/bin/sh
# Run the packaged Claude paths without network access, child processes or real credentials.
set -eu
binary="${1:-.build/YUsage.app/Contents/MacOS/YUsage}"
test -x "$binary"
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
probe() {
    env -i PATH=/usr/bin:/bin HOME="$root" YUSAGE_DATA_DIR="$root" CLAUDE_CONFIG_DIR="$root" \
        /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)(deny process-fork)' "$binary" "$@"
}
printf '%s\n' '{"oauthAccount":{"accountUuid":"fixture","profileFetchedAt":1}}' > "$root/.claude.json"
printf '%s\n' '{"session_id":"private-test","cost":{"total_duration_ms":1500},"rate_limits":{"five_hour":{"used_percentage":30,"resets_at":1900000000},"seven_day":{"used_percentage":42}}}' > "$root/input"
probe --probe-claude-local | grep -q '等待本地额度快照'
probe --capture-claude-statusline < "$root/input" > "$root/output"
cmp "$root/input" "$root/output"
test "$(stat -f %Lp "$root/claude-statusline.json")" = 600
if grep -qE 'private-test|fixture' "$root/claude-statusline.json"; then exit 1; fi
probe --probe-claude-local | grep -q 'Claude Code Status Line'
printf '%s\n' '{"oauthAccount":{"accountUuid":"switched","profileFetchedAt":1}}' > "$root/.claude.json"
probe --probe-claude-local | grep -q '等待本地额度快照'
echo 'Claude local quota checks passed'
