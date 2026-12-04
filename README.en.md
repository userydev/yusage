# YUsage

[简体中文](README.md) · English

<img src="Artwork/YUsage.iconset/icon_128x128.png" width="72" height="72" alt="YUsage app icon">

**See how much quota your coding agents have left and when it resets, right in the Mac menu bar.** YUsage uses your existing client sign-ins to track Codex, Claude Code, and other agents, summarize token usage, and follow public reset and card announcements.

[Download for macOS](https://github.com/userydev/yusage/releases/latest) · [Supported clients](#supported-clients) · [Reset data sources](#reset-data-sources)

![YUsage Quota Overview showing remaining quota, reset times, consumption heatmaps, and reset messages by agent](docs/screenshots/quotas-en.png)

*The screenshots use sample quota, usage, and message data.*

## Install and connect

1. Download the DMG from [GitHub Releases](https://github.com/userydev/yusage/releases/latest), open it, and drag YUsage into Applications. The universal build supports **macOS 14.0 or later** on Apple silicon and Intel Macs.
2. Sign in to the agents you want to monitor, then open YUsage. Click its menu bar item to see your remaining quota. The window button at the bottom opens the main window.
3. Open **Agents & Sign-in** to see connection status. Choose **Check Again** to refresh the reading. For Claude Code, **Sign in to Claude Code…** starts the terminal sign-in flow. [Claude Code authentication](https://code.claude.com/docs/en/authentication)

The release includes a SHA-256 checksum for the ad-hoc signed DMG. If macOS asks you to verify the app on first launch, check the checksum first. [Apple’s guide to opening the app](https://support.apple.com/en-us/102445)

## Features

### Menu bar and Quota Overview

The heavy outline shows remaining quota. The markers inside show time until reset. Click the menu bar item for percentages and recent messages. **Quota Overview** compares 5-hour, weekly, and monthly windows, with reset times and consumption heatmaps. It also shows Codex credits and available reset cards when the account reports them. Choose a quota group where the provider exposes multiple groups.

Use the gear to change colors, square or round frames, markers, and language. Pin up to two agents, rotate through them, prioritize events, or choose **Follow Apps**. Follow Apps gives every running, monitored desktop agent its own quota item. Show available windows together or rotate through them every five seconds.

<img src="docs/screenshots/menu-en.png" width="382" alt="Menu bar popover showing new messages and remaining quota for five agents">

### Usage Calendar and analytics

- **Usage Calendar** displays 12 months of daily token usage. Select a date to inspect totals by agent, quota resets, and reset card expirations.
- **Usage Analytics** lets you filter by agent, model, project, and time range, then drill down from trends to individual sessions. Available log fields determine whether YUsage can identify long context, cache rebuilds, or subagent usage.
- **Equivalent API cost** applies published API rates to priced models so you can compare usage across sessions and models. Switch to the token view for raw counts. Your provider supplies the actual bill.

![Usage Calendar and analytics summary showing the daily heatmap, selected date, estimated API cost, and context metrics](docs/screenshots/calendar-en.png)

### Messages and alerts

Open **Messages** to see previews, global resets, card releases, and personal arrivals. Filter by agent or unread status. When a rollout time can be parsed, YUsage shows it in the system time zone and adds Pacific Time where applicable. A notification opens the original post when available. A personal arrival opens that agent’s messages.

Public feed reading is on by default. To get notifications, choose **Messages → Enable notifications**. Under **Quota Overview → agent row → …**, set **Periodic reset alerts** and **Public reset notifications** for that agent.

![Messages showing a Codex reset preview, an Antigravity global reset, a sample personal card arrival, and a Codex card announcement](docs/screenshots/messages-en.png)

## Supported clients

| Agent | Quota and sign-in | Local token records |
| --- | --- | --- |
| Codex | Signed-in Codex App Server for quota windows and account data. | Session and archive `rollout-*.jsonl` / `.jsonl.zst` logs. |
| Claude Code | Tries the signed-in usage endpoint first, then CLI `/usage`, status line `rate_limits`, or a Claude Desktop snapshot as available. | Claude Code project session `.jsonl` logs. |
| Antigravity | Antigravity CLI `agy` **1.1.11 or later**, using `/quota` for model quota. | Desktop and CLI session `transcript.jsonl` logs. |
| Cursor | Reads subscription usage via the desktop login. YUsage points to Grok Build quota when it verifies the same migrated account. | Cursor’s local `state.vscdb`. |
| Grok Build | `grok usage --json` on the unified CLI, or a subscription query via `grok agent stdio` on the older CLI. | Per-turn counts in session `usage.json`. |
| OpenCode | Detects local authentication configuration. | Token counts attached to messages in `opencode.db`. |
| Kimi Code | Detects local authentication configuration. | Session `wire.jsonl` logs. |
| GitHub Copilot | Detects the desktop app. | Token counts written to the local `session-store.db`. |
| DeepSeek TUI | Detects local authentication configuration and provides a setup command. | — |

[Quota providers](Sources/YUsageCore/LocalProviders.swift) · [Token record readers](Sources/YUsageCore/DailyTokenSources.swift)

## Reset data sources

### Public announcements

The public feeds cover **previews, global resets, and card releases**. The table lists the endpoints the app polls and their usual intervals. Open the source control in Messages for current status. **Read public reset messages** in the gear menu controls polling.

| Agent | Source | Endpoint and method | Interval |
| --- | --- | --- | --- |
| Codex | [Tibo on X · @thsottiaux](https://x.com/thsottiaux) | Third-party [FxTwitter timeline](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) for original X posts. | 10 minutes |
| Codex | [Tibo’s Bluesky mirror bot](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky public author feed](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) for mirrored posts. | 15 minutes |
| Claude Code | [ClaudeDevs on X · @ClaudeDevs](https://x.com/ClaudeDevs) | [FxTwitter timeline](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) for public card announcements. | 10 minutes |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | Third-party [RSS](https://geminireset.com/feed.xml) covering one-off resets from `@_mohansolo`, `@_anshulr`, and `@antigravity`. | 10 minutes |
| All agents | YUsage Curated | The maintainers use GitHub [`feed/resets.json`](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json) to publish, correct, or withdraw entries. | 15 minutes |

YUsage merges original posts, mirrors, and curated entries when it can match them, and backs off after errors or rate limits. It fetches the public feeds anonymously and reuses existing sign-ins for account readings. [Feed configuration](Sources/YUsageCore/PublicResetPost.swift) · [Curated feed format](docs/feed.md)

### Personal quota and cards

| Data | Account source | What YUsage detects |
| --- | --- | --- |
| Codex reset cards | `rateLimitResetCredits` from the local Codex App Server’s `account/rateLimits/read`. | Available cards and reported expirations. A new available grant or a rise in inventory for the same account can trigger an arrival. Codex credits come from the same response’s `credits` field and have their own balance. [Codex reset guide](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code reset cards | `cedar_ember.grants` from `api.anthropic.com/api/oauth/usage?cedar_ember=1` using the local Claude Code sign-in. | Available counts, scheduled grants, and expirations. YUsage compares readings for the same account to detect arrivals. [Claude reset guide](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) |
| Antigravity account usage | `/quota` and `/credits` from the signed-in `agy` CLI. | `/quota` supplies personal model quota. Google AI credits have their own balance. |
| Routine quota resets | Window and usage readings from each monitored account. | A passed deadline shows **Reset pending confirmation**. YUsage alerts after a fresh reading confirms a new window and restored quota. |

The first inventory reading establishes a baseline. Calendar expiration markers use the dates reported by your account. [Response parsers](Sources/YUsageCore/ProviderDecoders.swift) · [Arrival detection](Sources/YUsageCore/CreditMonitoring.swift)

## Local data and development

YUsage reads and incrementally indexes client logs on your Mac. Quota snapshots, settings, messages, and indexes live in `~/Library/Application Support/YUsage/`. Set `YUSAGE_DATA_DIR` to use a separate data directory.

<details>
<summary>Build from source and troubleshoot</summary>

You need Swift 6 and macOS developer tools, including `iconutil` and `codesign`. Building with Xcode 16 requires macOS 14.5 or later. On macOS 14.0–14.4, use a standalone Swift 6 toolchain with the local SDK. [Install Swift](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

- `swift run YUsage --probe` checks account quota sources, timestamps, and available cards.
- `swift run YUsage --probe-public-feeds` checks the status of all five public feeds.
- To reuse a Claude Code status line, add `YUsage --capture-claude-statusline` with its absolute path at the front of the pipeline. The rest of the pipeline still receives the original input.
- Add a verified official offer to `credit-announcements.json` in the data directory. The file is an array of objects with `id`, `agent`, `title`, `sourceURL`, `opensAt`, and `eligibility`. Use a supported official HTTPS URL and a future ISO 8601 time.
- Run `swift test` for the test suite. Packaging uses the repository’s existing app icons. [Release procedure](docs/releasing.md) · [Icon generator](Artwork/make-icon.cjs)

</details>

## License

YUsage is MIT licensed. `libzstd` and its bundled xxHash code use BSD terms. Agent marks come from Lobe Icons. RunCat365 and Lucide artwork in the earlier prototypes retain their respective licenses. [MIT](LICENSE) · [Agent marks](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) · [zstd](scripts/licenses/zstd.txt) · [xxHash](scripts/licenses/xxhash.txt) · [RunCat365](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) · [Lucide](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
