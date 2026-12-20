import Foundation
import YUsageCore

extension UsageNotice {
    func localizedTitle(in locale: AppLocale, includesAgent: Bool = true) -> String {
        let key: String
        switch category {
        case .quotaReset: key = publication?.quotaTitle ?? "全员额度已重置"
        case .cardAnnouncement: key = isPreview ? "重置卡发放预告" : "重置卡发放公告"
        case .cardArrival:
            if case .inventoryIncrease = details { key = "可用重置卡增加" }
            else { key = id.hasPrefix("inventory-") ? "可用重置卡增加" : "重置卡到账" }
        case nil:
            guard kind == .reset, id != "yusage-test-notification" else { return locale.text(title) }
            key = "额度已重置"
        }
        let shortTitle = locale.text(key)
        guard includesAgent else { return shortTitle }
        return agent.quotaOwner.name + (locale == .english && category != nil ? ": " : " ") + shortTitle
    }

    func localizedBody(in locale: AppLocale) -> String {
        if let publication {
            let timing = publication.timing.map { locale.publicNoticeTiming($0) }
            return [author.map { "@" + $0 }, channelName(locale), localizedScope(locale), timing ?? note.map { locale.text($0) }]
                .compactMap { $0 }.joined(separator: " · ")
        }
        switch details {
        case let .quotaReset(changes):
            let periods = changes.map { change in
                (change.group.map { locale.group($0) + " " } ?? "") + locale.period(change.period)
            }
            return locale.text("%@进入新周期", locale.list(periods))
        case let .scheduled(quantity, startsAt):
            return locale.text("账户显示 %@，%@ 起可用", locale.cardCount(quantity), locale.noteDate(startsAt))
        case let .grant(title, expiresAt):
            let received = locale.text("到账 %@", locale.cardCount(1))
            let name = title == "重置卡" || title.isEmpty ? nil : locale.text(title)
            return [received, name, expiresAt.map { locale.text("到期 %@", locale.noteDate($0)) }]
                .compactMap { $0 }.joined(separator: " · ")
        case let .inventoryIncrease(quantity):
            return locale.text("比上次多 %@，账户尚未返回完整明细", locale.cardCount(quantity))
        case let .announcement(title, opensAt, eligibility):
            return locale.text("%@ · %@ 起 · %@", title, locale.noteDate(opensAt), eligibility)
        case nil:
            return legacyBody(in: locale)
        }
    }

