# YUsage for Chrome

[简体中文](chrome.md) · English

The optional extension reads Gemini quotas, Google AI credits, Flow credits and Colab compute units every 10 minutes. Chrome must be running and signed in. The popup follows the Chrome interface language. The readings below are examples.

<img src="screenshots/chrome-en.png" width="356" alt="Chrome popup showing remaining Gemini quotas, three balances, timestamps and Refresh all">

## Install or update

1. Install the Mac app at `/Applications/YUsage.app`. Use **Chrome 120 or later**. Sign in to Google in **one** Chrome profile. The extension uses the default account. Multiple profiles write to the same local files.
2. Download `YUsage-Chrome-v1.1.2.zip` from the [v0.1.6 release](https://github.com/userydev/yusage/releases/tag/v0.1.6) and unzip it. In Terminal, change to the folder containing `scripts` and `ChromeExtension`. Run the command below.
3. Open `chrome://extensions/`. Enable **Developer mode**, click **Load unpacked** and select the folder printed by the installer. In the file dialog, press **⌘⇧G** to paste the path. Keep using that folder after deleting the download.
4. Open YUsage in Chrome and choose **Refresh all**. Confirm that the popup shows a recent time. In the Mac app, open **Quota Overview → Gemini → Read locally** to check the saved snapshot.

```sh
sh scripts/install-chrome.sh
```

**Updating from 1.1.1** — Run the new script, then click **Reload** on the existing YUsage card in Chrome. No need to uninstall it. The extension ID, permissions, local cache and per-user host stay the same. Updating the Mac app alone leaves the browser extension at its previous version.

## Network activity and privacy

**Closing YUsage or launching it with `--offline` leaves Chrome sync running.** Turn off Gemini monitoring under **Agent Management → Gemini**. The extension checks that setting before its next batch of requests. To stop the extension entirely, disable it in Chrome.

| Source | What the extension requests | What is stored |
| --- | --- | --- |
| [Gemini usage](https://gemini.google.com/usage) | The page’s `UsagePageQuery` | 5-hour and weekly usage, reset times and explicit AI credits |
| [Google One](https://one.google.com/ai/activity) | `GET /ai/activity?hl=en` | AI credit balance above the activity list |
| [Flow](https://flow.google.com/) | Home page, then a same-site read-only `nzlxg` request | Available credits and the next valid reset |
| [Colab](https://github.com/googlecolab/google-colab-cli/blob/main/src/colab_cli/client.py) | `GET /tun/m/ccu-info?authuser=0` | Available compute units from `currentBalance` |

**Flow can include Google AI credits. Do not add them together.** When Gemini and Google One both return AI credits, the newer reading wins. A failed check preserves the last value and its original time. A dash means there is no reading.

No open website or Accessibility permission is needed. The extension requests alarms, storage, native messaging and access to the Google hosts listed in its [manifest](../ChromeExtension/manifest.json). It reads the Gemini page and static resources as text if a query identifier changes. It does not inject page scripts, read browsing history, generate content or start a Colab runtime.

Chrome stores the query identifier, sync status and latest values. Native messaging sends only the source, numeric readings and times. The app writes `chrome-{gemini,ai,flow,colab}.json` under `~/Library/Application Support/YUsage/`. Page contents, cookies, access tokens and activity lists are not copied to the app. No local network listener is required.

## Troubleshooting and removal

- **No connection** — Check the Mac app path, rerun the script for the current user and reload the extension. The installed folder is `~/Library/Application Support/YUsage/ChromeExtension`.
- **Sign in again** — Check the default Google account. Automatic checks wait an hour after sign-in expires. Sleeping or quitting Chrome interrupts polling.
- **Rate limited** — Wait 20 to 120 minutes. Manual refresh also respects that delay. Otherwise allow at least 30 seconds between refreshes. Each source retries independently.
- **No reading** — A provider may have changed its response. Check the timestamp and compare it with the provider page before relying on a cached value.
- **Remove** — Remove YUsage in Chrome. The optional extension directory and `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/work.ydev.yusage.json` can then be removed separately. Keep the parent YUsage data directory to preserve history.
