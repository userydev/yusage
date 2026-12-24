# Public reset feed protocol

[简体中文](feed.md) · English · [All five public sources](../README.en.md#reset-data-sources)

## Current source

**Upgrade to v0.1.8 or later** to keep receiving curated notices. Maintainers should use the latest publishing script on `main`.

YUsage reads [the curated feed on `main`](https://raw.githubusercontent.com/userydev/yusage/main/resets.json) every **60 minutes** after a successful request. The Tibo Bluesky mirror uses the same interval. The two X timelines and GeminiReset RSS use 30 minutes. Polling depends on the relevant monitoring switches and public subscription. Retries are independent. See the [source configuration](../Sources/YUsageCore/PublicResetPost.swift).

This protocol covers curated announcements. The app checks [personal card inventory and periodic resets](product.en.md) separately.

## Transport and schema

Serve a complete UTF-8 JSON snapshot directly over HTTPS, without redirects. The decoded body limit is 256 KiB. Support `ETag`, `If-None-Match` and `304`. Keep the latest valid snapshot when possible. Return `503` for an unavailable source and `429` with `Retry-After` for rate limits. An empty successful snapshot has `items: []`.

The top-level fields are integer `schemaVersion` set to 1, ISO 8601 `updatedAt` and an `items` array. Keep the timestamp stable for unchanged content.

| Field | Purpose |
| --- | --- |
| `id` | Required, unique and stable, 1–160 characters. |
| `agent` | Required provider ID. See [agent identifiers](../Sources/YUsageCore/Models.swift) and [approved source domains](../Sources/YUsageCore/CreditMonitoring.swift). |
| `category` | Required. Use `quotaReset` for resets or `cardAnnouncement` for card releases. |
| `stage` | Required. Use `announced` for a preview and `rollout` for confirmation or availability. |
| `publishedAt` | Required ISO 8601 timestamp of the original post with an explicit offset. Use UTC when possible. |
| `sourceURL` | Required HTTPS URL of the verified original. |
| `effectiveAt`, `approximate`, `timeZone` | Optional effective time, estimated-time flag and IANA zone. Put deadlines in `note`. |
| `scope`, `note`, `retracted` | Optional localized maps with `zh-Hans` or `en` entries of 1–80 characters. Supply at least one language per map. |
| `author`, `quote` | Optional display author without @ and short excerpt, limited to 40 and 200 characters respectively. |
| `aliases` | Approved mirrors of the same original, including the registered Bluesky mirror or a matching GeminiReset link. |

Accepted X authors are `@thsottiaux` for Codex, `@ClaudeDevs` for Claude, and `@_mohansolo`, `@_anshulr` or `@antigravity` for Antigravity. The difference between the X post ID timestamp and `publishedAt` must be under two seconds.

A preview and a later confirmation have separate IDs, timestamps and original URLs. Corrections retain the original identity. To withdraw a record, keep its ID, URL, published time and valid aliases, and provide a localized `retracted` reason. Omitting a record does not retract it.

## Example and validation

The confirmation and preview below refer to the same event. They remain separate messages.

~~~json
{
  "schemaVersion": 1,
  "updatedAt": "2026-12-12T04:09:55.000Z",
  "items": [
    {
      "id": "codex-tibo-mirror-3n4h24j4rym2a",
      "agent": "codex",
      "category": "quotaReset",
      "stage": "rollout",
      "publishedAt": "2026-12-12T04:09:55.000Z",
      "sourceURL": "https://x.com/thsottiaux/status/2131602423676641488",
      "quote": "Reset landed.",
      "scope": {
        "zh-Hans": "适用范围未公布",
        "en": "Eligibility not announced"
      },
      "aliases": [
        "https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/3n4h24j4rym2a"
      ]
    },
    {
      "id": "codex-reset-2026-12-11",
      "agent": "codex",
      "category": "quotaReset",
      "stage": "announced",
      "publishedAt": "2026-12-11T21:00:18Z",
      "sourceURL": "https://x.com/thsottiaux/status/2131494304573215049",
      "quote": "Reset lands by 8pm PST.",
      "note": {
        "zh-Hans": "预计太平洋时间 12 月 11 日 20:00 前重置",
        "en": "Reset expected by 8:00 PM Pacific on December 11"
      }
    }
  ]
}
~~~

Run the installed app’s validator. Expect zero skipped records. An unsupported version, invalid top-level object or oversized body rejects the snapshot. The app skips individual invalid items. The CLI returns a nonzero exit code if any item fails. [Decoder](../Sources/YUsageCore/CuratedResetFeed.swift)

~~~sh
(
  set -eu
  sample="$(mktemp)"
  trap 'rm -f "$sample"' EXIT
  curl --fail --silent --show-error https://raw.githubusercontent.com/userydev/yusage/main/resets.json -o "$sample"
  /Applications/YUsage.app/Contents/MacOS/YUsage --validate-feed "$sample"
)
~~~

## Maintaining the curated feed

Run `swift build` in a checkout, then preview an entry with the following command. X post IDs provide the publication time. For other sources specify `--published`.

~~~sh
scripts/push-reset.sh https://x.com/thsottiaux/status/2127647342405054646 \
  --id 2026-12-01-codex-global-reset --agent codex \
  --category quotaReset --stage announced \
  --effective 2026-12-02T00:00:00Z --approximate --tz America/Los_Angeles \
  --scope-zh 全部用户 --scope-en "All users" \
  --quote "Global reset tomorrow around 4pm PST. We're so back" --dry-run
~~~

Use repeated `--alias` options for mirrors and `--note-zh` or `--note-en` for notes. Reuse the ID when editing and supply all fields to keep. Use `--retract-zh` or `--retract-en` for withdrawals.

Without `--dry-run`, the script clones `origin/main` in a temporary folder and validates the complete snapshot using `.build/debug/YUsage --validate-feed resets.json`. It commits and pushes only [`resets.json`](../resets.json) at the repository root. Feed updates do not require an app release. If another commit lands first, review it and rerun the command.

## Planned integration

YNews provides a compatible `/api/v1/resets` endpoint. Validate the complete snapshot, aliases, retractions and retries before switching.
