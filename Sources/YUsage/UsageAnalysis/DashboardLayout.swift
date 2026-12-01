import SwiftUI
import YUsageCore

enum DashboardPalette {
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }
    static func canvas(dark: Bool) -> Color { dark ? rgb(24,24,26) : rgb(243,243,245) }
    static func card(dark: Bool) -> Color { dark ? rgb(37,37,40) : .white }
    static func border(dark: Bool) -> Color { dark ? rgb(50,50,54) : rgb(228,228,232) }
}

private struct DashboardCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let metric: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        content.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 14).padding(.top, metric ? 11 : 12).padding(.bottom, metric ? 10 : 14)
            .background(DashboardPalette.card(dark: scheme == .dark), in: shape)
            .overlay { shape.strokeBorder(DashboardPalette.border(dark: scheme == .dark)) }
    }
}

extension View {
    func dashboardCard(metric: Bool = false) -> some View { modifier(DashboardCard(metric: metric)) }
}

private enum DetailStart: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { 0 } }
private enum DetailEnd: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { 0 } }
private enum RankedFooterEnd: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d.height } }
private enum PinnedFooterEnd: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d.height } }
extension VerticalAlignment {
    static let rankedFooterEnd = VerticalAlignment(RankedFooterEnd.self)
    static let pinnedFooterEnd = VerticalAlignment(PinnedFooterEnd.self)
    static let detailStart = VerticalAlignment(DetailStart.self)
    static let detailEnd = VerticalAlignment(DetailEnd.self)
}

/// Children have their grid-column widths already. Use the expanded detail's
/// explicit guides to give the project map exactly the collapsed list height.
struct DashboardRow: Layout {
    let sessionPair: Bool
    struct Cache {
        let sizes: [CGSize]
        let projectHeight: CGFloat
    }
    func makeCache(subviews: Subviews) -> Cache {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard sessionPair, let list = subviews.first else { return Cache(sizes: sizes, projectHeight: 0) }
        let d = list.dimensions(in: .unspecified)
        let detail = (d[explicit: .detailEnd] ?? 0) - (d[explicit: .detailStart] ?? 0)
        let extraFooter = (d[explicit: .pinnedFooterEnd] ?? 0) - (d[explicit: .rankedFooterEnd] ?? 0)
        return Cache(sizes: sizes, projectHeight: max(sizes[1].height, d.height - max(0, detail) - max(0, extraFooter)))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        CGSize(width: cache.sizes.reduce(12) { $0 + $1.width }, height: cache.sizes.map(\.height).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var x = bounds.minX
        for i in subviews.indices {
            let height = sessionPair && i == 1 ? cache.projectHeight : bounds.height
            subviews[i].place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: cache.sizes[i].width, height: height))
            x += cache.sizes[i].width + 12
        }
    }
}

@MainActor @Observable
final class ProjectHover {
    @ObservationIgnored private var row: String?
    private(set) var project: String?

    func track(_ session: UsageSessionSummary, inside: Bool) {
        guard inside || row == session.id else { return }
        row = inside ? session.id : nil
        let next = inside ? session.projectKey ?? "" : nil
        if project != next { project = next }
    }
}

/// A link can target a ranked row before the lazy grid has mounted its card.
/// Resolve the nested anchor only once the target row is registered.
@MainActor
final class DashboardNavigation {
    private var mounted: Set<String> = []
    private var pending: String?

    func show(_ anchor: DashboardAnchor, proxy: ScrollViewProxy) {
        if case .row(let id) = anchor {
            pending = id
            if mounted.contains(id) { reveal(id, proxy: proxy) }
            else { proxy.scrollTo(DashboardAnchor.sessions, anchor: .top) }
        } else {
            pending = nil
            withAnimation { proxy.scrollTo(anchor, anchor: .top) }
        }
    }

    func row(_ id: String, visible: Bool, proxy: ScrollViewProxy) {
        if visible {
            mounted.insert(id)
            if pending == id { reveal(id, proxy: proxy) }
        } else { mounted.remove(id) }
    }

    private func reveal(_ id: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            await Task.yield()
            guard pending == id, mounted.contains(id) else { return }
            pending = nil
            withAnimation { proxy.scrollTo(DashboardAnchor.row(id), anchor: .top) }
        }
    }
}
