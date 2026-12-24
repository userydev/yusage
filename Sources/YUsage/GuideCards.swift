import AppKit
import SwiftUI
import YUsageCore

/// The same surface is used by the quota summary, the category cards and the open directory.
struct GuideSurface: ViewModifier {
    @Environment(\.colorScheme) private var appearance
    var highlighted = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        content
            .background(appearance == .dark ? Color(red: 0.165, green: 0.173, blue: 0.192) : .white, in: shape)
            .overlay(shape.strokeBorder(highlighted ? Color.accentColor.opacity(0.48) : Color.secondary.opacity(0.12)))
            .shadow(color: .black.opacity(highlighted ? 0.07 : 0.035), radius: highlighted ? 5 : 2, y: 1)
    }
}

@MainActor
enum GuideArtwork {
    private static var images: [String: NSImage] = [:]

    static func image(named name: String) -> NSImage? {
        if let image = images[name] { return image }
        guard let url = AppResources.bundle?.url(forResource: name, withExtension: "svg", subdirectory: "GuideIcons") else {
            return nil
        }
        images[name] = NSImage(contentsOf: url)
        return images[name]
    }
}

struct GuideCategoryCards: View {
    let categories: [GuideCategory]
    let locale: AppLocale
    let width: CGFloat
    let choose: (GuideCategory) -> Void

    var body: some View {
        let columns = width < 455 ? 1 : 2
        let gap: CGFloat = width < 600 ? 11 : 14
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(Array(stride(from: 0, to: categories.count, by: columns)), id: \.self) { index in
                GridRow {
                    ForEach(categories[index...].prefix(columns)) { category in
                        CategoryCard(category: category, locale: locale, stacked: columns == 2 && width < 600,
                                     large: width >= 700, action: { choose(category) })
                    }
                }
            }
        }
    }
}

private struct CategoryCard: View {
    let category: GuideCategory
    let locale: AppLocale
    let stacked: Bool
    let large: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack { artwork; Spacer(); count }
                        description
                    }
                } else {
                    HStack(spacing: large ? 14 : 10) {
                        artwork
                        description
                        count
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, large ? 17 : 14)
            .padding(.vertical, stacked ? 12 : 14)
            .frame(maxWidth: .infinity, minHeight: stacked ? 108 : 98, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(GuideSurface(highlighted: hovering))
        .onHover { hovering = $0 }
        .accessibilityLabel(category.title(locale))
        .accessibilityValue(category.subtitle(locale) + " · " + locale.guideCount(category.count))
    }

    private var artwork: some View {
        let size: CGFloat = large ? 40 : 34
        return Group {
            if let icon = GuideArtwork.image(named: category.icon) {
                Image(nsImage: icon).renderingMode(.original).resizable().scaledToFit()
            } else {
                Image(systemName: category.sections.first?.symbol ?? "folder").font(.title).foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: category.title(locale)).font(.system(size: 15, weight: .semibold))
            Text(verbatim: category.subtitle(locale)).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var count: some View {
        HStack(spacing: 5) {
            Text(locale.guideCount(category.count)).monospacedDigit()
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium))
        }
        .font(.callout).foregroundStyle(hovering ? Color.accentColor : Color.secondary).fixedSize()
    }
}

struct GuideQuotaCard: View {
    let section: GuideSection
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    let width: CGFloat
    let open: (UsageTopic) -> Void
    private var locale: AppLocale { store.locale }

    var body: some View {
        let balances = section.topics.filter { $0.source != .windows }
        VStack(spacing: 0) {
            if let topic = section.topics.first(where: { $0.source == .windows }) {
                let reading = UsageGuideReading.make(.windows, for: agent, store: store, now: now)
                Button { open(topic) } label: {
                    if let reading {
                        meters(reading)
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: "gauge.with.dots.needle.0percent").font(.title2)
                            Text(locale.text("暂无额度读数"))
                            Spacer()
                            Text(topic.title(locale))
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .foregroundStyle(.secondary).padding(.vertical, 24).contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .help(reading?.origin(relativeTo: now, locale: locale) ?? topic.title(locale))
            }
            if !balances.isEmpty {
                Divider().opacity(0.7)
                HStack(spacing: 0) {
                    ForEach(balances) { topic in
                        if topic.id != balances.first?.id {
                            Divider().frame(height: 23).padding(.horizontal, width < 600 ? 10 : 16)
                        }
                        balance(topic, stacked: width < 635 || locale == .english && balances.count > 1)
                    }
                }
                .padding(.vertical, 16)
            }
        }
        .padding(.horizontal, width < 600 ? 18 : 23)
        .modifier(GuideSurface())
    }

    private func meters(_ reading: UsageGuideReading) -> some View {
        let visible = reading.summaryWindows
        let extra = reading.windows.count - visible.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: width < 600 ? 22 : 35) {
                ForEach(Array(visible.enumerated()), id: \.offset) { index, window in
                    GuideMeter(window: window, locale: locale, stale: reading.stale, secondary: index == 1)
                }
            }
            if let info = store.menuReading(for: agent)?.codexDetails,
               info.ordinaryUsageAllowed == false || info.spendControlReached == true {
                Label(locale.text(info.ordinaryUsageAllowed == false ? "订阅额度暂不可用" : "已达消费上限"),
                      systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
            }
            if extra > 0 {
                Label(locale.text("另有 %lld 项读数", extra), systemImage: "chevron.down")
                    .font(.callout).foregroundStyle(Color.accentColor)
            }
        }
        .padding(.vertical, 20).contentShape(Rectangle())
    }

