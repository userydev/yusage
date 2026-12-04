# YUsage

[简体中文](README.md) · English

<img src="Artwork/YUsage.iconset/icon_128x128.png" width="88" height="88" alt="YUsage app icon">

**YUsage is a native macOS menu bar app for tracking AI agents’ remaining quota, reset countdowns, and card releases.** It uses your existing client sign-ins, shows daily token usage on a 12-month calendar, and delivers the quota and reset-card alerts you enable through macOS.

[Get started](#get-started) · [Features](#features) · [Supported clients](#supported-clients) · [Reset card monitoring](#reset-card-monitoring)

![YUsage Usage Calendar. The agent list sits beside a 12-month heatmap and daily details for token usage, quota resets, and card expirations.](docs/screenshots/calendar-en.png)

*Usage Calendar. The screenshots show the development build with sample quota, usage, and personal arrivals. Reset Card History also shows an archived public announcement.*

## Get started

YUsage runs on **macOS 14.0 or later**. Download the universal DMG from [GitHub Releases](https://github.com/userydev/yusage/releases/latest), open it, and drag YUsage to Applications. The disk image contains an ad hoc–signed app. If macOS prompts on first launch, check the release checksum and follow [Apple’s app-opening instructions](https://support.apple.com/en-us/102445).

Building from source requires **Swift 6** and the macOS developer tools, including `iconutil` and `codesign`. A build machine using Xcode 16 needs macOS 14.5 or later. On macOS 14.0–14.4, use a standalone Swift 6 toolchain with the local SDK. [Install Swift on macOS](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

1. Sign in to the agent clients you want to monitor, then launch YUsage.
2. Click the menu bar icon to see remaining quota. Use the window button in the popover or right-click the menu bar icon to open the main window.
3. Check the connection under **Agents & Sign-in** and recheck it if needed. For Claude Code, **Sign in to Claude Code…** starts the official terminal sign-in. [Claude Code authentication](https://code.claude.com/docs/en/authentication)
4. In **Quota Overview**, open the agent’s **…** menu to turn on the alerts you want, then allow macOS notifications. You can send a test notification from the gear menu at the top of the page.

## Features

### Menu bar

- **Read quota and time at a glance.** The heavy outline shows how much quota remains, and the markers inside show how long until reset. Click the item for the exact percent remaining in each window.
- **Choose what appears.** Pin up to two agents, rotate through one agent at a time every 12 seconds, or prioritize agents with events. A monitored agent’s desktop app takes priority while it’s in the foreground.
- **Follow Apps.** Each running, monitored desktop agent gets a separate item up to two quota cells wide. Unread news appears as a dot in the upper-right corner. Hold ⌘ and drag the item next to its app’s menu bar icon. Hover to see which agent the item tracks. [Apple’s menu bar guide](https://support.apple.com/guide/mac-help/mchlp1446/mac)
- **Choose which quotas appear.** Across all menu bar modes, show both the five-hour and weekly quotas, or alternate between them every five seconds.
- **Customize appearance and language.** Use the gear in the menu bar popover or the main window’s Usage Calendar. Click an icon preview to choose a layout, quota display, color, frame, or marker shape. The marker shape also applies to both heatmaps and the sidebar status indicators. Choose English, Simplified Chinese, or your system language for the interface and future notifications.

<img src="docs/screenshots/menu-en.png" width="352" alt="Color menu bar glyphs with an unread red ticket and the remaining-quota popover for five agents">

*Menu bar indicators and popover.*

### Usage Calendar

- The main window opens to **12 months** in a single heatmap, with nine previous months, the current month, and two upcoming months. Each column is a week, each cell a day, and darker cells indicate more recorded tokens. Click **Today** to return to the current day.
- Select a date for per-agent token totals, quota windows resetting that day, and card expiration times and quantities. **Colored outlines** mark quota resets and **tickets** mark card expirations. On narrow windows, the details move below the chart.
- The first scan runs in the background and later scans update the local index incrementally. Totals use your local time zone and include cached tokens when sources count them. English uses K, M, and B, and Chinese uses 万 and 亿. Hover for the full count. The calendar lists detected clients with no counts for the selected date under **No data**.

### Quota Overview and sign-in

- **Quota Overview** compares remaining quota, percent used, and reset times across 5-hour, weekly, and monthly windows. Select a model group where supported. The development build also displays the credit balance when Codex returns one.
- The **Usage** heatmaps accumulate observed changes to quota. Cells represent five minutes, three hours, or twelve hours for the 5-hour, weekly, and monthly windows respectively. A faint outline marks an unobserved interval. Hover for the time and consumption in percentage points.
- Under **Agents & Sign-in**, see which desktop apps and CLIs are installed and whether YUsage can read their data. Open the client, copy a sign-in command, recheck the connection, or pause quota monitoring and associated alerts for an agent.

![YUsage Quota Overview showing remaining quota, reset countdowns, and consumption heatmaps for five agents.](docs/screenshots/quotas-en.png)

## Supported clients

| Agent | Quota and sign-in | Token source for the calendar |
| --- | --- | --- |
| Codex | The signed-in Codex App Server’s `account/rateLimits/read` returns quota windows and usage. YUsage can find the CLI on its own or inside a supported app bundle. | Local session and archive logs, including `rollout-*.jsonl` and `.jsonl.zst`. |
| Claude Code | YUsage tries signed-in subscription usage first, then the CLI’s `/usage`, an integrated status line’s `rate_limits`, and Claude Desktop’s local snapshot. | Claude Code project session `.jsonl` logs. |
| Antigravity | Signed-in Antigravity CLI `agy` (**1.1.11** or later). `/quota` returns model quota and `/credits` returns Google AI credits. | Local `transcript.jsonl` files from Antigravity Desktop and CLI sessions. |
| Cursor | YUsage reads `GetCurrentPeriodUsage` using the Cursor desktop session. When a migrated Cursor account matches a verified Grok Build account, Grok Build provides its quota. [Grok Build migration](https://docs.grok.com/build/whats-new) | Usage records in Cursor’s local `state.vscdb`. |
| Grok Build | The unified CLI uses `grok whoami` to verify sign-in and `grok usage --json` to read plan usage. Older CLIs use `_x.ai/billing` over `grok agent stdio`. [Grok Build documentation](https://docs.grok.com/build/whats-new) | Local session `usage.json` files. |
| OpenCode | Detects local authentication configuration and provides a sign-in command. | Token counts attached to messages in the local `opencode.db`. |
| Kimi Code | Detects local authentication configuration and provides a sign-in command. | Local session `wire.jsonl` logs. |
| GitHub Copilot | Detects the desktop app. Check sign-in from the client. [GitHub Copilot desktop app](https://github.com/github/app) | Counts written by the client to its local `session-store.db`. |
| DeepSeek TUI | Detects local authentication configuration and provides a configuration command. | — |

[Quota provider implementation](Sources/YUsageCore/LocalProviders.swift) · [Token log and database readers](Sources/YUsageCore/DailyTokenSources.swift)

## Reset card monitoring

A reset card can restore the quota it covers. The provider specifies which limit it applies to and when it expires. YUsage tracks three kinds of events.

- **Global resets, previews, and card announcements** come from public feeds and describe rollout timing or eligibility.
- **Scheduled cards and personal arrivals** come from the signed-in account’s card data. Use an available card from the provider’s usage page.
- **Quota window resets** are confirmed from account readings. Once the reset time passes, it stays pending until YUsage observes a new window and reset usage.

YUsage reads reset news by default. Open **Messages** below **Quota Overview** to see upcoming resets, filter by agent or unread status, and check source health. A recent unread global reset replaces the visible agent’s icon with a red megaphone. Card news uses a red ticket. A red dot at the far right signals news for another agent. Reduce Motion keeps the marks steady.

In **Quota Overview → agent row → …**, set **Periodic reset alerts** and **Public reset notifications** separately. Enable notifications in **Messages**. Selecting a notification opens the original post and marks it as read. An account event without a link opens that agent’s messages.

![Codex Reset Card History showing two available cards, the earliest expiration, a past announcement from Tibo via FxTwitter, and a sample personal arrival.](docs/screenshots/cards-en.png)

### Personal account readings

| Agent | Account data YUsage reads | What the account can confirm |
| --- | --- | --- |
| Codex | `rateLimitResetCredits` from the local Codex App Server’s `account/rateLimits/read`. The development build reads the separate credit balance from `rateLimitsByLimitId["codex"].credits` or `rateLimits.credits`. | Available card count, details, and expiration times when the response includes them. YUsage detects arrivals from a new grant or an increase in inventory for the same account. [OpenAI’s guide to Codex resets](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code | `cedar_ember.grants` from `api.anthropic.com/api/oauth/usage?cedar_ember=1` using the local Claude Code sign-in. On HTTP 400 or 403, YUsage retries the usage endpoint without the query parameter. | Available count, scheduled batches, and expiration times when the account exposes this data. An increase in available cards for the same account indicates an arrival. CLI `/usage`, the status line, and Desktop snapshots supply quota data. [Claude’s limit reset guide](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) |
| Antigravity | `/quota` and `/credits` from the signed-in Antigravity CLI. | `/quota` gives account quota and `/credits` gives the Google AI credit balance. The public feeds below cover one-off quota resets. |

YUsage refreshes actively monitored quota and card inventory about every three minutes. It reads the Antigravity credit balance about every 15 minutes. The first inventory reading establishes a baseline, and calendar expiration markers use the dates returned by the account. Open Messages for publication times and source links. [Account response parsers](Sources/YUsageCore/ProviderDecoders.swift) · [Arrival and expiration logic](Sources/YUsageCore/CreditMonitoring.swift) · [Refresh logic](Sources/YUsage/AppStore.swift)

### Four public sources and YUsage Curated

| Agent | Original account or tracker | Feed YUsage reads | Source type | Typical interval |
| --- | --- | --- | --- | --- |
| Codex | [Tibo on X · @thsottiaux](https://x.com/thsottiaux) | [FxTwitter timeline](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) | Original account via a third-party relay | 10 minutes |
| Codex | [Tibo’s Bluesky mirror bot](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky public author feed](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) | Automated mirror | 15 minutes |
| Claude Code | [ClaudeDevs on X · @ClaudeDevs](https://x.com/ClaudeDevs) | [FxTwitter timeline](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) | Original account via a third-party relay | 10 minutes |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | [GeminiReset RSS](https://geminireset.com/feed.xml) | Third-party tracker, filtered to confirmed or promised resets that cite an original post | 10 minutes |
| All agents | [YUsage Curated](https://github.com/userydev/yusage/tree/feed) | [resets.json](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json) | Maintainer announcements, corrections and withdrawals | 15 minutes |

- YUsage requests the latest 20 posts including replies from FxTwitter and the latest 50 entries from Bluesky. GeminiReset’s RSS adds Antigravity posts from `@_mohansolo`, `@_anshulr`, or `@antigravity`. Public polling runs without agent account credentials. YUsage merges duplicate announcements and links to the original post when it can verify it. [Public feed configuration](Sources/YUsageCore/PublicResetPost.swift) · [Feed parsers](Sources/YUsageCore/PublicCreditFeed.swift)
- YUsage checks for feeds due for a refresh about every five minutes. The table lists the usual minimum interval for each feed. Rate limits or upstream outages delay retries. [Polling and retries](Sources/YUsageCore/PublicResetPolling.swift)
- Reading public feeds contacts FxTwitter, Bluesky, GeminiReset, and GitHub without sending account information. Turn off **Read public reset messages** in the gear menu to stop these requests. Pausing an agent also pauses its sources and curated entries. [Curated feed format and address](docs/feed.md)

<details>
<summary>Add a release preview from a verified official announcement</summary>

Put `credit-announcements.json` in `~/Library/Application Support/YUsage/`. Use ISO 8601 timestamps, a supported official HTTPS source, and an agent ID such as `codex`, `claude`, or `antigravity`. Future entries appear in Messages under the relevant agent. This example shows the file format.

```json
[
  {
    "id": "example-offer-id",
    "agent": "codex",
    "title": "Example release",
    "sourceURL": "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex",
    "opensAt": "2030-01-01T18:00:00Z",
    "eligibility": "Use the eligibility criteria stated in the original announcement"
  }
]
```

</details>

## Local data and troubleshooting

Quota snapshots, card history, alert settings, and the calendar index live in `~/Library/Application Support/YUsage/` by default. YUsage reads and aggregates token records locally. Account quota queries use the provider’s service or its signed-in CLI. Set `YUSAGE_DATA_DIR` to use a separate YUsage data directory.

- **Check the personal quota source.** Run `.build/YUsage.app/Contents/MacOS/YUsage --probe` to see data sources, reading times, quota windows, and available card counts on your Mac.
- **Check public feeds.** Run `swift run YUsage --probe-public-feeds` to see the result for each of the five feeds and its latest recognized post.
- **Integrate with a Claude Code status line.** Add `.build/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline` (using the absolute path) at the front of your existing status line pipeline. It saves the quota reading and passes the original stdin to the next command.
- **Test and package.** `swift test` covers provider parsing, quota resets, and alert rules. The build script packages an ad-hoc signed app and uses the icon PNGs in the repository. Regenerating the PNGs requires Node.js and Playwright with Chromium. Use `node Artwork/make-icon.cjs --svg` to generate only the SVGs. [Icon generator](Artwork/make-icon.cjs)

[Product scope in Chinese](docs/product.md) · [Quota tool comparison in Chinese](docs/research/2026-11-28-macos-quota-tools.md) · [Earlier interaction prototype](docs/research/menu-prototypes/)

## License

- YUsage is MIT licensed and ships with its license in the app bundle. [MIT](LICENSE)
- `libzstd` 1.6.0 and its bundled xxHash code are distributed under BSD terms. [zstd license](scripts/licenses/zstd.txt) · [xxHash license](scripts/licenses/xxhash.txt)
- Agent artwork comes from Lobe Icons (MIT). Names and trademarks belong to their respective owners. [Lobe Icons](https://github.com/lobehub/lobe-icons) · [Bundled license](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt)
- The earlier interaction prototype uses assets from RunCat365 (Apache 2.0) and Lucide (ISC). [RunCat365 license](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) · [Lucide license](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
