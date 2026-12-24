import SwiftUI
import YUsageCore

struct UsageGuideControls: View {
    let locale: AppLocale
    let agentName: String
    let results: UsageGuideResults
    @Binding var category: GuideCategory?
    @Binding var query: String

    private var topics: [UsageTopic] { results.sections.flatMap(\.topics) }
    private var browsing: Bool { results.searching || category != nil }

    var body: some View {
        HStack(spacing: 9) {
            if browsing {
                let back = locale.text(results.searching && category != nil ? "返回分类" : "返回权益目录")
                Button {
                    if !results.searching { category = nil }
                    query = ""
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.left").font(.callout.weight(.semibold))
                        Text(results.searching ? back : agentName)
                    }
                    .font(.system(size: 14, weight: .medium))
                    .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(back).accessibilityLabel(back)
            } else {
                Text(locale.text("权益目录")).font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            if results.searching || !browsing {
                Text(locale.guideCount(topics.count))
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            Spacer(minLength: 0)
            search.frame(minWidth: 138, maxWidth: 188)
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

/// Local readings keep their detailed breakdowns and timestamps in the sheet and search.
struct UsageTopicDetails: View {
    let topic: UsageTopic
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    var showsSources = true
    private var locale: AppLocale { store.locale }

    var body: some View {
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        VStack(alignment: .leading, spacing: 11) {
            if let reading {
                VStack(alignment: .leading, spacing: 12) {
                    if !reading.windows.isEmpty {
                        meters(reading)
                    } else {
                        HStack(spacing: 12) {
                            GuideSymbol(icon: topic.icon, size: 37)
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(reading.values.enumerated()), id: \.offset) { index, value in
                                    Text(verbatim: value)
                                        .font(.system(size: index == 0 ? 18 : 13, weight: index == 0 ? .semibold : .regular))
                                        .monospacedDigit().fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                }
                            }
                            .foregroundStyle(reading.stale ? Color.secondary : Color.primary)
                        }
                    }
                    Label(reading.origin(relativeTo: now, locale: locale), systemImage: "clock")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if topic.source == .windows, let quota = store.menuReading(for: agent),
               quota.claudeDetails != nil || quota.codexDetails != nil {
                QuotaDetailsView(reading: quota, locale: locale, now: now, showsGroups: false)
            }
            Text(verbatim: topic.detail(locale))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 650, alignment: .leading).textSelection(.enabled)
            if showsSources {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { sources(reading) }.fixedSize()
                    VStack(alignment: .leading, spacing: 6) { sources(reading) }
                }
                .font(.callout)
            } else if reading == nil {
                Text(locale.text("暂无读数")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func meters(_ reading: UsageGuideReading) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 14) {
            ForEach(Array(stride(from: 0, to: reading.windows.count, by: 2)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + 2, reading.windows.count), id: \.self) { index in
                        GuideMeter(window: reading.windows[index], locale: locale,
                                   stale: reading.stale, secondary: !index.isMultiple(of: 2), compact: true)
                    }
                }
            }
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
