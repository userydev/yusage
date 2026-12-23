import AppKit
import UserNotifications
import XCTest
@testable import YUsageCore
@testable import YUsage

enum NewsFixture {
    static func time(_ local: String) -> Date {
        ISO8601DateFormatter().date(from: local + ":00+08:00")!
    }
    static let now = time("2026-12-01T23:00")
    static let due = time("2026-12-02T09:10")
    static let preview = "cx-global", reset = "ag-global", arrival = "cx-arrive"

    static func post(_ id: String, _ source: PublicResetSource, _ category: NoticeCategory,
                     _ local: String, _ url: String, _ quote: String, scope: String? = nil,
                     author: String = "thsottiaux", preview: Bool = false, withdrawn: Bool = false) -> UsageNotice {
        let agent = source.agent ?? .codex
        let published = time(local)
        let post = PublicCreditLead(source: source, sourceURL: URL(string: url)!, author: author,
            publishedAt: published, stage: preview ? .announced : .rollout, scope: scope,
            deliveryAt: preview ? time("2026-12-02T08:00") : nil, timing: nil, mirrorSignature: nil, legacyID: nil,
            agent: agent, category: category, quote: quote, approximate: preview,
            timeZone: preview ? TimeZone(identifier: "America/Los_Angeles") : nil,
            localizedScope: id == "cx-biz" ? ["zh-Hans": "Business 团队 · 12月31日前", "en": "Business teams · through Dec 31"] : nil,
            localizedRetraction: withdrawn ? ["zh-Hans": "YUsage 精选已撤回：这条是计费调整，不是重置",
                                              "en": "Withdrawn by YUsage Curated: this was a billing change."] : nil,
            calibrated: preview)
        return post.notice(id: id, observedAt: preview || id == reset ? now : published)
    }

    static let items: [UsageNotice] = [
        post(preview, .tibo, .quotaReset, "2026-12-01T14:13", "https://x.com/thsottiaux/status/2127647342405054646",
             "Global reset tomorrow around 4pm PST. We’re so back", preview: true),
        post(reset, .geminiReset, .quotaReset, "2026-12-01T14:19", "https://x.com/_mohansolo/status/2127648858826223888",
             "Resetting Gemini quota on AGY for all users 🚀", scope: "全部用户 · Gemini 模型", author: "_mohansolo"),
        post("ag-thanks", .geminiReset, .quotaReset, "2026-11-26T15:19", "https://geminireset.com/resets/2026-11-26/",
             "Thanksgiving reset for all Antigravity users", scope: "全部用户", author: "GeminiReset 整理"),
        post("cx-online", .tibo, .cardAnnouncement, "2026-11-26T15:26", "https://x.com/thsottiaux/status/2125853628250599730",
             "Banked reset is online", scope: "付费计划"),
        UsageNotice(id: arrival, agent: .codex, kind: .arrival, title: "Codex 重置卡到账", body: "",
                    observedAt: time("2026-11-26T16:02"), details: .grant(title: "重置卡", expiresAt: time("2026-12-26T16:02"))),
        post("cx-biz", .tibo, .cardAnnouncement, "2026-11-25T02:43", "https://x.com/thsottiaux/status/2125299248782778588",
             "a banked reset and fast mode at no extra charge through Dec 31", scope: "Business 团队 · 12月31日前"),
        post("cx-retract", .tibo, .quotaReset, "2026-11-26T10:50", "https://x.com/thsottiaux/status/2125784147889393806",
             "you will reach your limits 40% faster on GPT-6.2 Astra", withdrawn: true)
    ]