    private func balance(_ topic: UsageTopic, stacked: Bool) -> some View {
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        let name = locale.text(topic.source.shortTitle)
        let origin = reading?.origin(relativeTo: now, locale: locale) ?? locale.text("暂无读数")
        let tooltip = topic.source == .google(.flow) ? origin + "\n" + locale.text("Flow 可能已包含 AI 点数，两项不能相加。") : origin
        let title = HStack(spacing: 6) {
            if !stacked {
                Image(systemName: topic.source.symbol).accessibilityHidden(true)
            }
            Text(name)
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        let amount = Text(reading?.summary ?? "—")
            .font(.system(size: 17, weight: .semibold)).monospacedDigit()
            .foregroundStyle(reading?.stale == false ? Color.primary : Color.secondary)
        return Button { open(topic) } label: {
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    if !stacked {
                        HStack(spacing: 6) {
                            title.fixedSize()
                            Spacer(minLength: 0)
                            amount.fixedSize()
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) { title; amount }
                }
                if let reading, reading.stale {
                    Text(locale.text("上次读数 %@", PanelDate.stamp(reading.capturedAt, relativeTo: now)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(([reading?.summary, origin].compactMap { $0 }).joined(separator: ", "))
        .help(tooltip)
    }
}

private extension UsageTopic.Source {
    var shortTitle: String {
        switch self {
        case .inventory: "重置卡"
        case .codexCredits: "积分余额"
        case .google(.ai): "AI 点数"
        case .google(.flow): "Flow 可用点数"
        case .google(.colab): "Colab 计算单元"
        case .balance: "Google AI 点数"
        case .claudeExtra: "额外消费"
        case .grokSpend: "按量付费"
        default: "本机读数"
        }
    }

    var symbol: String {
        switch self {
        case .inventory: "ticket"
        case .google(.flow): "film"
        case .google(.colab): "cpu"
        case .claudeExtra, .grokSpend: "creditcard"
        default: "circle.grid.2x2"
        }
    }
}

struct GuideMeter: View {
    let window: UsageGuideReading.Window
    let locale: AppLocale
    let stale: Bool
    let secondary: Bool
    var compact = false
    @Environment(\.colorScheme) private var appearance

    private var tint: Color {
        if stale { return .secondary }
        if secondary { return appearance == .dark ? Color(red: 0.67, green: 0.63, blue: 1) : Color(red: 0.45, green: 0.41, blue: 0.87) }
        return appearance == .dark ? Color(red: 0.51, green: 0.66, blue: 0.98) : Color(red: 0.28, green: 0.47, blue: 0.91)
    }

    var body: some View {
        let reset = window.reset ?? locale.text("重置时间未知")
        let number = window.remaining.formatted(.number.locale(locale.foundation).precision(.fractionLength(0...1)))
        let amount = HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(number).font(.system(size: compact ? 23 : 35, weight: .semibold)).monospacedDigit()
            Text("%").font(.system(size: compact ? 16 : 24, weight: .semibold))
        }
        .foregroundStyle(stale ? Color.secondary : Color.primary)
        let time = Text(reset).font(.system(size: 12)).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 5) {
            Text(window.caption).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    amount.fixedSize()
                    Spacer(minLength: 0)
                    time.fixedSize()
                }
                VStack(alignment: .leading, spacing: 3) { amount; time }
            }
            // Clip one continuous fill to a fixed number of pixels. Fractions stay proportional.
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Color.secondary.opacity(0.14)
                    tint.frame(width: geometry.size.width * window.remaining / 100)
                }
                .mask {
                    HStack(spacing: 2) {
                        ForEach(0..<25, id: \.self) { _ in RoundedRectangle(cornerRadius: 1.4) }
                    }
                }
            }
            .frame(height: 7).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([window.label, window.amount, reset].joined(separator: ", "))
    }
}
