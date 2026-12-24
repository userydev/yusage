import SwiftUI
import YUsageCore

struct UsageGuideControls: View {
    let locale: AppLocale
    let sections: [GuideSection]
    let topics: [UsageTopic]
    @Binding var category: String?
    @Binding var query: String
    @Binding var expanded: Set<String>

    private var allExpanded: Bool { topics.allSatisfy { expanded.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    heading
                    categories
                    search.frame(minWidth: 195, maxWidth: 245)
                    expandButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack { heading; expandButton }
                    HStack { categories; search }
                }
            }
            Text(locale.text("资料核对 %@ · 权益因账号和地区而异，余额与费用请以官网为准。", UsageGuide.reviewed))
                .foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
            if topics.isEmpty {
                Text(locale.text("没有匹配的项目")).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Text(locale.text("用量与权益")).font(.headline).accessibilityAddTraits(.isHeader)
            Text(String(topics.count)).monospacedDigit().foregroundStyle(.secondary)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var categories: some View {
        Picker(locale.text("按分类筛选"), selection: $category) {
            Text(locale.text("全部分类")).tag(String?.none)
            ForEach(sections) { section in
                Text(section.title(locale)).tag(Optional(section.id))
            }
        }
        .labelsHidden().pickerStyle(.menu).controlSize(.small)
        .fixedSize()
        .accessibilityLabel(locale.text("按分类筛选"))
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
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
    }

    private var expandButton: some View {
        Button(locale.text(allExpanded && !topics.isEmpty ? "收起全部" : "展开全部")) {
            if allExpanded { expanded.subtract(topics.map(\.id)) }
            else { expanded.formUnion(topics.map(\.id)) }
        }
        .buttonStyle(.link).disabled(topics.isEmpty).fixedSize()
    }
}

struct UsageGuideRow: View {
    let topic: UsageTopic
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    @Binding var expanded: Set<String>
    private var locale: AppLocale { store.locale }
    private var isOpen: Bool { expanded.contains(topic.id) }

    var body: some View {
        let reading = UsageGuideReading.make(topic.source, for: agent, store: store, now: now)
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    disclosure(hasReading: reading != nil)
                    destination
                }
                VStack(alignment: .leading, spacing: 5) {
                    disclosure(hasReading: reading != nil)
                    destination.padding(.leading, 20)
                }
            }
            if let reading {
                values(reading).padding(.leading, 20)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 7) {
                    if topic.source == .windows, let quota = store.menuReading(for: agent),
                       quota.claudeDetails != nil || quota.codexDetails != nil {
                        QuotaDetailsView(reading: quota, locale: locale, now: now, showsGroups: false)
                    }
                    Text(verbatim: topic.detail(locale))
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    ForEach(Array(topic.references.enumerated()), id: \.element) { index, url in
                        let label = topic.references.count == 1 ? locale.text("官方来源") : locale.text("官方来源 %lld", index + 1)
                        Link(destination: url) {
                            Text(label + " · " + (url.host() ?? url.absoluteString)) + Text(" ") + Text(Image(systemName: "arrow.up.right"))
                        }
                        .font(.caption).help(url.absoluteString)
                    }
                }
                .padding(.leading, 20).padding(.bottom, 3)
            }
        }
        .padding(.vertical, 5)
    }

    private func disclosure(hasReading: Bool) -> some View {
        let name = topic.title(locale)
        let label = switch topic.source {
        case .plan: locale.text("套餐说明")
        case .web: locale.text("官网查看")
        default: locale.text(hasReading ? "本机读数" : "暂无读数")
        }
        return Button {
            if isOpen { expanded.remove(topic.id) } else { expanded.insert(topic.id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold)).frame(width: 12).foregroundStyle(.secondary)
                Text(verbatim: name).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Text(label).font(.caption)
                    .foregroundStyle(hasReading ? Color.accentColor : Color.secondary)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + " · " + label)
        .accessibilityValue(locale.text(isOpen ? "已展开" : "已收起"))
    }

    private var destination: some View {
        Link(destination: topic.url) {
            HStack(spacing: 4) {
                Text(verbatim: topic.action(locale))
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
            }
        }
        .font(.callout).help(topic.url.absoluteString)
        .accessibilityLabel(locale.text("打开官网查看%@", topic.title(locale)))
    }

    private func values(_ reading: UsageGuideReading) -> some View {
        let stamp = PanelDate.stamp(reading.capturedAt, relativeTo: now)
        let time = locale.text(reading.stale ? "上次读数 %@" : "读数 %@", stamp)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(reading.values.prefix(isOpen ? reading.values.count : 2).enumerated()), id: \.offset) { _, value in
                Text(verbatim: value).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !isOpen && reading.values.count > 2 {
                Text(locale.text("另有 %lld 项读数", reading.values.count - 2)).font(.caption)
            }
            Text(reading.source + "  ·  " + time)
                .font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .foregroundStyle(reading.stale ? Color.secondary : Color.primary)
        .textSelection(.enabled)
    }
}
