import AppKit
import SwiftUI
import YUsageCore

enum PixelShape: String, CaseIterable, Codable, Identifiable, Sendable {
    case square, round, bead

    var id: Self { self }
    var name: String {
        switch self {
        case .square: "像素"
        case .round: "圆形"
        case .bead: "拼豆"
        }
    }

    func outline(in rect: CGRect) -> CGPath {
        if self == .square { return CGPath(rect: rect, transform: nil) }
        return CGPath(ellipseIn: rect, transform: nil)
    }

    func mark(in rect: CGRect) -> CGPath {
        let outer = outline(in: rect)
        guard self == .bead else { return outer }
        // A real cutout works equally well on a menu bar template and in the heatmap.
        let inset = rect.width * 0.33
        let path = CGMutablePath()
        path.addPath(outer)
        path.addEllipse(in: rect.insetBy(dx: inset, dy: rect.height * 0.33))
        return path
    }
}

struct PixelMark: View {
    let shape: PixelShape
    let color: Color?
    let size: CGFloat

    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        Group {
            if color != nil || shape == .bead {
                Path(shape.mark(in: rect)).fill(color ?? .secondary.opacity(0.16), style: FillStyle(eoFill: true))
            } else {
                let width = max(0.55, size * 0.08)
                Path(shape.outline(in: rect.insetBy(dx: width / 2, dy: width / 2)))
                    .stroke(.secondary.opacity(0.42), lineWidth: width)
            }
        }
        .frame(width: size, height: size)
    }
}

struct HeatGrid: View {
    let tiles: [HeatTile]
    let shape: PixelShape
    let colors: [Color]
    let pixel, gap: CGFloat
    let tip: (HeatTile) -> String
    @State private var hover: Int?

    static func index(at point: CGPoint, step: CGFloat, count: Int) -> Int? {
        guard point.x >= 0, point.y >= 0, point.y < step * CGFloat(QuotaPeriod.rows),
              point.x < step * CGFloat(count / QuotaPeriod.rows) else { return nil }
        return Int(point.x / step) * QuotaPeriod.rows + Int(point.y / step)
    }

    var body: some View {
        let step = pixel + gap
        let rows = QuotaPeriod.rows
        Canvas { context, _ in
            let marks = (-1...4).map { context.resolveSymbol(id: $0) }
            for (i, tile) in tiles.enumerated() {
                let origin = CGPoint(x: CGFloat(i / rows) * step, y: CGFloat(i % rows) * step)
                if let mark = marks[(tile.intensity ?? -1) + 1] { context.draw(mark, at: origin, anchor: .topLeading) }
            }
        } symbols: {
            PixelMark(shape: shape, color: nil, size: pixel).tag(-1)
            ForEach(colors.indices, id: \.self) { i in
                PixelMark(shape: shape, color: colors[i], size: pixel).tag(i)
            }
        }
        .frame(width: CGFloat(tiles.count / rows) * step - gap, height: CGFloat(rows) * step - gap)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let point) = phase { hover = Self.index(at: point, step: step, count: tiles.count) }
            else { hover = nil }
        }
        .help(hover.flatMap { tiles.indices.contains($0) ? tip(tiles[$0]) : nil } ?? "")
    }
}
