import AppKit
import ApplicationServices
import YUsageCore

// This reader never activates an application, changes selection, sends keys or requests trust.
enum GooglePanels {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func read(includeBrowser: Bool) async -> ProbeReport {
        guard trusted else { return ProbeReport(issue: .noLocalSnapshot) }
        return await Task.detached(priority: .utility) {
            var reader = Reader()
            let gemini = reader.geminiText()
            if !includeBrowser { return GoogleUsage.parse(gemini: gemini) }
            let web = reader.browserText()
            return GoogleUsage.parse(gemini: gemini, flow: web.flow, colab: web.colab)
        }.value
    }

    static func allows(_ url: URL) -> GoogleUnit? {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil else { return nil }
        switch url.host?.lowercased() {
        case "flow.google.com" where ["", "/"].contains(url.path): return .flow
        case "labs.google" where url.path == "/fx/tools/flow": return .flow
        case "one.google.com" where url.path == "/ai/activity": return .flow
        case "colab.research.google.com" where url.path == "/notebooks/pro.ipynb": return .colab
        default: return nil
        }
    }

    private struct Reader {
        let deadline = ContinuousClock.now + .seconds(3)
        var budget = 1800

        func attribute<T>(_ node: AXUIElement, _ key: String) -> T? {
            guard ContinuousClock.now < deadline else { return nil }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
            return value as? T
        }

        func windows(_ id: String) -> [AXUIElement] {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).flatMap { app -> [AXUIElement] in
                let element = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(element, 0.15)
                let list: [AXUIElement] = attribute(element, kAXWindowsAttribute) ?? []
                return Array(list.prefix(10))
            }
        }

        mutating func geminiText() -> String {
            guard let id = Agent.gemini.desktopBundleIdentifier else { return "" }
            for window in windows(id) {
                let title: String = attribute(window, kAXTitleAttribute) ?? ""
                guard ["Usage limits", "用量限额", "使用限制", "用量限制"].contains(title) else { continue }
                return labels(window, target: .ai)
            }
            return ""
        }

        mutating func browserText() -> (flow: String, colab: String) {
            var found: [GoogleUnit: String] = [:]
            var ambiguous = Set<GoogleUnit>()
            for id in ["com.google.Chrome", "com.apple.Safari", "com.google.Chrome.beta", "com.microsoft.edgemac"] {
                for window in windows(id) {
                    let title: String = attribute(window, kAXTitleAttribute) ?? ""
                    guard ["Flow", "Colab", "Credit History", "点数活动", "积分记录"].contains(where: title.contains) else { continue }
                    guard let (web, unit) = webArea(window) else { continue }
                    let text = labels(web, target: unit)
                    if text.isEmpty { continue }
                    if found[unit] != nil { ambiguous.insert(unit) }
                    found[unit] = text
                }
            }
            return (ambiguous.contains(.flow) ? "" : found[.flow] ?? "",
                    ambiguous.contains(.colab) ? "" : found[.colab] ?? "")
        }

        mutating func webArea(_ node: AXUIElement, depth: Int = 0) -> (AXUIElement, GoogleUnit)? {
            guard budget > 0, depth < 18, ContinuousClock.now < deadline else { return nil }
            budget -= 1
            let role: String = attribute(node, kAXRoleAttribute) ?? ""
            if role == "AXWebArea" {
                let raw: Any? = attribute(node, kAXURLAttribute)
                guard let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:)),
                      let unit = GooglePanels.allows(url) else { return nil }
                return (node, unit)
            }
            if ["AXToolbar", "AXTabGroup", "AXTextField", "AXList", "AXMenuBar"].contains(role) { return nil }
            let children: [AXUIElement] = attribute(node, kAXChildrenAttribute) ?? []
            for child in children.prefix(100) {
                if let match = webArea(child, depth: depth + 1) { return match }
            }
            return nil
        }

        mutating func labels(_ node: AXUIElement, target: GoogleUnit, depth: Int = 0) -> String {
            guard budget > 0, depth < 32, ContinuousClock.now < deadline else { return "" }
            budget -= 1
            let role: String = attribute(node, kAXRoleAttribute) ?? ""
            if ["AXTextArea","AXTextField","AXSecureTextField","AXToolbar","AXMenuBar","AXTable","AXOutline"].contains(role)
                || (depth > 0 && role == "AXWebArea") { return "" }
            if role == kAXStaticTextRole || role == "AXLink" || role == "AXHeading" {
                let primary = role == "AXLink" ? kAXDescriptionAttribute : kAXValueAttribute
                let value: String = attribute(node, primary) ?? attribute(node, kAXDescriptionAttribute) ?? ""
                if value.utf8.count > 1800 { return "" }
                switch target {
                case .ai: return value
                case .flow:
                    if ["Flow credits","Flow 点数","Flow 积分","Resets","Refreshes","重置时间","刷新时间"].contains(where: value.contains) {
                        return value
                    }
                case .colab:
                    if ["compute units", "计算单元"].contains(where: value.contains) { return value }
                }
                if role != "AXLink" { return "" }
            }
            let children: [AXUIElement] = attribute(node, kAXChildrenAttribute) ?? []
            var text = ""
            for child in children.prefix(160) {
                let line = labels(child, target: target, depth: depth + 1)
                if !line.isEmpty { text += " " + line }
                if text.utf8.count > 8192 || budget == 0 { break }
            }
            return text
        }
    }
}
