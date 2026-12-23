import AppKit
import SwiftUI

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

struct PixelOutline: InsettableShape {
    let shape: PixelShape
    private var insetAmount: CGFloat = 0

    init(shape: PixelShape) { self.shape = shape }

    func path(in rect: CGRect) -> Path {
        Path(shape.outline(in: rect.insetBy(dx: insetAmount, dy: insetAmount)))
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

struct PixelMark: View {
    let shape: PixelShape
    let color: Color?
    let size: CGFloat

    var body: some View {
        Group {
            if color != nil || shape == .bead {
                Path(shape.mark(in: CGRect(x: 0, y: 0, width: size, height: size)))
                    .fill(color ?? Color.secondary.opacity(0.16), style: FillStyle(eoFill: true))
            } else {
                PixelOutline(shape: shape).strokeBorder(.secondary.opacity(0.42), lineWidth: max(0.55, size * 0.08))
            }
        }
        .frame(width: size, height: size)
    }
}
