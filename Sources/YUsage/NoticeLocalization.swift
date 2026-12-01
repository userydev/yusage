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
        return agent.name + (locale == .english && category != nil ? ": " : " ") + shortTitle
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

extension AppLocale {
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
        guard schedule(at: now) == .upcoming, let effectiveAt else { return nil }
        let minutes = max(1, Int(ceil(effectiveAt.timeIntervalSince(now) / 60)))
        let hours = minutes / 60
        let duration: String
        if minutes >= 180 { duration = locale.text("%lld 小时", Int((Double(minutes) / 60).rounded())) }
        else if hours > 0 { duration = locale.text("%lld 小时 %lld 分", hours, minutes % 60) }
        else { duration = locale.text("%lld 分钟", minutes) }
        return isApproximate && includeApproximation ? locale.text("约 %@", duration) : duration
    }

    func effectiveStamp(_ locale: AppLocale, at now: Date) -> String? {
        effectiveAt.map {
            let stamp = locale.newsStamp($0, now: now, approximate: isApproximate)
            guard isApproximate && locale == .simplifiedChinese else { return stamp }
            return locale.text("约%@", stamp)
        }
    }

    func summary(in locale: AppLocale, at now: Date) -> String {
        if let left = countdown(locale, at: now, includeApproximation: false), let stamp = effectiveStamp(locale, at: now) {
            return stamp + " · " + locale.text("还有 %@", left)
        }
        if schedule(at: now) == .elapsed { return locale.text("已过预计时间 · 以本机额度读数为准") }
        let detail = localizedScope(locale) ?? (publication == nil ? localizedBody(in: locale) : nil)
        let stamp = locale.newsStamp(publishedAt ?? observedAt, now: now)
        return [detail, publishedAt == nil ? locale.text("本机发现 %@", stamp) : stamp].compactMap { $0 }.joined(separator: " · ")
    }

    func sourceZoneStamp(_ locale: AppLocale, at now: Date) -> String? {
        guard let zone = sourceTimeZone, let date = effectiveAt else { return nil }
        let name = zone.identifier == "America/Los_Angeles" ? locale.text("太平洋时间")
            : zone.localizedName(for: .generic, locale: locale.foundation) ?? zone.identifier
        return locale.text("（%@ %@）", name, locale.newsStamp(date, now: now, zone: zone, relative: false))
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

    func metadata(_ locale: AppLocale, at now: Date, upcoming: Bool) -> String {
        let stamp = locale.newsStamp(publishedAt ?? observedAt, now: now)
        var parts: [String?] = []
        if let retraction { parts.append(localized(publication?.localizedRetraction, locale) ?? retraction) }
        else if !upcoming {
            if schedule(at: now) == .elapsed, let stamp = effectiveStamp(locale, at: now) {
                parts.append(locale.text("%@ 已过预计时间", stamp))
            }
            parts += [localizedScope(locale), localized(publication?.localizedNote, locale) ?? note.map { locale.text($0) }]
            if publication == nil { parts.append(localizedBody(in: locale)) }
        }
        parts += [author.map { $0.hasPrefix("GeminiReset") ? locale.text($0) : "@" + $0 }, channelName(locale),
                  locale.text(publishedAt == nil ? "本机发现 %@" : "发布 %@", stamp)]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}
