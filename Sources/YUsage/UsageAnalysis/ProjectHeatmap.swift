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
    var otherProjects: [ProjectFilter] = []
    let level: Int

    static func make(_ projects: [UsageProjectShare], metric: UsageMetric) -> [Self] {
        let sorted = projects.filter { $0.amount.value(metric) > 0 }.sorted {
            let a = $0.amount.value(metric), b = $1.amount.value(metric)
            return a == b ? ($0.projectKey ?? "") < ($1.projectKey ?? "") : a > b
        }
        let named = sorted.filter { !($0.projectKey ?? "").isEmpty }
        let top = named.prefix(10)
        let scale = UsageHeatScale(top.map { $0.amount.value(metric) })
        var groups = top.map { Self(key: .project($0.projectKey ?? ""), share: $0, level: scale.level($0.amount.value(metric))) }
        let rest = named.dropFirst(10)
        if !rest.isEmpty {
            groups.append(other(rest.map { Self(key: .project($0.projectKey ?? ""), share: $0, level: 0) }))
        }
        if let missing = sorted.first(where: { ($0.projectKey ?? "").isEmpty }) {
            groups.append(Self(key: .project(""), share: missing, level: 0))
        }
        return groups.sorted { $0.share.amount.value(metric) > $1.share.amount.value(metric) }
    }

    private static func other(_ groups: [Self]) -> Self {
        var combined = UsageProjectShare()
        var members: [ProjectFilter] = []
        for group in groups {
            let p = group.share
            switch group.key {
            case .project: members.append(ProjectFilter(p))
            case .other: members += group.otherProjects
            }
            combined.sessions += p.sessions
            combined.amount += p.amount
            for (agent, amount) in p.byAgent { combined.byAgent[agent, default: UsageAmount()] += amount }
        }
        return Self(key: .other, share: combined, otherProjects: members, level: 0)
    }

    /// The two-point gutter leaves a minimum of 24 points for the hit target.
    /// Reserve a strip for an aggregate or unassigned tile if its true area is too small.
    static func layout(_ groups: [Self], metric: UsageMetric, size: CGSize) -> [(group: Self, box: CGRect)] {
        let minimum: CGFloat = 26
        guard size.width >= minimum, size.height >= minimum else { return [] }
        var map = groups
        var strip: [Self] = []
        while !map.isEmpty {
            let height = size.height - (strip.isEmpty ? 0 : minimum)
            let boxes = projectRects(weights: map.map { $0.share.amount.value(metric) },
                                     size: CGSize(width: size.width, height: height))
            let small = map.indices.filter { min(boxes[$0].width, boxes[$0].height) < minimum }
            guard !small.isEmpty else {
                return Array(zip(map, boxes)) + stripBoxes(strip, size: size, height: minimum)
            }
            let names = small.filter { if case .project(let name) = map[$0].key { return !name.isEmpty }; return false }
            if !names.isEmpty {
                let mergedKeys = Set(names.map { map[$0].key }).union([.other])
                let combined = other((map + strip).filter { mergedKeys.contains($0.key) })
                map.removeAll { mergedKeys.contains($0.key) }
                strip.removeAll { $0.key == .other }
                map.append(combined)
                map.sort { $0.share.amount.value(metric) > $1.share.amount.value(metric) }
            } else {
                let keys = Set(small.map { map[$0].key })
                strip += map.filter { keys.contains($0.key) }
                map.removeAll { keys.contains($0.key) }
            }
        }
        return stripBoxes(strip, size: size, height: size.height)
    }

    private static func stripBoxes(_ groups: [Self], size: CGSize, height: CGFloat) -> [(Self, CGRect)] {
        let width = size.width / CGFloat(max(1, groups.count))
        return groups.enumerated().map { i, group in
            (group, CGRect(x: CGFloat(i) * width, y: size.height - height, width: width, height: height))
        }
    }

}

private struct ProjectTile {
    let group: ProjectGroup
    var key: ProjectTileKey { group.key }
    let label: String
    let level: Int
    let amount: String
    let share: String
    let tip: String
    let mix: [(Agent, Double)]
}

