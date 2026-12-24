#!/bin/bash
# Exercise the publisher in disposable local repositories. All push attempts are intercepted.
set -euo pipefail
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/yusage-feed-test.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=Fixture GIT_COMMITTER_NAME=Fixture
export GIT_AUTHOR_EMAIL=fixture@users.noreply.github.com
export GIT_COMMITTER_EMAIL=fixture@users.noreply.github.com
git init -q -b main "$tmp/remote"
git init -q "$tmp/local"
git -C "$tmp/local" remote add origin "file://$tmp/remote"
mkdir -p "$tmp/local/scripts" "$tmp/local/.build/debug" "$tmp/bin"
cp "$root/scripts/push-reset.sh" "$tmp/local/scripts/"
ln -s "$root/.build/debug/YUsage" "$tmp/local/.build/debug/YUsage"
export FIXTURE_GIT=$(command -v git) FIXTURE_PUSH="$tmp/attempted-push"
cat > "$tmp/bin/git" <<'GIT'
#!/bin/bash
if [[ $1 == push ]]; then
    if [[ -n ${CAPTURE_FEED_TREE:-} ]]; then
        [[ "$*" == "push origin HEAD:refs/heads/main" ]] || exit 2
        "$FIXTURE_GIT" diff --name-only HEAD^ HEAD > "$CAPTURE_FEED_TREE"
        "$FIXTURE_GIT" show HEAD:resets.json | grep -Fq '"id": "fixture"' || exit 2
        exit 0
    fi
    touch "$FIXTURE_PUSH"
    exit 1
fi
if [[ $1 == commit && -n ${CHANGE_COMMITTER:-} ]]; then export GIT_COMMITTER_EMAIL=fixture@example.invalid; fi
exec "$FIXTURE_GIT" "$@"
GIT
chmod +x "$tmp/bin/git"
export PATH="$tmp/bin:$PATH"
run() {
    "$tmp/local/scripts/push-reset.sh" https://openai.com/news/test --id fixture --agent codex \
        --category quotaReset --stage rollout --published 2026-12-01T00:00:00Z "$@"
}
reject() {
    local expected=$1
    shift
    if run "$@" > "$tmp/output" 2>&1; then echo "Expected rejection: $expected" >&2; exit 1; fi
    grep -Fq "$expected" "$tmp/output"
    [[ ! -e "$FIXTURE_PUSH" ]]
}
cd "$tmp/remote"
echo '# Fixture' > README.md
git add -- README.md
git commit -qm 'Main without snapshot'
reject 'resets.json 必须是克隆内的普通文件' --dry-run
echo '{"schemaVersion":1,"items":[]}' > resets.json
git add -- resets.json
git commit -qm fixture
git branch another
git switch --quiet another
git rm -q resets.json
git commit -qm 'Make another branch the default'
run --dry-run >/dev/null
[[ ! -e "$FIXTURE_PUSH" ]]
CAPTURE_FEED_TREE="$tmp/feed-tree" run >/dev/null
[[ "$(cat "$tmp/feed-tree")" == resets.json ]]
git switch --quiet main
rm resets.json
ln -s README.md resets.json
git add -- resets.json
git commit -qm 'Link fixture'
reject 'resets.json 必须是克隆内的普通文件' --dry-run
git restore --source HEAD^ --staged --worktree resets.json
git commit -qm 'Restore fixture'
GIT_AUTHOR_EMAIL=fixture@example.invalid reject 'GIT_AUTHOR_IDENT' --dry-run
GIT_COMMITTER_EMAIL=fixture@example.invalid reject 'GIT_COMMITTER_IDENT' --dry-run
CHANGE_COMMITTER=1 reject '拒绝推送'
echo 'PASS: only main/resets.json, dry runs, missing file and symlink, both effective identities and pre-push commit verification'
