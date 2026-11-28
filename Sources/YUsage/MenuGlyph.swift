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

struct MenuGlyph {
    let agent: Agent
    let group: QuotaGroup?
    let creditMessage: Bool
    let notice: UsageNotice?

    var periods: [QuotaPeriod] {
        let configured = agent.periods(in: group)
        return configured.isEmpty ? [.week] : configured
    }

    var width: CGFloat { CGFloat(periods.count * 24 + (creditMessage ? 14 : 0)) }
}

@MainActor
enum MenuGlyphImage {
    static func make(_ glyphs: [MenuGlyph], now: Date, dark: Bool, motion: Bool) -> NSImage {
        let width = glyphs.reduce(CGFloat.zero) { $0 + $1.width } + CGFloat(max(0, glyphs.count - 1) * 5)
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: 0, y: 22)
            context.scaleBy(x: 1, y: -1)
            for glyph in glyphs {
                let elapsed = glyph.notice.map { now.timeIntervalSince($0.observedAt) } ?? 2
                let flash = motion && elapsed >= 0 && elapsed < 0.85
                let reset = flash && glyph.notice?.kind == .reset
                let fade = reset ? 0.6 + 0.4 * min(1, elapsed / 0.6) : 1
                let palette = glyph.agent.menuInks(dark: dark).map(\.cgColor)
                if glyph.creditMessage {
                    let offset = flash && !reset ? -5 * max(0, 1 - elapsed / 0.48) : 0
                    drawTicket(context, dark: dark, offset: offset)
                    context.translateBy(x: 14, y: 0)
                }
                for period in glyph.periods {
                    square(context, window: glyph.group?.windows[period], period: period, palette: palette, now: now, opacity: fade)
                    context.translateBy(x: 24, y: 0)
                }
                context.translateBy(x: 5, y: 0)
            }
            context.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    private nonisolated static func square(
        _ context: CGContext, window: QuotaWindow?, period: QuotaPeriod,
        palette: [CGColor], now: Date, opacity: Double
    ) {
        let bounds = CGRect(x: 1.5, y: 1.5, width: 19, height: 19)
        let rim = CGPath(rect: bounds, transform: nil)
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
            let progress = remainingQuota >= 1 ? rim : perimeter(remainingQuota)
            stroke(context, path: progress, width: 3, palette: palette, alpha: opacity)
        }
        for i in 0..<hollow {
            let rect = pixel(index: i, bottom: false).insetBy(dx: 0.5, dy: 0.5)
            stroke(context, path: CGPath(rect: rect, transform: nil), width: 0.65, palette: palette, alpha: 0.36)
        }
        for i in 0..<solid {
            paint(context, path: CGPath(rect: pixel(index: i, bottom: true), transform: nil), palette: palette, alpha: opacity)
        }
    }

    private nonisolated static func pixel(index: Int, bottom: Bool) -> CGRect {
        let row = bottom ? 2 - index / 3 : index / 3
        return CGRect(x: 4 + 5 * (index % 3), y: 4 + 5 * row, width: 4, height: 4)
    }

    private nonisolated static func perimeter(_ fraction: Double) -> CGPath {
        let points = [CGPoint(x: 1.5, y: 1.5), CGPoint(x: 20.5, y: 1.5), CGPoint(x: 20.5, y: 20.5),
                      CGPoint(x: 1.5, y: 20.5), CGPoint(x: 1.5, y: 1.5)]
        let path = CGMutablePath()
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

    private nonisolated static func paint(_ context: CGContext, path: CGPath, palette: [CGColor], alpha: CGFloat) {
        context.saveGState()
        context.setAlpha(alpha)
        if palette.count == 4, let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: palette as CFArray, locations: [0, 0.30, 0.53, 0.82]) {
            context.addPath(path)
            context.clip()
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 22), options: [.drawsAfterEndLocation])
        } else if let color = palette.first {
            context.addPath(path)
            context.setFillColor(color)
            context.fillPath()
        }
        context.restoreGState()
    }

    private nonisolated static func drawTicket(_ context: CGContext, dark: Bool, offset: CGFloat) {
        context.saveGState()
        context.translateBy(x: 0, y: offset)
        let color = CGColor(red: dark ? 1 : 0.68, green: dark ? 0.61 : 0.18, blue: dark ? 0.77 : 0.40, alpha: 1)
        let points = [CGPoint(x: 1, y: 7), CGPoint(x: 12, y: 7), CGPoint(x: 12, y: 10), CGPoint(x: 10, y: 10),
                      CGPoint(x: 10, y: 12), CGPoint(x: 12, y: 12), CGPoint(x: 12, y: 15), CGPoint(x: 1, y: 15),
                      CGPoint(x: 1, y: 12), CGPoint(x: 3, y: 12), CGPoint(x: 3, y: 10), CGPoint(x: 1, y: 10)]
        context.beginPath()
        context.addLines(between: points)
        context.closePath()
        context.setFillColor(color)
        context.fillPath()
        context.restoreGState()
    }
}
