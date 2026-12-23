import AppKit
import SwiftUI
import YUsageCore

extension Agent {
    var symbol: String {
        switch self {
        case .gemini: "sparkle"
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
        case .gemini: NSColor(srgbRed: dark ? 0.52 : 0.12, green: dark ? 0.74 : 0.36, blue: dark ? 1 : 0.84, alpha: 1)
        case .codex: NSColor(srgbRed: dark ? 0.75 : 0.36, green: dark ? 0.70 : 0.28, blue: dark ? 1 : 0.77, alpha: 1)
        case .claude: NSColor(srgbRed: dark ? 1 : 0.64, green: dark ? 0.66 : 0.29, blue: dark ? 0.51 : 0.18, alpha: 1)
        case .antigravity: NSColor(srgbRed: dark ? 0.52 : 0.16, green: dark ? 0.71 : 0.36, blue: dark ? 1 : 0.74, alpha: 1)
        case .cursor: NSColor(white: dark ? 0.89 : 0.19, alpha: 1)
        case .grok: NSColor(srgbRed: dark ? 0.67 : 0.19, green: dark ? 0.80 : 0.34, blue: dark ? 0.87 : 0.41, alpha: 1)
        case .opencode: NSColor(white: dark ? 0.83 : 0.34, alpha: 1)
        case .kimi: NSColor(srgbRed: dark ? 0.63 : 0.20, green: dark ? 0.77 : 0.38, blue: dark ? 1 : 0.74, alpha: 1)
        case .copilot: NSColor(white: dark ? 0.86 : 0.27, alpha: 1)
        case .deepseek: .secondaryLabelColor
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
    // Load only marks that have actually appeared. Both caches are bounded by Agent.allCases.
    private static var images: [Agent: NSImage] = [:]
    private static var masks: [Agent: CGImage] = [:]

    static func image(_ agent: Agent) -> NSImage? {
        if let image = images[agent] { return image }
        guard let url = AppResources.bundle?.url(forResource: agent.rawValue, withExtension: "svg", subdirectory: "AgentMarks") else { return nil }
        images[agent] = NSImage(contentsOf: url)
        return images[agent]
    }

    static func mask(_ agent: Agent) -> CGImage? {
        if let mask = masks[agent] { return mask }
        let source = image(agent) ?? NSImage(systemSymbolName: agent.symbol, accessibilityDescription: nil)
        var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        masks[agent] = source?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        return masks[agent]
    }
}

struct AgentMark: View {
    let agent: Agent

    var body: some View {
        if let image = AgentArtwork.image(agent) {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
        } else {
            Image(systemName: agent.symbol)
        }
    }
}

struct MenuGlyph: Sendable {
    let agent: Agent
    let group: QuotaGroup?
    let newsMark: NewsMark?
    let notice: NoticeKind?

    func periods(compact: Bool, preferredPeriod: QuotaPeriod? = nil) -> [QuotaPeriod] {
        let configured = agent.periods(in: group)
        guard let preferredPeriod, let first = configured.first else {
            return compact ? Array(configured.prefix(2)) : configured
        }
        if configured.contains(preferredPeriod) { return [preferredPeriod] }
        if preferredPeriod == .week, configured.contains(.month) { return [.month] }
        return [first]
    }

    static let markWidth: CGFloat = 18
}

@MainActor
enum MenuGlyphImage {
    private static let quotaSpacing: CGFloat = 24
    private nonisolated static let groupSpacing: CGFloat = 5
    private static let newsSpace: CGFloat = 6

    static func combinedWidth(periodCounts: [Int], reservingNews: Bool) -> CGFloat {
        width(periodCounts: periodCounts, markWidth: MenuGlyph.markWidth, spacing: quotaSpacing) +
            (reservingNews ? newsSpace : 0)
    }

    private static func width(periodCounts: [Int], markWidth: CGFloat, spacing: CGFloat) -> CGFloat {
        guard !periodCounts.isEmpty else { return 22 }
        let glyphWidth = periodCounts.reduce(CGFloat.zero) { $0 + markWidth + CGFloat(max(1, $1)) * spacing }
        return glyphWidth + CGFloat(periodCounts.count - 1) * groupSpacing
    }

    static func make(_ glyphs: [MenuGlyph], palette style: MenuPalette, shape: PixelShape, frame: MenuFrameShape,
                     now: Date, dark: Bool, motion: Bool, resetOpacity: Double = 1, hiddenArrival: Date? = nil,
                     drawsDot: Bool = true, compact: Bool = false, preferredPeriod: QuotaPeriod? = nil,
                     minimumWidth: CGFloat = 0) -> NSImage {
        let markWidth = compact ? 0 : MenuGlyph.markWidth
        let spacing: CGFloat = compact ? 22 : quotaSpacing
        let quotaInset: CGFloat = compact ? 1 : 0
        let quotaScale: CGFloat = compact ? 20.0 / 22.0 : 1
        let monochrome = NSColor(white: dark ? 1 : 0, alpha: 1).cgColor
        let drawing = glyphs.map { glyph in
            let periods = glyph.periods(compact: compact, preferredPeriod: preferredPeriod)
            let palette = style == .black ? [monochrome] : glyph.agent.menuInks(dark: dark).map(\.cgColor)
            let ink = style == .black ? monochrome : glyph.agent.ink(dark: dark).cgColor
            return (glyph: glyph, periods: periods.isEmpty ? [.week] : periods,
                    mask: compact ? nil : AgentArtwork.mask(glyph.agent), ink: ink, palette: palette)
        }
        let glyphWidth = width(periodCounts: drawing.map { $0.periods.count }, markWidth: markWidth, spacing: spacing)
        let dot = hiddenArrival.map { _ -> CGRect in
            if compact { return CGRect(x: glyphWidth - 5, y: 2, width: 4, height: 4) }
            guard let last = drawing.last, let period = last.periods.last else {
                return CGRect(x: 20, y: 8, width: 6, height: 6)
            }
            let window = last.glyph.group?.windows[period]
            let progress = quotaProgress(window, frame: frame)?.copy(strokingWithWidth: 3, lineCap: .butt,
                                                                    lineJoin: .miter, miterLimit: 10)
            let rimEdge = quotaBounds.maxX + 0.5
            let x = glyphWidth - spacing + max(rimEdge, progress?.boundingBoxOfPath.maxX ?? rimEdge) + 2
            return CGRect(x: x, y: 8, width: 6, height: 6)
        }
        let contentWidth = compact ? glyphWidth : dot?.maxX ?? glyphWidth
        let width = compact ? contentWidth : max(contentWidth, minimumWidth)
        let leadingInset = width - contentWidth
        let ticketAlpha = !motion || Int(now.timeIntervalSince1970).isMultiple(of: 2) ? 1.0 : 0.32
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { @Sendable _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: leadingInset, y: 22)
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
            context.saveGState()
            for (glyph, periods, mask, ink, palette) in drawing {
                let fade = motion && glyph.notice == .reset ? resetOpacity : 1
                if !compact && glyph.newsMark == .horn {
                    drawHorn(context, dark: dark, alpha: ticketAlpha)
                } else if !compact && glyph.newsMark == .ticket {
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
                context.translateBy(x: markWidth, y: 0)
                for period in periods {
                    context.saveGState()
                    context.translateBy(x: 0, y: quotaInset)
                    context.scaleBy(x: quotaScale, y: quotaScale)
                    drawQuota(context, window: glyph.group?.windows[period], period: period, shape: shape, frame: frame,
                              palette: palette, now: now, opacity: fade)
                    context.restoreGState()
                    context.translateBy(x: spacing, y: 0)
                }
                context.translateBy(x: groupSpacing, y: 0)
            }
            context.restoreGState()
            if drawsDot, let hiddenArrival, let dot {
                let age = now.timeIntervalSince(hiddenArrival)
                let offset = !compact && motion && (0..<15).contains(age) ? -2.5 * pow(sin(.pi * age / 1.2), 2) : 0
                context.setFillColor(alertColor(dark: dark, alpha: 1))
                context.fillEllipse(in: dot.offsetBy(dx: 0, dy: offset))
            }
            context.restoreGState()
            return true
        }
        let showsNewsMarks = !compact && glyphs.contains { $0.newsMark != nil }
        image.isTemplate = hiddenArrival == nil && (glyphs.isEmpty || (style == .black && !showsNewsMarks))
        return image
    }

    private nonisolated static let quotaBounds = CGRect(x: 1.5, y: 1.5, width: 19, height: 19)

    private nonisolated static func quotaRim(_ frame: MenuFrameShape) -> CGPath {
        frame == .square ? CGPath(rect: quotaBounds, transform: nil) : CGPath(ellipseIn: quotaBounds, transform: nil)
    }

    private nonisolated static func quotaProgress(_ window: QuotaWindow?, frame: MenuFrameShape) -> CGPath? {
        guard let remaining = window?.remaining, remaining > 0 else { return nil }
        return remaining >= 100 ? quotaRim(frame) : perimeter(remaining / 100, in: quotaBounds, frame: frame)
    }

    private nonisolated static func drawQuota(
        _ context: CGContext, window: QuotaWindow?, period: QuotaPeriod, shape: PixelShape, frame: MenuFrameShape,
        palette: [CGColor], now: Date, opacity: Double
    ) {
        let remaining = window?.resetAt.map { max(0, $0.timeIntervalSince(now)) } ?? 0
        let capacity = period == .fiveHours ? 5 : 7
        let seconds: Double = switch period {
        case .fiveHours: 3_600
        case .week: 86_400
        case .month: 5 * 86_400
        }
        let solid = min(capacity, Int(ceil(remaining / seconds)))
        let hollow = capacity - solid
        stroke(context, path: quotaRim(frame), width: 1, palette: palette, alpha: window == nil ? 0.24 : 0.44)
        if let progress = quotaProgress(window, frame: frame) {
            stroke(context, path: progress, width: 3, palette: palette, alpha: opacity)
        }
        // Reserve a dash for a known balance with no deadline. An elapsed
        // deadline keeps its hollow markers until a fresh reading arrives.
        if let window, window.resetAt == nil {
            paint(context, path: CGPath(rect: CGRect(x: 7, y: 10, width: 8, height: 2), transform: nil),
                  palette: palette, alpha: opacity)
            return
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

    nonisolated static func alertColor(dark: Bool, alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: dark ? 1 : 0.86, green: dark ? 0.30 : 0.06, blue: dark ? 0.32 : 0.12, alpha: alpha)
    }

    private nonisolated static func drawHorn(_ context: CGContext, dark: Bool, alpha: CGFloat) {
        context.saveGState()
        context.setStrokeColor(alertColor(dark: dark, alpha: alpha))
        context.setLineWidth(1.4)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.beginPath()
        context.addLines(between: [CGPoint(x: 0.7, y: 9.5), CGPoint(x: 4, y: 9.5),
                                   CGPoint(x: 10.8, y: 6.7), CGPoint(x: 10.8, y: 14.7),
                                   CGPoint(x: 4, y: 12), CGPoint(x: 0.7, y: 12)])
        context.closePath()
        context.addLines(between: [CGPoint(x: 3.5, y: 12), CGPoint(x: 4.5, y: 15.3),
                                   CGPoint(x: 6.5, y: 15.3), CGPoint(x: 5.8, y: 12.8)])
        context.move(to: CGPoint(x: 13.3, y: 9))
        context.addQuadCurve(to: CGPoint(x: 13.3, y: 12.3), control: CGPoint(x: 15.2, y: 10.65))
        context.strokePath()
        context.restoreGState()
    }

    private nonisolated static func drawTicket(_ context: CGContext, dark: Bool, alpha: CGFloat) {
        context.saveGState()
        let color = alertColor(dark: dark, alpha: alpha)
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

/// A separate layer lets the status image keep its cached quota drawing throughout a bounce.
@MainActor
final class MenuNewsDot: NSView {
    private var centerOffset: NSLayoutConstraint?
    private var animatedArrival: Date?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(button: NSButton, arrival: Date?, now: Date, motion: Bool, dark: Bool) {
        guard let arrival, let image = button.image else { stop(); isHidden = true; return }
        if superview == nil {
            translatesAutoresizingMaskIntoConstraints = false
            wantsLayer = true
            button.addSubview(self)
            let center = centerXAnchor.constraint(equalTo: button.centerXAnchor)
            centerOffset = center
            NSLayoutConstraint.activate([center, centerYAnchor.constraint(equalTo: button.centerYAnchor),
                                         widthAnchor.constraint(equalToConstant: 6), heightAnchor.constraint(equalToConstant: 6)])
            layer?.cornerRadius = 3
        }
        centerOffset?.constant = image.size.width / 2 - 3
        layer?.backgroundColor = MenuGlyphImage.alertColor(dark: dark, alpha: 1)
        isHidden = false
        let age = now.timeIntervalSince(arrival)
        guard motion, (0..<15).contains(age) else { stop(); return }
        guard animatedArrival != arrival else { return }
        let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
        let up = button.isFlipped ? -2.5 : 2.5
        bounce.values = [0, up, 0]
        bounce.timingFunctions = [.init(name: .easeInEaseOut), .init(name: .easeInEaseOut)]
        bounce.duration = 1.2
        bounce.repeatDuration = 15
        bounce.beginTime = (layer?.convertTime(CACurrentMediaTime(), from: nil) ?? CACurrentMediaTime()) - age
        animatedArrival = arrival
        layer?.add(bounce, forKey: "arrival")
    }

    func stop() {
        layer?.removeAnimation(forKey: "arrival")
        animatedArrival = nil
    }
}
