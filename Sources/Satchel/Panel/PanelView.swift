import AppKit
import SwiftUI

/// 面板里需要应用层处理的动作。
struct PanelActions {
    var emptyTrash: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// 点击菜单栏图标弹出的面板：标题与概况、仓库列表，底部是菜单式的工具行。
/// 仓库行与工具行用同一套行样式：左侧图标列、悬停高亮、右侧灰字操作，不另加底色卡片。
struct PanelView: View {
    @ObservedObject var store: RepoStore
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var trashHotKey: GlobalHotKey
    let actions: PanelActions

    private static let width: CGFloat = 340
    private static let rowHeight: CGFloat = 42
    private static let maxVisibleRows = 7

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            sectionHeader
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
            repoList
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

            Divider()
                .padding(.horizontal, 14)

            VStack(spacing: 2) {
                keepAwakeRow
                MenuRow(symbol: "trash", title: "清空废纸篓", action: actions.emptyTrash) {
                    Text(trashHotKey.isEnabled ? trashHotKey.shortcut.displayString : "")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Divider()
                .padding(.horizontal, 14)

            HStack(spacing: 0) {
                MenuRow(symbol: "gearshape", title: "设置…", action: actions.openSettings) { EmptyView() }
                    .keyboardShortcut(",", modifiers: .command)
                MenuRow(symbol: "power", title: "退出", action: actions.quit) { EmptyView() }
                    .keyboardShortcut("q", modifiers: .command)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(width: Self.width)
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Satchel")
                    .font(.system(size: 17, weight: .bold))
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: actions.openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("设置")
        }
    }

    private var summary: String {
        guard store.hasScanned else { return "正在查找仓库…" }
        let repos = store.repos
        guard !repos.isEmpty else { return "没有找到仓库" }
        let behind = repos.filter { $0.light == .red }.count
        let ahead = repos.filter { $0.light == .yellow }.count
        var parts: [String] = []
        if behind > 0 { parts.append("\(behind) 个落后远端") }
        if ahead > 0 { parts.append("\(ahead) 个本地领先") }
        return parts.isEmpty ? "\(repos.count) 个仓库全部同步" : parts.joined(separator: "，")
    }

    // MARK: - 仓库

    private var sectionHeader: some View {
        HStack(spacing: 4) {
            Text("仓库")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            if store.isFetchingAll || store.isSyncingAll {
                ProgressView()
                    .controlSize(.mini)
                    .padding(.leading, 4)
            }
            Spacer()
            QuietButton(symbol: "arrow.clockwise", title: "获取", help: fetchHelp) {
                Task { await store.fetchAll() }
            }
            .disabled(store.isFetchingAll || store.isSyncingAll)
            QuietButton(symbol: "arrow.triangle.2.circlepath", title: "同步", help: "先获取，再快进拉取落后的仓库、推送领先的仓库；分叉的仓库跳过") {
                Task { await store.syncAll() }
            }
            .disabled(store.isSyncingAll)
        }
        .frame(height: 24)
    }

    private var fetchHelp: String {
        var text = "检查所有仓库的远端更新（git fetch），不改动本地文件"
        if let lastFetch = store.lastFetch { text += "\n上次获取：\(Self.relative(lastFetch))" }
        return text
    }

    @ViewBuilder
    private var repoList: some View {
        let repos = store.sortedRepos
        if repos.isEmpty {
            Text(store.hasScanned ? "在设置中添加存放仓库的文件夹" : "正在查找仓库…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
        } else {
            let visible = min(repos.count, Self.maxVisibleRows)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(repos) { repo in
                        RepoRow(repo: repo, store: store)
                            .frame(height: Self.rowHeight)
                    }
                }
            }
            .frame(height: CGFloat(visible) * Self.rowHeight + (repos.count > visible ? Self.rowHeight / 2 : 0))
        }
    }

    // MARK: - 工具行

