import Foundation
import Combine
import YUsageCore

@MainActor
final class TokenCalendarStore: ObservableObject {
    @Published private(set) var snapshot = DailyTokenSnapshot()
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private let index: DailyTokenIndex

    init(files: UsageFiles, snapshot: DailyTokenSnapshot = DailyTokenSnapshot()) {
        self.snapshot = snapshot
        index = DailyTokenIndex(directory: files.directory)
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        // Keep indexing when the user navigates to quotas or closes the workspace.
        Task(priority: .utility) {
            defer { loading = false }
            do {
                snapshot = try await index.refresh { [weak self] partial in
                    await self?.receive(partial)
                }
                failed = false
            } catch {
                failed = true
            }
        }
    }

    private func receive(_ value: DailyTokenSnapshot) { snapshot = value }
}
