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

/// Paired cards share the height of the taller column.
struct DashboardRow: Layout {
    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        CGSize(width: cache.reduce(12) { $0 + $1.width }, height: cache.map(\.height).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        var x = bounds.minX
        for i in subviews.indices {
            subviews[i].place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: cache[i].width, height: bounds.height))
            x += cache[i].width + 12
        }
    }
}
