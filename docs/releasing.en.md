# Release and verification

[简体中文](releasing.md) · English · [Back to YUsage](../README.en.md)

## Prepare the release

Release the public app from `main`. Check changes against the [product scope](product.en.md). Verify the worktree, remote and publishing account. Update the short version and increment the build in `scripts/Info.plist`. When the extension changes, update `ChromeExtension/manifest.json`, both guides and download names. Keep its ID and data paths stable.

Periodically review the bilingual text, card highlights, charts and links in [Guides](../Sources/YUsage/Guides) against official sources. After a full review, update `UsageGuide.reviewed` in [AgentUsageGuide.swift](../Sources/YUsage/AgentUsageGuide.swift). The guides ship with the app and require no separate deployment.

## Test and build

Use macOS, Swift 6, Xcode command line tools, Node.js and Python 3. Run these checks in a clean checkout of the candidate commit. The snapshot directory enables the UI screenshot tests.

```sh
export YUSAGE_SNAPSHOT_DIR="$(mktemp -d)"
swift test
node --test Tests/Chrome/*.test.mjs
bash Tests/push-reset.sh
.build/debug/YUsage --validate-feed resets.json
sh scripts/package-release.sh
```

The default build produces an ad-hoc signed universal app in a DMG, a Chrome ZIP and a SHA-256 file for both. Run `sh scripts/verify-release.sh <directory>` on the folder containing the printed DMG. This checks digests, disk image, signature, architectures, minimum system version, local Claude reads, Chrome messaging and ZIP contents. Installer testing requires an existing `/Applications/YUsage.app` and writes to a temporary home.

**Claude local checks** — `verify-release.sh` runs [verify-claude-local.sh](../scripts/verify-claude-local.sh) against the app in the DMG. The sandbox terminates the test process on attempted network access or child process creation. Isolated fixtures cover Desktop without a CLI, CLI only, Automatic, repeated reads, missing snapshots and account changes. Raw status line input must pass through unchanged. The saved snapshot must have mode `0600` and omit raw session and account identifiers. Also check cache parsing, account separation and wake tests. Record public feed availability separately.

**Developer ID distribution** — If a Developer ID Application identity and a notarytool Keychain profile are available, set both `YUSAGE_DEVELOPER_ID` (full certificate name) and `YUSAGE_NOTARY_PROFILE` (profile name) before packaging. The script enables the hardened runtime, signs the app and DMG, submits the image for notarization and staples the ticket. Failures stop packaging. Keep credentials out of the repository. [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

**Debug symbols** — Packaging strips local symbols from the executable inside the app before signing. SwiftPM keeps the original binary and `YUsage.dSYM` in the build directory. Before release, use `xcrun dwarfdump --uuid` to match the executable and dSYM for each architecture. Archive the matching dSYM by version for crash reports.

## Release checklist

- [ ] Inspect each agent’s quota steps and bilingual benefits directory offline. Test copying commands. Confirm that browsing guides and checking for updates in offline mode send no requests.
- [ ] Test a fresh browser download with normal download attributes. Check system prompts and first launch. Record actual coverage on Apple silicon, Intel and the oldest supported macOS.
- [ ] Upgrade a previous installation with fixture data. Compare language, pinned items, muted alerts, quota history, messages and the older index. Check that calendar, session and token analytics remain absent.
- [ ] Check five quota states, two appearances and both languages. Exercise independent periodic, public and arrival alerts, permission denial, reauthorization and test notifications.
- [ ] Load the extension in an isolated profile. Check pause, resume and rate limiting. Run `swift run YUsage --probe-public-feeds` for the five public sources. Replay individual source failures and validate the [curated sample](feed.en.md).
- [ ] Verify both READMEs, local links, images and versions. Use the releasing account’s GitHub noreply address for the commit and annotated tag. The `vX.Y.Z` tag must match the short version.
- [ ] Package and verify the exact commit. Upload the DMG, ZIP and checksums. Describe signing, notarization, preferences and extension reload steps in both languages. Download again and verify checksums, tag and remote `main`.
- [ ] Confirm the latest stable GitHub release includes `YUsage-vX.Y.Z-macOS.dmg`. Match the asset’s `size` and `digest` to the local file size and SHA-256. Verify that Check for Updates only offers newer versions and blocks opening a DMG that fails verification.
