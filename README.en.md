# YUsage

[简体中文](README.md) · English

YUsage puts quotas and reset times for Codex, Claude Code, Antigravity, and other agents in the macOS menu bar.
See which agent has room for the next task, revisit local token usage, and follow public reset and card announcements.

[Download for macOS](https://github.com/userydev/yusage/releases/latest) · [Getting started](#install-and-connect) ·
[Menu bar styles](#menu-bar-styles) · [Reset data sources](#reset-data-sources)

## Menu bar styles

![Color square, color round, black square, and black round quota frames, with pixel, circle, and bead markers](docs/screenshots/menu-styles-en.png)

*Sample indicators, enlarged to show 5-hour quota on the left and weekly quota on the right for each agent.*

**Read the indicators.** The thick outline shows the fraction of quota left. More filled markers mean more time until
reset. Each marker represents about an hour, a day, or five days in the 5-hour, weekly, and monthly windows respectively.
Click the item for percentages and recent messages.

**Change the style.** Open **YUsage in the menu bar → gear** and click a preview to apply it.
The gear in **Usage Calendar** opens the same settings.

| Setting | Effect |
| --- | --- |
| Menu Bar Style | **Color** uses each agent’s colors. **Black** uses a monochrome palette that adapts to the menu bar’s appearance. |
| Quota Frame | Switch between **Square** and **Circle**. |
| Marker Shape | Choose square **Pixel**, solid **Circle**, or ring-shaped **Bead**. The shape also applies to the heatmaps and sidebar indicators. |
| Quota Display | **Show Both** displays the available windows side by side. **Alternate Every 5 Seconds** shows one window at a time. |

### Choose which agents to show

| Menu Bar Mode | Behavior |
| --- | --- |
| Pinned | Show up to two selected agents in one YUsage menu bar item. |
| Rotate | Switch agents every 12 seconds. |
| Events | Prioritize an agent with an unread reset message or a recent reset. |
| Follow Apps | Give each running, monitored desktop agent a separate quota item. Hold ⌘ and drag it beside that app’s menu bar icon. |

In Pinned, Rotate, and Events modes, a monitored agent in the foreground takes priority. Grok Bot and linked Cursor accounts show the same Grok Build quota and share one menu bar item in Follow Apps mode.
A red horn, ticket, or dot also marks unread reset or card messages.

<details>
<summary>See the menu bar popover and settings</summary>

<img src="docs/screenshots/menu-en.png" width="381" alt="Menu bar popover showing recent messages and quota percentages">

<img src="docs/screenshots/menu-settings-en.png" width="381" alt="Settings with clickable style and mode previews">

</details>

## Install and connect

1. Download the DMG from [GitHub Releases](https://github.com/userydev/yusage/releases/latest) and drag YUsage into
   Applications. Requires **macOS 14 or later** and supports Apple silicon and Intel.
2. Sign in to the agents you want to monitor, then open YUsage. Click its menu bar item for quota, and use the
   window button at the bottom to open the main window.
3. Open **Agents & Sign-in** to check your connection. Use **Check Again** to refresh it or **Sign in to Claude Code…**
   to start the terminal sign-in. [Claude Code authentication](https://code.claude.com/docs/en/authentication)

The release includes a SHA-256 checksum. The DMG contains an ad-hoc signed app. [Apple’s guide to opening the app](https://support.apple.com/en-us/102445)

## What’s in the main window

- **Quota Overview** compares 5-hour, weekly, and monthly quota, with reset times and consumption heatmaps.
  Card counts and credit balances appear when the account reports them.
- **Usage Calendar and analytics** shows daily tokens, quota resets, and card expirations over 12 months.
  Filter by agent, model, project, or time, then drill into sessions.
  Switch between tokens and equivalent API cost calculated from public rates.
- **Messages** brings together public resets, card announcements, and personal arrivals. Filter by agent or unread status
  and open the original posts. Known rollout times appear in your system time zone, with Pacific Time where applicable.

![Usage Calendar with a daily token heatmap, selected day details, and analytics summary](docs/screenshots/calendar-en.png)

<details>
<summary>See Quota Overview and Messages</summary>

![Quota Overview with remaining quota, reset times, and consumption heatmaps](docs/screenshots/quotas-en.png)

![Messages with a reset preview, global reset, card announcement, and sample account arrival](docs/screenshots/messages-en.png)

</details>

The screenshots use sample account quota and usage data.

## Supported clients

| Agent | Quota or sign-in | Local token records |
| --- | --- | --- |
| Codex | Signed-in Codex App Server. | Session and archive logs. |
| Claude Code | Subscription usage endpoint, CLI `/usage`, status line, or Claude Desktop snapshot. | Project session `.jsonl` logs. |
| Antigravity | Signed-in `agy` **1.1.11+**, via `/quota`. | Desktop and CLI session logs. |
| Cursor | Desktop subscription usage. YUsage points to Grok Build quota after verifying the same migrated account. | Local `state.vscdb`. |
| Grok Build | `grok usage --json`, or `grok agent stdio` on older CLIs. | Per-turn counts in session `usage.json`. |
| OpenCode | Detects local authentication configuration. | Local `opencode.db`. |
| Kimi Code | Detects local authentication configuration. | Session `wire.jsonl` logs. |
| GitHub Copilot | Detects the desktop app. | Local `session-store.db`. |
| DeepSeek TUI | Detects local authentication configuration and shows a setup command. | — |

[Quota providers](Sources/YUsageCore/LocalProviders.swift) · [Token record readers](Sources/YUsageCore/DailyTokenSources.swift)

## Reset data sources

### Public previews, global resets, and card announcements

The app polls these **five sources**. Check their status in **Messages** or turn off **Read public reset messages** in settings.

| Agent | Publisher or tracker | How YUsage reads it | Typical interval |
| --- | --- | --- | --- |
| Codex | [Tibo on X](https://x.com/thsottiaux) | Original posts through the third-party [FxTwitter timeline](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1). | 10 min |
| Codex | [Tibo’s Bluesky mirror](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky public author feed](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50). | 15 min |
| Claude Code | [ClaudeDevs on X](https://x.com/ClaudeDevs) | Public card posts through the [FxTwitter timeline](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1). | 10 min |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | Third-party [RSS](https://geminireset.com/feed.xml) covering one-off resets from `@_mohansolo`, `@_anshulr`, and `@antigravity`. | 10 min |
| All agents | YUsage Curated | The maintainers publish, correct, or withdraw entries in GitHub [`feed/resets.json`](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json). | 15 min |

Public feeds are fetched anonymously. Matching originals, mirrors, and curated entries are merged.
[Feed configuration](Sources/YUsageCore/PublicResetPost.swift) · [Curated feed format](docs/feed.md)

### Personal arrivals, card expiry, and routine resets

| Data | Account source used to confirm it |
| --- | --- |
| Codex reset cards | `rateLimitResetCredits` from the Codex App Server’s `account/rateLimits/read`. The response’s `credits` field supplies the separate credit balance. [Codex reset guide](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code reset cards | `cedar_ember.grants` from the signed-in Claude Code usage endpoint `api.anthropic.com/api/oauth/usage?cedar_ember=1`. It supplies counts, start times, and expirations. [Claude reset guide](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset) |
| Antigravity quota and credits | `agy /quota` for model quota and `/credits` for the separate Google AI credit balance. |
| Routine quota resets | The account’s quota window and used percentage. The reset stays pending until readings show a new window and restored quota. |

The first card reading establishes a baseline. New grants or a higher count for the same account can trigger an arrival.
Expiration dates come from the account.
[Response parsers](Sources/YUsageCore/ProviderDecoders.swift) · [Arrival detection](Sources/YUsageCore/CreditMonitoring.swift)

**Get alerts.** Public feed reading is on by default. Choose **Messages → Enable notifications** to get alerts.
Set routine reset alerts and public notifications for each agent in **Quota Overview → agent row → …**.

## Local data and development

Usage logs are indexed on your Mac. Settings, messages, quota snapshots, and indexes are stored in
`~/Library/Application Support/YUsage/` by default. Set `YUSAGE_DATA_DIR` to use another directory.

<details>
<summary>Build from source and troubleshoot</summary>

Requires Swift 6 and macOS developer tools. Xcode 16 requires macOS 14.5 or later.
For macOS 14.0–14.4, use a standalone Swift 6 toolchain. [Install Swift](https://www.swift.org/install/macos/)

```sh
git clone https://github.com/userydev/yusage.git
cd yusage
sh scripts/build-app.sh
open .build/YUsage.app
```

- `swift run YUsage --probe` shows local quota sources and readings.
- `swift run YUsage --probe-public-feeds` checks public feed status.
- To reuse a Claude Code status line, add `YUsage --capture-claude-statusline` with its absolute path at the start of the
  pipeline. Downstream commands receive the original input.
- Verified official offers can be entered in `credit-announcements.json` in the data directory. Each object has `id`,
  `agent`, `title`, `sourceURL`, `opensAt`, and `eligibility`.
  Use a supported official HTTPS URL and a future ISO 8601 time.
- `swift test` runs the tests. [Release procedure](docs/releasing.md) · [Icon generator](Artwork/make-icon.cjs)

</details>

## License

YUsage is MIT licensed. `libzstd` and its bundled xxHash use BSD terms. Agent marks come from Lobe Icons.
The earlier prototypes include separately licensed RunCat365 and Lucide assets.
[MIT](LICENSE) · [Lobe Icons](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) ·
[zstd](scripts/licenses/zstd.txt) · [xxHash](scripts/licenses/xxhash.txt) ·
[RunCat365](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) ·
[Lucide](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