extension UsageDashboard {
    private func projectTiles(_ groups: [ProjectGroup]) -> [ProjectTile] {
        let shares = AnalysisFormat.shareLabels(groups.map { $0.share.amount.value(metric) })
        return groups.enumerated().map { i, group in
            let key = group.key, p = group.share
            let names = group.otherProjects.map { projectName($0.name) }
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
            return ProjectTile(group: group, label: label, level: group.level,
                               amount: amount(value), share: shares[i], tip: tip, mix: mix)
        }
    }

    private func projectColor(_ level: Int) -> Color {
        scheme == .light && level == 4 ? color(.codex).opacity(0.88) : heatColor(level)
    }

    func projects(_ report: DashboardReport, paired: Bool) -> some View {
        let groups = ProjectGroup.make(report.projects, metric: metric)
        let selected = analysis.expandedSession.map { $0.projectKey ?? "" }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                heading("项目", locale.text("块越大、颜色越浓用得越多；点开会话时标出它的项目"))
                Spacer(minLength: 0)
                heatLegend(levels: 1...5, palette: projectColor)
            }
            if groups.isEmpty { note(locale.text("没有用量。")) }
            else {
                GeometryReader { geometry in
                    let layout = ProjectGroup.layout(groups, metric: metric, size: geometry.size)
                    ProjectMap(tiles: projectTiles(layout.map(\.group)), boxes: layout.map(\.box), hovered: analysis.projectHover, selected: selected, filter: report.project,
                           badge: locale.text("所选会话"), heatColor: projectColor, agentColor: color, applyFilter: analysis.toggleProject)
                }
                .frame(minHeight: paired ? 80 : 427, maxHeight: paired ? .infinity : 427)
            }
        }
    }
}

private struct ProjectMap: View {
    let tiles: [ProjectTile]
    let boxes: [CGRect]
    @State private var showOther = false
    let hovered: ProjectHover
    let selected: String?
    let filter: String?
    let badge: String
    let heatColor: (Int) -> Color
    let agentColor: (Agent) -> Color
    let applyFilter: (ProjectFilter) -> Void

    private func key(for project: String?) -> ProjectTileKey? {
        guard let project else { return nil }
        let key = ProjectTileKey.project(project)
        if tiles.contains(where: { $0.key == key }) { return key }
        return tiles.first { $0.key == .other && $0.group.otherProjects.contains { $0.key == project } }?.key
    }

    var body: some View {
        let current = key(for: selected), hover = key(for: hovered.project)
        ZStack(alignment: .topLeading) {
            ForEach(tiles.indices, id: \.self) { i in
                let tile = tiles[i], box = boxes[i]
                let rect = CGRect(x: box.minX + 1, y: box.minY + 1, width: max(0, box.width - 2), height: max(0, box.height - 2))
                let active = current == tile.key
                let face = tileFace(tile, size: rect.size, active: active)
                    .overlay {
                        let filtered = key(for: filter) == tile.key
                        if active || hover == tile.key || filtered {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: active || hover == tile.key ? 2 : 1.5)
                        }
                    }
                Group {
                    if case .project = tile.key {
                        DashboardButton { applyFilter(ProjectFilter(tile.group.share)) } label: { face }.buttonStyle(.plain)
                    } else {
                        DashboardButton { showOther = true } label: { face }.buttonStyle(.plain)
                            .popover(isPresented: $showOther) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(tile.group.otherProjects, id: \.key) { project in
                                            DashboardButton(project.name ?? "") { showOther = false; applyFilter(project) }.buttonStyle(.link)
                                        }
                                    }.padding(10)
                                }.frame(minWidth: 140, idealHeight: min(260, CGFloat(tile.group.otherProjects.count) * 24 + 20))
                            }
                    }
                }
                .usageHoverHelp(tile.tip).accessibilityLabel(tile.tip + (active ? " · " + badge : ""))
                .offset(x: rect.minX, y: rect.minY)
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
                if size.width > 52 && size.height >= 24 {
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
