import SwiftUI
import YUsageCore

struct UsageHeatScale {
    private let cuts: [Double]
    init(_ amounts: [Double]) {
        let nonzero = amounts.filter { $0 > 0 }.sorted()
        cuts = nonzero.isEmpty ? [] : (1...4).map { nonzero[$0 * nonzero.count / 5] }
    }
    func level(_ amount: Double) -> Int { amount > 0 ? 1 + cuts.filter { amount > $0 }.count : 0 }
}

enum ProjectTileKey: Hashable { case project(String), other }

struct ProjectGroup {
    let key: ProjectTileKey
    let share: UsageProjectShare
    var otherNames: [String] = []
    let level: Int

    static func make(_ projects: [UsageProjectShare], metric: UsageMetric) -> [Self] {
        let sorted = projects.filter { $0.amount.value(metric) > 0 }.sorted {
            let a = $0.amount.value(metric), b = $1.amount.value(metric)
            return a == b ? ($0.project ?? "") < ($1.project ?? "") : a > b
        }
        let named = sorted.filter { !($0.project ?? "").isEmpty }
        let top = named.prefix(10)
        let scale = UsageHeatScale(top.map { $0.amount.value(metric) })
        var groups = top.map { Self(key: .project($0.project ?? ""), share: $0, level: scale.level($0.amount.value(metric))) }
        let rest = named.dropFirst(10)
        if !rest.isEmpty {
            var combined = UsageProjectShare()
            for p in rest {
                combined.sessions += p.sessions
                combined.amount += p.amount
                for (a, v) in p.byAgent { combined.byAgent[a, default: UsageAmount()] += v }
            }
            groups.append(Self(key: .other, share: combined, otherNames: rest.compactMap(\.project), level: 0))
        }
        if let missing = sorted.first(where: { ($0.project ?? "").isEmpty }) {
            groups.append(Self(key: .project(""), share: missing, level: 0))
        }
        return groups.sorted { $0.share.amount.value(metric) > $1.share.amount.value(metric) }
    }
}

private struct ProjectTile {
    let key: ProjectTileKey
    let otherNames: [String]
    let label: String
    let value: Double
    let level: Int
    let amount: String
    let share: String
    let tip: String
    let mix: [(Agent, Double)]
}

extension UsageDashboard {
    private func projectTiles(_ report: DashboardReport) -> [ProjectTile] {
        let metric = metric
        let groups = ProjectGroup.make(report.projects, metric: metric)
        let shares = AnalysisFormat.shareLabels(groups.map { $0.share.amount.value(metric) })
        return groups.enumerated().map { i, group in
            let key = group.key, p = group.share, names = group.otherNames
            let value = p.amount.value(metric)
            let label = names.isEmpty ? projectName(p.project) : locale.text("其他 %lld 个项目", names.count)
            let second = amount(value) + " · " + shares[i]
            let mix = Agent.allCases.compactMap { a -> (Agent, Double)? in
                guard let part = p.byAgent[a]?.value(metric), part > 0 else { return nil }
                return (a, part / value)
            }
            let mixText = mix.map { $0.0.name + " " + pct($0.1) }.joined(separator: " · ")
            let extra = key == .project("") ? locale.text("这些 Agent 的日志里没有项目目录") : locale.list(names)
            let tip = [label, second, locale.text("%lld 个会话", p.sessions), mixText, extra].filter { !$0.isEmpty }.joined(separator: "\n")
            return ProjectTile(key: key, otherNames: names, label: label, value: value, level: group.level,
                               amount: amount(value), share: shares[i], tip: tip, mix: mix)
        }
    }

    private func projectColor(_ level: Int) -> Color {
        scheme == .light && level == 4 ? color(.codex).opacity(0.88) : heatColor(level)
    }

