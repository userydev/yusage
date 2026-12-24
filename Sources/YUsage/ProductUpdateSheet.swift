import AppKit
import SwiftUI

struct ProductUpdateSheet: View {
    let locale: AppLocale
    let offline: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .checking
    @State private var progress: Double = 0

    enum Phase: Equatable {
        case checking, current, available(ProductUpdate.Release), downloading(ProductUpdate.Release)
        case ready(ProductUpdate.Download), opened, revealed, failed(ProductUpdate.Failure)

        func discardUnclaimedDownload() {
            if case .ready(let download) = self { download.discard() }
        }

        @MainActor
        func handOff(open: (URL) -> Bool, reveal: ([URL]) -> Void) -> Phase {
            guard case .ready(let download) = self else { return self }
            if open(download.file) { return .opened }
            reveal([download.file])
            return .revealed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 13) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 35))
                    .foregroundStyle(Color.accentColor).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(locale.text("更新 YUsage")).font(.title2.bold())
                    if let version = ProductUpdate.installedVersion {
                        Text(locale.text("当前版本 %@", "v" + version)).foregroundStyle(.secondary)
                    }
                }
            }
            status
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Link(locale.text("GitHub 发布页"), destination: releasePage)
                Spacer()
                Button(locale.text(busy ? "取消" : "关闭")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                action
            }
        }
        .frame(width: 395, alignment: .leading)
        .padding(23)
        .task(id: phase) { await perform(phase) }
        .onDisappear { phase.discardUnclaimedDownload() }
    }

    private var busy: Bool {
        switch phase {
        case .checking, .downloading: true
        default: false
        }
    }

    private var releasePage: URL {
        switch phase {
        case .available(let release), .downloading(let release): release.page
        case .ready(let download): download.release.page
        default: ProductUpdate.latestPage
        }
    }

    @ViewBuilder private var status: some View {
        switch phase {
        case .checking:
            HStack {
                ProgressView().controlSize(.small)
                Text(locale.text("正在检查 GitHub 上的最新正式版…"))
            }
        case .current:
            Label(locale.text("YUsage 已是最新版本。"), systemImage: "checkmark.circle")
        case .available(let release):
            VStack(alignment: .leading, spacing: 7) {
                Text(locale.text("发现新版本 %@", "v" + release.version)).font(.headline)
                Text(verbatim: release.name + " · " + ByteCountFormatter.string(fromByteCount: Int64(release.size), countStyle: .file))
                    .font(.callout).foregroundStyle(.secondary)
                Text(locale.text("下载后会核对文件大小和 SHA-256。请手动打开安装包完成更新。"))
            }
        case .downloading:
            ProgressView(value: progress) {
                Text(locale.text("正在下载并校验安装包…"))
            }
        case .ready:
            Label(locale.text("安装包校验通过。打开后请退出 YUsage，将新版拖入「应用程序」并选择替换。"),
                  systemImage: "checkmark.circle")
        case .opened:
            Text(locale.text("请先退出 YUsage，再将新版拖入「应用程序」并选择替换。"))
        case .revealed:
            Text(locale.text("未能自动打开安装包。请在访达中手动打开已选中的 DMG 文件。"))
        case .failed(let failure):
            Label(locale.text(failure.message), systemImage: failure == .offline ? "wifi.slash" : "exclamationmark.circle")
        }
    }

    @ViewBuilder private var action: some View {
        switch phase {
        case .available(let release):
            Button(locale.text("下载更新")) { phase = .downloading(release) }
                .buttonStyle(.borderedProminent)
        case .ready:
            Button(locale.text("打开安装包")) {
                phase = phase.handOff(open: { NSWorkspace.shared.open($0) },
                                      reveal: { NSWorkspace.shared.activateFileViewerSelecting($0) })
            }
            .buttonStyle(.borderedProminent)
        case .opened:
            Button(locale.text("退出 YUsage")) { NSApp.terminate(nil) }
        case .failed(let failure) where failure != .offline && failure != .development:
            Button(locale.text("重试")) { phase = .checking }
        default: EmptyView()
        }
    }

    private func perform(_ operation: Phase) async {
        let service = ProductUpdate(offline: offline)
        do {
            switch operation {
            case .checking:
                let result = try await service.check()
                if !Task.isCancelled { phase = result.map(Phase.available) ?? .current }
            case .downloading(let release):
                progress = 0
                let download = try await service.download(release) { value in
                    await MainActor.run { progress = value }
                }
                if Task.isCancelled { download.discard() }
                else { phase = .ready(download) }
            default: break
            }
        } catch {
            if !Task.isCancelled { phase = .failed(error as? ProductUpdate.Failure ?? .unavailable) }
        }
    }
}

private extension ProductUpdate.Failure {
    var message: String {
        switch self {
        case .offline: "当前以离线模式运行。请正常启动 YUsage 后再检查更新。"
        case .development: "此构建没有版本信息，请到 GitHub 发布页查看最新版本。"
        case .unavailable: "暂时无法连接 GitHub，请稍后重试。"
        case .rateLimited: "GitHub 暂时限制了请求，请稍后重试。"
        case .invalidRelease: "未找到可校验的正式版安装包，请查看 GitHub 发布页。"
        case .integrity: "文件大小或 SHA-256 校验失败，下载已丢弃。"
        case .save: "无法保存安装包，请检查可用空间后重试。"
        }
    }
}
