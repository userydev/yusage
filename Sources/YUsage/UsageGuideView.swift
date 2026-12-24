import SwiftUI
import YUsageCore

struct UsageGuideControls: View {
    let locale: AppLocale
    let results: UsageGuideResults
    @Binding var category: GuideCategory?
    @Binding var query: String
    @Binding var expanded: Set<String>

    private var topics: [UsageTopic] { results.sections.flatMap(\.topics) }
    private var browsing: Bool { results.searching || category != nil }
    private var title: String {
        results.searching ? locale.text("搜索结果") : category?.title(locale) ?? locale.text("权益目录")
    }

    var body: some View {
        HStack(spacing: 9) {
            if browsing {
                let back = locale.text(results.searching && category != nil ? "返回分类" : "返回权益目录")
                Button {
                    if !results.searching { category = nil }
                    query = ""
                } label: {
                    Image(systemName: "chevron.left").fontWeight(.semibold)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(back).accessibilityLabel(back)
            }
            Text(verbatim: title).font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
            Text(locale.guideCount(topics.count))
                .font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 0)
            search.frame(minWidth: 138, maxWidth: 188)
            if browsing { expandButton }
        }
        .padding(.vertical, 14)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(locale.text("搜索全部权益")))
                .labelsHidden().textFieldStyle(.plain)
                .accessibilityLabel(locale.text("搜索全部权益"))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(locale.text("清除搜索"))
            }
        }
        .font(.system(size: 12)).padding(.horizontal, 10).frame(height: 31)
        .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
    }

    private var expandButton: some View {
        let allExpanded = !topics.isEmpty && topics.allSatisfy { expanded.contains($0.id) }
        let title = locale.text(allExpanded ? "收起全部" : "展开全部")
        return Button {
            if allExpanded { expanded.subtract(topics.map(\.id)) }
            else { expanded.formUnion(topics.map(\.id)) }
        } label: {
            Image(systemName: allExpanded ? "arrow.down.and.line.horizontal.and.arrow.up" : "arrow.up.and.line.horizontal.and.arrow.down")
                .frame(width: 22, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(topics.isEmpty)
        .help(title).accessibilityLabel(title)
    }
}

struct UsageGuideGroup: View {
    let section: GuideSection
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    let ink: Color
    @Binding var expanded: Set<String>
    var showHeading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showHeading {
                Label(section.title(store.locale), systemImage: section.symbol)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader).padding(.leading, 4).padding(.bottom, 9)
            }
            VStack(spacing: 0) {
                ForEach(section.topics) { topic in
                    if topic.id != section.topics.first?.id { Divider().opacity(0.6) }
                    row(topic)
                }
            }
            .padding(.horizontal, 16)
            .modifier(GuideSurface())
        }
        .padding(.bottom, 18)
    }

    private func row(_ topic: UsageTopic) -> some View {
        let locale = store.locale
        let isOpen = expanded.contains(topic.id)
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    if isOpen { expanded.remove(topic.id) } else { expanded.insert(topic.id) }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                            .foregroundStyle(isOpen ? ink : Color.secondary)
                        Text(verbatim: topic.title(locale))
                            .fontWeight(isOpen ? .semibold : .medium)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 15).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(locale.text(isOpen ? "已展开" : "已收起"))
                GuideOfficialLink(topic: topic, locale: locale)
                    .frame(maxWidth: locale == .english ? 152 : 124, alignment: .trailing)
            }
            if isOpen {
                UsageTopicDetails(topic: topic, agent: agent, store: store, now: now)
                    .padding(.leading, 21).padding(.bottom, 17)
            } else if topic.source.isLocal {
                Text(reading?.values.prefix(2).joined(separator: "   ·   ") ?? locale.text("暂无读数"))
                    .foregroundStyle(.secondary).font(.callout).monospacedDigit()
                    .padding(.leading, 21).padding(.bottom, 12)
                    .help(reading?.origin(relativeTo: now, locale: locale) ?? locale.text("暂无读数"))
            }
        }
    }
}

struct GuideOfficialLink: View {
    let topic: UsageTopic
    let locale: AppLocale

    var body: some View {
        Link(destination: topic.url) {
            HStack(spacing: 5) {
                Text(verbatim: topic.action(locale)).multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
            }
            .font(.callout.weight(.medium)).foregroundStyle(Color.accentColor)
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .help(topic.url.absoluteString)
        .accessibilityLabel(locale.text("打开官网查看%@", topic.title(locale)))
    }
}

/// The reading sheet and search results use identical rules, sources and timestamps.
struct UsageTopicDetails: View {
    let topic: UsageTopic
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    private var locale: AppLocale { store.locale }

    var body: some View {
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        VStack(alignment: .leading, spacing: 11) {
            if let reading {
                ForEach(Array(reading.values.enumerated()), id: \.offset) { _, value in
                    Text(verbatim: value).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(reading.stale ? Color.secondary : Color.primary)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                Text(reading.origin(relativeTo: now, locale: locale)).font(.callout).foregroundStyle(.secondary)
            }
            if topic.source == .windows, let quota = store.menuReading(for: agent),
               quota.claudeDetails != nil || quota.codexDetails != nil {
                QuotaDetailsView(reading: quota, locale: locale, now: now, showsGroups: false)
            }
            Text(verbatim: topic.detail(locale))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 650, alignment: .leading).textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { sources(reading) }.fixedSize()
                VStack(alignment: .leading, spacing: 6) { sources(reading) }
            }
            .font(.callout)
        }
    }

    @ViewBuilder private func sources(_ reading: UsageGuideReading?) -> some View {
        let label = switch topic.source {
        case .plan: locale.text("套餐说明")
        case .web: locale.text("官网查看")
        default: locale.text(reading == nil ? "暂无读数" : "本机读数")
        }
        Text(label).foregroundStyle(.secondary)
        ForEach(Array(topic.references.enumerated()), id: \.element) { index, url in
            let title = topic.references.count == 1 ? locale.text("官方来源") : locale.text("官方来源 %lld", index + 1)
            Link(destination: url) {
                HStack(spacing: 4) {
                    Text(title + " · " + (url.host() ?? url.absoluteString))
                    Image(systemName: "arrow.up.right").font(.caption)
                }
            }
            .help(url.absoluteString)
        }
    }
}
