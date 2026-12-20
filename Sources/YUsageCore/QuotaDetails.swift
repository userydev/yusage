import Foundation

/// Display-only information, excluded from reset detection and usage accounting.
public struct CodexDetails: Codable, Sendable, Equatable {
    public let plan: String?
    public let ordinaryUsageAllowed: Bool?
    public let spendControlReached: Bool?
    public let limitReason: String?

    public var sharesChatGPTAllowance: Bool {
        ["pro", "prolite", "plus", "business", "businesspremium"].contains(plan?.lowercased() ?? "")
    }
}

public struct GrokDetails: Codable, Sendable, Equatable {
    public let mode: String?
    public let usedCents: Int?
}

public struct ClaudeDetails: Codable, Sendable, Equatable {
    public struct Model: Codable, Sendable, Equatable {
        public let name: String
        public let used: Double
        public let weeklyShare: Double?
        public let resetAt: Date?
    }

    public let capturedAt: Date
    public let models: [Model]
    public let distribution: [String: Double]
    public let pace: String?
    public let runsOutAt: Date?
    public let extraEnabled: Bool?
    public let extraUsed: Double?
    public let extraLimit: Double?
    public let currency: String?
    public let limitReached: Bool?
}

// Optional labels from provider payloads are identifiers, never arbitrary prose.
func quotaLabel(_ value: String?) -> String? {
    guard let value, !value.isEmpty, value.utf8.count <= 48,
          value.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
              (48...57).contains($0) || [32, 45, 46, 95].contains($0) }) else { return nil }
    return value
}
