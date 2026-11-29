import AppKit
import SwiftUI
import YUsageCore

extension Agent {
    var symbol: String {
        switch self {
        case .codex: "terminal"
        case .claude: "asterisk"
        case .antigravity: "circle.hexagongrid"
        case .cursor: "cursorarrow.rays"
        case .grok: "bolt"
        case .opencode: "chevron.left.slash.chevron.right"
        case .kimi: "sparkle"
        case .copilot: "chevron.left.forwardslash.chevron.right"
        case .deepseek: "waveform"
        }
    }

    func ink(dark: Bool) -> NSColor {
        switch self {
        case .codex: NSColor(srgbRed: dark ? 0.75 : 0.36, green: dark ? 0.70 : 0.28, blue: dark ? 1 : 0.77, alpha: 1)
        case .claude: NSColor(srgbRed: dark ? 1 : 0.64, green: dark ? 0.66 : 0.29, blue: dark ? 0.51 : 0.18, alpha: 1)
        case .antigravity: NSColor(srgbRed: dark ? 0.52 : 0.16, green: dark ? 0.71 : 0.36, blue: dark ? 1 : 0.74, alpha: 1)
        case .cursor: NSColor(white: dark ? 0.89 : 0.19, alpha: 1)
        case .grok: NSColor(srgbRed: dark ? 0.67 : 0.19, green: dark ? 0.80 : 0.34, blue: dark ? 0.87 : 0.41, alpha: 1)
        case .opencode: NSColor(white: dark ? 0.83 : 0.34, alpha: 1)
        case .kimi, .copilot, .deepseek: .secondaryLabelColor
        }
    }

    func menuInks(dark: Bool) -> [NSColor] {
        guard self == .antigravity else { return [ink(dark: dark)] }
        return [
            NSColor(srgbRed: dark ? 1 : 0.68, green: dark ? 0.61 : 0.28, blue: dark ? 0.49 : 0.20, alpha: 1),
            NSColor(srgbRed: dark ? 0.93 : 0.60, green: dark ? 0.77 : 0.37, blue: dark ? 0.44 : 0.08, alpha: 1),
            NSColor(srgbRed: dark ? 0.44 : 0.16, green: dark ? 0.84 : 0.46, blue: dark ? 0.69 : 0.36, alpha: 1),
            ink(dark: dark)
        ]
    }
}

@MainActor
private enum AgentArtwork {
    static let images: [Agent: NSImage] = Dictionary(uniqueKeysWithValues: Agent.allCases.compactMap { agent in
        guard let url = AppResources.bundle?.url(forResource: agent.rawValue, withExtension: "svg", subdirectory: "AgentMarks"),
              let image = NSImage(contentsOf: url) else { return nil }
        return (agent, image)
    })

    static let masks: [Agent: CGImage] = Dictionary(uniqueKeysWithValues: Agent.allCases.compactMap { agent in
        guard let image = images[agent] ?? NSImage(systemSymbolName: agent.symbol, accessibilityDescription: nil)
        else { return nil }
        var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil).map { (agent, $0) }
    })
}

struct AgentMark: View {
    let agent: Agent

    var body: some View {
        if let image = AgentArtwork.images[agent] {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
        } else {
            Image(systemName: agent.symbol)
        }
    }
}

struct MenuGlyph: Sendable {
    let agent: Agent
    let group: QuotaGroup?
    let creditMessage: Bool
    let notice: UsageNotice?

    var periods: [QuotaPeriod] {
        let configured = agent.periods(in: group)
        return configured.isEmpty ? [.week] : configured
    }

    static let markWidth: CGFloat = 18
    var width: CGFloat { Self.markWidth + CGFloat(periods.count * 24) }
}

