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
| Pinned | Show up to four selected agents in one YUsage menu bar item. |
| Rotate | Switch agents every 12 seconds. |
| Events | Prioritize an agent with an unread reset message or a recent reset. |
| Follow Apps | Give each running, monitored desktop agent a separate quota item. Hold ⌘ and drag it beside that app’s menu bar icon. |

In Pinned, Rotate, and Events modes, a monitored agent in the foreground takes priority. Grok Bot and Cursor use the same Grok Build sign-in and quota, and share one menu bar item in Follow Apps mode.
When Orca, T3 Code, cmux, or YDouble is in front, the menu bar shows your pinned quotas. The selected mode resumes when you leave the manager.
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
3. Open **Agent Management** to see how a check works, enable monitoring or refresh an agent. View limits and reset cards in **Quota Overview**. Sign in through Claude Code itself. [Claude Code authentication](https://code.claude.com/docs/en/authentication)

The release includes a SHA-256 checksum. The DMG contains an ad-hoc signed app. [Apple’s guide to opening the app](https://support.apple.com/en-us/102445)

## Inspect session usage

- **Menu bar → Codex session** follows the last local thread opened in Codex Desktop. When the selection is unavailable, the panel labels the fallback as recent activity. You can also select a thread manually. While open, it checks local logs every three seconds for turn status, model, requests, cache hits, reasoning usage, and the latest input as a fraction of the model context window.
- **Usage Calendar → View day’s sessions** opens the selected day. Filter by period or project and sort by recent request, cost or tokens, context size, or duration. Rows reflect the filtered period. Details cover the full session and appear below the list in narrow windows.
- **Session details → Context sources** identifies opening instructions, memory, project rules, the skill catalog, and tool results in Codex logs. Detected skill reads appear separately from available skills. Cached input and reasoning output each count once. Visible text estimates use roughly four UTF-8 bytes per token. Keep these estimates separate from measured totals.

Session analysis runs locally and requires no conversation uploads or Accessibility permission.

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
| Claude Code | Local Claude Desktop usage cache first, then status line and matching Desktop history. | Project session `.jsonl` logs. |
| Gemini | 5-hour and weekly quotas, resets, Google AI credits, balance available in Flow and Colab compute units. | Not collected. |
| Antigravity | Signed-in `agy` **1.1.11+**, via `/quota`. | Desktop and CLI session logs. |
| Cursor | Shares the Grok Build CLI sign-in and quota. | Local `state.vscdb`. |
| Grok Build | `grok whoami --format json` checks sign-in and `grok usage --json` reads quota. | Per-turn counts in session `usage.json`. |
| OpenCode | Detects local authentication configuration. | Local `opencode.db`. |
| Kimi Code | Reads the 5-hour and weekly quotas for the CLI sign-in. | Session `wire.jsonl` logs. |
| GitHub Copilot | Reads monthly account quotas through the signed-in Copilot CLI. | Local `session-store.db`. |

**The [YUsage Chrome extension](docs/chrome.md) checks Gemini usage, Google AI credits, the balance available in Flow and Colab compute units every 10 minutes.** Keep Chrome running and signed in. No open pages or Accessibility access are required. Use **刷新全部** in Chrome for an immediate online check. **Read locally** in YUsage checks local snapshots and authorized panels. Flow may include Google AI credits. Do not add the balances together. Disable Gemini monitoring to pause the extension checks.

In **Quota Overview**, click an agent name with a chevron to expand details without sending a request. Claude shows model limits, usage mix, pace and extra usage. Codex shows plan and availability. Grok and Cursor show metered spend. Antigravity lists all model groups. Matching Google AI credit values appear once with separate timestamps. The app does not assume the accounts match.

**Claude personal quota stays offline.** YUsage locates and validates local Claude Desktop usage responses for the current organization. Quota and card inventory keep separate response timestamps. Desktop responses up to 15 minutes old take priority, followed by status line snapshots up to 30 minutes old and recent Desktop history. Newer history samples may reuse a verified reset time for the same organization and cycle when usage has not dropped. A missing or unsupported cache never triggers a network request. Public news is independent.

In **Quota Overview**, hover over a refresh button to preview commands, API requests or file paths. Select the method to see the steps and copy commands or paths. Hover over the agent name for the actual source and reading time. **Refresh quota** checks just that agent, even when its client is closed. It requires a valid sign-in, respects rate limits and leaves monitoring settings unchanged. For Claude, **Refresh locally** only rereads the Desktop cache, Claude Code Status Line snapshot and Desktop usage history. “No new data” leaves the original reading time intact.

With the app closed, `open /Applications/YUsage.app --args --offline --show-quotas` opens the overview with network checks and public feeds paused for this launch. A normal launch resumes the previous settings.

**Automatic refresh** waits 10 minutes after each quota check round. Claude reads local files only. Claude Code triggers snapshot capture when its Status Line updates. Other agents reuse cached readings. Foreground apps and recognized CLI processes normally refresh every 10 minutes. Background apps wait at least 15 minutes, typically until the 20-minute mark. Closed clients pause until a known reset or a manual refresh. Detected rate limits delay retries for 15 to 120 minutes, including manual checks.

[Quota providers](Sources/YUsageCore/LocalProviders.swift) · [Token record readers](Sources/YUsageCore/DailyTokenSources.swift)

## Reset data sources

### Public previews, global resets, and card announcements

The app polls these **five sources**. Check their status in **Messages** or turn off **Read public reset messages** in settings.

| Agent | Publisher or tracker | How YUsage reads it | Typical interval |
| --- | --- | --- | --- |
| Codex | [Tibo on X](https://x.com/thsottiaux) | Original posts through the third-party [FxTwitter timeline](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1). | 30 min |
| Codex | [Tibo’s Bluesky mirror](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky public author feed](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50). | 60 min |
| Claude Code | [ClaudeDevs on X](https://x.com/ClaudeDevs) | Public card posts through the [FxTwitter timeline](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1). | 30 min |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | Third-party [RSS](https://geminireset.com/feed.xml) covering one-off resets from `@_mohansolo`, `@_anshulr`, and `@antigravity`. | 30 min |
| All agents | YUsage Curated | The maintainers publish, correct, or withdraw entries in GitHub [`feed/resets.json`](https://raw.githubusercontent.com/userydev/yusage/feed/resets.json). | 60 min |

Public feeds are fetched anonymously. Matching originals, mirrors, and curated entries are merged.
[Feed configuration](Sources/YUsageCore/PublicResetPost.swift) · [Curated feed format](docs/feed.md)

### Personal arrivals, card expiry, and routine resets

| Data | Account source used to confirm it |
| --- | --- |
| Codex reset cards | `rateLimitResetCredits` from the Codex App Server’s `account/rateLimits/read`. The response’s `credits` field supplies the separate credit balance. [Codex reset guide](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) |
| Claude Code reset cards | Remaining uses, activation, and expiry come from cached Desktop `cedar_ember.grants`. Paused, expired, and unavailable cards are excluded. Missing inventory stays unknown. |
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

- `swift run YUsage --probe-claude-local` reports the Claude source, timestamp, remaining quota, reset times, and card summary offline.
- `swift run YUsage --probe` checks all providers. Other agents can connect to the network.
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
