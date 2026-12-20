import Combine
import SwiftUI
import YUsageCore

@MainActor final class CalendarEventCache: ObservableObject {
    private let store: UsageStore
    private var subscriptions: Set<AnyCancellable> = []
    private var firstMonth: Date?
    private var timeZone = ""
    private var calculatedAt = Date.distantPast
    private var validUntil = Date.distantPast
    private var cached: [String: CalendarDayEvents] = [:]

    init(store: UsageStore) {
        self.store = store
        Publishers.Merge3(store.$quota.map { _ in () }, store.$credit.map { _ in () },
                          store.$settings.map(\.paused).removeDuplicates().map { _ in () })
            .sink { [weak self] in self?.firstMonth = nil }
            .store(in: &subscriptions)
    }

    func events(in range: UsageCalendarRange, now: Date) -> [String: CalendarDayEvents] {
        let first = range.monthStarts[0], zone = range.calendar.timeZone.identifier
        if first == firstMonth, zone == timeZone, now >= calculatedAt, now < validUntil {
            return cached
        }
        var events: [String: CalendarDayEvents] = [:]
        for reset in store.quota.calendarResets(now: now) where range.includes(reset.time) && store.isMonitoring(reset.agent) {
            events[range.key(reset.time), default: CalendarDayEvents()].resets.append(reset)
        }
        for expiry in store.credit.calendarExpirations() where range.includes(expiry.time) && store.isMonitoring(expiry.agent) {
            events[range.key(expiry.time), default: CalendarDayEvents()].expirations.append(expiry)
        }
        firstMonth = first
        timeZone = zone
        calculatedAt = now
        validUntil = events.values.flatMap(\.resets).filter { $0.status == .scheduled && $0.time > now }.map(\.time).min() ?? .distantFuture
        cached = events
        return events
    }
}

struct CalendarDayEvents {
    var resets: [CalendarReset] = []
    var expirations: [CalendarCreditExpiration] = []
    var resetAgents: [Agent] { Agent.displayedAgents.filter { agent in resets.contains { $0.agent.quotaOwner == agent } } }
    var expiryAgents: [Agent] { Agent.displayedAgents.filter { agent in expirations.contains { $0.agent.quotaOwner == agent } } }
}

struct HeatDay: Identifiable {
    enum Tone: Equatable { case selected, future, usage(Int) }
    let date: Date, key: String, count: Int64, events: CalendarDayEvents
    let column: Int, row: Int
    let tone: Tone
    var id: Int { column * 7 + row }
    var hasEvent: Bool { !events.resets.isEmpty || !events.expirations.isEmpty }
    var plainBackground: Bool { !hasEvent && (tone == .usage(0) || tone == .future) }
}

struct CalendarMarks<Cell: View>: View {
    let cells: [HeatDay]
    let layout: CalendarHeatmapLayout
    let shape: PixelShape
    let color: (HeatDay.Tone) -> Color
    let label: (HeatDay) -> String
    let select: (Date) -> Void
    @ViewBuilder var eventCell: (HeatDay) -> Cell
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private func center(_ cell: HeatDay) -> CGPoint {
        CGPoint(x: (CGFloat(cell.column) + 0.5) * layout.cellPitch, y: (CGFloat(cell.row) + 0.5) * layout.cellPitch)
    }

    @Environment(\.displayScale) private var displayScale

    private func markPaths(origin: CGPoint) -> (empty: Path, future: Path) {
        let scale = displayScale, pitch = layout.cellPitch, size = layout.markSize
        func offsets(count: Int, origin: CGFloat) -> [CGFloat] {
            let snappedOrigin = (origin * scale).rounded()
            return (0..<count).map { index in
                let position = (CGFloat(index) + 0.5) * pitch - size / 2
                return (((origin + position) * scale).rounded() - snappedOrigin) / scale
            }
        }
        let x = offsets(count: layout.weeks, origin: origin.x)
        let y = offsets(count: 7, origin: origin.y)
        let empty = CGMutablePath(), future = CGMutablePath()
        let mark = shape.mark(in: CGRect(x: 0, y: 0, width: size, height: size))
        for cell in cells where cell.plainBackground {
            let target = cell.tone == .future ? future : empty
            target.addPath(mark, transform: CGAffineTransform(translationX: x[cell.column], y: y[cell.row]))
        }
        return (Path(empty), Path(future))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if voiceOver || NSApplication.shared.isFullKeyboardAccessEnabled {
                ForEach(cells) { cell in eventCell(cell).position(center(cell)) }
            } else {
                GeometryReader { geometry in
                    let paths = markPaths(origin: geometry.frame(in: .named("usageCalendarContent")).origin)
                    paths.future.fill(color(.future), style: FillStyle(eoFill: true))
                    paths.empty.fill(color(.usage(0)), style: FillStyle(eoFill: true))
                }
                ForEach(cells.filter { !$0.plainBackground }) { cell in
                    if cell.hasEvent { eventCell(cell).position(center(cell)) }
                    else {
                        PixelMark(shape: shape, color: color(cell.tone), size: layout.markSize)
                            .position(center(cell))
                    }
                }
                CalendarHitArea(cells: cells, layout: layout, label: label, select: select)
            }
        }
        .frame(width: layout.width(for: layout.weeks), height: layout.cellPitch * 7)
    }
}

private struct CalendarHitArea: View {
    let cells: [HeatDay]
    let layout: CalendarHeatmapLayout
    let label: (HeatDay) -> String
    let select: (Date) -> Void
    @State private var hovered: Int?

    private func hit(_ point: CGPoint) -> HeatDay? {
        guard let first = cells.first, point.x >= 0, point.y >= 0, point.y < 7 * layout.cellPitch else { return nil }
        let id = Int(point.x / layout.cellPitch) * 7 + Int(point.y / layout.cellPitch)
        let index = id - first.id
        return cells.indices.contains(index) ? cells[index] : nil
    }

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                let id: Int?
                switch phase {
                case .active(let point): id = hit(point)?.id
                case .ended: id = nil
                }
                if hovered != id { hovered = id }
            }
            .onTapGesture { point in if let cell = hit(point) { select(cell.date) } }
            .overlay(alignment: .topLeading) {
                if let hovered, let first = cells.first, cells.indices.contains(hovered - first.id) {
                    let cell = cells[hovered - first.id]
                    Color.clear.frame(width: layout.cellPitch, height: layout.cellPitch)
                        .usageHoverAnchor(label(cell))
                        .position(x: (CGFloat(cell.column) + 0.5) * layout.cellPitch,
                                  y: (CGFloat(cell.row) + 0.5) * layout.cellPitch)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityChildren {
                ForEach(cells) { cell in
                    Button(label(cell)) { select(cell.date) }
                        .accessibilityAddTraits(cell.tone == .selected ? .isSelected : [])
                }
            }
    }
}

struct CalendarHeatmapLayout {
    let width: CGFloat
    let weeks: Int
    let axisWidth: CGFloat
    let axisGap: CGFloat = 6
    let headingHeight: CGFloat = 27
    private let referenceMark: CGFloat = 22
    private let referencePitch: CGFloat = 28.4

    var cellPitch: CGFloat {
        let gridWidth = width - axisWidth - axisGap
        return min(referencePitch, max(1, gridWidth / CGFloat(weeks)))
    }
    var markSize: CGFloat { cellPitch * referenceMark / referencePitch }
    var markInset: CGFloat { (cellPitch - markSize) / 2 }
    var badgeSize: CGFloat { min(9, max(4.5, markSize * 0.49)) }

    func width(for columns: Int) -> CGFloat { CGFloat(columns) * cellPitch }
}
