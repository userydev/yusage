import SwiftUI

extension GuideIcon {
    var tint: Color {
        switch self {
        case .time, .calendar, .quota, .cloud, .storage, .file, .activity, .plans: .blue
        case .gift, .store, .credits, .home: .orange
        case .key, .research, .code, .terminal, .bot, .security, .billing: .teal
        case .image, .music, .video, .voice, .game, .health: .pink
        case .team, .chat, .school, .book, .email: .purple
        case .link, .tools, .globe, .speed, .search, .settings, .devices: .indigo
        }
    }
}

struct GuideSymbol: View {
    let icon: GuideIcon
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: icon.rawValue)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(icon.tint)
            .frame(width: size, height: size)
            .background(icon.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Structured terms replace the topic's prose here. A topic still has just one link to the provider.
struct GuideVisualView: View {
    let visual: GuideVisual
    let locale: AppLocale
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            switch visual {
            case let .table(header, rows, note):
                table(header, rows)
                footnote(note)
            case let .steps(steps, note):
                sequence(steps)
                footnote(note)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func table(_ header: GuideVisual.Row, _ rows: [GuideVisual.Row]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(spacing: 0) {
            line(header, heading: true)
                .background(.secondary.opacity(0.095))
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider().opacity(0.5) }
                line(row, heading: false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(locale.list(zip(header.cells, row.cells).map { $0(locale) + " " + $1(locale) }))
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.secondary.opacity(0.16)))
    }

    private func line(_ row: GuideVisual.Row, heading: Bool) -> some View {
        let padding: CGFloat = width >= 520 ? 15 : 10
        let available = max(0, width - 4 * padding)
        return HStack(alignment: .firstTextBaseline, spacing: padding) {
            Text(verbatim: row.label(locale))
                .frame(width: available * 0.24, alignment: .leading)
            Text(verbatim: row.value(locale))
                .fontWeight(heading ? .medium : .semibold).monospacedDigit()
                .frame(width: available * 0.31, alignment: .leading)
            Text(verbatim: row.condition(locale))
                .foregroundStyle(heading ? Color.secondary : Color.primary.opacity(0.78))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: heading ? 12 : 13, weight: heading ? .medium : .regular))
        .foregroundStyle(heading ? Color.secondary : Color.primary)
        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, padding).padding(.vertical, heading ? 8 : 10)
    }

    private func sequence(_ steps: [GuideVisual.Step]) -> some View {
        let stacked = width < CGFloat(steps.count) * 166
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let item = stacked ? AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
                item {
                    HStack(spacing: 10) {
                        GuideSymbol(icon: step.icon, size: 32)
                        if !stacked && index < steps.count - 1 {
                            HStack(spacing: -6) {
                                Rectangle().frame(height: 1)
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: step.title(locale)).font(.system(size: 13, weight: .semibold))
                        Text(verbatim: step.detail(locale)).font(.system(size: 13))
                            .lineSpacing(3).foregroundStyle(.primary.opacity(0.76))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(15)
        .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private func footnote(_ note: GuideText?) -> some View {
        if let note {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "info.circle").accessibilityHidden(true)
                Text(verbatim: note(locale)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}
