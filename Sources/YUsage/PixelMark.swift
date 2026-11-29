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

    @MainActor
    var toolbarImage: NSImage {
        let ink = CGColor(gray: 0, alpha: 1)
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { @Sendable rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(ink)
            context.addPath(mark(in: rect.insetBy(dx: 1, dy: 1)))
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        return image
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

struct PixelShapePicker: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        Picker(store.locale.text("全局像素形状"), selection: Binding(get: { store.settings.shape }, set: store.setShape)) {
            ForEach(PixelShape.allCases) { shape in
                Text(store.locale.text(shape.name)).tag(shape)
            }
        }
    }
}
