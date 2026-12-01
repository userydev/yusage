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
email=$(git config user.email || true)
name=$(git config user.name || true)
if [[ "$email" != *@users.noreply.github.com ]]; then
    echo '请先在仓库里设置 GitHub 匿名邮箱：git config user.email <id>+<user>@users.noreply.github.com' >&2
    exit 1
fi
git clone --quiet --no-checkout -- "$(git remote get-url origin)" "$tmp/feed"
cd "$tmp/feed"
git config user.email "$email"
git config user.name "${name:-ydev}"
if git show-ref --verify --quiet refs/remotes/origin/feed; then
    git switch --quiet -C feed origin/feed
else
    git switch --quiet --orphan feed
    echo '# YUsage 精选重置消息' > README.md
    echo '{"schemaVersion":1,"items":[]}' > resets.json
fi
python3 - "$@" <<'PY'
import argparse
import datetime as dt
import hashlib
import json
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
feed = json.loads(path.read_text())
feed["items"] = [old for old in feed["items"] if not isinstance(old, dict) or old.get("id") != key] + [item]
feed["updatedAt"] = iso(dt.datetime.now(dt.timezone.utc))
path.write_text(json.dumps(feed, indent=2, ensure_ascii=False) + "\n")
Path("../item-id").write_text(key)
if a.dry_run:
    Path("../dry-run").touch()
    print(path.read_text(), end="")
PY
"$validator" --validate-feed resets.json
if [[ ! -e ../dry-run ]]; then
    git add -- resets.json
    if [[ -f README.md ]]; then git add -- README.md; fi
    git commit -m "Feed: $(cat ../item-id)"
    git push origin HEAD:refs/heads/feed
fi