    func projects(_ report: DashboardReport, paired: Bool) -> some View {
        let tiles = projectTiles(report)
        let selected = analysis.expandedSession.map { $0.project ?? "" }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                heading("项目", locale.text("块越大、颜色越浓用得越多；点开会话时标出它的项目"))
                Spacer(minLength: 0)
                heatLegend(levels: 1...5, palette: projectColor)
            }
            if tiles.isEmpty { note(locale.text("没有用量。")) }
            else {
                ProjectMap(tiles: tiles, hovered: analysis.projectHover, selected: selected, filter: analysis.project,
                           badge: locale.text("所选会话"), heatColor: projectColor, agentColor: color) { key in
                    analysis.project = analysis.project == key ? nil : key
                }
                .frame(minHeight: paired ? 80 : 427, maxHeight: paired ? .infinity : 427)
            }
        }
    }
}

private struct ProjectMap: View {
    let tiles: [ProjectTile]
    let hovered: ProjectHover
    let selected: String?
    let filter: String?
    let badge: String
    let heatColor: (Int) -> Color
    let agentColor: (Agent) -> Color
    let applyFilter: (String) -> Void

    private func key(for project: String?) -> ProjectTileKey? {
        guard let project else { return nil }
        let key = ProjectTileKey.project(project)
        if tiles.contains(where: { $0.key == key }) { return key }
        return tiles.first { $0.key == .other && $0.otherNames.contains(project) }?.key
    }

    var body: some View {
        let current = key(for: selected), hover = key(for: hovered.project)
        GeometryReader { geo in
            let boxes = projectRects(weights: tiles.map(\.value), size: geo.size)
            ZStack(alignment: .topLeading) {
                ForEach(tiles.indices, id: \.self) { i in
                    let tile = tiles[i], box = boxes[i]
                    let rect = CGRect(x: box.minX + 1, y: box.minY + 1, width: max(0, box.width - 2), height: max(0, box.height - 2))
                    let active = current == tile.key
                    let face = tileFace(tile, size: rect.size, active: active)
                        .overlay {
                            let filtered = filter.map { ProjectTileKey.project($0) == tile.key } ?? false
                            if active || hover == tile.key || filtered {
                                RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: active || hover == tile.key ? 2 : 1.5)
                            }
                        }
                    Group {
                        if case .project(let key) = tile.key {
                            Button { applyFilter(key) } label: { face }.buttonStyle(.plain)
                        } else { face }
                    }
                    .usageHoverHelp(tile.tip).accessibilityLabel(tile.tip + (active ? " · " + badge : ""))
                    .offset(x: rect.minX, y: rect.minY)
                }
            }
        }
    }

    @Environment(\.colorScheme) private var scheme
    private var secondaryInk: Color { scheme == .dark ? Color(white: 0.86) : Color(white: 0.24) }

    private func tileFace(_ tile: ProjectTile, size: CGSize, active: Bool) -> some View {
        let ink: Color = tile.level >= 4 ? .white : tile.level == 0 ? secondaryInk : .primary
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(tile.level == 0 ? Color.secondary.opacity(0.08) : heatColor(tile.level))
            VStack(alignment: .leading, spacing: 2) {
                if size.width > 52 && size.height > 26 {
                    Text(tile.label).layoutPriority(1).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ink)
                }
                if size.width > 64 && size.height > 36 {
                    ViewThatFits(in: [.horizontal, .vertical]) {
                        Text(tile.amount + " · " + tile.share).fixedSize()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tile.amount)
                            Text(tile.share)
                        }.fixedSize()
                        Text(tile.amount).fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }.font(.system(size: 10.5)).foregroundStyle(tile.level >= 4 ? .white : secondaryInk)
                }
            }.lineLimit(1).padding(.horizontal, 6).padding(.top, active && size.width < 135 ? 20 : 5)
                .padding(.bottom, 5).frame(width: size.width, height: size.height, alignment: .topLeading)
            HStack(spacing: 0) {
                ForEach(tile.mix, id: \.0) { agent, fraction in agentColor(agent).frame(width: size.width * fraction) }
            }.frame(height: 4).frame(maxHeight: .infinity, alignment: .bottom)
        }
        .overlay(alignment: .topTrailing) {
            if active {
                Text(badge).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(.white).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule()).padding(3)
            }
        }
        .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
    }
}
