# Quota sources and refresh rules

[简体中文](product.md) · [Back to YUsage](../README.en.md)

Click the menu bar icon for remaining quotas and recent messages. Right-click to open the main window at Quota Overview. See [supported clients](../README.en.md#supported-clients) for setup requirements.

## Usage and benefits in Agent Management

Choose an agent to see remaining quotas, reset times and balances first. Bars show the percentage remaining. Credits, charges and cards keep their own units and timestamps. OpenCode only checks local configuration, so its page starts with the directory.

Click a quota or balance to see its source, timestamp and official link. Under **Benefits**, open a card once to read the entire category. Each guide starts with three highlights. Tables compare plans, periods and eligibility, and bar charts compare values in the same unit. Follow the icons for redemption, activation or top-up steps. Charts describe published terms. Check the overview or reading details for your balance.

Click a topic heading to visit the provider. Right-click the heading for additional sources. A book marks plan terms and a diagonal arrow marks online checks. Use the top-left arrow to return. You can search the current agent’s benefits and local reading labels in English or Chinese. Clearing the search returns to the previous category or directory.

Each agent page shows **How quota is checked** next to **Benefits** in wide windows. In smaller windows, click the summary above the directory to jump to the steps below it. You can select and copy the commands, RPC methods, network requests and local paths for each step. Viewing or copying them runs no commands. Gemini also offers **Import readings** directly on its page.

- **Local reading** uses an existing snapshot and its original timestamp. **No reading** means there is no usable value on this Mac. Check the timestamp if monitoring is off.
- **Plan guide** describes published terms. It does not identify your plan. **Online only** means the provider confirms balances, activation or eligibility. Some links require sign-in or admin access.
- **Gemini** and **Antigravity** keep browser and CLI readings separate. Google One, Flow and CLI balances can overlap. Colab compute units, developer credits and AI credits have different uses.
- **Grok / Cursor** separates unified subscriptions and legacy plans on one page. **Kimi Code** distinguishes the rolling 5-hour limit from monthly membership credits. A weekly allowance appears only when the provider specifies a 7-day window. Unlabelled counters in older snapshots no longer appear as weekly allowances.

Maintainers periodically review the [bilingual guides](../Sources/YUsage/Guides) by hand and ship revisions with app updates. The review date appears below the directory. Browsing and searching work offline. Refreshing personal quotas leaves the guide unchanged. Only following a link opens the browser, even when YUsage starts offline. YUsage cannot claim perks, change plans or pay on your behalf.

## Network and credential use

See **Agent Management → How quota is checked** for commands and files used by the selected source. This table covers personal quota checks. Public feeds, update checks and opening official links are separate actions.

| Client | What may go online | Sign-in and access |
| --- | --- | --- |
| Claude Desktop / Claude Code CLI | YUsage reads local files and makes no Claude API calls | Matches account and organization identifiers. No Keychain or cookie access, token use or renewal |
| Codex | Local Codex App Server | App Server handles sign-in. YUsage reads quota through standard input and output |
| Gemini, Google One, Flow and Colab | Optional Chrome extension | The extension uses Chrome’s default account. The Mac app can also read snapshots, authorized panels or manual imports |
| Antigravity | Local `agy` | The CLI manages sign-in. Quotas and credits use separate commands |
| Grok Build / Cursor | Local Grok CLI | `whoami` checks the shared sign-in, then `usage` returns quota |
| Kimi Code | YUsage sends HTTPS requests to `api.kimi.com` | Uses the valid access token stored by Kimi CLI. Sign in through the CLI again when it expires |
| GitHub Copilot | Local Copilot CLI | The CLI checks sign-in and returns quota |
| OpenCode | Local check only | Reads `auth.json` to detect configured accounts without contacting providers |

### How Claude snapshots are matched

YUsage reads only the files for the [selected sources](guide.en.md#choose-a-claude-quota-source). Automatic uses the following rules.

- **Desktop** — YUsage reads `lastKnownAccountUuid` and `lastActiveOrgUuid` from `~/Library/Application Support/Claude/config.json`. No CLI is required. The usage URL in the code identifies specific cache filenames for the organization. `plan-usage-history.json` can supply percentages for the same organization but cannot confirm resets alone.
- **CLI** — YUsage identifies the account and organization from the local environment or `oauthAccount` in `.claude.json`. The optional status line pipeline saves limits, reset times, capture time and a hashed identifier. It passes the original input downstream without saving it in the snapshot.
- **Both** — When profiles disagree, only the matching CLI snapshot is eligible. YUsage excludes Desktop cards, model details and history. If an older Desktop installation has no profile file, Automatic can use the CLI organization to locate its cache. Without a usable identity YUsage waits for a snapshot.

YUsage never launches Claude CLI, runs `/usage`, starts sessions or opens web pages to refresh Claude quota. Official clients manage their own connections. When enabled, Claude announcements come separately from [FxTwitter and GitHub](../README.en.md#reset-data-sources) without Claude credentials. Turn off public feeds in settings to stop those checks.

## Update YUsage

Click **Check for Updates** at the bottom of the main window’s sidebar to query [the latest stable release on GitHub](https://github.com/userydev/yusage/releases/latest) anonymously. YUsage checks only on request and skips update requests entirely when launched with `--offline`.

If a newer version is available, you can download the DMG. YUsage checks the file size and SHA-256 digest against GitHub’s release metadata. These checks confirm file integrity but cannot verify the publisher’s identity. Open the disk image when ready, quit the old app, drag YUsage to Applications and choose Replace. YUsage never replaces itself automatically. Update the [Chrome extension](chrome.en.md) separately.

## Details and polling

In **Quota Overview**, click an agent name with a chevron to expand details without sending a request. Claude shows model limits, usage mix, pace and extra usage. Codex shows plan and availability. Grok and Cursor show metered spend. Antigravity lists all model groups. Matching Google AI credit values appear once with separate timestamps. The app does not assume the accounts match.

**Claude personal quota stays offline.** Automatic prefers Desktop cache up to 15 minutes old, then CLI status line snapshots up to 30 minutes old, then recent Desktop history. Single-source modes skip the other source. Quota and cards retain their original timestamps. If all eligible readings are stale, YUsage shows the most recent one with its time. Missing or incompatible cache files never trigger a network request.

In **Quota Overview**, hover over a refresh button to preview commands, API requests or file paths. Select the method to see the steps and copy commands or paths. Hover over the agent name for the actual source and reading time. **Refresh quota** checks just that agent, even when its client is closed. It requires a valid sign-in, respects rate limits and leaves monitoring settings unchanged. For Claude, **Refresh locally** only rereads the Desktop cache, Claude Code Status Line snapshot and Desktop usage history. “No new data” leaves the original reading time intact.

**Automatic refresh** waits 10 minutes after each quota check round. Claude reads local files only. Claude Code triggers snapshot capture when its Status Line updates. The Gemini extension runs independently. Other agents reuse cached readings. Foreground apps and recognized CLI processes normally refresh every 10 minutes. Background apps wait at least 15 minutes, typically until the 20-minute mark. Closed clients pause until a known reset or a manual refresh. Detected rate limits delay retries for 15 to 120 minutes, including manual checks.

**Menu bar updates** run independently of quota checks. Follow Apps responds to system changes in the running app list. An idle menu updates once a minute. A scheduled announcement, animation, agent rotation (12 seconds), or quota rotation (5 seconds) can update it sooner. These display changes do not trigger network requests. The menu and monitoring stay active when you close the main window.

## Alert rules and exceptions

System permission, monitoring, public subscriptions and per-agent alerts are separate controls. Public feeds start enabled. Periodic alerts start disabled. After granting permission, use **Send Test Notification** under the main window’s gear to check delivery.

- Each eligible row has periodic and public switches. Codex and Claude Code also have **Personal reset card arrivals**, including scheduled cards reported by the account. On upgrade, the old mute choice initializes this switch. Later changes are independent.
- First readings and account changes establish an inventory baseline. An increase can trigger an arrival. Ordinary Codex credits and the Antigravity `/credits` balance are separate values.
- A reset requires comparable readings for the account, an elapsed window, a later deadline and restored quota. Claude Desktop history only supplements the readings. Gemini snapshots from the extension, a panel or manual import cannot establish account continuity, so Gemini displays quotas and reset times without periodic notifications. OpenCode only reports configuration.
- Cursor and Grok Build share a login, readings and alert preferences. Flow may include Google AI credits. Do not add them together.

## Local storage

YUsage stores settings, quota history and messages in `settings.json`, `quota.json` and `credits.json` under `~/Library/Application Support/YUsage/`. Set `YUSAGE_DATA_DIR` for isolated tests. Upgrades preserve an older usage index. Heatmaps compare adjacent readings in the same account and window. The public app does not scan conversation logs.

`--offline` affects the desktop app only. The Chrome extension can run independently. Turning off Gemini monitoring pauses it before the next batch of requests.

[Chrome network and storage](chrome.en.md) · [Reset feed](feed.en.md) · [Quota providers](../Sources/YUsageCore/LocalProviders.swift) · [Reset detection](../Sources/YUsageCore/QuotaMonitoring.swift)