@MainActor
enum MenuGlyphImage {
    static func make(_ glyphs: [MenuGlyph], palette style: MenuPalette, shape: PixelShape, frame: MenuFrameShape,
                     now: Date, dark: Bool, motion: Bool, resetOpacity: Double = 1) -> NSImage {
        let width = glyphs.isEmpty ? 22 : glyphs.reduce(0) { $0 + $1.width } + CGFloat((glyphs.count - 1) * 5)
        let monochrome = NSColor(white: dark ? 1 : 0, alpha: 1).cgColor
        let drawing = glyphs.map { glyph in
            let palette = style == .black ? [monochrome] : glyph.agent.menuInks(dark: dark).map(\.cgColor)
            let ink = style == .black ? monochrome : glyph.agent.ink(dark: dark).cgColor
            return (glyph: glyph, mask: AgentArtwork.masks[glyph.agent], ink: ink, palette: palette)
        }
        let ticketAlpha = !motion || Int(now.timeIntervalSince1970).isMultiple(of: 2) ? 1.0 : 0.32
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { @Sendable _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: 0, y: 22)
            context.scaleBy(x: 1, y: -1)
            if drawing.isEmpty {
                context.setFillColor(monochrome)
                for x in [4, 12] {
                    for y in [4, 12] {
                        context.addPath(shape.mark(in: CGRect(x: x, y: y, width: 6, height: 6)))
                    }
                }
                context.fillPath(using: .evenOdd)
            }
            for (glyph, mask, ink, palette) in drawing {
                let fade = motion && glyph.notice?.kind == .reset ? resetOpacity : 1
                if glyph.creditMessage {
                    drawTicket(context, dark: dark, alpha: ticketAlpha)
                } else if let mask {
                    context.saveGState()
                    context.translateBy(x: 0, y: 22)
                    context.scaleBy(x: 1, y: -1)
                    let rect = CGRect(x: 0, y: 3.5, width: 15, height: 15)
                    context.clip(to: rect, mask: mask)
                    context.setFillColor(ink)
                    context.fill(rect)
                    context.restoreGState()
                }
                context.translateBy(x: MenuGlyph.markWidth, y: 0)
                for period in glyph.periods {
                    drawQuota(context, window: glyph.group?.windows[period], period: period, shape: shape, frame: frame,
                              palette: palette, now: now, opacity: fade)
                    context.translateBy(x: 24, y: 0)
                }
                context.translateBy(x: 5, y: 0)
            }
            context.restoreGState()
            return true
        }
        image.isTemplate = glyphs.isEmpty || (style == .black && !glyphs.contains(where: \.creditMessage))
        return image
    }

    private nonisolated static func drawQuota(
        _ context: CGContext, window: QuotaWindow?, period: QuotaPeriod, shape: PixelShape, frame: MenuFrameShape,
        palette: [CGColor], now: Date, opacity: Double
    ) {
        let bounds = CGRect(x: 1.5, y: 1.5, width: 19, height: 19)
        let rim = frame == .square ? CGPath(rect: bounds, transform: nil) : CGPath(ellipseIn: bounds, transform: nil)
        let remaining = window?.resetAt.map { max(0, $0.timeIntervalSince(now)) } ?? 0
        let capacity = period == .fiveHours ? 5 : 7
        let seconds: Double = switch period {
        case .fiveHours: 3_600
        case .week: 86_400
        case .month: 5 * 86_400
        }
        let solid = min(capacity, Int(ceil(remaining / seconds)))
        let hollow = capacity - solid
        let remainingQuota = (window?.remaining ?? 0) / 100
        stroke(context, path: rim, width: 1, palette: palette, alpha: window == nil ? 0.24 : 0.44)
        if remainingQuota > 0 {
            let progress = remainingQuota >= 1 ? rim : perimeter(remainingQuota, in: bounds, frame: frame)
            stroke(context, path: progress, width: 3, palette: palette, alpha: opacity)
        }
        for i in 0..<hollow {
            let rect = pixel(index: i, bottom: false, frame: frame).insetBy(dx: 0.5, dy: 0.5)
            if shape == .bead {
                paint(context, path: shape.mark(in: rect), palette: palette, alpha: 0.26, rule: .evenOdd)
            } else {
                stroke(context, path: shape.outline(in: rect), width: 0.65, palette: palette, alpha: 0.36)
            }
        }
        for i in 0..<solid {
            paint(context, path: shape.mark(in: pixel(index: i, bottom: true, frame: frame)),
                  palette: palette, alpha: opacity, rule: .evenOdd)
        }
    }

    private nonisolated static func pixel(index: Int, bottom: Bool, frame: MenuFrameShape) -> CGRect {
        let row = bottom ? 2 - index / 3 : index / 3
        // Leave room for square markers at the corners of the circular frame.
        let spacing: CGFloat = frame == .square ? 5 : 3.75
        let size: CGFloat = frame == .square ? 4 : 3.25
        let origin = 11 - spacing - size / 2
        return CGRect(x: origin + CGFloat(index % 3) * spacing, y: origin + CGFloat(row) * spacing,
                      width: size, height: size)
    }

    private nonisolated static func perimeter(_ fraction: Double, in bounds: CGRect, frame: MenuFrameShape) -> CGPath {
        let path = CGMutablePath()
        if frame == .round {
            let top = -CGFloat.pi / 2
            // The menu glyph's y-axis points down, so increasing angles go clockwise on screen.
            path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: bounds.width / 2,
                        startAngle: top, endAngle: top + 2 * .pi * CGFloat(fraction), clockwise: false)
            return path
        }

        let points = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
                      CGPoint(x: bounds.maxX, y: bounds.maxY), CGPoint(x: bounds.minX, y: bounds.maxY),
                      CGPoint(x: bounds.minX, y: bounds.minY)]
        path.move(to: points[0])
        var remaining = fraction * 4
        for (start, end) in zip(points, points.dropFirst()) where remaining > 0 {
            let part = min(1, remaining)
            path.addLine(to: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
            remaining -= part
        }
        return path
    }

    private nonisolated static func stroke(_ context: CGContext, path: CGPath, width: CGFloat, palette: [CGColor], alpha: CGFloat) {
        context.saveGState()
        context.setLineWidth(width)
        context.setLineJoin(.miter)
        context.addPath(path)
        context.replacePathWithStrokedPath()
        guard let outline = context.path else { context.restoreGState(); return }
        context.beginPath()
        paint(context, path: outline, palette: palette, alpha: alpha)
        context.restoreGState()
    }

    private nonisolated static func paint(_ context: CGContext, path: CGPath, palette: [CGColor], alpha: CGFloat,
                                          rule: CGPathFillRule = .winding) {
        context.saveGState()
        context.setAlpha(alpha)
        if palette.count == 4, let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: palette as CFArray, locations: [0, 0.30, 0.53, 0.82]) {
            context.addPath(path)
            context.clip(using: rule)
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 22), options: [.drawsAfterEndLocation])
        } else if let color = palette.first {
            context.addPath(path)
            context.setFillColor(color)
            context.fillPath(using: rule)
        }
        context.restoreGState()
    }

    private nonisolated static func drawTicket(_ context: CGContext, dark: Bool, alpha: CGFloat) {
        context.saveGState()
        let color = CGColor(srgbRed: dark ? 1 : 0.86, green: dark ? 0.30 : 0.06, blue: dark ? 0.32 : 0.12, alpha: alpha)
        let points = [CGPoint(x: 0, y: 6), CGPoint(x: 15, y: 6), CGPoint(x: 15, y: 9.5), CGPoint(x: 13, y: 9.5),
                      CGPoint(x: 13, y: 12.5), CGPoint(x: 15, y: 12.5), CGPoint(x: 15, y: 16), CGPoint(x: 0, y: 16),
                      CGPoint(x: 0, y: 12.5), CGPoint(x: 2, y: 12.5), CGPoint(x: 2, y: 9.5), CGPoint(x: 0, y: 9.5)]
        context.beginPath()
        context.addLines(between: points)
        context.closePath()
        for y in [7, 10, 13] {
            context.addRect(CGRect(x: 9, y: y, width: 1, height: 2))
        }
        context.setFillColor(color)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }
}
