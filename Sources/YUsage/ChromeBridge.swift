import Foundation
import YUsageCore

enum ChromeBridge {
    static let origin = "chrome-extension://jfhnepkjllgdljgmbbbgfahnjgdjamlk/"
    static let notification = Notification.Name("work.ydev.yusage.chrome.updated")

    // One native message per process, before NSApplication is created. Never write to quota.json here.
    static func run(files: UsageFiles) {
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        func receive(_ size: Int) throws -> Data {
            var bytes = Data()
            while bytes.count < size {
                guard let data = try input.read(upToCount: size - bytes.count), !data.isEmpty else {
                    throw ProbeIssue.invalidResponse
                }
                bytes.append(data)
            }
            return bytes
        }
        func respond(_ json: String) {
            let data = Data(json.utf8)
            let frame = withUnsafeBytes(of: UInt32(data.count).littleEndian) { Data($0) } + data
            try? output.write(contentsOf: frame)
        }
        do {
            let size = try receive(4).withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
            guard (1...2048).contains(size) else { throw ProbeIssue.invalidResponse }
            let payload = try receive(size)
            if files.read(UsageSettings.self, from: "settings.json")?.isMonitoring(.gemini) == false {
                respond(#"{"ok":false,"paused":true}"#)
                return
            }
            if (try? JSONDecoder().decode([String: String].self, from: payload)) != ["type": "check"] {
                let snapshot = try GoogleChrome(data: payload)
                try files.write(snapshot, to: GoogleChrome.filename(snapshot.source))
                DistributedNotificationCenter.default().postNotificationName(notification, object: nil,
                    userInfo: nil, deliverImmediately: true)
            }
            respond(#"{"ok":true}"#)
        } catch {
            respond(#"{"ok":false}"#)
        }
    }
}
