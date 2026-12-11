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
        eligible: [Agent] = Agent.allCases.filter(\.monitorsQuota)
    ) -> Bool {
        let quotas = Self.quotaAgents(eligible)
        guard mode == .rotate, quotas.count > 1, frontmost.map(eligible.contains) != true, !panelOpen else {
            rotationAt = nil
            return false
        }
        guard let rotationAt else {
            self.rotationAt = now.addingTimeInterval(Self.dwell)
            return false
        }
        guard now >= rotationAt else { return false }
        cycleIndex = (cycleIndex + 1) % quotas.count
        self.rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public func agents(
        mode: MenuMode, pinned: [Agent], pendingEvent: Agent?,
        eligible: [Agent] = Agent.allCases.filter(\.monitorsQuota), runningBundleIdentifiers: Set<String> = []
    ) -> [Agent] {
        if mode != .followApps, let frontmost, eligible.contains(frontmost) { return [frontmost.quotaOwner] }
        let quotas = Self.quotaAgents(eligible)
        guard let first = quotas.first else { return [] }
        let favorites = Self.quotaAgents(pinned).filter(quotas.contains)
        switch mode {
        case .pinned: return favorites.isEmpty ? [first] : favorites
        case .rotate: return [quotas[cycleIndex % quotas.count]]
        case .events:
            let eventQuota = pendingEvent?.quotaOwner
            return [eventQuota.flatMap { quotas.contains($0) ? $0 : nil } ?? favorites.first ?? first]
        case .followApps:
            let runningQuotas = Set(eligible.compactMap { agent -> Agent? in
                guard let bundle = agent.desktopBundleIdentifier, runningBundleIdentifiers.contains(bundle) else { return nil }
                return agent.quotaOwner
            })
            return quotas.filter(runningQuotas.contains)
        }
    }

    public static func quotaAgents(_ agents: [Agent]) -> [Agent] {
        agents.reduce(into: []) { result, agent in
            let quota = agent.quotaOwner
            if !result.contains(quota) { result.append(quota) }
        }
    }
}
