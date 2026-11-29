import SwiftUI
import YUsageCore

struct MenuQuotaPanel: View {
    @ObservedObject var store: UsageStore
    let openWorkspace: () -> Void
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
            Button("打开 YUsage", action: openWorkspace)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .fixedSize()
    }

    private func value(_ remaining: Double?) -> some View {
        Text(remaining.map(formatQuotaPercent) ?? "—")
            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            .foregroundStyle(remaining == nil ? Color.secondary : Color.primary)
            .frame(width: 52, alignment: .trailing)
    }
}