    static func ledger(_ state: String = "msgs-unread") throws -> CreditLedger {
        var items = Self.items
        var unread = [preview, reset]
        switch state {
        case "msgs-partial", "pop-partial", "quota-partial":
            items = [
                post(preview, .tibo, .quotaReset, "2026-12-01T14:13", Self.items[0].sourceURL!.absoluteString,
                     "We’ll reset quotas for Pro users tomorrow around 4pm PST.", scope: "Pro", preview: true),
                post(reset, .geminiReset, .quotaReset, "2026-12-01T14:19", Self.items[1].sourceURL!.absoluteString,
                     "We just reset Gemini quota for Ultra users.", scope: "Ultra", author: "_mohansolo")
            ]
        case "mb-read", "pop-upcoming-read": unread = []
        case "pop-empty", "msgs-empty": items = []; unread = []
        case "pop-local-item", "mb-card-unread":
            items = [UsageNotice(id: arrival, agent: .codex, kind: .arrival, title: "", body: "", observedAt: now,
                                 details: .grant(title: "重置卡", expiresAt: time("2026-12-26T16:02")))]
            unread = [arrival]
        case "pop-many": unread += ["ag-thanks", "cx-online", arrival]
        case "mb-rotate-unread": unread = [reset]
        case "msgs-retracted": items = items.filter { $0.retraction != nil }; unread = []
        default: break
        }
        let encoder = JSONEncoder()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(CreditLedger())) as? [String: Any])
        object["activity"] = try JSONSerialization.jsonObject(with: encoder.encode(items))
        object["unread"] = unread
        return try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func files() -> UsageFiles {
        UsageFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent("reset-news-" + UUID().uuidString))
    }
}

@MainActor
final class ResetNewsPresentationTests: XCTestCase {
    func testMessageSourceOutageUsesTheSelectedAgentsAvailableSources() {
        let now = NewsFixture.now
        let earlier = now.addingTimeInterval(-300)
        let x = PublicSourceStatus(source: .tibo, lastSuccess: earlier, lastFailure: now)
        let mirror = PublicSourceStatus(source: .tiboMirror, lastSuccess: now, lastFailure: earlier)
        let unavailableMirror = PublicSourceStatus(source: .tiboMirror, lastSuccess: nil, lastFailure: now)
        let claude = PublicSourceStatus(source: .claudeDevs, lastSuccess: nil, lastFailure: now)
        let curated = PublicSourceStatus(source: .curated, lastSuccess: now, lastFailure: nil)
        let statuses = [x, mirror, claude, curated]
        XCTAssertNil(MessageSourceOutage.current(in: statuses, selection: .codex))
        XCTAssertEqual(MessageSourceOutage.current(in: statuses, selection: nil), .agent(.claude))
        XCTAssertEqual(MessageSourceOutage.current(in: [x, unavailableMirror, curated], selection: .codex), .agent(.codex))
        XCTAssertEqual(MessageSourceOutage.current(in: [x, unavailableMirror, claude], selection: nil), .all)
        XCTAssertNil(MessageSourceOutage.current(in: [], selection: nil))
    }

    func testPopoverLimitsOnlyQuotaResetSummaries() {
        XCTAssertEqual(MenuQuotaPanel.summaryLineLimit(for: .quotaReset), 2)
        XCTAssertNil(MenuQuotaPanel.summaryLineLimit(for: .cardAnnouncement))
        XCTAssertNil(MenuQuotaPanel.summaryLineLimit(for: .cardArrival))
        XCTAssertNil(MenuQuotaPanel.summaryLineLimit(for: nil))
    }

    func testMarkAndHiddenAgentsInMenuModes() throws {
        let items = NewsFixture.items
        let news = MenuNews(alerts: Array(items.prefix(2)) + [items[4]])
        XCTAssertEqual(news.mark(for: .codex), .horn)
        XCTAssertEqual(news.mark(for: .antigravity), .horn)
        XCTAssertNil(news.mark(for: .claude))
        XCTAssertEqual(MenuNews(alerts: [items[4]]).mark(for: .codex), .ticket)
        var selection = MenuSelection()
        for mode: MenuMode in [.pinned, .events, .rotate] {
            let visible = selection.agents(mode: mode, pinned: [.codex, .claude], pendingEvent: .antigravity)
            XCTAssertNotNil(news.hiddenArrival(visible: visible))
            XCTAssertNil(MenuNews(alerts: items.filter { visible.contains($0.agent) }).hiddenArrival(visible: visible))
        }
        _ = selection.setFrontmost(bundleIdentifier: Agent.claude.desktopBundleIdentifier, now: NewsFixture.now)
        XCTAssertNotNil(news.hiddenArrival(visible: selection.agents(mode: .pinned, pinned: [.codex], pendingEvent: nil)))
        let ledger = try NewsFixture.ledger()
        XCTAssertTrue(ledger.alerting(at: NewsFixture.now.addingTimeInterval(4 * 86_400)).isEmpty)
    }

