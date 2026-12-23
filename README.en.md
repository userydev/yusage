# <img src="Artwork/YUsage.iconset/icon_128x128.png" width="48" alt=""> YUsage

[简体中文](README.md) · English

**See how much quota you have left and when it resets, right in the Mac menu bar.** Compare Codex, Claude Code, Gemini and other coding assistants in one click. Want to hear only when a reset card lands in your account? You can turn on just those alerts.

[Download v0.1.7](https://github.com/userydev/yusage/releases/tag/v0.1.7) · [Supported clients](#supported-clients) · [Install and connect](#install-and-connect) · [Menu bar styles](#menu-bar-styles) · [Reset data sources](#reset-data-sources)

**macOS 14+ · Apple silicon and Intel**　v0.1.7 has an ad hoc signature and no Apple notarization. macOS may block the first launch. Read [Signing and first launch](#signing-and-first-launch) before opening the app.

<img src="docs/screenshots/menu-en.png" width="381" alt="Menu bar popover with a reset announcement, percentages, a pending reset, an unknown deadline and a cached reading">

*Screenshots use sample data. 0% means the quota is exhausted. A dash in a percentage column means no reading is available for that window.*

## Supported clients

| Client | What you need | Readings and alerts |
| --- | --- | --- |
| Codex | Signed-in Codex App Server | 5-hour and weekly limits, plan, credits and reset cards. Periodic resets, public announcements and personal arrivals. |
| Claude Code | Claude Desktop cache or a configured Claude Code status line | 5-hour, weekly and model limits. Periodic resets, public announcements and personal arrivals. Only the Desktop cache supplies cards. |
| Gemini | [Chrome extension](docs/chrome.en.md), an authorized panel or a manual import | 5-hour and weekly limits, reset times, Google AI and Flow credits, Colab compute units. Readings only, no periodic reset alerts. |
| Antigravity | Signed-in `agy` 1.1.11 or later | Model group quotas, reset times and separate Google AI credits. Periodic resets and public announcements. |
| Grok Build / Cursor | Signed-in Grok Build CLI | Shared sign-in, quota and alert settings. Windows depend on the response. Pay-as-you-go charges appear separately. |
| Kimi Code | Signed-in Kimi CLI | 5-hour and weekly quotas, periodic resets. |
| GitHub Copilot | Signed-in Copilot CLI | Monthly quota and periodic resets. |
| OpenCode | Local authentication configuration | Configuration detection only. No quota readings. |

## Install and connect

1. Download `YUsage-v0.1.7-macOS.dmg`. Quit any previous version and drag YUsage into Applications. Replace the old app and keep its data.
2. Sign in to the clients you use, then open YUsage. Click its icon in the menu bar at the top of your screen. The window button at the bottom of the popover opens **Quota Overview**.
3. Under **Agent Management**, select a client, check the setup instructions and enable monitoring. **Refresh quota** checks one agent. For Gemini, **Read locally** checks saved readings. Use **Refresh all** in Chrome to request new values.

### Signing and first launch

YUsage v0.1.7 is signed ad hoc. It lacks a [Developer ID Application distribution signature](https://developer.apple.com/help/account/certificates/certificates-overview/) and Apple notarization. An Apple Development certificate is for development and testing only. On first launch, macOS may say it cannot verify the developer or Apple cannot check the app for malicious software.

Download the DMG and `YUsage-v0.1.7-SHA256SUMS.txt` from the [project release page](https://github.com/userydev/yusage/releases/tag/v0.1.7) into the same folder. Run this command there. To check the optional extension, substitute `YUsage-Chrome-v1.1.2.zip` for the DMG name.

```sh
grep 'YUsage-v0.1.7-macOS.dmg$' YUsage-v0.1.7-SHA256SUMS.txt | shasum -a 256 -c -
```

An `OK` result only confirms that the file matches the checksum list. It cannot verify publisher identity. **Stop if the checksum fails, the source is uncertain, or macOS reports that the app is damaged or will harm your computer.**

If the only warning concerns the developer or notarization and you trust the source and integrity of the file, follow [Apple’s instructions](https://support.apple.com/en-us/102445). After trying to open YUsage, go to **System Settings → Privacy & Security → Open Anyway** for YUsage only. Leave system protections enabled.

### Upgrading

Upgrades preserve preferences, quota history, messages and any old usage index. YUsage keeps the separate public alert and personal arrival settings from v0.1.6. When upgrading from v0.1.5 or earlier, agents with muted public alerts start with personal arrival alerts muted too. You can change each setting independently in the row menu.

Chrome extension 1.1.2 needs no update. For 1.1.1, follow the [upgrade and reload steps](docs/chrome.en.md).

## Quota Overview

**Quota Overview** opens by default. Compare 5-hour, weekly, and monthly limits, check reset times, and see available
reset cards and credits. The heatmaps show changes between quota readings. Darker cells indicate more quota used.
An outline marks a period with no readings.

![Quota Overview showing remaining limits, reset cards, refresh controls, and quota consumption](docs/screenshots/quotas-en.png)

Expand an agent with a chevron for details. Hover over the agent name for the source and timestamp. YUsage calculates heatmaps from changes in quota readings. It does not scan conversation logs or analyze tokens.

## Menu bar styles

![Color square, color round, black square, and black round quota frames, with pixel, circle, and bead markers](docs/screenshots/menu-styles-en.png)

*Sample indicators, enlarged to show 5-hour quota on the left and weekly quota on the right for each agent.*

**A longer thick outline means more quota left. More filled markers mean more time until reset.** One marker represents about an hour, a day or five days for a 5-hour, weekly or monthly window respectively. A dash inside the frame means the deadline is unknown. Hollow markers can mean a reset is pending. Open the popover to check the status or the last reading time.

Click the **menu bar icon → gear** to change styles. Codex and Claude Code are pinned by default. Choose up to four agents. A monitored app in the foreground can take priority.

<details>
<summary>Appearance, rotation and pinned agents</summary>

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

In Pinned, Rotate, and Events modes, a monitored agent in the foreground takes priority. Grok Build and Cursor use the same Grok Build sign-in and quota, and share one menu bar item in Follow Apps mode.
When Orca, T3 Code, cmux, or YDouble is in front, the menu bar shows your pinned quotas. The selected mode resumes when you leave the manager.
A red horn, ticket, or dot also marks unread reset or card messages.

<img src="docs/screenshots/menu-settings-en.png" width="381" alt="Settings with clickable style and mode previews">

</details>

## Messages and alerts

Grant permission in **Messages → Enable notifications**. Choose the alerts you want in **Quota Overview → agent row → …**.

| Switch | When it notifies you |
| --- | --- |
| Periodic reset alerts | Readings confirm a new quota window and replenished quota for the account. |
| Public reset notifications | A feed publishes a matching preview, global reset or public card announcement. Muted posts remain in Messages. |
| Personal reset card arrivals | Codex or Claude Code reports a new card, an inventory increase or scheduled activation. This works independently of public alerts. |

**Messages** collects public reset announcements, card releases, and confirmed arrivals for your accounts.
Filter by agent or unread status, check scheduled times in your time zone, and open the original post.

<details>
<summary>See the Messages page</summary>

![Reset preview, global reset, card announcement, and sample account arrival](docs/screenshots/messages-en.png)

</details>

## FAQ

**Why do I see a dash or an old value after signing in?** Check the sign-in source, monitoring switch and last reading in Agent Management. Claude reads local data. Open the usage page in Claude Desktop or configure the Claude Code status line, then refresh locally. Signing in to the CLI alone does not populate Desktop’s card cache. [Claude sign-in guide](https://code.claude.com/docs/en/authentication)

**Why was a card announced but nothing arrived?** Public posts describe a rollout. Eligibility and inventory depend on your account. The first reading establishes a baseline. Credits and reset cards are tracked separately.

**Why is a reset still pending?** The timer has elapsed. YUsage waits for a new window and restored quota before confirming a reset. Manual refresh also respects rate limits.

**How can I check notifications?** Click the gear in the main window and select **Send Test Notification**. Check macOS Notifications and Focus if it never arrives. A successful test still requires monitoring and the appropriate alert switch for real events.

**How do I stop all network checks?** Disable the extension or turn off Gemini monitoring, then quit YUsage. To view cached data, launch the desktop app offline as shown below.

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
[Feed configuration](Sources/YUsageCore/PublicResetPost.swift) · [Curated feed format](docs/feed.en.md)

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

## Privacy and local data

YUsage stores settings, quotas and messages under `~/Library/Application Support/YUsage/`. It uses local client sessions or snapshots. Public feeds are read anonymously by default. Turn off **Read public reset messages** in settings to stop fetching them. Personal inventory checks remain independent. Upgrades keep any old usage index. This version leaves that index untouched.

**Desktop offline mode lasts for one launch.** Quit YUsage and run the command below. A normal launch restores your preferences. The Chrome extension can still poll every 10 minutes while the desktop app is closed or offline. [See what the extension reads and how to pause it](docs/chrome.en.md).

```sh
open /Applications/YUsage.app --args --offline --show-quotas
```

[Quota sources and refresh rules](docs/product.en.md) · [Feed format](docs/feed.en.md) · [Release checks](docs/releasing.en.md)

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
- `swift test` runs the tests. [Release procedure](docs/releasing.en.md) · [Icon generator](Artwork/make-icon.cjs)

</details>

## License

YUsage is MIT licensed. `libzstd` and its bundled xxHash use BSD terms. Agent marks come from Lobe Icons.
The earlier prototypes include separately licensed RunCat365 and Lucide assets.
[MIT](LICENSE) · [Lobe Icons](Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) ·
[zstd](scripts/licenses/zstd.txt) · [xxHash](scripts/licenses/xxhash.txt) ·
[RunCat365](docs/research/menu-prototypes/assets/RunCat365-LICENSE.txt) ·
[Lucide](docs/research/menu-prototypes/assets/Lucide-LICENSE.txt)
