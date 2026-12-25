# YUsage

[简体中文](README.md) · English

Compare **remaining quotas and reset times** for Codex, Claude Code, Gemini and other coding tools in your Mac menu bar. Get alerts when reset cards reach your account, even if you mute public announcements.

[**Download v0.1.10**](https://github.com/userydev/yusage/releases/latest) · macOS 14 or later · Apple silicon and Intel · [First launch](#signing-and-first-launch)

**YUsage reads your Claude quota locally and makes no Claude API calls.** Claude Desktop works without CLI setup. The Claude Code CLI can optionally supply a Status Line snapshot. [Choose a source](docs/guide.en.md#choose-a-claude-quota-source) · [Network and credential use by client](docs/product.en.md#network-and-credential-use)

![YUsage menu bar with an enlarged Codex quota frame and countdown markers. The popover shows 63% of the 5-hour quota and 39% of the weekly quota left, plus one new reset card.](docs/screenshots/overview.png)

## Menu bar styles

In this example, Codex has 63% of its 5-hour quota and 39% of its weekly quota remaining. The two frames next to the cloud show those limits from left to right. The red ticket marks an unread card message.

- **A longer thick outline means more quota left.** Click the icon for exact percentages. `0%` means the quota is exhausted. A dash (`—`) in a percentage column means there’s no reading.
- **More filled markers mean more time until reset.** Each marker represents about one hour, one day or five days for a 5-hour, weekly or monthly window, respectively. A dash inside a frame means the reset time is unknown.
- **Click the gear to customize the display.** Choose color or monochrome, square or round frames, and pixel, circle or bead markers. Pin up to four tools or try [Rotate, Events or Follow Apps](docs/guide.en.md#menu-bar-styles).

## Install and connect

> **Still using v0.1.0 through v0.1.3?** Those builds could use a Claude sign-in token to check quota. Quit the old app and install the latest release. Claude quota checks have been local since v0.1.4.

1. Open `YUsage-v0.1.10-macOS.dmg` and drag YUsage into Applications. To upgrade, quit the old version first and replace it. Your settings and data stay in place.
2. Sign in to the clients you use and open YUsage. Right-click the menu bar icon, go to **Agent Management**, select a client and enable monitoring.
3. Open **Quota Overview** to compare quotas, reset times and credits. Click a name with a chevron to expand it. Hover over the name to see the source and time of the reading.

Each agent page includes [quota retrieval steps and a built-in benefits guide](docs/product.en.md#usage-and-benefits-in-agent-management). Use [Check for Updates](docs/product.en.md#update-yusage) at the bottom of the main window’s sidebar to find and download a newer version of YUsage.

### Signing and first launch

v0.1.10 is signed ad hoc. It lacks a Developer ID distribution signature and Apple notarization, so macOS may block the first launch. [Verify the download](docs/guide.en.md#verify-the-download) first. If macOS only warns about an unidentified developer and you trust the source, follow [Apple’s instructions](https://support.apple.com/en-us/102445). Stop if verification fails or macOS says the app is damaged or will harm your computer.

## Supported clients

| Client | Source | What you can see |
| --- | --- | --- |
| Codex | Signed-in Codex App Server | 5-hour and weekly quotas, plan, credits and reset cards |
| Claude Desktop | Local cache and usage history | 5-hour and weekly quotas. The cache can also supply model limits, extra usage and reset cards |
| Claude Code CLI | Optional local Status Line snapshot | 5-hour and weekly quotas and reset times |
| Gemini | [Chrome extension v1.1.2](docs/chrome.en.md), authorized panel or manual import | 5-hour and weekly quotas, Google AI and Flow credits, Colab compute units. No periodic alerts |
| Antigravity | `agy` 1.1.11 or later | Model group quotas, reset times and separate Google AI credits |
| Grok Build / Cursor | Grok Build CLI | Shared quota and alert settings, with pay-as-you-go charges listed separately |
| Kimi Code | YUsage queries Kimi using the access token stored by Kimi CLI | Rolling 5-hour limit. Check monthly membership credits on Kimi’s site |
| GitHub Copilot | Copilot CLI | Monthly quota |
| OpenCode | Local authentication settings | Configuration detection only. No quota readings |

## Messages and alerts

Choose **Enable notifications** in **Messages**. In **Quota Overview**, click **…** on a tool’s row to set alerts for periodic resets, public announcements and personal cards independently. To hear only about your own cards, leave just **Personal reset card arrivals** on.

## Reset data sources

**YUsage tracks public announcements and personal arrivals separately.** The first reading records the cards already in your account. A new card or an increase in available uses can then trigger an alert. When a quota timer expires, the reset stays pending until a reading confirms a new window and restored quota.

- **Codex** reports cards in `rateLimitResetCredits` from the App Server’s `account/rateLimits/read`. The separate `credits` field supplies the credit balance.
- **Claude** gets remaining uses, activation and expiry from `cedar_ember.grants` in the Desktop cache. Choose **Automatic** or **Desktop only** for personal cards. Public notices remain available with **CLI Status Line only**.

The five feeds below cover public resets and card announcements. Check each feed in **Messages**. Turning off **Read public reset messages** in settings leaves personal card checks active.

| Applies to | Public source | Access method | Typical interval |
| --- | --- | --- | --- |
| Codex | [Tibo on X](https://x.com/thsottiaux) | [FxTwitter timeline](https://api.fxtwitter.com/2/profile/thsottiaux/statuses?count=20&with_replies=1) | 30 min |
| Codex | [Tibo’s Bluesky mirror](https://bsky.app/profile/thsottiaux-bot.eurosky.social) | [Bluesky author feed](https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50) | 60 min |
| Claude Code | [ClaudeDevs on X](https://x.com/ClaudeDevs) | [FxTwitter timeline](https://api.fxtwitter.com/2/profile/ClaudeDevs/statuses?count=20&with_replies=1) | 30 min |
| Antigravity | [GeminiReset](https://geminireset.com/methodology/) | [RSS](https://geminireset.com/feed.xml) | 30 min |
| All tools | YUsage maintainers | [Curated feed on GitHub](https://raw.githubusercontent.com/userydev/yusage/main/resets.json) | 60 min |

## Privacy and documentation

For scheduled Claude checks, wake and manual refresh, YUsage reads only the selected local files. It never reads the Keychain or browser cookies for Claude, uses or renews Claude sign-in tokens, or launches the Claude CLI. Missing snapshots never trigger a network fallback. [Local reader](Sources/YUsageCore/ClaudeLocalQuota.swift) · [Offline test](scripts/verify-claude-local.sh)

Settings, quotas and messages stay on your Mac. YUsage reads public feeds anonymously and never scans conversations or analyzes tokens. The optional Chrome extension [can still make requests after you quit the desktop app](docs/chrome.en.md).

[User guide and FAQ](docs/guide.en.md) · [Quota and refresh rules](docs/product.en.md) · [Feed format](docs/feed.en.md) · [Build from source](docs/guide.en.md#build-from-source-and-troubleshoot) · [Release checks](docs/releasing.en.md) · [MIT license](LICENSE)
