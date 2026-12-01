import SwiftUI

/// Compact plots share a linear scale and paths. The detailed session chart
/// keeps its request-level annotations and native axes.
struct UsageSparkline: View {
    let values: [Double?]
    let ceiling: Double
    let ink: Color
    var threshold: Double? = nil
    var hot: Color = .clear

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let paths = paths(in: size)
            if !paths.line.isEmpty || !paths.dots.isEmpty {
                let line = paths.line, area = paths.area
                area.fill(ink.opacity(threshold == nil ? 0.12 : 0.15))
                if let threshold {
                    let y = size.height * max(0, 1 - threshold / max(1, ceiling))
                    area.fill(hot.opacity(0.4)).mask(alignment: .top) { Rectangle().frame(height: y) }
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }.stroke(hot, style: StrokeStyle(lineWidth: 0.8, dash: [2,3]))
                }
                paths.dots.fill(ink)
                line.stroke(ink, lineWidth: threshold == nil ? 1.25 : 1)
            }
        }.clipped()
    }
    private func paths(in size: CGSize) -> (line: Path, area: Path, dots: Path) {
        var line = Path(), area = Path(), dots = Path()
        var first: CGPoint?, last: CGPoint?
        func finishRun() {
            guard let start = first, let end = last else { return }
            if start == end {
                dots.addEllipse(in: CGRect(x: end.x - 1, y: end.y - 1, width: 2, height: 2))
            } else {
                area.addLine(to: CGPoint(x: end.x, y: size.height))
                area.addLine(to: CGPoint(x: start.x, y: size.height))
                area.closeSubpath()
            }
            first = nil
            last = nil
        }
        for (i, value) in values.enumerated() {
            guard let value else { finishRun(); continue }
            let p = CGPoint(x: CGFloat(i) * size.width / CGFloat(max(1, values.count - 1)),
                            y: size.height * (1 - min(1, max(0, value / max(1, ceiling)))))
            if first == nil {
                first = p
                line.move(to: p)
                area.move(to: p)
            } else {
                line.addLine(to: p)
                area.addLine(to: p)
            }
            last = p
        }
        finishRun()
        return (line, area, dots)
    }

}
