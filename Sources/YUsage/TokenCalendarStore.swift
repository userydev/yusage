import Foundation
import Combine
import YUsageCore

@MainActor
final class TokenCalendarStore: ObservableObject {
    @Published private(set) var snapshot = DailyTokenSnapshot()
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private(set) var amounts: [String: Int64] = [:]
    private(set) var monthlyTotals: [String: Int64] = [:]
    private(set) var monthlyPeaks: [String: Int64] = [:]
    let hasInitialIndex: Bool
    private let files: UsageFiles
    private let index: DailyTokenIndex

    init(files: UsageFiles, snapshot: DailyTokenSnapshot = DailyTokenSnapshot()) {
        hasInitialIndex = FileManager.default.fileExists(atPath: files.directory.appending(path: "daily-tokens.sqlite").path)
        self.files = files
        self.snapshot = snapshot
        index = DailyTokenIndex(directory: files.directory)
        updateAmounts(snapshot.days)
    }

    func makeUsageAnalysisProvider() -> any UsageAnalysisProviding {
        UsageAnalysisService(index: index, files: files)
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !loading else { return nil }
        loading = true
        // Keep indexing when the user navigates to quotas or closes the workspace.
        return Task(priority: .utility) {
            defer { loading = false }
            do {
                let final = try await index.refresh { [weak self] partial in
                    await self?.receive(partial)
                }
                receive(final)
                if failed { failed = false }
            } catch {
                failed = true
            }
        }
    }

    private func receive(_ value: DailyTokenSnapshot) {
        guard snapshot != value else { return }
        if snapshot.days != value.days { updateAmounts(value.days) }
        snapshot = value
    }

    private func updateAmounts(_ days: [String: [Agent: Int64]]) {
        amounts = days.mapValues { $0.values.reduce(0, +) }
        monthlyTotals = [:]
        monthlyPeaks = [:]
        for (key, amount) in amounts {
            let month = String(key.prefix(7))
            monthlyTotals[month, default: 0] += amount
            monthlyPeaks[month] = max(monthlyPeaks[month] ?? 0, amount)
        }
    }
}
