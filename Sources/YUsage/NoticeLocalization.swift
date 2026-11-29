import Foundation
import YUsageCore

extension UsageNotice {
    func localizedTitle(in locale: AppLocale, includesAgent: Bool = true) -> String {
        let prefix = agent.name + " "
        guard title.hasPrefix(prefix) else { return locale.text(title) }
        let subject = locale.text(String(title.dropFirst(prefix.count)))
        return includesAgent ? prefix + subject : subject
    }

    func localizedBody(in locale: AppLocale) -> String {
        if let publication {
            let source = publication.source
            let via = source.usesFxTwitter ? "FxTwitter" : locale.text(source.label)
            let accountTime = agent == .antigravity ? "个人额度以 /quota 为准" : "个人到账以账户库存为准"
            let time = publication.deliveryAt.map { locale.text("预计 %@", locale.noteDate($0)) }
                ?? publication.timing.map { locale.publicNoticeTiming($0) }
                ?? locale.text(publication.isAnnouncement ? "具体时间未公布" : accountTime)
            let scope = locale.publicNoticeScope(publication.scope ?? "适用范围未说明")
            return locale.text("@%@（%@） · %@ · %@", publication.author, via, scope, time)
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
            let name = locale.text(title)
            return expiresAt.map { locale.text("%@，到期 %@", name, locale.noteDate($0)) } ?? name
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
