import SwiftUI
import Charts
import YUsageCore

struct ContextCurve: View {
    let points: [UsageSessionDetail.Point]
    let threshold: Int
    let ink: Color, hot: Color, rebuild: Color
    let locale: AppLocale
    var peak: Int = 0

    static func ticks(peak: Int, height: CGFloat) -> [Int] {
        let intervals = max(1, min(4, Int(height / 36)))
        let target = max(1, Double(peak) / Double(intervals))
        let power = pow(10, floor(log10(target)))
        let multiplier = [1.0, 2, 2.5, 5, 10].first { $0 * power >= target } ?? 10
        let step = max(1, Int(ceil(multiplier * power)))
        let top = max(step, ((peak + step - 1) / step) * step)
        return Array(stride(from: 0, through: top, by: step))
    }

    var body: some View {
        let ticks = Self.ticks(peak: max(peak, threshold, points.map(\.context).max() ?? 0), height: 130)
        let maxY = ticks.last!
        let top = Double(threshold) / Double(maxY)
        let area = LinearGradient(stops: [
            .init(color: ink.opacity(0.15), location: 0),
            .init(color: ink.opacity(0.15), location: min(1, top)),
            .init(color: hot.opacity(0.4), location: min(1, top)),
            .init(color: hot.opacity(0.4), location: 1)
        ], startPoint: .bottom, endPoint: .top)
        let first = points.first?.index ?? 1, last = points.last?.index ?? 2
        VStack(spacing: 1) {
            Chart {
                if #available(macOS 15.0, *) {
                    AreaPlot(points, x: .value("Request", \.index), y: .value("Context", \.context))
                        .foregroundStyle(area).alignsMarkStylesWithPlotArea()
                    LinePlot(points, x: .value("Request", \.index), y: .value("Context", \.context))
                        .lineStyle(.init(lineWidth: 1.4)).foregroundStyle(ink)
                    ForEach(points.filter(\.cacheRebuild), id: \.index) { rebuildMark($0) }
                } else {
                    ForEach(points, id: \.index) { p in
                        AreaMark(x: .value("Request", p.index), y: .value("Context", p.context))
                            .foregroundStyle(area).alignsMarkStylesWithPlotArea()
                        LineMark(x: .value("Request", p.index), y: .value("Context", p.context))
                            .lineStyle(.init(lineWidth: 1.4)).foregroundStyle(ink)
                        if p.cacheRebuild {
                            rebuildMark(p)
                        }
                    }
                }
                RuleMark(y: .value("Threshold", threshold)).lineStyle(.init(lineWidth: 0.8, dash: [2,3])).foregroundStyle(hot)
            }.chartYScale(domain: 0...maxY).chartXScale(domain: first...max(first + 1,last))
            .chartYAxis {
                AxisMarks(position: .trailing, values: ticks) { v in
                    AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(UsageTokenFormat.compact(Int64(n), locale: locale)).font(.system(size: 9)) } }
                }
            }.chartXAxis(.hidden)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    if let frame = proxy.plotFrame {
                        let rect = geo[frame]
                        HStack {
                            Text(locale.text("第 %lld 次请求", first))
                            Spacer()
                            Text(locale.text("第 %lld 次", last))
                        }.font(.system(size: 9)).foregroundStyle(.secondary)
                            .frame(width: rect.width, alignment: .leading)
                            .offset(x: rect.minX, y: rect.maxY + 8)
                        ForEach(points.filter(\.compaction), id: \.index) { point in
                            if let pos = proxy.position(for: (x: point.index, y: point.context)) {
                                let x = rect.minX + pos.x, y = rect.minY + pos.y
                                Image(systemName: "arrowtriangle.down.fill")
                                    .font(.system(size: 7)).foregroundStyle(ink)
                                    .position(x: x, y: y - 9)
                                Text(locale.text("压缩")).font(.system(size: 9)).fixedSize()
                                    .padding(.horizontal, 2).background(.background.opacity(0.88))
                                    .position(x: x, y: y - 21)
                            }
                        }
                    }
                }.allowsHitTesting(false)
            }
            .padding(.bottom, 22)
        }.accessibilityLabel(locale.text("上下文变化"))
    }
    private func rebuildMark(_ point: UsageSessionDetail.Point) -> some ChartContent {
        PointMark(x: .value("Request", point.index), y: .value("Context", point.context))
            .symbol { Circle().fill(rebuild).overlay { Circle().stroke(.background, lineWidth: 1) }.frame(width: 7, height: 7) }
    }

}
