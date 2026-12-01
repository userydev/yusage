import Foundation

/// Standard text API list price in USD per million tokens, using the short-lived cache write rate.
public struct ModelPrice: Hashable, Sendable {
    public let input, output, cacheRead: Double
    public let cacheWrite: Double?
    public let source: String
    public let checkedOn: String
    public let effectiveFrom: Date?
}

struct ModelTariff {
    let standard: ModelPrice
    var changedAt: TimeInterval?
    var promptLimit: Int?
    var alternate: ModelPrice?

    func price(at time: TimeInterval, context: Int?) -> ModelPrice? {
        if let limit = promptLimit {
            guard let context else { return nil }
            if context > limit { return alternate }
        }
        if let changedAt, time >= changedAt { return alternate }
        return standard
    }
}

public enum ModelPrices {
    private static let entries: [String: ModelTariff] = {
        var result: [String: ModelTariff] = [:]
        func add(_ names: [String], _ source: String, _ input: Double, _ output: Double, _ read: Double, _ write: Double?,
                 after date: TimeInterval? = nil, over limit: Int? = nil, factor: Double = 1, outputFactor: Double? = nil) {
            for name in names {
                let link = source.contains("aistudio.google") ? source + "#" + name : source
                func rates(_ multiplier: Double, _ outputMultiplier: Double, effectiveFrom: TimeInterval? = nil) -> ModelPrice {
                    ModelPrice(input: input * multiplier, output: output * outputMultiplier, cacheRead: read * multiplier,
                               cacheWrite: write.map { $0 * multiplier }, source: link, checkedOn: "2026-12-01",
                               effectiveFrom: effectiveFrom.map(Date.init(timeIntervalSince1970:)))
                }
                result[name] = ModelTariff(standard: rates(1, 1), changedAt: date, promptLimit: limit,
                                          alternate: factor == 1 ? nil : rates(factor, outputFactor ?? factor, effectiveFrom: date))
            }
        }
        let models = "https://developers.openai.com/api/docs/models/"
        add(["gpt-6.2-astra"], models + "gpt-6.2-astra", 8, 40, 0.4, 10, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6-astra"], models + "gpt-6-astra", 10, 50, 1, 12.5, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6.2-sol"], models + "gpt-6.2-sol", 2, 10, 0.1, 2.5, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6.1-sol"], models + "gpt-6.1-sol", 2, 10, 0.1, 2.5, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6-sol"], models + "gpt-6-sol", 2, 10, 0.2, 2.5, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6.1-terra"], models + "gpt-6.1-terra", 1, 5, 0.05, 1.25, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-6-luna"], models + "gpt-6-luna", 0.1, 0.5, 0.01, 0.125, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-5.4"], models + "gpt-5.4", 2.5, 15, 0.25, nil, over: 272_000, factor: 2, outputFactor: 1.5)
        add(["gpt-5.4-mini"], models + "gpt-5.4-mini", 0.75, 4.5, 0.075, nil)
        add(["gpt-5.3-codex"], models + "gpt-5.3-codex", 1.75, 14, 0.175, nil)
        let claude = "https://platform.claude.com/docs/en/about-claude/pricing"
        add(["claude-opus-5-5"], claude, 4, 20, 0.2, 5)
        add(["claude-sonnet-5-5"], claude, 2, 10, 0.1, 2.5)
        add(["claude-haiku-5-5"], claude, 0.1, 0.5, 0.01, 0.125, over: 100_000, factor: 5)
        add(["claude-opus-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6", "claude-opus-4-5"], claude, 5, 25, 0.5, 6.25)
        add(["claude-sonnet-4-6", "claude-sonnet-4-5", "claude-sonnet-4"], claude, 3, 15, 0.3, 3.75)
        add(["claude-fable-5-2", "claude-mythos-5-2"], claude, 8, 40, 0.2, 10)
        add(["claude-opus-4", "claude-opus-4-1"], claude, 15, 75, 1.5, 18.75)
        add(["claude-haiku-4-5"], claude, 1, 5, 0.1, 1.25)
        let google = "https://aistudio.google.com/docs/pricing"
        add(["gemini-4-neon"], google, 3, 15, 0.15, nil)
        // Published date changes use midnight UTC. Quarter-hour spans never straddle these boundaries.
        add(["gemini-4-argon", "gemini-4-carbon"], google, 2, 10, 0.1, nil, after: 1_796_083_200, factor: 2)
        add(["gemini-4-hydrogen"], google, 1.5, 7.5, 0.075, nil)
        add(["gemini-3.8-flash"], google, 0.75, 3.75, 0.075, nil, after: 1_798_761_600, factor: 2)
        add(["grok-4.7"], "https://docs.grok.com/developers/models/grok-4.7", 2, 6, 0.5, nil)
        return result
    }()

    public static func price(for model: String, at date: Date = .now, context: Int = 0) -> ModelPrice? {
        tariff(for: model)?.price(at: date.timeIntervalSince1970, context: context)
    }

    static func tariff(for model: String) -> ModelTariff? {
        var name = model.lowercased()
        if let exact = entries[name] { return exact }
        if let separator = name.lastIndex(of: "-"),
           ["high", "medium", "low", "latest", "xhigh"].contains(name[name.index(after: separator)...]) {
            name.removeSubrange(separator...)
            if let match = entries[name] { return match }
        }
        // Snapshot suffixes are YYYYMMDD or YYYY-MM-DD. Keep numeric model versions intact.
        func decimal(_ text: Substring, count: Int) -> Bool {
            text.utf8.count == count && text.utf8.allSatisfy { (48...57).contains($0) }
        }
        guard let last = name.lastIndex(of: "-") else { return nil }
        let suffix = name[name.index(after: last)...]
        if decimal(suffix, count: 8) { return entries[String(name[..<last])] }
        guard decimal(suffix, count: 2), let month = name[..<last].lastIndex(of: "-"),
              decimal(name[name.index(after: month)..<last], count: 2),
              let year = name[..<month].lastIndex(of: "-"),
              decimal(name[name.index(after: year)..<month], count: 4) else { return nil }
        return entries[String(name[..<year])]
    }
}
