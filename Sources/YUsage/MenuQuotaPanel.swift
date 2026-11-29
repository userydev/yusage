import SwiftUI
import YUsageCore

struct MenuQuotaPanel: View {
    @ObservedObject var store: UsageStore
    let openWorkspace: () -> Void
    @State private var showsQuickSettings = false
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        let agents = store.activeAgents
        let groups = Dictionary(uniqueKeysWithValues: agents.compactMap { agent in
            store.group(for: agent).map { (agent, $0) }
        })
        let periods = QuotaPeriod.allCases.filter { period in groups.values.contains { $0.windows[period] != nil } }
        VStack {
            if agents.isEmpty {
                Text("暂无剩余额度").foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 8) {
                    GridRow {
                        Text("剩余额度")
                        if periods.isEmpty {
                            Text("—").frame(width: 52, alignment: .trailing)
                        }
                        ForEach(periods) { period in
                            Text(period.name).frame(width: 52, alignment: .trailing)
                        }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(agents) { agent in
                        GridRow {
                            HStack(spacing: 7) {
                                AgentMark(agent: agent).foregroundStyle(Color(nsColor: agent.ink(dark: appearance == .dark)))
                                    .frame(width: 15, height: 15).accessibilityHidden(true)
                                Text(agent.name).font(.system(size: 13, weight: .medium))
                            }
                            if periods.isEmpty {
                                value(nil).accessibilityLabel(agent.name + "，暂无额度")
                            }
                            ForEach(periods) { period in
                                let remaining = groups[agent]?.windows[period]?.remaining
                                value(remaining)
                                    .accessibilityLabel(agent.name + "，" + period.name +
                                        (remaining.map { "，剩余 " + formatQuotaPercent($0) } ?? "，暂无记录"))
                            }
                        }
                    }
                }
            }
            Divider()
            if showsQuickSettings {
                VStack(alignment: .leading, spacing: 8) {
                    MenuDisplaySettings(store: store)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(minWidth: 235, alignment: .leading)
                Divider()
            }
            footer
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .fixedSize()
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button(action: openWorkspace) {
                Image(systemName: "macwindow").frame(width: 20, height: 16)
            }
            .accessibilityLabel("打开主窗口")
            .help("打开主窗口")

            Button {
                showsQuickSettings.toggle()
            } label: {
                Image(systemName: "gearshape").frame(width: 20, height: 16)
            }
            .accessibilityLabel("快捷设置")
            .accessibilityValue(showsQuickSettings ? "已展开" : "已收起")
            .help("快捷设置")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func value(_ remaining: Double?) -> some View {
        Text(remaining.map(formatQuotaPercent) ?? "—")
            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            .foregroundStyle(remaining == nil ? Color.secondary : Color.primary)
            .frame(width: 52, alignment: .trailing)
    }
}

struct MenuDisplaySettings: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        Picker("菜单栏风格", selection: Binding(get: { store.settings.selectedMenuPalette }, set: store.setMenuPalette)) {
            ForEach(MenuPalette.allCases) { Text($0.name).tag($0) }
        }
        PixelShapePicker(store: store)
        Divider()
        Picker("菜单栏显示", selection: Binding(get: { store.settings.mode }, set: store.setMode)) {
            ForEach(MenuMode.allCases) { Text($0.name).tag($0) }
        }
        Menu("常驻 Agent") {
            ForEach(store.activeAgents) { agent in
                Button { store.togglePinned(agent) } label: {
                    Label(agent.name, systemImage: store.settings.pinned.contains(agent) ? "checkmark.square" : "square")
                }
            }
        }
    }
}