    private var keepAwakeRow: some View {
        MenuRow(
            symbol: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
            title: "保持唤醒",
            action: keepAwake.toggle
        ) {
            HStack(spacing: 8) {
                Button {
                    showDurationMenu()
                } label: {
                    HStack(spacing: 3) {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(keepAwake.isActive ? keepAwake.remainingText(now: context.date) : "定时")
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("选择保持唤醒多久")

                Toggle("", isOn: Binding(get: { keepAwake.isActive }, set: { _ in keepAwake.toggle() }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Color(nsColor: .systemGray))
                    .labelsHidden()
            }
        }
    }

    /// 在鼠标处弹出原生菜单选择时长，外观与系统菜单一致。
    private func showDurationMenu() {
        let menu = NSMenu()
        for duration in KeepAwake.durations {
            let item = ClosureMenuItem(title: duration.title) { keepAwake.start(duration) }
            menu.addItem(item)
        }
        if keepAwake.isActive {
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: "停止") { keepAwake.stop() })
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private static func relative(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "刚刚" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - 仓库行

private struct RepoRow: View {
    let repo: Repo
    @ObservedObject var store: RepoStore
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            StatusBadge(repo: repo)
            VStack(alignment: .leading, spacing: 1) {
                Text(repo.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Text(repo.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(repo.error != nil ? AnyShapeStyle(StatusLight.red.color) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(tooltip)
        .contextMenu { contextMenu }
    }

    @ViewBuilder
    private var trailing: some View {
        if let activity = repo.activity {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(activity.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 2) {
                if isHovered, repo.status?.upstream != nil {
                    QuietButton(symbol: "arrow.clockwise", title: nil, help: "检查远端更新（git fetch）") {
                        Task { await store.fetch(repo.id) }
                    }
                }
                if let action = repo.syncAction {
                    QuietButton(
                        symbol: action == .pull ? "arrow.down" : "arrow.up",
                        title: action.title,
                        help: action == .pull ? "快进拉取远端的新提交" : "推送本地提交"
                    ) {
                        Task { await store.sync(repo.id) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([repo.url]) }
        Button("在终端中打开") {
            if let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                NSWorkspace.shared.open([repo.url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        Button("拷贝路径") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(repo.url.path, forType: .string)
        }
        Divider()
        Button("检查远端更新") { Task { await store.fetch(repo.id) } }
            .disabled(repo.status?.upstream == nil || repo.activity != nil)
        if let action = repo.syncAction {
            Button(action.title) { Task { await store.sync(repo.id) } }
                .disabled(repo.activity != nil)
        }
        Divider()
        Button("不再显示此仓库") { store.hide(repo.id) }
    }

    private var tooltip: String {
        var lines = [(repo.url.path as NSString).abbreviatingWithTildeInPath]
        if let upstream = repo.status?.upstream { lines.append("上游：\(upstream)") }
        if let lastFetch = repo.lastFetch {
            lines.append("上次获取：\(lastFetch.formatted(date: .abbreviated, time: .shortened))")
        }
        if let error = repo.error { lines.append(error) }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 状态徽标

/// 状态徽标：浅色圆底 + 同色符号。形状和颜色同时区分状态，比纯色圆点安静，又不至于分不清。
private struct StatusBadge: View {
    let repo: Repo

    var body: some View {
        let tint = repo.light.color
        Image(systemName: repo.badgeSymbol)
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(tint)
            .frame(width: 20, height: 20)
            .background(Circle().fill(tint.opacity(0.14)))
    }
}

private extension Repo {
    /// ✓ 已同步，↑ 领先，↓ 落后，分支符号表示已分叉，✎ 有改动，! 出错，– 无远端或读取中。
    var badgeSymbol: String {
        if error != nil { return "exclamationmark" }
        guard let status, status.branch != nil, status.upstream != nil else { return "minus" }
        if status.behind > 0 && status.ahead > 0 { return "arrow.triangle.branch" }
        if status.behind > 0 { return "arrow.down" }
        if status.ahead > 0 { return "arrow.up" }
        if status.upstreamGone { return "questionmark" }
        if status.changes > 0 { return "pencil" }
        return "checkmark"
    }
}

/// 状态色：比系统纯色略收敛的绿、琥珀、红，深色模式用更亮的一档。
extension StatusLight {
    var nsColor: NSColor? {
        switch self {
        case .gray: return nil
        case .green: return Self.adaptive(light: 0x2F9E5B, dark: 0x4CC38A)
        case .yellow: return Self.adaptive(light: 0xD18A00, dark: 0xF1B13A)
        case .red: return Self.adaptive(light: 0xD93D42, dark: 0xFF6369)
        }
    }

    var color: Color {
        nsColor.map { Color(nsColor: $0) } ?? Color.secondary
    }

    private static func adaptive(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }
}

// MARK: - 小组件

/// 灰字按钮：图标 + 可选文字，悬停时文字变深并出现浅底，和“剩余 1 小时”一类的次要操作同一风格。
private struct QuietButton: View {
    let symbol: String
    let title: String?
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                if let title {
                    Text(title)
                        .font(.system(size: 12))
                }
            }
            .padding(.horizontal, title == nil ? 0 : 7)
            .frame(minWidth: 22, minHeight: 22)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

/// 菜单式的一行：左侧描边图标 + 文字，右侧放快捷键或开关；悬停高亮，整行可点。
private struct MenuRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 14))
                        .frame(width: 20)
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.system(size: 13))
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
        )
        .onHover { isHovered = $0 }
    }
}

/// 带闭包的菜单项，免去为每个选项写 @objc 方法。
private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func run() { handler() }
}
