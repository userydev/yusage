#!/bin/bash
set -euo pipefail
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
validator="$repo/.build/debug/YUsage"
if [[ ! -x "$validator" ]]; then
    echo '请先在项目根目录构建 YUsage。' >&2
    exit 1
fi
tmp=$(mktemp -d "${TMPDIR:-/tmp}/yusage-feed.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$repo"
anonymous_email() {
    [[ "$1" =~ ^[^@[:space:]]+@users\.noreply\.github\.com$ ]]
}
check_identity() {
    local key ident pattern='^[^<>]*<([^<>]+)> [0-9]+ [+-][0-9]{4}$'
    for key in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
        ident=$(git var "$key")
        if ! [[ "$ident" =~ $pattern ]] || ! anonymous_email "${BASH_REMATCH[1]}"; then
            echo "拒绝发布：$key 未使用 GitHub 匿名邮箱" >&2
            return 1
        fi
    done
}
check_identity
email=$(git config user.email || true)
name=$(git config user.name || true)
git clone --quiet --no-checkout -- "$(git remote get-url origin)" "$tmp/feed"
cd "$tmp/feed"
if [[ -n "$email" ]]; then git config user.email "$email"; fi
if [[ -n "$name" ]]; then git config user.name "$name"; fi
check_identity
new_feed=0
if git show-ref --verify --quiet refs/remotes/origin/feed; then
    git switch --quiet -C feed origin/feed
else
    git switch --quiet --orphan feed
    new_feed=1
fi
NEW_FEED="$new_feed" python3 - "$@" <<'PY'
import argparse
import datetime as dt
import hashlib
import json
import os
import stat
import tempfile
from pathlib import Path
import re

p = argparse.ArgumentParser()
p.add_argument("url")
p.add_argument("--agent", required=True)
p.add_argument("--category", required=True, choices=["quotaReset", "cardAnnouncement"])
p.add_argument("--stage", required=True, choices=["announced", "rollout"])
for name in ["published", "effective", "tz", "quote", "id"]:
    p.add_argument("--" + name)
for field in ["scope", "note", "retract"]:
    for lang in ["zh", "en"]:
        p.add_argument(f"--{field}-{lang}")
p.add_argument("--alias", action="append")
p.add_argument("--approximate", action="store_true")
p.add_argument("--dry-run", action="store_true")
a = p.parse_args()
def iso(t):
    return t.isoformat(timespec="milliseconds").replace("+00:00", "Z")

published = a.published
if published is None:
    match = re.fullmatch(r"https://(?:x|twitter)\.com/\w+/status/(\d{18,20})", a.url)
    if not match:
        p.error("此链接需要 --published")
    millis = (int(match[1]) >> 22) + 1288834974657
    published = iso(dt.datetime.fromtimestamp(millis // 1000, dt.timezone.utc)
                    + dt.timedelta(milliseconds=millis % 1000))
key = a.id or (a.agent + "-" + hashlib.sha256(a.url.encode()).hexdigest()[:24])
item = dict(id=key, agent=a.agent, category=a.category, stage=a.stage, publishedAt=published, sourceURL=a.url)
for field, value in [("effectiveAt", a.effective), ("timeZone", a.tz), ("quote", a.quote),
                     ("aliases", a.alias), ("approximate", True if a.approximate else None)]:
    if value is not None:
        item[field] = value
for arg, field in [("scope", "scope"), ("note", "note"), ("retract", "retracted")]:
    values = {lang: getattr(a, arg + "_" + suffix) for lang, suffix in [("zh-Hans", "zh"), ("en", "en")]}
    values = {k: v for k, v in values.items() if v is not None}
    if values:
        item[field] = values
path = Path("resets.json")
root = Path.cwd().resolve()
readme = Path("README.md")
new_feed = os.environ["NEW_FEED"] == "1"
def verify(path):
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError:
        if new_feed or path == readme:
            return
        p.error(f"{path} 必须是克隆内的普通文件")
    if not stat.S_ISREG(mode) or path.resolve().parent != root:
        p.error(f"{path} 必须是克隆内的普通文件")

def replace(path, contents):
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=root, delete=False) as out:
        out.write(contents)
    os.replace(out.name, path)

for target in (path, readme):
    verify(target)
if new_feed:
    replace(readme, "# YUsage 精选重置消息\n")
    feed = {"schemaVersion": 1, "items": []}
else:
    feed = json.loads(path.read_text(encoding="utf-8"))
feed["items"] = [old for old in feed["items"] if not isinstance(old, dict) or old.get("id") != key] + [item]
feed["updatedAt"] = iso(dt.datetime.now(dt.timezone.utc))
replace(path, json.dumps(feed, indent=2, ensure_ascii=False) + "\n")
Path("../item-id").write_text(key)
if a.dry_run:
    Path("../dry-run").touch()
    print(path.read_text(), end="")
PY
"$validator" --validate-feed resets.json
if [[ ! -e ../dry-run ]]; then
    git add -- resets.json
    if [[ -f README.md ]]; then git add -- README.md; fi
    check_identity
    git commit -m "Feed: $(cat ../item-id)"
    identities=$(git log -1 --format='%ae %ce')
    read -r author committer extra <<< "$identities"
    if [[ -n "$extra" ]] || ! anonymous_email "$author" || ! anonymous_email "$committer"; then
        echo '拒绝推送：提交中的作者或提交者未使用 GitHub 匿名邮箱' >&2
        exit 1
    fi
    git push origin HEAD:refs/heads/feed
fi
