import Foundation

/// Standard text API list price in USD per million tokens, using the short-lived cache write rate.
public struct ModelPrice: Hashable, Sendable {
    public let input, output, cacheRead, cacheWrite: Double
    public let source: String
    public let checkedOn: String
}

public enum ModelPrices {
    private static let entries: [String: ModelPrice] = {
        var result: [String: ModelPrice] = [:]
        func add(_ names: [String], _ source: String, _ input: Double, _ output: Double, _ read: Double, _ write: Double) {
            for name in names {
                result[name] = ModelPrice(input: input, output: output, cacheRead: read, cacheWrite: write,
                                          source: source, checkedOn: "2026-11-30")
            }
        }
        let openAI = "https://developers.openai.com/api/docs/pricing"
        add(["gpt-6.2-astra"], openAI, 8, 40, 0.4, 10)
        add(["gpt-6-astra"], openAI, 10, 50, 1, 12.5)
        add(["gpt-6.2-sol", "gpt-6.1-sol"], openAI, 2, 10, 0.1, 2.5)
        add(["gpt-6-sol"], openAI, 2, 10, 0.2, 2.5)
        add(["gpt-6.1-terra"], openAI, 1, 5, 0.05, 1.25)
        add(["gpt-6-luna"], openAI, 0.1, 0.5, 0.01, 0.125)
        let models = "https://developers.openai.com/api/docs/models/"
        add(["gpt-5.4"], models + "gpt-5.4", 2.5, 15, 0.25, 2.5)
        add(["gpt-5.4-mini"], models + "gpt-5.4-mini", 0.75, 4.5, 0.075, 0.75)
        add(["gpt-5.3-codex"], models + "gpt-5.3-codex", 1.75, 14, 0.175, 1.75)
        let claude = "https://platform.claude.com/docs/en/about-claude/pricing"
        add(["claude-opus-5-5"], claude, 4, 20, 0.2, 5)
        add(["claude-sonnet-5-5"], claude, 2, 10, 0.1, 2.5)
        add(["claude-haiku-5-5"], claude, 0.1, 0.5, 0.01, 0.125)
        add(["claude-opus-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6", "claude-opus-4-5"], claude, 5, 25, 0.5, 6.25)
        add(["claude-sonnet-4-6", "claude-sonnet-4-5", "claude-sonnet-4"], claude, 3, 15, 0.3, 3.75)
        add(["claude-fable-5-2", "claude-mythos-5-2"], claude, 8, 40, 0.2, 10)
        add(["claude-opus-4", "claude-opus-4-1"], claude, 15, 75, 1.5, 18.75)
        add(["claude-haiku-4-5"], claude, 1, 5, 0.1, 1.25)
        let google = "https://ai.google.dev/gemini-api/docs/pricing"
        add(["gemini-4-neon"], google, 3, 15, 0.15, 3)
        add(["gemini-4-argon", "gemini-4-carbon"], google, 2, 10, 0.1, 2)
        add(["gemini-4-hydrogen"], google, 1.5, 7.5, 0.075, 1.5)
        add(["gemini-3.8-flash"], google, 0.75, 3.75, 0.075, 0.75)
        add(["grok-4.7"], "https://docs.grok.com/developers/models/grok-4.7", 2, 6, 0.5, 2)
        return result
    }()

    public static func price(for model: String) -> ModelPrice? {
        var name = model.lowercased()
        if let exact = entries[name] { return exact }
        // Only dated snapshots and known effort suffixes identify variants of the same model.
        while let separator = name.lastIndex(of: "-") {
            let suffix = name[name.index(after: separator)...]
            guard ["high", "medium", "low", "latest", "xhigh"].contains(String(suffix))
                    || (suffix.count >= 2 && suffix.allSatisfy(\.isNumber)) else { break }
            name.removeSubrange(separator...)
            if let match = entries[name] { return match }
        }
        return nil
    }
}