    func testTooltipAndPopover() throws {
        let now = NewsFixture.now
        let ledger = try NewsFixture.ledger()
        let alerts = ledger.alerting(at: now)
        XCTAssertEqual(MenuNews.tooltip(alerts, locale: .simplifiedChinese), "2 条未读：Codex 计划全员重置；Antigravity 全员额度已重置")
        XCTAssertEqual(MenuNews.tooltip(alerts, locale: .english), "2 unread: Codex: Global reset planned; Antigravity: Quota reset for all users")
        XCTAssertNil(MenuNews.tooltip([], locale: .english))
        let many = PopoverNews(ledger: try NewsFixture.ledger("pop-many"), now: now)
        XCTAssertEqual(many.candidates.count, 5)
        XCTAssertEqual(many.rows.count, 3)
        let read = try NewsFixture.ledger("pop-upcoming-read")
        XCTAssertEqual(PopoverNews(ledger: read, now: now).rows.count, 1)
        XCTAssertEqual(PopoverNews(ledger: read, now: now).unreadCount, 0)
        XCTAssertTrue(PopoverNews(ledger: read, now: now.addingTimeInterval(-86_400)).rows.isEmpty)
        XCTAssertTrue(PopoverNews(ledger: read, now: NewsFixture.due).rows.isEmpty)
    }

    func testPartialPlanTitlesAcrossMessagesAndNotifications() throws {
        for item in try NewsFixture.ledger("msgs-partial").activity {
            for (locale, prefix, short) in [
                (AppLocale.simplifiedChinese, item.agent.name + " ", item.isPreview ? "计划重置部分用户额度" : "部分用户额度已重置"),
                (.english, item.agent.name + ": ", item.isPreview ? "Quota reset planned for some plans" : "Quota reset for some plans")
            ] {
                XCTAssertEqual(item.localizedTitle(in: locale, includesAgent: false), short)
                XCTAssertEqual(item.localizedTitle(in: locale), prefix + short)
                XCTAssertTrue(NewsNotification.content(item, locale: locale, now: NewsFixture.now).body.hasPrefix(prefix + short + " · "))
            }
        }
    }

