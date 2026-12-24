import Foundation

/// Authored alongside each topic. Both representations use the same official destinations.
enum GuideVisual: Sendable {
    struct Row: Sendable {
        let label, value, condition: GuideText

        init(_ label: String, _ englishLabel: String, _ value: String, _ englishValue: String,
             _ condition: String, _ englishCondition: String) {
            self.label = .init(label, englishLabel)
            self.value = .init(value, englishValue)
            self.condition = .init(condition, englishCondition)
        }

        var cells: [GuideText] { [label, value, condition] }
    }

    struct Step: Sendable {
        let icon: GuideIcon
        let title, detail: GuideText

        init(_ icon: GuideIcon, _ title: String, _ englishTitle: String, _ detail: String, _ englishDetail: String) {
            self.icon = icon
            self.title = .init(title, englishTitle)
            self.detail = .init(detail, englishDetail)
        }
    }

    case table(Row, [Row], note: GuideText? = nil)
    case steps([Step], note: GuideText? = nil)

    var text: [GuideText] {
        switch self {
        case let .table(header, rows, note):
            return header.cells + rows.flatMap(\.cells) + [note].compactMap { $0 }
        case let .steps(steps, note):
            return steps.flatMap { [$0.title, $0.detail] } + [note].compactMap { $0 }
        }
    }
}

enum GuideIcon: String, Sendable, CaseIterable {
    case quota = "gauge.with.dots.needle.67percent"
    case time = "clock"
    case calendar = "calendar"
    case credits = "circle.hexagongrid.fill"
    case billing = "creditcard"
    case gift = "gift.fill"
    case plans = "square.stack.3d.up.fill"
    case key = "key.fill"
    case speed = "speedometer"
    case team = "person.2.fill"
    case school = "graduationcap.fill"
    case research = "flask.fill"
    case terminal = "terminal.fill"
    case cloud = "cloud.fill"
    case storage = "externaldrive.fill"
    case image = "photo.fill"
    case video = "video.fill"
    case music = "music.note"
    case voice = "waveform"
    case file = "doc.fill"
    case code = "chevron.left.forwardslash.chevron.right"
    case chat = "bubble.left.and.bubble.right.fill"
    case bot = "cpu.fill"
    case tools = "wrench.and.screwdriver.fill"
    case globe = "globe"
    case security = "lock.shield.fill"
    case settings = "gearshape.fill"
    case link = "link"
    case health = "heart.fill"
    case home = "house.fill"
    case store = "bag.fill"
    case book = "book.fill"
    case search = "magnifyingglass"
    case devices = "desktopcomputer"
    case email = "envelope.fill"
    case game = "gamecontroller.fill"
    case activity = "chart.bar.fill"
}
