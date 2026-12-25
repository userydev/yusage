#!/bin/sh
# Run the packaged Claude paths without network access, child processes or real credentials.
set -eu
binary="${1:-.build/YUsage.app/Contents/MacOS/YUsage}"
test -x "$binary"
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
probe() {
    # Terminate on an attempted operation, even when a caller would ignore a denial.
    env -i PATH=/usr/bin:/bin HOME="$root" CFFIXED_USER_HOME="$root" YUSAGE_DATA_DIR="$root" CLAUDE_CONFIG_DIR="$root" \
        /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network* process-fork (with send-signal SIGKILL))' "$binary" "$@"
}
check() {
    probe --probe-claude-local > "$root/result"
    grep -q "$1" "$root/result"
}
account=11111111-1111-1111-1111-111111111111
org=22222222-2222-2222-2222-222222222222
printf '{"oauthAccount":{"accountUuid":"%s","organizationUuid":"%s","profileFetchedAt":1}}\n' "$account" "$org" > "$root/.claude.json"
printf '%s\n' '{"session_id":"private-test","cost":{"total_duration_ms":1500},"rate_limits":{"five_hour":{"used_percentage":30,"resets_at":1900000000},"seven_day":{"used_percentage":42}}}' > "$root/input"
check '等待本地额度快照'
probe --capture-claude-statusline < "$root/input" > "$root/output"
cmp "$root/input" "$root/output"
test "$(stat -f %Lp "$root/claude-statusline.json")" = 600
if grep -qE "private-test|$account|$org" "$root/claude-statusline.json"; then exit 1; fi
check 'Claude Code Status Line'
desktop="$root/Library/Application Support/Claude"
mkdir -p "$desktop"
printf '{"lastKnownAccountUuid":"%s","lastActiveOrgUuid":"%s"}\n' "$account" "$org" > "$desktop/config.json"
printf '{"samples":[{"org":"%s","t":%s000,"u":{"fh":12}}]}\n' "$org" "$(date +%s)" > "$desktop/plan-usage-history.json"
mv "$root/.claude.json" "$root/cli-profile"
check 'Claude Desktop 用量历史'
printf '%s\n' '{"claudeMode":"desktop"}' > "$root/settings.json"
check 'Claude Desktop 用量历史'
mv "$root/cli-profile" "$root/.claude.json"
mv "$root/claude-statusline.json" "$root/saved"
probe --capture-claude-statusline < "$root/input" > "$root/output"
cmp "$root/input" "$root/output"
test ! -e "$root/claude-statusline.json"
printf '%s\n' '{"claudeMode":"statusLine"}' > "$root/settings.json"
check '等待本地额度快照'
mv "$root/saved" "$root/claude-statusline.json"
check 'Claude Code Status Line'
printf '%s\n' '{}' > "$root/settings.json"
i=0
while [ "$i" -lt 32 ]; do
    check 'Claude Code Status Line'
    i=$((i + 1))
done
printf '%s\n' '{"oauthAccount":{"accountUuid":"switched","profileFetchedAt":1}}' > "$root/.claude.json"
check '等待本地额度快照'
echo 'Claude local quota checks passed'
