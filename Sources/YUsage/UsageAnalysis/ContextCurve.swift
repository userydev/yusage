import SwiftUI
import Charts
import YUsageCore

struct ContextCurve: View {
    let points: [UsageSessionDetail.Point]
    let threshold: Int
    let ink: Color, hot: Color, rebuild: Color
    let locale: AppLocale
    let small: Bool
    var body: some View {
        let maxY = small ? 1_000_000 : max(threshold, points.map(\.context).max() ?? threshold)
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
                ForEach(points, id: \.index) { p in
                    AreaMark(x: .value("Request", p.index), y: .value("Context", p.context))
                        .foregroundStyle(area).alignsMarkStylesWithPlotArea()
                    LineMark(x: .value("Request", p.index), y: .value("Context", p.context))
                        .lineStyle(.init(lineWidth: small ? 1 : 1.4)).foregroundStyle(ink)
                    if !small && p.cacheRebuild {
                        PointMark(x: .value("Request", p.index), y: .value("Context", p.context))
                            .symbol { Circle().fill(rebuild).overlay { Circle().stroke(.background, lineWidth: 1) }.frame(width: 7, height: 7) }
                    }
                }
                RuleMark(y: .value("Threshold", threshold)).lineStyle(.init(lineWidth: 0.8, dash: [2,3])).foregroundStyle(hot)
            }.chartYScale(domain: 0...maxY).chartXScale(domain: first...max(first + 1,last))
            .chartYAxis {
                if !small {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine(); AxisValueLabel { if let n = v.as(Int.self) { Text(UsageTokenFormat.compact(Int64(n), locale: locale)).font(.system(size: 9)) } }
                    }
                }
            }.chartXAxis(.hidden)
            .chartOverlay { proxy in
                if !small {
                    GeometryReader { geo in
                        if let frame = proxy.plotFrame {
                            let rect = geo[frame]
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
            }
            if !small {
                HStack {
                    Text(locale.text("第 %lld 次请求", first))
                    Spacer()
                    Text(locale.text("第 %lld 次", last))
                }.font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }.accessibilityLabel(locale.text("上下文变化"))
    }
}
