import Foundation

public enum MenuMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case pinned, rotate, events

    public var id: Self { self }
    public var name: String {
        switch self {
        case .pinned: "自选常驻"
        case .rotate: "单格轮询"
        case .events: "事件优先"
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
        let agent: Agent? = switch bundleIdentifier {
        case "com.openai.codex": .codex
        case "com.anthropic.claudefordesktop": .claude
        case "com.google.antigravity": .antigravity
        default: nil
        }
        guard agent != frontmost else { return false }
        frontmost = agent
        rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public mutating func advance(mode: MenuMode, panelOpen: Bool, now: Date) -> Bool {
        guard mode == .rotate, frontmost == nil, !panelOpen else {
            rotationAt = nil
            return false
        }
        guard let rotationAt else {
            self.rotationAt = now.addingTimeInterval(Self.dwell)
            return false
        }
        guard now >= rotationAt else { return false }
        cycleIndex = (cycleIndex + 1) % Agent.allCases.count
        self.rotationAt = now.addingTimeInterval(Self.dwell)
        return true
    }

    public func agents(mode: MenuMode, pinned: [Agent], pendingEvent: Agent?) -> [Agent] {
        if let frontmost { return [frontmost] }
        switch mode {
        case .pinned: return pinned.isEmpty ? [.codex] : pinned
        case .rotate: return [Agent.allCases[cycleIndex]]
        case .events: return [pendingEvent ?? pinned.first ?? .codex]
        }
    }
}
