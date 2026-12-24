import SwiftUI
import YUsageCore

struct UsageGuideControls: View {
    let locale: AppLocale
    let sections: [GuideSection]
    let topics: [UsageTopic]
    @Binding var category: String?
    @Binding var query: String
    @Binding var expanded: Set<String>
    @State private var about = false

    private var allExpanded: Bool { !topics.isEmpty && topics.allSatisfy { expanded.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Text(locale.text("用量与权益")).font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader).fixedSize()
                Text(String(topics.count)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Button { about.toggle() } label: {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(locale.text("关于用量与权益"))
                .help(locale.text("资料核对 %@", UsageGuide.reviewed))
                .popover(isPresented: $about) {
                    Text(locale.text("资料核对 %@ · 权益因账号和地区而异，余额与费用请以官网为准。", UsageGuide.reviewed))
                        .frame(width: 248, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true).padding(14)
                }
                Spacer(minLength: 0)
                categories
                search.frame(minWidth: 122, maxWidth: 230)
                expandButton
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            Divider()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var categories: some View {
        let selected = sections.first { $0.id == category }
        let title = selected?.title(locale) ?? locale.text("全部分类")
        return Menu {
            Picker(locale.text("按分类筛选"), selection: $category) {
                Text(locale.text("全部分类")).tag(String?.none)
                ForEach(sections) { section in
                    Label(section.title(locale), systemImage: section.symbol).tag(Optional(section.id))
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                Text(title).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.callout).foregroundStyle(selected == nil ? Color.primary : Color.accentColor)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(minWidth: 88, maxWidth: 178, alignment: .trailing)
        .accessibilityLabel(locale.text("按分类筛选")).accessibilityValue(title)
        .help(title)
    }

    private var search: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(locale.text("搜索套餐、功能或权益")))
                .labelsHidden().textFieldStyle(.plain)
                .accessibilityLabel(locale.text("搜索套餐、功能或权益"))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(locale.text("清除搜索"))
            }
        }
        .font(.callout)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
    }

    private var expandButton: some View {
        let title = locale.text(allExpanded ? "收起全部" : "展开全部")
        return Button {
            if allExpanded { expanded.subtract(topics.map(\.id)) }
            else { expanded.formUnion(topics.map(\.id)) }
        } label: {
            Image(systemName: allExpanded ? "arrow.down.and.line.horizontal.and.arrow.up" : "arrow.up.and.line.horizontal.and.arrow.down")
                .frame(width: 22, height: 24).contentShape(Rectangle())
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
    var overview = false

    var body: some View {
        let hasLocal = section.topics.contains { $0.source.isLocal }
        VStack(alignment: .leading, spacing: 0) {
            if !overview {
                HStack(spacing: 8) {
                    Image(systemName: section.symbol).foregroundStyle(ink)
                        .frame(width: 18).accessibilityHidden(true)
                    Text(verbatim: section.title(store.locale)).accessibilityAddTraits(.isHeader)
                    Text(String(section.topics.count)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.bottom, 9)
            }

            VStack(spacing: 0) {
                ForEach(section.topics) { topic in
                    if topic.id != section.topics.first?.id {
                        Divider().padding(.leading, 30).padding(.trailing, 12).opacity(0.65)
                    }
                    UsageGuideRow(topic: topic, agent: agent, store: store, now: now, ink: ink, expanded: $expanded)
                }
            }
            .background(hasLocal ? ink.opacity(0.055) : Color.secondary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.horizontal, 20).padding(.top, overview ? 0 : 18)
    }
}

private struct UsageGuideRow: View {
    let topic: UsageTopic
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    let ink: Color
    @Binding var expanded: Set<String>
    @State private var hovered = false
    private var locale: AppLocale { store.locale }
    private var isOpen: Bool { expanded.contains(topic.id) }
    private var actionWidth: CGFloat { locale == .english ? 142 : 116 }
    private var linkColor: Color { agent == .opencode || agent == .copilot ? .accentColor : ink }

    var body: some View {
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        let inline = !isOpen && reading?.windows.isEmpty == true && reading?.values.count == 1
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                disclosure(reading, inline: inline)
                Link(destination: topic.url) {
                    HStack(spacing: 5) {
                        Text(verbatim: topic.action(locale)).multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.callout.weight(.medium)).foregroundStyle(linkColor)
                    .padding(.vertical, 6).contentShape(Rectangle())
                }
                .frame(width: actionWidth, alignment: .trailing)
                .help(topic.url.absoluteString)
                .accessibilityLabel(locale.text("打开官网查看%@", topic.title(locale)))
            }
            if let reading, !inline {
                values(reading).padding(.leading, 20).padding(.bottom, 12)
            }
            if isOpen {
                details.padding(.leading, 20).padding(.bottom, 14)
            }
        }
        .padding(.horizontal, 12)
        .background(ink.opacity(isOpen ? 0.055 : hovered ? 0.04 : 0))
        .onHover { hovered = $0 }
    }

    private func disclosure(_ reading: UsageGuideReading?, inline: Bool) -> some View {
        let name = topic.title(locale)
        let label = switch topic.source {
        case .plan: locale.text("套餐说明")
        case .web: locale.text("官网查看")
        default: locale.text(reading == nil ? "暂无读数" : "本机读数")
        }
        let symbol = switch topic.source {
        case .plan: "book"
        case .web: "globe"
        default: reading == nil ? "minus.circle" : "internaldrive"
        }
        return Button {
            if isOpen { expanded.remove(topic.id) } else { expanded.insert(topic.id) }
        } label: {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                    .foregroundStyle(isOpen ? ink : Color.secondary)
                let title = Text(verbatim: name).fontWeight(isOpen ? .semibold : .medium)
                    .fixedSize(horizontal: false, vertical: true)
                if let reading, let value = reading.values.first, inline {
                    let amount = Text(verbatim: value)
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(reading.stale ? Color.secondary : Color.primary)
                    let source = Text(origin(reading))
                        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) {
                            title.fixedSize()
                            source.fixedSize()
                            Spacer(minLength: 0)
                            amount.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            title
                            amount
                            source
                        }
                    }
                    .padding(.vertical, 7)
                } else {
                    title
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Image(systemName: symbol).frame(width: 13)
                        Text(label)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(reading?.stale == false ? ink : Color.secondary)
                    .fixedSize().frame(width: locale == .english ? 93 : 66, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .padding(.vertical, 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + " · " + label)
        .accessibilityValue(accessibilityState(inline ? reading : nil))
    }

    private func accessibilityState(_ reading: UsageGuideReading?) -> String {
        let state = locale.text(isOpen ? "已展开" : "已收起")
        guard let reading else { return state }
        return (reading.values + [origin(reading), state]).joined(separator: ", ")
    }

    private func origin(_ reading: UsageGuideReading) -> String {
        let stamp = PanelDate.stamp(reading.capturedAt, relativeTo: now)
        return reading.source + "  ·  " + locale.text(reading.stale ? "上次读数 %@" : "读数 %@", stamp)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            if topic.source == .windows, let quota = store.menuReading(for: agent),
               quota.claudeDetails != nil || quota.codexDetails != nil {
                QuotaDetailsView(reading: quota, locale: locale, now: now, showsGroups: false)
            }
            Text(verbatim: topic.detail(locale))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 650, alignment: .leading).textSelection(.enabled)
            if !topic.references.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { references }.fixedSize()
                    VStack(alignment: .leading, spacing: 6) { references }
                }
                .foregroundStyle(linkColor).font(.callout)
            }
        }
    }

