# YUsage user guide

[Back to YUsage](../README.en.md) · [简体中文](guide.md) · [FAQ](#faq) · [Offline mode](#offline-mode) · [Build from source](#build-from-source-and-troubleshoot)

## Verify the download

YUsage v0.1.10 is signed ad hoc. It lacks a [Developer ID Application distribution signature](https://developer.apple.com/help/account/certificates/certificates-overview/) and Apple notarization. An Apple Development certificate is for development and testing only. On first launch, macOS may say it cannot verify the developer or Apple cannot check the app for malicious software.

Download the DMG and `YUsage-v0.1.10-SHA256SUMS.txt` from the [project release page](https://github.com/userydev/yusage/releases/latest) into the same folder. Run this command there. To check the optional extension, substitute `YUsage-Chrome-v1.1.2.zip` for the DMG name.

```sh
grep 'YUsage-v0.1.10-macOS.dmg$' YUsage-v0.1.10-SHA256SUMS.txt | shasum -a 256 -c -
```

An `OK` result only confirms that the file matches the checksum list. It cannot verify publisher identity. **Stop if the checksum fails, the source is uncertain, or macOS reports that the app is damaged or will harm your computer.**

If the only warning concerns the developer or notarization and you trust the source and integrity of the file, follow [Apple’s instructions](https://support.apple.com/en-us/102445). After trying to open YUsage, go to **System Settings → Privacy & Security → Open Anyway** for YUsage only. Leave system protections enabled.

### Upgrading

**Upgrade promptly if you use v0.1.0 through v0.1.3.** Those versions could send a Claude token to check quota. Quit the old app, download the [latest release](https://github.com/userydev/yusage/releases/latest) and verify it. Since v0.1.4 Claude quota checks have been local. Keep your data folder in place. YUsage needs no Claude key.

For v0.1.8 and earlier, download the DMG from the release page. Starting with v0.1.9, use [Check for Updates](product.en.md#update-yusage) at the bottom of the sidebar to download and verify a newer version. Open the DMG, quit YUsage, drag the new app into Applications and choose Replace.

Upgrades preserve preferences, quota history, messages and any old usage index. YUsage keeps the separate public alert and personal arrival settings from versions v0.1.6 through v0.1.8. When upgrading from v0.1.5 or earlier, agents with muted public alerts start with personal arrival alerts muted too. You can change each setting independently in the row menu.

Use v0.1.8 or later to receive [curated messages](feed.en.md) from the main branch. Chrome extension 1.1.2 needs no update. For 1.1.1, follow the [upgrade and reload steps](chrome.en.md).

## Check your quota

Click the menu bar icon to open the [quota popover](screenshots/menu-en.png). Percentages show the remaining quota. Check the timestamp on a cached reading. A pending reset needs another reading. A dash inside a frame means the reset time is unknown. A dash in a percentage column means there’s no reading for that window.

Right-click the menu bar icon or click the window button at the bottom of the popover to open [Quota Overview](screenshots/quotas-en.png).

- Click a name with a chevron for plan details, model limits, reset cards and balances. The available fields [vary by client](../README.en.md#supported-clients).
- Hover over a name for the source and timestamp. **Refresh quota** checks one tool. For Gemini, **Read locally** checks snapshots and authorized panels. Use **Refresh all** in the [Chrome extension](chrome.en.md) for a network update.
- The heatmap compares consecutive readings for the same account and quota window. Darker cells mean more quota used. An empty outline marks a period with no readings.

## Choose a Claude quota source

Open **Agent Management → Claude Code** and choose a source beside the local read notice. Upgrades default to **Automatic**. All three modes read local data without calling the Claude API. YUsage waits 10 minutes between rounds. Wake and **Refresh locally** also just reread files.

| Option | Best for | Available data |
| --- | --- | --- |
| Automatic | Desktop and CLI together | Checks Desktop cache up to 15 minutes old, then CLI snapshots up to 30 minutes old, then Desktop history. Checks cards separately |
| Desktop only | Desktop users and anyone tracking reset cards | Cached model details, spending, cards and quota windows. History can supply percentages. No CLI or status line required |
| CLI Status Line only | Claude Code CLI users | 5-hour and weekly quotas and reset times. Skips Desktop files and personal card tracking |

**Desktop** — Sign in to Claude Desktop and open **Settings → Usage**. Return to YUsage and click **Refresh locally**. YUsage needs recognizable account, organization and usage data on disk. If the cache is missing, YUsage waits for a snapshot or shows the last reading. A dash for cards means the inventory is unknown.

**CLI** — [Status Line](https://code.claude.com/docs/en/statusline) is optional and specific to the Claude Code CLI. If you already have a status line command, keep it and prepend the following text, including the final pipe. Signing in or opening Desktop alone won’t connect the pipeline.

```sh
/Applications/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline |
```

Claude Code supplies JSON on status line updates. YUsage extracts quota fields and passes the original input to your existing command. Use only trusted commands downstream. **Desktop only** keeps passing the input through without saving a status line snapshot.

**Different accounts** — Automatic keeps different accounts and organizations separate. If the profiles disagree, YUsage accepts only the matching CLI snapshot. Choose **Desktop only** to see the Desktop account. Switching sources preserves history, messages and alert preferences. You can still refresh manually while monitoring is paused. [Identity and network details](product.en.md#network-and-credential-use)

## Menu bar styles

Click the **menu bar icon → gear** to open [appearance settings](screenshots/menu-settings-en.png). Codex and Claude Code are pinned by default. The [enlarged style examples](screenshots/menu-styles-en.png) show the 5-hour quota on the left and weekly quota on the right for each tool.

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

## Messages and alerts

Choose **Enable notifications** in [Messages](screenshots/messages-en.png), then click **…** on the relevant row in **Quota Overview**. Each alert has its own switch. Periodic reset alerts are off by default.

| Switch | When it notifies you |
| --- | --- |
| Periodic reset alerts | Readings confirm a new quota window and replenished quota for the account. |
| Public reset notifications | A feed publishes a matching preview, global reset or public card announcement. Muted posts remain in Messages. |
| Personal reset card arrivals | Codex or Claude Code reports a new card, an inventory increase or scheduled activation. This works independently of public alerts. |

**Messages** collects public reset announcements, card releases, and confirmed arrivals for your accounts.
Filter by agent or unread status, check scheduled times in your time zone, and open the original post.

### Check where a message came from

- The [feed configuration](../Sources/YUsageCore/PublicResetPost.swift) defines the [five public sources and polling intervals](../README.en.md#reset-data-sources). Both X accounts are read through FxTwitter. The GeminiReset RSS feed covers one-off resets from `@_mohansolo`, `@_anshulr` and `@antigravity`. YUsage merges matching original posts, mirrors and [curated entries](feed.en.md).
- [Codex reset cards](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) are separate from ordinary credits. Only the Claude Desktop cache supplies Claude cards. Paused, expired or unavailable cards are excluded. Missing inventory stays unknown. The first reading after switching accounts establishes a new baseline. [Response parsers](../Sources/YUsageCore/ProviderDecoders.swift) · [Arrival detection](../Sources/YUsageCore/CreditMonitoring.swift)
- YUsage calls Antigravity’s `agy` 1.1.11 or later with `-p /quota` for model quotas and `-p /credits` for Google AI credits. Google AI and Flow balances can overlap, so avoid adding them together. [Quota sources and refresh rules](product.en.md)

## FAQ

**Why do I see a dash or an old value after signing in?** Check the sign-in source, monitoring switch and timestamp in Agent Management. For Claude, check the [selected source](#choose-a-claude-quota-source). A missing, incompatible or mismatched snapshot never triggers an online lookup. [Claude sign-in guide](https://code.claude.com/docs/en/authentication)

**Why was a card announced but nothing arrived?** Public posts describe a rollout. Eligibility and inventory depend on your account. The first reading establishes a baseline. Credits and reset cards are tracked separately.

**Why is a reset still pending?** The timer has elapsed. YUsage waits for a new window and restored quota before confirming a reset. Manual refresh also respects rate limits.

**How can I check notifications?** Click the gear in the main window and select **Send Test Notification**. Check macOS Notifications and Focus if it never arrives. A successful test still requires monitoring and the appropriate alert switch for real events.

**How do I stop all network checks?** Disable the extension or turn off Gemini monitoring, then quit YUsage. To view cached data, launch the desktop app offline as shown below.

## Offline mode

The default folder for settings, quotas and messages is `~/Library/Application Support/YUsage/`. Upgrades preserve the old usage index. The public app leaves it untouched.

**Desktop offline mode lasts for one launch.** Quit YUsage and run the command below. A normal launch restores your preferences. The Chrome extension can still poll every 10 minutes while the desktop app is closed or offline. [See what the extension reads and how to pause it](chrome.en.md).

```sh
open /Applications/YUsage.app --args --offline --show-quotas
```

## Build from source and troubleshoot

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
- `swift test` runs the tests. [Release procedure](releasing.en.md) · [Icon generator](../Artwork/make-icon.cjs)

## License

YUsage is MIT licensed. `libzstd` and its bundled xxHash use BSD terms. Agent marks come from Lobe Icons.
The earlier prototypes include separately licensed RunCat365 and Lucide assets.
[MIT](../LICENSE) · [Lobe Icons](../Sources/YUsage/AgentMarks/LICENSE-Lobe-Icons.txt) ·
[zstd](../scripts/licenses/zstd.txt) · [xxHash](../scripts/licenses/xxhash.txt) ·
[RunCat365](research/menu-prototypes/assets/RunCat365-LICENSE.txt) ·
[Lucide](research/menu-prototypes/assets/Lucide-LICENSE.txt)