    private func legacyBody(in locale: AppLocale) -> String {
        guard locale == .english else { return body }
        // Notices saved before localization contain rendered text only.
        let resetSuffix = "进入新周期"
        if kind == .reset, body.hasSuffix(resetSuffix) {
            let periods = body.dropLast(resetSuffix.count).components(separatedBy: "、").map { name in
                guard let period = QuotaPeriod.allCases.first(where: { name.hasSuffix($0.name) }) else { return name }
                let group = String(name.dropLast(period.name.count)).trimmingCharacters(in: .whitespaces)
                return group.isEmpty ? locale.period(period) : locale.group(group) + " " + locale.period(period)
            }
            return locale.text("%@进入新周期", locale.list(periods))
        }
        if id.hasPrefix("scheduled-"), let match = body.wholeMatch(of: #/账户显示 (\d+) 张，(.+) 起可用/#),
           let quantity = Int(match.1) {
            return locale.text("账户显示 %@，%@ 起可用", locale.cardCount(quantity), String(match.2))
        }
        if id.hasPrefix("inventory-"), let match = body.wholeMatch(of: #/比上次多 (\d+) 张，账户尚未返回完整明细/#),
           let quantity = Int(match.1) {
            return locale.text("比上次多 %@，账户尚未返回完整明细", locale.cardCount(quantity))
        }
        if id.hasPrefix("grant-"), let expiry = body.range(of: "，到期 ", options: .backwards) {
            return locale.text("%@，到期 %@", locale.text(String(body[..<expiry.lowerBound])), String(body[expiry.upperBound...]))
        }
        if id.hasPrefix("offer-") {
            let parts = body.components(separatedBy: " · ")
            if parts.count == 3, parts[1].hasSuffix(" 起") {
                return locale.text("%@ · %@ 起 · %@", parts[0], String(parts[1].dropLast(2)), parts[2])
            }
        }
        return locale.text(body)
    }
}

private extension AppLocale {
    func publicNoticeScope(_ scope: String) -> String {
        scope.components(separatedBy: " · ").map { part in
            list(part.components(separatedBy: "、").map { text($0) })
        }.joined(separator: " · ")
    }

    func publicNoticeTiming(_ timing: String) -> String {
        for label in ["原帖时间", "使用截止"] {
            let prefix = label + " "
            if timing.hasPrefix(prefix) { return text(label + " %@", String(timing.dropFirst(prefix.count))) }
        }
        return text(timing)
    }
}

enum ResetStampStyle { case full, compact }

struct ResetStamp {
    let local: String
    var pacific = ""
    var text: String { local + pacific }
}

extension AppLocale {
    static let pacificZone = TimeZone(identifier: "America/Los_Angeles")!

    func resetStamp(_ date: Date, now: Date, style: ResetStampStyle, approximate: Bool = false,
                    systemZone: TimeZone = .current) -> ResetStamp {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = systemZone
        let formatter = DateFormatter()
        formatter.locale = foundation
        formatter.calendar = calendar
        formatter.timeZone = systemZone
        let clock = self == .english ? "h:mm a" : "HH:mm"
        formatter.dateFormat = clock
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
        let local: String
        if let days, (-1...1).contains(days) {
            let key = days == 0 ? "今天 %@" : (days == 1 ? "明天 %@" : "昨天 %@")
            local = text(key, formatter.string(from: date))
        } else {
            formatter.dateFormat = self == .english ? "MMM d, " + clock : "M月d日 " + clock
            local = formatter.string(from: date)
        }
        var stamp = ResetStamp(local: approximate ? text(self == .english ? "约 %@" : "约%@", local) : local)
        guard systemZone.secondsFromGMT(for: date) != Self.pacificZone.secondsFromGMT(for: date) else { return stamp }
        formatter.timeZone = Self.pacificZone
        let day = self == .english ? "MMM d, " : (style == .full ? "M月d日 " : "M/d ")
        formatter.dateFormat = day + clock
        stamp.pacific = text(style == .full ? "（太平洋时间 %@）" : " · 太平洋 %@", formatter.string(from: date))
        return stamp
    }

    func newsStamp(_ date: Date, now: Date, zone: TimeZone = NSTimeZone.default, relative: Bool = true, approximate: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
        let formatter = DateFormatter()
        formatter.locale = foundation
        formatter.timeZone = zone
        if approximate && self == .english {
            let day: String
            if let days, (-1...1).contains(days) {
                day = text(days == 0 ? "今天" : (days == 1 ? "明天" : "昨天"))
            } else {
                formatter.setLocalizedDateFormatFromTemplate("MMMd")
                day = formatter.string(from: date)
            }
            formatter.setLocalizedDateFormatFromTemplate("jmm")
            return text("%@约 %@", day, formatter.string(from: date))
        }
        if relative, let days, (-1...1).contains(days) {
            formatter.setLocalizedDateFormatFromTemplate("jmm")
            let key = days == 0 ? "今天 %@" : (days == 1 ? "明天 %@" : "昨天 %@")
            return text(key, formatter.string(from: date))
        }
        formatter.setLocalizedDateFormatFromTemplate("MMMdjmm")
        return formatter.string(from: date)
    }
}

extension UsageNotice {
    func localizedScope(_ locale: AppLocale) -> String? {
        if let s = localized(publication?.localizedScope, locale) { return s }
        return scope.map { locale.publicNoticeScope($0) }
    }

    private func localized(_ values: [String: String]?, _ locale: AppLocale) -> String? {
        values?[locale == .english ? "en" : "zh-Hans"]
    }

    func countdown(_ locale: AppLocale, at now: Date, includeApproximation: Bool = true) -> String? {
        guard !hasDeliveryDeadline, schedule(at: now) == .upcoming, let effectiveAt else { return nil }
        let minutes = max(1, Int(ceil(effectiveAt.timeIntervalSince(now) / 60)))
        let hours = minutes / 60
        let duration: String
        if minutes >= 180 { duration = locale.text("%lld 小时", Int((Double(minutes) / 60).rounded())) }
        else if hours > 0 { duration = locale.text("%lld 小时 %lld 分", hours, minutes % 60) }
        else { duration = locale.text("%lld 分钟", minutes) }
        return isApproximate && includeApproximation ? locale.text("约 %@", duration) : duration
    }

    func effectiveResetStamp(_ locale: AppLocale, at now: Date, style: ResetStampStyle,
                             systemZone: TimeZone = NSTimeZone.default) -> ResetStamp? {
        guard let effectiveAt else { return nil }
        if category == .quotaReset {
            let stamp = locale.resetStamp(effectiveAt, now: now, style: style, approximate: isApproximate, systemZone: systemZone)
            if hasDeliveryDeadline {
                return ResetStamp(local: locale.text("预计 %@ 前", stamp.local), pacific: stamp.pacific)
            }
            return stamp
        }
        let stamp = locale.newsStamp(effectiveAt, now: now, zone: systemZone, approximate: isApproximate)
        return ResetStamp(local: isApproximate && locale == .simplifiedChinese ? locale.text("约%@", stamp) : stamp)
    }

    private func inferenceNote(_ locale: AppLocale) -> String? {
        publication?.timeZoneInferred == true ? locale.text("按太平洋时间推测") : nil
    }

    func summary(in locale: AppLocale, at now: Date, style: ResetStampStyle = .compact,
                 systemZone: TimeZone = NSTimeZone.default) -> String {
        let assumed = inferenceNote(locale)
        if let stamp = effectiveResetStamp(locale, at: now, style: style, systemZone: systemZone) {
            if hasDeliveryDeadline, schedule(at: now) == .upcoming {
                return [stamp.text, localizedScope(locale), assumed].compactMap { $0 }.joined(separator: " · ")
            }
            if let left = countdown(locale, at: now, includeApproximation: false) {
                if category != .quotaReset { return stamp.text + " · " + locale.text("还有 %@", left) }
                let summary = locale.text("%@ · 还有 %@", stamp.text, left)
                return [summary, assumed].compactMap { $0 }.joined(separator: " · ")
            }
            if schedule(at: now) == .elapsed {
                let elapsed = locale.text("已过预计时间 · 以本机额度读数为准")
                return [category == .quotaReset ? stamp.text : nil, elapsed, assumed].compactMap { $0 }.joined(separator: " · ")
            }
        }
        let detail = localizedScope(locale) ?? (publication == nil ? localizedBody(in: locale) : nil)
        if category == .quotaReset, !isPreview, let date = effectiveAt ?? publishedAt {
            let stamp = locale.resetStamp(date, now: now, style: style, approximate: isApproximate, systemZone: systemZone)
            return [stamp.text, detail].compactMap { $0 }.joined(separator: " · ")
        }
        let stamp = locale.newsStamp(publishedAt ?? observedAt, now: now, zone: systemZone)
        return [detail, publishedAt == nil ? locale.text("本机发现 %@", stamp) : stamp].compactMap { $0 }.joined(separator: " · ")
    }

    // Standalone zone description retained for callers of the original API.
    func sourceZoneStamp(_ locale: AppLocale, at now: Date) -> String? {
        guard category == .quotaReset, let effectiveAt else { return nil }
        return locale.text("（%@ %@）", locale.text("太平洋时间"),
                           locale.newsStamp(effectiveAt, now: now, zone: AppLocale.pacificZone, relative: false))
    }

    private func channelName(_ locale: AppLocale) -> String? {
        let channelKey: String? = switch channel {
        case .x: "X"
        case .blueskyMirror: "Bluesky 镜像"
        case .geminiReset: "GeminiReset 收录"
        case .curated: "YUsage 精选"
        default: nil
        }
        return channelKey.map { locale.text($0) }
    }

    func metadata(_ locale: AppLocale, at now: Date, upcoming: Bool, systemZone: TimeZone = NSTimeZone.default) -> String {
        var stamp = locale.newsStamp(publishedAt ?? observedAt, now: now, zone: systemZone)
        var parts: [String?] = []
        if let retraction { parts.append(localized(publication?.localizedRetraction, locale) ?? retraction) }
        else if !upcoming {
            if let effective = effectiveResetStamp(locale, at: now, style: .full, systemZone: systemZone) {
                if schedule(at: now) == .elapsed {
                    parts.append(locale.text("%@ 已过预计时间", effective.text))
                } else if category == .quotaReset {
                    parts.append(effective.text)
                }
            } else if category == .quotaReset, !isPreview, let publishedAt {
                stamp = locale.resetStamp(publishedAt, now: now, style: .full, systemZone: systemZone).text
            }
            parts += [localizedScope(locale), localized(publication?.localizedNote, locale) ?? note.map { locale.text($0) }]
            if publication == nil { parts.append(localizedBody(in: locale)) }
        }
        parts += [inferenceNote(locale), author.map { $0.hasPrefix("GeminiReset") ? locale.text($0) : "@" + $0 }, channelName(locale),
                  locale.text(publishedAt == nil ? "本机发现 %@" : "发布 %@", stamp)]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}
