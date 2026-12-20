import AppKit
import SwiftUI
import YUsageCore

struct MenuDisplaySettings: View {
    @ObservedObject var store: UsageStore
    @Environment(\.colorScheme) private var appearance
    @State private var expandedExplanation: String?
    private var locale: AppLocale { store.locale }

    var body: some View {
        let glyphs = [Self.example(for: .codex)]
        VStack(alignment: .leading, spacing: 8) {
            choices("额度外框", MenuFrameShape.allCases, selected: store.settings.selectedMenuFrame,
                    name: \.name, select: store.setMenuFrame) { frame in
                image(glyphs, frame: frame, compact: true, period: .fiveHours)
            }
            choices("全局像素形状", PixelShape.allCases, selected: store.settings.shape,
                    name: \.name, select: store.setShape) { shape in
                PixelMark(shape: shape, color: .primary, size: 12)
            }
            choices("额度显示", MenuQuotaDisplay.allCases, selected: store.settings.menuQuotaDisplay,
                    name: \.name, select: store.setMenuQuotaDisplay) { display in
                image(glyphs, compact: true, period: display == .alternate ? .fiveHours : nil)
            }
            choices("菜单栏风格", MenuPalette.allCases, selected: store.settings.selectedMenuPalette,
                    name: \.name, select: store.setMenuPalette) { palette in
                image(glyphs, palette: palette, compact: true, period: .fiveHours)
            }
            choices("菜单栏显示", MenuMode.allCases, selected: store.settings.mode, columns: 1,
                    name: \.name, select: store.setMode, explanations: [
                        .pinned: "选中的 Agent 额度集中显示在一个 YUsage 菜单栏项里。受监控的 Agent 在前台时，优先显示它的额度。",
                        .followApps: Self.followAppsExplanation
                    ], preview: modePreview)
            Menu(locale.text("常驻 Agent")) {
                ForEach(store.activeAgents) { agent in
                    Button { store.togglePinned(agent) } label: {
                        Label(agent.name, systemImage: store.pinnedQuotaAgents.contains(agent) ? "checkmark.square" : "square")
                    }
                }
            }
            .fixedSize()
            .help(locale.text("Orca、T3 Code、cmux 或 YDouble 在前台时，菜单栏会显示选中的常驻额度。"))
            if store.settings.mode == .followApps && expandedExplanation != Self.followAppsExplanation {
                Text(locale.text("按住 ⌘ 将额度图标拖到对应应用图标右边"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            Picker(locale.text("产品语言"), selection: Binding(get: { store.settings.selectedLanguage }, set: store.setLanguage)) {
                ForEach(AppLanguage.allCases) { option in
                    Text(option.name(in: locale)).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func choices<Option: Identifiable & Hashable, Preview: View>(
        _ title: String, _ options: [Option], selected: Option, columns: Int? = nil,
        name: KeyPath<Option, String>, select: @escaping (Option) -> Void,
        explanations: [Option: String] = [:],
        @ViewBuilder preview: @escaping (Option) -> Preview
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(locale.text(title)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: columns ?? options.count), spacing: 5) {
                ForEach(options) { option in
                    let label = locale.text(option[keyPath: name])
                    let isSelected = option == selected
                    let border = isSelected ? Color.accentColor : Color.secondary.opacity(0.23)
                    let explanation = explanations[option]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Button { select(option) } label: {
                                HStack(spacing: 0) {
                                    Text(label).font(.caption2).lineLimit(1).minimumScaleFactor(0.85)
                                    Spacer(minLength: 6)
                                    preview(option).frame(height: 22).accessibilityHidden(true)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(isSelected ? Color.accentColor.opacity(0.10) : .clear,
                                            in: RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5).strokeBorder(border)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(label)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .help(label)
                            if let explanation {
                                explanationButton(explanation, label: label)
                            } else if !explanations.isEmpty {
                                Color.clear.frame(width: 22, height: 1).accessibilityHidden(true)
                            }
                        }
                        if let explanation, expandedExplanation == explanation {
                            Text(locale.text(explanation))
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 4)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(locale.text(title))
    }

    private func explanationButton(_ explanation: String, label: String) -> some View {
        let expanded = expandedExplanation == explanation
        let title = locale.text("关于 %@", label)
        return Button {
            expandedExplanation = expanded ? nil : explanation
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(expanded ? Color.accentColor : Color.secondary)
                .frame(width: 22, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(locale.text(expanded ? "已展开" : "已收起"))
    }

    private static let followAppsExplanation = """
        1. 选中「跟随应用」，打开要跟随的桌面应用，并在「Agent 管理」中确认已启用额度监控。
        2. 悬停在菜单栏的额度图标上，确认它对应哪个 Agent。
        3. 按住 ⌘，把额度图标拖到对应应用原有菜单栏图标的右侧，再松开。

        Cursor 和 Grok Bot 共用一个 Grok Build 额度图标。额度图标在对应应用全部退出后收起。
        """

    @ViewBuilder
    private func modePreview(_ mode: MenuMode) -> some View {
        let codex = Self.example(for: .codex)
        let claude = Self.example(for: .claude)
        let period: QuotaPeriod? = store.settings.menuQuotaDisplay == .alternate ? .fiveHours : nil
        switch mode {
        case .pinned: image([codex, claude], period: period)
        case .rotate: image([codex], period: period)
        case .events: image([Self.example(for: .claude, mark: .ticket)], period: period)
        case .followApps:
            HStack(spacing: 12) {
                followedApp(codex, period: period)
                followedApp(claude, period: period)
            }
        }
    }

    private func followedApp(_ glyph: MenuGlyph, period: QuotaPeriod?) -> some View {
        HStack(spacing: 2) {
            AgentMark(agent: glyph.agent).foregroundStyle(.primary).frame(width: 15, height: 15)
            image([glyph], compact: true, period: period)
        }
    }

    private func image(_ glyphs: [MenuGlyph], palette: MenuPalette? = nil, frame: MenuFrameShape? = nil,
                       compact: Bool = false, period: QuotaPeriod? = nil) -> Image {
        let icon = MenuGlyphImage.make(glyphs, palette: palette ?? store.settings.selectedMenuPalette,
                                      shape: store.settings.shape, frame: frame ?? store.settings.selectedMenuFrame,
                                      now: Self.exampleDate, dark: appearance == .dark, motion: false,
                                      compact: compact, preferredPeriod: period)
        return Image(nsImage: icon).renderingMode(.original)
    }

    private static let exampleDate = Date(timeIntervalSinceReferenceDate: 0)
    private static let exampleGroup: QuotaGroup = {
        let windows: [QuotaPeriod: QuotaWindow?] = [
            .fiveHours: QuotaWindow(used: 26, resetAt: exampleDate.addingTimeInterval(3 * 3_600)),
            .week: QuotaWindow(used: 48, resetAt: exampleDate.addingTimeInterval(5 * 86_400))
        ]
        return QuotaGroup(id: "preview", name: "", windows: windows.compactMapValues { $0 })
    }()

    private static func example(for agent: Agent, mark: NewsMark? = nil) -> MenuGlyph {
        MenuGlyph(agent: agent, group: exampleGroup, newsMark: mark, notice: nil)
    }
}

struct PublicFeedsToggle: View {
    @ObservedObject var store: UsageStore
    var body: some View {
        Toggle(store.locale.text("读取公开重置消息"), isOn: Binding(get: { store.settings.readsPublicFeeds }, set: store.setPublicFeeds))
    }
}

struct AppSettingsButton: View {
    @ObservedObject var store: UsageStore
    @State private var presented = false
    private var locale: AppLocale { store.locale }

    var body: some View {
        Button { presented.toggle() } label: {
            Image(systemName: "gearshape").frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(locale.text("显示与应用设置"))
        .accessibilityLabel(locale.text("显示与应用设置"))
        .popover(isPresented: $presented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                MenuDisplaySettings(store: store)
                PublicFeedsToggle(store: store)
                Divider()
                HStack {
                    Button(locale.text("发送测试通知")) { Task { await store.sendTestNotification() } }
                    Spacer()
                    Button(locale.text("退出 YUsage")) { NSApp.terminate(nil) }
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
            .frame(width: 355)
            .padding(13)
        }
    }
}
