import AppKit
import Darwin
import YUsageCore

struct QuotaActivity {
    var active: Set<Agent> = []
    var running: Set<Agent> = []

    @MainActor
    static func current() -> Self {
        let workspace = NSWorkspace.shared
        let front = workspace.frontmostApplication?.bundleIdentifier
        let bundles = Set(workspace.runningApplications.compactMap(\.bundleIdentifier))
        var result = Self()
        for agent in Agent.supportedAgents {
            guard let id = agent.desktopBundleIdentifier else { continue }
            if bundles.contains(id) { result.running.insert(agent.quotaOwner) }
            if id == front { result.active.insert(agent.quotaOwner) }
        }

        // Match local executable names only. Never inspect command lines or environments.
        let tools: [String: Agent] = ["codex": .codex, "grok": .grok, "agy": .antigravity,
                                     "kimi": .kimi, "copilot": .copilot]
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return result }
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = processes.count * stride
        let status = processes.withUnsafeMutableBytes { sysctl(&mib, 4, $0.baseAddress, &size, nil, 0) }
        guard status == 0 else { return result }
        for process in processes.prefix(size / stride) {
            let name = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if let agent = tools[name] { result.active.insert(agent) }
        }
        return result
    }
}

struct QuotaRefreshPolicy {
    static let pollInterval: TimeInterval = 10 * 60

    private var lastAttempt: [Agent: Date] = [:]
    private var cooldown: [Agent: TimeInterval] = [:]

    func retryAt(_ agent: Agent, now: Date) -> Date? {
        guard agent.quotaNeedsNetwork, let last = lastAttempt[agent], let delay = cooldown[agent] else { return nil }
        let retry = last.addingTimeInterval(delay)
        return retry > now ? retry : nil
    }

    func shouldRead(_ agent: Agent, reading: QuotaReading?, activity: QuotaActivity,
                    manual: Bool, now: Date) -> Bool {
        if agent == .claude || agent == .gemini || agent == .opencode { return true }
        if retryAt(agent, now: now) != nil { return false }
        if manual { return true }
        let last = lastAttempt[agent] ?? .distantPast
        let checked = max(last, reading?.capturedAt ?? .distantPast)
        // Check a known reset once, even if the app closed since the last reading.
        if let reading, reading.groups.contains(where: { group in
            group.windows.values.contains { window in
                guard let due = window.resetAt else { return false }
                return checked < due && due <= now
            }
        }) { return true }
        if activity.active.contains(agent) { return now.timeIntervalSince(checked) >= Self.pollInterval }
        return activity.running.contains(agent) && now.timeIntervalSince(checked) >= 900
    }

    mutating func record(_ agent: Agent, issue: ProbeIssue?, now: Date) {
        lastAttempt[agent] = now
        if issue == .throttled {
            cooldown[agent] = min(7_200, (cooldown[agent] ?? 450) * 2)
        } else {
            cooldown[agent] = nil
        }
    }
}