    func testAnimationFramesReuseMenuNewsUntilLedgerOrClockChanges() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try files.write(NewsFixture.ledger(), to: "credits.json")
        let store = UsageStore(files: files)
        let now = NewsFixture.now
        let first = store.menuNews(at: now)
        for frame in 1...30 {
            XCTAssertTrue(first === store.menuNews(at: now.addingTimeInterval(Double(frame) / 15)))
        }
        XCTAssertFalse(first === store.menuNews(at: now.addingTimeInterval(60)))
        store.markRead(id: NewsFixture.preview)
        let refreshed = store.menuNews(at: now)
        XCTAssertFalse(first === refreshed)
        XCTAssertEqual(refreshed.news.alerts.map(\.id), [NewsFixture.reset])
        XCTAssertNotEqual(first.tooltip, refreshed.tooltip)
    }

    func testHiddenAgentDotAnimatesIndependentlyOfStatusImage() {
        let now = NewsFixture.now
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 48, height: 22))
        let image = NSImage(size: .init(width: 40, height: 22))
        button.image = image
        let dot = MenuNewsDot()
        dot.update(button: button, arrival: now, now: now, motion: true, dark: false)
        let began = dot.layer?.animation(forKey: "arrival")?.beginTime
        XCTAssertNotNil(began)
        dot.update(button: button, arrival: now, now: now.addingTimeInterval(1), motion: true, dark: true)
        XCTAssertEqual(dot.layer?.animation(forKey: "arrival")?.beginTime, began)
        XCTAssertTrue(button.image === image)
        XCTAssertNil(dot.hitTest(.zero))
        dot.update(button: button, arrival: now, now: now, motion: false, dark: false)
        XCTAssertNil(dot.layer?.animation(forKey: "arrival"))
        XCTAssertFalse(dot.isHidden)
        dot.update(button: button, arrival: nil, now: now, motion: true, dark: false)
        XCTAssertTrue(dot.isHidden)
    }

    func testExpiredUnreadIsClearedOnOfflineLaunch() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let old = Date.now.addingTimeInterval(-91 * 86400)
        let notice = UsageNotice(id: "old", agent: .codex, kind: .arrival, title: "Old", body: "", observedAt: old)
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(CreditLedger())) as? [String: Any])
        data["activity"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([notice]))
        data["unread"] = [notice.id]
        let ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: data))
        try files.write(ledger, to: "credits.json")
        var settings = UsageSettings()
        settings.publicFeeds = false
        try files.write(settings, to: "settings.json")
        let store = UsageStore(files: files)
        XCTAssertTrue(store.credit.unread.isEmpty)
        let saved = try XCTUnwrap(files.read(CreditLedger.self, from: "credits.json"))
        XCTAssertTrue(saved.activity.isEmpty && saved.unread.isEmpty)
    }

    func testScopedReadAndPersistence() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try files.write(NewsFixture.ledger(), to: "credits.json")
        let store = UsageStore(files: files)
        store.markAllRead(agent: .codex)
        let reloaded = UsageStore(files: files)
        XCTAssertEqual(reloaded.credit.unread, [NewsFixture.reset])
        reloaded.markRead(id: NewsFixture.reset)
        XCTAssertTrue(UsageStore(files: files).credit.unread.isEmpty)
    }

    func testNotificationContentAndMenuCopy() {
        let locale = AppLocale.simplifiedChinese
        for item in [NewsFixture.items[0], NewsFixture.items[1], NewsFixture.items[4]] {
            let content = NewsNotification.content(item, locale: locale, now: NewsFixture.now)
            XCTAssertEqual(content.title, "YUsage")
            XCTAssertTrue(content.body.hasPrefix(item.localizedTitle(in: locale) + " · "))
            XCTAssertEqual(content.userInfo["noticeID"] as? String, item.id)
            XCTAssertEqual(content.userInfo["sourceURL"] as? String, item.sourceURL?.absoluteString)
            XCTAssertEqual(content.userInfo["agent"] as? String, item.agent.rawValue)
            XCTAssertEqual(content.categoryIdentifier, item.sourceURL != nil ? NewsNotification.category : "")
            if let quote = item.quote { XCTAssertTrue(content.body.hasSuffix("@"+item.author!+"："+quote)) }
        }
        let category = NewsNotification.actions(locale)
        XCTAssertEqual(category.identifier, NewsNotification.category)
        XCTAssertEqual(category.actions.map(\.identifier), [NewsNotification.openAction])
        XCTAssertEqual(category.actions.map(\.title), ["查看原帖"])
        XCTAssertEqual(NewsNotification.actions(.english).actions.first?.title, "View original post")
        XCTAssertEqual(AppLocale.english.text("周期重置提醒"), "Periodic reset alerts")
        XCTAssertEqual(AppLocale.english.text("公开重置消息通知"), "Public reset notifications")
        XCTAssertEqual(AppLocale.english.text("查看 %@ 消息", "Codex"), "View Codex messages")
        XCTAssertNotEqual(AppLocale.english.text("Agent 管理…"), "Agent 管理…")
    }

    func testOpeningOriginalAndLocalNoticesMarksOnlyTheClickedMessage() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try files.write(NewsFixture.ledger("pop-many"), to: "credits.json")
        let store = UsageStore(files: files)
        var openedURL: URL?
        var openedAgent: Agent?
        store.openMessages = { openedAgent = $0 }
        let post = NewsFixture.items[0]
        store.openNotice(id: post.id, agent: .codex) { openedURL = $0 }
        XCTAssertEqual(openedURL, post.sourceURL)
        XCTAssertNil(openedAgent)
        openedURL = nil
        for id in ["cx-retract", "merged-away"] {
            store.openNotice(id: id, agent: .codex) { openedURL = $0 }
            XCTAssertNil(openedURL)
            XCTAssertEqual(openedAgent, .codex)
        }
        let stale = UsageNotice(id: post.id, agent: post.agent, kind: .announcement, title: "", body: "",
                                observedAt: post.observedAt, sourceURL: URL(string: "https://openai.com/old"))
        store.openNotice(id: stale.id, agent: stale.agent) { openedURL = $0 }
        XCTAssertEqual(openedURL, post.sourceURL)
        store.openNotice(NewsFixture.items[4])
        XCTAssertEqual(openedAgent, .codex)
        XCTAssertEqual(UsageStore(files: files).credit.unread, [NewsFixture.reset, "ag-thanks", "cx-online"])
    }

    func testUpcomingCountdownAndSourceTime() {
        let item = NewsFixture.items[0]
        let near = NewsFixture.time("2026-12-02T05:24")
        XCTAssertEqual(item.countdown(.simplifiedChinese, at: near), "约 2 小时 36 分")
        XCTAssertEqual(item.countdown(.english, at: near), "about 2 hr 36 min")
        XCTAssertTrue(item.sourceZoneStamp(.english, at: near)?.contains("Pacific Time Dec 1 at 4:00") == true)
        XCTAssertNil(item.countdown(.english, at: NewsFixture.due))
    }

    func testAllThreeAlertTypesHandleNotificationPermission() async {
        final class Access: NotificationPermissionAccess {
            var status: NotificationPermission = .undetermined
            var requests = 0, settingsVisits = 0, checks = 0
            func permission() async -> NotificationPermission { checks += 1; return status }
            func authorize() async { requests += 1; status = .allowed }
            func openSettings() { settingsVisits += 1 }
        }

        let files = NewsFixture.files(), access = Access()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let store = UsageStore(files: files, permissionAccess: access)
        for kind in [NoticeKind.reset, .announcement, .arrival] {
            access.status = .undetermined
            let requests = access.requests, visits = access.settingsVisits
            await store.setAlerts(true, kind: kind, agent: .codex)?.value
            XCTAssertEqual(access.requests, requests + 1)
            XCTAssertEqual(store.notificationAuthorization, .allowed)
            XCTAssertEqual(access.settingsVisits, visits)
            let checks = access.checks
            await store.setAlerts(false, kind: kind, agent: .codex)?.value
            XCTAssertEqual(access.checks, checks)

            access.status = .denied
            await store.setAlerts(true, kind: kind, agent: .codex)?.value
            XCTAssertEqual(access.settingsVisits, visits + 1)
            XCTAssertEqual(access.requests, requests + 1)
            XCTAssertEqual(store.notificationAuthorization, .denied)
        }
        XCTAssertTrue(UsageStore(files: files).settings.resets.contains(.codex))
    }

    func testGrantCountDetectionAndExpiryAreDistinct() throws {
        let item = try XCTUnwrap(NewsFixture.ledger("pop-local-item").messages(at: NewsFixture.now).first)
        for (locale, count, detection, expiry): (AppLocale, String, String, String) in [
            (.simplifiedChinese, "到账 1 张", "本机发现 ", "到期 "),
            (.english, "1 card received", "Detected locally: ", "Expires ")
        ] {
            for text in [item.summary(in: locale, at: NewsFixture.now), item.metadata(locale, at: NewsFixture.now, upcoming: false)] {
                XCTAssertTrue(text.hasPrefix(count + " · " + expiry), text)
                XCTAssertTrue(text.contains(" · " + detection), text)
            }
        }
        XCTAssertEqual(NewsFixture.items[3].localizedTitle(in: .english), "Codex: Reset card announced")
        XCTAssertEqual(NewsFixture.items[3].localizedTitle(in: .english, includesAgent: false), "Reset card announced")
    }

    func testFeedsAndNotificationPermissionsAreIndependent() {
        var settings = UsageSettings()
        let notice = NewsFixture.items[0]
        XCTAssertEqual(settings.publicSubscriptions, Set(Agent.supportedAgents))
        XCTAssertTrue(settings.allowsNotification(notice, authorization: .allowed))
        XCTAssertFalse(settings.allowsNotification(notice, authorization: .denied))
        XCTAssertFalse(settings.allowsNotification(notice, authorization: .undetermined))
        settings.mutedPublicNotifications = [.codex]
        XCTAssertTrue(settings.publicSubscriptions.contains(.codex))
        XCTAssertFalse(settings.allowsNotification(notice, authorization: .allowed))
        let routine = UsageNotice(id: "routine", agent: .codex, kind: .reset, title: "", body: "", observedAt: NewsFixture.now)
        settings.resets = [.codex]
        XCTAssertTrue(settings.allowsNotification(routine, authorization: .allowed))
        settings.paused = [.codex]
        XCTAssertFalse(settings.publicSubscriptions.contains(.codex))
        XCTAssertTrue(settings.publicSubscriptions.contains(.cursor))
        XCTAssertFalse(settings.allowsNotification(routine, authorization: .allowed))
        settings.publicFeeds = false
        XCTAssertTrue(settings.publicSubscriptions.isEmpty)
    }

    func testCardArrivalsAndPublicAnnouncementsCanBeMutedIndependently() throws {
        let now = NewsFixture.now
        for agent in [Agent.codex, .claude] {
            var ledger = CreditLedger()
            func snapshot(_ count: Int, _ offset: TimeInterval, account: String = "fixture") -> CreditReading {
                CreditReading(agent: agent, source: "fixture", account: account, capturedAt: now.addingTimeInterval(offset),
                              value: .inventory(count: count, grants: nil))
            }
            XCTAssertTrue(ledger.record(snapshot(1, 0)).isEmpty)
            let arrival = try XCTUnwrap(ledger.record(snapshot(2, 60)).first)
            XCTAssertEqual(arrival.kind, .arrival)
            XCTAssertTrue(ledger.record(snapshot(2, 120)).isEmpty)
            XCTAssertTrue(ledger.record(snapshot(5, 180, account: "other")).isEmpty)
            let news = UsageNotice(id: "public", agent: agent, kind: .announcement, title: "", body: "", observedAt: now)
            let scheduled = UsageNotice(id: "card", agent: agent, kind: .announcement, title: "", body: "", observedAt: now,
                                        details: .scheduled(quantity: 1, startsAt: now.addingTimeInterval(120)))
            let reset = UsageNotice(id: "routine", agent: agent, kind: .reset, title: "", body: "", observedAt: now)
            var settings = UsageSettings()
            settings.mutedPublicNotifications = [agent]
            settings.resets = [agent]
            XCTAssertFalse(settings.allowsNotification(news, authorization: .allowed))
            XCTAssertTrue(settings.allowsNotification(reset, authorization: .allowed))
            settings.publicFeeds = false
            for personal in [arrival, scheduled] {
                XCTAssertTrue(settings.allowsNotification(personal, authorization: .allowed))
                XCTAssertFalse(settings.allowsNotification(personal, authorization: .denied))
                XCTAssertFalse(settings.allowsNotification(personal, authorization: .undetermined))
            }
            settings.setMonitoring(false, for: agent)
            XCTAssertFalse(settings.allowsNotification(arrival, authorization: .allowed))
            settings.setMonitoring(true, for: agent)
            settings.publicFeeds = true
            settings.mutedPublicNotifications = []
            settings.mutedArrivals = [agent]
            XCTAssertTrue(settings.allowsNotification(news, authorization: .allowed))
            XCTAssertTrue(settings.allowsNotification(reset, authorization: .allowed))
            XCTAssertFalse(settings.allowsNotification(arrival, authorization: .allowed))
            XCTAssertFalse(settings.allowsNotification(scheduled, authorization: .allowed))
        }
    }

    @MainActor
    func testArrivalMuteMigratesOnceAndSurvivesIndependentEdits() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try files.write(["mutedPublicNotifications": ["claude"], "resets": ["codex"]], to: "settings.json")
        let store = UsageStore(files: files, offline: true)
        XCTAssertEqual(store.settings.mutedArrivals, [.claude])
        store.setAlerts(false, kind: .announcement, agent: .codex)
        let updated = UsageStore(files: files, offline: true)
        XCTAssertTrue(updated.settings.arrivalNotificationsEnabled(.codex))
        XCTAssertFalse(updated.settings.arrivalNotificationsEnabled(.claude))
        updated.setAlerts(false, kind: .arrival, agent: .codex)
        let saved = try XCTUnwrap(files.read(UsageSettings.self, from: "settings.json"))
        XCTAssertEqual(saved.mutedArrivals, [.codex, .claude])
        XCTAssertEqual(saved.mutedPublicNotifications, [.claude, .codex])
        XCTAssertEqual(saved.resets, [.codex])
        let legacy = try JSONDecoder().decode(UsageSettings.self, from: Data(#"{"credits":["claude"]}"#.utf8))
        XCTAssertEqual(legacy.mutedArrivals, [.codex])
    }

    func testLegacySettingsPreserveSelectedPublicNotifications() throws {
        let json = #"{"shape":"bead","mode":"rotate","pinned":["claude"],"group":[],"resets":["cursor"],"credits":["codex"],"paused":["grok"],"language":"en","longContextThreshold":128000}"#
        let settings = try JSONDecoder().decode(UsageSettings.self, from: Data(json.utf8))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        XCTAssertNil(saved["credits"])
        XCTAssertTrue(settings.readsPublicFeeds)
        XCTAssertEqual(settings.mutedPublicNotifications, Set(Agent.allCases).subtracting([.codex]))
        for (input, expected) in [(#"{"credits":[]}"#, Set<Agent>()), ("{}", []),
                                  (#"{"credits":["codex"],"mutedPublicNotifications":[]}"#, []),
                                  (#"{"credits":["claude"],"mutedPublicNotifications":["cursor"]}"#, [.cursor])] {
            XCTAssertEqual(try JSONDecoder().decode(UsageSettings.self, from: Data(input.utf8)).mutedPublicNotifications, expected)
        }
        XCTAssertEqual(try JSONDecoder().decode(UsageSettings.self, from: JSONEncoder().encode(settings)).mutedPublicNotifications,
                       Set(Agent.allCases).subtracting([.codex]))
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let url = files.directory.appendingPathComponent("settings.json")
        try Data(json.utf8).write(to: url)
        XCTAssertEqual(UsageStore(files: files).settings.mutedPublicNotifications, Set(Agent.allCases).subtracting([.codex]))
        let migrated = try JSONDecoder().decode(UsageSettings.self, from: Data(contentsOf: url))
        XCTAssertFalse(migrated.migratedPublicNotifications)
        XCTAssertEqual(migrated.mutedPublicNotifications, Set(Agent.allCases).subtracting([.codex]))
        XCTAssertEqual(settings.resets, [.cursor])
        XCTAssertEqual(settings.paused, [.grok])
        XCTAssertEqual(settings.selectedLanguage, .english)
        XCTAssertEqual(settings.longContextThreshold, 128_000)
    }
}
