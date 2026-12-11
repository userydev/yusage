import Foundation

public enum MenuMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case pinned, rotate, events, followApps

    public var id: Self { self }
    public var name: String {
        switch self {
        case .pinned: "自选常驻"
        case .rotate: "单格轮询"
        case .events: "事件优先"
        case .followApps: "跟随应用"
        }
    }
}

public struct MenuSelection {
    static let dwell: TimeInterval = 12
    private var frontmost: Agent?
    private var cycleIndex = 0
    private var rotationAt: Date?

    public init() {}

    @discardableResult
    public mutating func setFrontmost(bundleIdentifier: String?, now: Date) -> Bool {
        let agent = bundleIdentifier.flatMap { identifier in
            Agent.allCases.first { $0.desktopBundleIdentifier == identifier }
        }
        guard agent != frontmost else { return false }
        frontmost = agent
        rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public mutating func advance(
        mode: MenuMode, panelOpen: Bool, now: Date,
        eligible: [Agent] = Agent.allCases.filter(\.monitorsQuota), cursorUsesGrokQuota: Bool = false
    ) -> Bool {
        let eligible = cursorUsesGrokQuota ? eligible.filter { $0 != .cursor } : eligible
        let foregroundQuota = frontmost?.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota)
        guard mode == .rotate, eligible.count > 1, foregroundQuota.map(eligible.contains) != true, !panelOpen else {
            rotationAt = nil
            return false
        }
        guard let rotationAt else {
            self.rotationAt = now.addingTimeInterval(Self.dwell)
            return false
        }
        guard now >= rotationAt else { return false }
        cycleIndex = (cycleIndex + 1) % eligible.count
        self.rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public func agents(
        mode: MenuMode, pinned: [Agent], pendingEvent: Agent?,
        eligible: [Agent] = Agent.allCases.filter(\.monitorsQuota), runningBundleIdentifiers: Set<String> = [],
        cursorUsesGrokQuota: Bool = false
    ) -> [Agent] {
        let eligible = cursorUsesGrokQuota ? eligible.filter { $0 != .cursor } : eligible
        if mode != .followApps, let foregroundQuota = frontmost?.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota),
           eligible.contains(foregroundQuota) { return [foregroundQuota] }
        guard let first = eligible.first else { return [] }
        let favorites = Self.pinnedQuotaAgents(pinned, cursorUsesGrokQuota: cursorUsesGrokQuota).filter(eligible.contains)
        switch mode {
        case .pinned: return favorites.isEmpty ? [first] : favorites
        case .rotate: return [eligible[cycleIndex % eligible.count]]
        case .events:
            let eventQuota = pendingEvent?.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota)
            return [eventQuota.flatMap { eligible.contains($0) ? $0 : nil } ?? favorites.first ?? first]
        case .followApps:
            let runningQuotas = Set(Agent.allCases.compactMap { agent -> Agent? in
                guard let bundle = agent.desktopBundleIdentifier, runningBundleIdentifiers.contains(bundle) else { return nil }
                return agent.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota)
            })
            return eligible.filter(runningQuotas.contains)
        }
    }

    public static func pinnedQuotaAgents(_ pinned: [Agent], cursorUsesGrokQuota: Bool) -> [Agent] {
        pinned.reduce(into: []) { result, agent in
            let quota = agent.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota)
            if !result.contains(quota) { result.append(quota) }
        }
    }
}
