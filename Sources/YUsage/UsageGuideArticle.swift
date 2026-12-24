import SwiftUI
import YUsageCore

/// A category opens as one article. The same text and destinations are used for search.
struct UsageGuideArticle: View {
    let results: UsageGuideResults
    let category: GuideCategory?
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    let width: CGFloat
    private var locale: AppLocale { store.locale }
    private var inset: CGFloat { width < 590 ? 18 : 24 }
    private var innerWidth: CGFloat { width - 2 * inset }
    private var gap: CGFloat { innerWidth >= 1060 ? 38 : 28 }

    var body: some View {
        if results.sections.isEmpty {
            ContentUnavailableView(locale.text("没有匹配的项目"), systemImage: "magnifyingglass")
                .padding(.vertical, 32).frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let category, !results.searching {
                    GuideArticleHeader(category: category, locale: locale, width: width, inset: inset)
                }
                ForEach(results.sections) { section in
                    chapter(section)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(locale.text("点击标题打开官网，右键查看参考资料。"))
                    Text(locale.text("资料核对 %@ · 权益因账号和地区而异，余额与费用请以官网为准。", UsageGuide.reviewed))
                }
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(inset)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(GuideSurface())
        }
    }

    private func chapter(_ section: GuideSection) -> some View {
        VStack(alignment: .leading, spacing: 23) {
            if results.searching || results.sections.count > 1 {
                HStack(spacing: 12) {
                    Text(verbatim: section.title(locale))
                        .font(.system(size: 17, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Rectangle().fill(.quaternary).frame(height: 1)
                }
            }
            ForEach(GuideArticleRow.rows(for: section, width: innerWidth)) { row in
                if let trailing = row.trailing {
                    let column = (innerWidth - gap) / 2
                    HStack(alignment: .top, spacing: gap) {
                        feature(row.leading, width: column)
                        feature(trailing, width: column)
                    }
                } else if let chart = row.leading.chart, innerWidth >= 550 {
                    HStack(alignment: .center, spacing: gap) {
                        feature(row.leading, width: (innerWidth - gap) / 2, inlineChart: false)
                        figure(chart)
                    }
                } else {
                    feature(row.leading, width: innerWidth)
                }
            }
        }
        .padding(.horizontal, inset)
        .padding(.top, 24).padding(.bottom, 6)
    }

    private func figure(_ chart: GuideComparison) -> some View {
        GuideFigure(chart: chart, locale: locale, tint: results.searching ? .blue : category?.articleTint ?? .blue)
    }

    private func feature(_ topic: UsageTopic, width: CGFloat, inlineChart: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            GuideArticleLink(topic: topic, locale: locale)
            if topic.source.isLocal {
                UsageTopicDetails(topic: topic, agent: agent, store: store, now: now, showsSources: false)
            } else if let visual = topic.visual {
                GuideVisualView(visual: visual, locale: locale, width: width)
            } else {
                Text(verbatim: topic.detail(locale))
                    .font(.system(size: 13)).foregroundStyle(.primary.opacity(0.78))
                    .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if inlineChart, let chart = topic.chart {
                    figure(chart).padding(.top, 3)
                }
            }
        }
        .frame(width: max(0, width), alignment: .topLeading)
    }
}

/// Keep related visuals together when two complete tables fit. Never squeeze a reading sheet into a narrow column.
struct GuideArticleRow: Identifiable {
    let leading: UsageTopic
    var trailing: UsageTopic?
    var id: String { leading.id }

