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
    private enum Frontmost: Equatable {
        case agent(Agent)
        case manager
    }
    private static let managerBundleIdentifiers: Set<String> = [
        "com.stablyai.orca", "com.t3tools.t3code", "com.cmuxterm.app", "local.ydouble"
    ]
    private var frontmost: Frontmost?
    private var cycleIndex = 0
    public private(set) var rotationAt: Date?

    public init() {}

    @discardableResult
    public mutating func setFrontmost(bundleIdentifier: String?, now: Date) -> Bool {
        let application: Frontmost? = bundleIdentifier.flatMap { identifier in
            if Self.managerBundleIdentifiers.contains(identifier) { return .manager }
            return Agent.supportedAgents.first { $0.desktopBundleIdentifier == identifier }.map { .agent($0.quotaOwner) }
        }
        guard application != frontmost else { return false }
        frontmost = application
        rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public func effectiveMode(_ mode: MenuMode) -> MenuMode {
        frontmost == .manager ? .pinned : mode
    }

    private var foregroundAgent: Agent? {
        if case .agent(let agent) = frontmost { return agent }
        return nil
    }

    public mutating func advance(
        mode: MenuMode, panelOpen: Bool, now: Date,
        eligible: [Agent] = Agent.allCases.filter(\.monitorsQuota)
    ) -> Bool {
        let quotas = Self.quotaAgents(eligible)
        guard effectiveMode(mode) == .rotate, quotas.count > 1, foregroundAgent.map(quotas.contains) != true, !panelOpen else {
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
        let mode = effectiveMode(mode)
        let quotas = Self.quotaAgents(eligible)
        if mode != .followApps, let foregroundAgent, quotas.contains(foregroundAgent) { return [foregroundAgent] }
        guard let first = quotas.first else { return [] }
        var favorites: [Agent] { Self.quotaAgents(pinned).filter(quotas.contains) }
        switch mode {
        case .pinned:
            let selected = favorites
            return selected.isEmpty ? [first] : selected
        case .rotate: return [quotas[cycleIndex % quotas.count]]
        case .events:
            let eventQuota = pendingEvent?.quotaOwner
            return [eventQuota.flatMap { quotas.contains($0) ? $0 : nil } ?? favorites.first ?? first]
        case .followApps:
            let runningQuotas = Set(Agent.supportedAgents.compactMap { agent -> Agent? in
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