    private var references: some View {
        ForEach(Array(topic.references.enumerated()), id: \.element) { index, url in
            let title = topic.references.count == 1 ? locale.text("官方来源") : locale.text("官方来源 %lld", index + 1)
            Link(destination: url) {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text")
                    Text(title + " · " + (url.host() ?? url.absoluteString))
                    Image(systemName: "arrow.up.right").font(.caption)
                }
            }
            .help(url.absoluteString)
        }
    }

    private func values(_ reading: UsageGuideReading) -> some View {
        let origin = Text(origin(reading))
            .font(.system(size: 11)).foregroundStyle(.secondary)
        let limit = isOpen ? reading.values.count : 2
        return VStack(alignment: .leading, spacing: 8) {
            if !reading.windows.isEmpty {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 28), count: min(2, reading.windows.count))
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(Array(reading.windows.prefix(limit).enumerated()), id: \.offset) { _, window in
                        meter(window, stale: reading.stale)
                    }
                }
                origin
            } else {
                let lines = ForEach(Array(reading.values.prefix(limit).enumerated()), id: \.offset) { _, value in
                    Text(verbatim: value).font(.system(size: 14, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        lines
                        origin
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 5) {
                        lines
                        origin
                    }
                }
            }
            if reading.values.count > limit {
                Text(locale.text("另有 %lld 项读数", reading.values.count - limit))
            }
        }
        .font(.callout).monospacedDigit()
        .foregroundStyle(reading.stale ? Color.secondary : Color.primary)
        .textSelection(.enabled)
    }

    private func meter(_ window: UsageGuideReading.Window, stale: Bool) -> some View {
        let reset = window.reset ?? locale.text("重置时间未知")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(window.label).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(window.amount).font(.system(size: 17, weight: .semibold)).fixedSize()
            }
            GeometryReader { geometry in
                Capsule().fill(ink.opacity(0.13))
                    .overlay(alignment: .leading) {
                        Capsule().fill(stale ? Color.secondary : ink)
                            .frame(width: geometry.size.width * window.remaining / 100)
                    }
            }
            .frame(height: 5)
            Text(reset).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([window.label, window.amount, reset].joined(separator: ", "))
    }
}