    static func rows(for section: GuideSection, width: CGFloat) -> [Self] {
        var topics = section.topics
        if !topics.contains(where: { $0.source.isLocal }),
           let first = topics.firstIndex(where: { if case .table = $0.visual { true } else { false } })
                ?? topics.firstIndex(where: { $0.chart != nil || $0.visual != nil }) {
            topics.insert(topics.remove(at: first), at: 0)
        }
        let wide = width >= 1060
        if wide, !topics.contains(where: { $0.source.isLocal }) {
            let figures = topics.filter { $0.chart != nil }
            let visuals = topics.filter { $0.visual != nil }
            let notes = topics.filter { !$0.requiresFullWidth }
            topics = Array(visuals.prefix(1)) + figures + visuals.dropFirst() + notes
        }
        var rows = [Self]()
        for topic in topics {
            if let previous = rows.last, previous.trailing == nil,
               !topic.source.isLocal, !previous.leading.source.isLocal,
               wide || (width >= 550 && !topic.requiresFullWidth && !previous.leading.requiresFullWidth) {
                rows[rows.count - 1].trailing = topic
            } else {
                rows.append(Self(leading: topic))
            }
        }
        return rows
    }
}

private extension UsageTopic {
    var requiresFullWidth: Bool { source.isLocal || visual != nil || chart != nil }
}

private extension GuideCategory {
    var articleTint: Color {
        switch icon {
        case "gift", "folder", "coins": .orange
        case "coupon", "stack": .teal
        case "stars", "layers", "school": .purple
        default: .blue
        }
    }
}

private struct GuideArticleHeader: View {
    let category: GuideCategory
    let locale: AppLocale
    let width: CGFloat
    let inset: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: category.title(locale))
                        .font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(verbatim: category.subtitle(locale))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let image = GuideArtwork.image(named: category.icon) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: 48, height: 48).accessibilityHidden(true)
                }
            }
            HStack(alignment: .top, spacing: width >= 600 ? 18 : 10) {
                ForEach(Array(category.highlights.enumerated()), id: \.offset) { index, item in
                    if index > 0 { Divider().frame(height: 41) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: item.value(locale))
                            .font(.system(size: width >= 600 ? 19 : 16, weight: .semibold))
                        Text(verbatim: item.scope(locale))
                            .font(.system(size: 12)).lineSpacing(2).foregroundStyle(.primary.opacity(0.68))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, inset).padding(.vertical, 18)
        .background(LinearGradient(colors: [category.articleTint.opacity(0.045), category.articleTint.opacity(0.15)],
                                   startPoint: .bottomLeading, endPoint: .topTrailing),
                    in: UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
    }
}

/// The title is the primary official destination. Keep related documentation in its contextual menu.
private struct GuideArticleLink: View {
    let topic: UsageTopic
    let locale: AppLocale
    @State private var hovered = false

    var body: some View {
        let kind = locale.text(topic.source == .plan ? "套餐说明" : topic.source == .web ? "官网查看" : "本机读数")
        let symbol = topic.source == .plan ? "book.closed" : "arrow.up.right"
        Link(destination: topic.url) {
            HStack(spacing: 9) {
                GuideSymbol(icon: topic.icon)
                (Text(verbatim: topic.title(locale)) + Text(" ") +
                 Text(Image(systemName: symbol)).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(hovered ? Color.accentColor : .primary)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help([kind, topic.action(locale), topic.url.host() ?? ""].joined(separator: " · ")
                + (topic.references.isEmpty ? "" : "\n" + locale.text("右键标题查看官方来源")))
        .accessibilityLabel(locale.text("打开官网查看%@", topic.title(locale)))
        .accessibilityHint(kind)
        .contextMenu {
            Link(topic.action(locale), destination: topic.url)
            if !topic.references.isEmpty {
                Divider()
                ForEach(Array(topic.references.enumerated()), id: \.element) { index, url in
                    Link(locale.text("官方来源 %lld", index + 1) + " · " + (url.host() ?? url.absoluteString), destination: url)
                        .help(url.absoluteString)
                }
            }
        }
    }
}

/// An illustration of public terms. One linear scale per figure, with an explicit unit in its caption.
private struct GuideFigure: View {
    let chart: GuideComparison
    let locale: AppLocale
    let tint: Color

    var body: some View {
        let largest = chart.samples.map(\.value).max() ?? 0
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: chart.caption(locale))
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(Array(chart.samples.enumerated()), id: \.offset) { _, sample in
                    GridRow {
                        Text(verbatim: sample.label(locale)).foregroundStyle(.secondary).fixedSize()
                        GeometryReader { geometry in
                            let fraction = largest > 0 ? sample.value / largest : 0
                            ZStack(alignment: .leading) {
                                Capsule().fill(tint.opacity(0.12))
                                Capsule().fill(tint.gradient).frame(width: geometry.size.width * fraction)
                            }
                        }
                        .frame(height: 7).accessibilityHidden(true)
                        Text(sample.value.formatted(.number.locale(locale.foundation)))
                            .fontWeight(.semibold).monospacedDigit().fixedSize()
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: 12))
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.065), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
