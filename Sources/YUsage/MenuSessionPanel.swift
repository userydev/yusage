import SwiftUI
import YUsageCore

struct MenuSessionPanel: View {
    let locale: AppLocale
    @State private var manualID: String?
    @State private var list: CodexSessionLocator.Snapshot?
    @State private var reading: (url: URL, value: CodexSessionDiagnostics?)?
    let reader: CodexSessionReader

    private var current: CodexSessionLocator.Session? {
        guard let manualID else { return list?.sessions.first }
        return list?.sessions.first { $0.id == manualID }
    }
    private var source: String {
        if manualID != nil { return locale.text("手动选择") }
        return locale.text(list?.focusedID != nil ? "跟随 Codex" : "最近活动")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let list {
                HStack {
                    Text(source).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button(locale.text("自动跟随")) { manualID = nil }
                        Divider()
                        ForEach(list.sessions) { session in
                            Button {
                                manualID = session.id
                            } label: {
                                let title = session.project + " · " + String(session.title.prefix(42))
                                if manualID == session.id { Label(title, systemImage: "checkmark") }
                                else { Text(title) }
                            }
                        }
                    } label: {
                        Text(locale.text("切换会话"))
                    }.menuStyle(.borderlessButton).fixedSize().controlSize(.small)
                }
                if let session = current {
                    HStack(alignment: .top, spacing: 6) {
                        AgentMark(agent: .codex).frame(width: 15, height: 15)
                        Text(session.title).font(.system(size: 13, weight: .semibold)).lineLimit(2).help(session.title)
                    }
                    if let reading, reading.url == session.logURL {
                        if let value = reading.value {
                            MenuSessionReadout(session: session, value: value, locale: locale).id(session.id)
                        } else {
                            message("暂时无法读取会话日志")
                        }
                    } else { message("正在读取会话日志…") }
                } else {
                    message(manualID != nil ? "所选会话已不可用，请切换会话。" : "未找到可读取的本机 Codex 会话。")
                }
            } else { message("正在读取会话日志…") }
        }
        .font(.system(size: 12))
        .frame(width: 355, alignment: .leading)
        .task(id: manualID) {
            let selection = manualID
            while !Task.isCancelled {
                let snapshot = await CodexSessionLocator.snapshot(including: selection)
                guard !Task.isCancelled, manualID == selection else { return }
                if list != snapshot { list = snapshot }
                if let url = current?.logURL {
                    let result = try? await reader.read(url)
                    guard !Task.isCancelled, manualID == selection else { return }
                    if reading?.url != url || reading?.value != result { reading = (url, result) }
                } else { reading = nil }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    private func message(_ key: String) -> some View {
        Text(locale.text(key)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 110)
    }
}

struct MenuSessionReadout: View {
    let session: CodexSessionLocator.Session
    let value: CodexSessionDiagnostics
    let locale: AppLocale
    private var updated: Date { value.updatedAt ?? session.updatedAt }

    static func status(_ value: CodexSessionDiagnostics, at date: Date) -> String {
        switch value.status {
        case .running:
            guard let stamp = value.updatedAt, date.timeIntervalSince(stamp) < 180 else { return "暂无新活动" }
            return "运行中"
        case .completed: return "本轮完成"
        case .failed: return "本轮失败"
        case .interrupted: return "已中断"
        case .unknown: return "状态未知"
        }
    }

    var body: some View {
        let tokens = SessionTokenBreakdown(value.usage)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text([session.project, value.model].compactMap { $0 }.joined(separator: " · "))
                    .lineLimit(1).foregroundStyle(.secondary).help(session.project)
                Spacer(minLength: 2)
                TimelineView(.periodic(from: .now, by: 10)) { tick in
                    let status = Self.status(value, at: tick.date)
                    HStack(spacing: 4) {
                        Circle().fill(status == "运行中" ? Color.green : status == "本轮失败" ? .red : .secondary).frame(width: 6, height: 6)
                        Text(locale.text(status))
                    }.fixedSize()
                }
            }
            HStack {
                Text(locale.text("%lld 次请求", value.requests))
                if value.compactions > 0 { Text(locale.text("压缩 %lld 次", value.compactions)) }
                Spacer()
                Text(locale.noteDate(updated))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if value.isPartial {
                        Text(locale.text("部分日志无法解析，明细可能不全。")).font(.caption).foregroundStyle(.secondary)
                    }
                    if tokens.total > 0 {
                        SessionTokenView(tokens: tokens, locale: locale)
                        CodexRequestView(snapshot: value, locale: locale)
                        if let advice = SessionExplanation.mix(tokens, requests: value.requests, locale: locale) {
                            Label(advice, systemImage: "lightbulb").font(.system(size: 11))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else { Text(locale.text("尚未记录 Token 用量。")).foregroundStyle(.secondary) }
                    Divider()
                    CodexContextSources(snapshot: value, locale: locale, showsPartialWarning: false)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 6)
            }.frame(height: 355)
        }.font(.system(size: 12)).monospacedDigit()
    }
}
