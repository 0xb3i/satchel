import AppKit
import SwiftUI

/// 面板里需要应用层处理的动作。
struct PanelActions {
    var emptyTrash: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// 点击菜单栏图标弹出的面板：标题、仓库列表，底部是菜单式的工具行。
/// 仓库行只放名字，状态用右侧的“符号 + 数字”表示；已同步的仓库折成一行。
struct PanelView: View {
    @ObservedObject var store: RepoStore
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var trashHotKey: GlobalHotKey
    let actions: PanelActions

    @State private var showsSynced = false

    private static let width: CGFloat = 340
    private static let rowHeight: CGFloat = 30
    private static let maxListHeight: CGFloat = 30 * 12

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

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
        HStack {
            Text("Satchel")
                .font(.system(size: 17, weight: .bold))
            Spacer()
            IconButton(symbol: "gearshape", size: 15, help: "设置", action: actions.openSettings)
        }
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
            IconButton(symbol: "arrow.clockwise", size: 12, help: fetchHelp) {
                Task { await store.fetchAll() }
            }
            .disabled(store.isFetchingAll || store.isSyncingAll)
            IconButton(symbol: "arrow.triangle.2.circlepath", size: 12, help: "全部同步：先获取，再快进拉取落后的仓库、推送领先的仓库；分叉的仓库跳过") {
                Task { await store.syncAll() }
            }
            .disabled(store.isSyncingAll)
        }
        .frame(height: 24)
    }

    private var fetchHelp: String {
        var text = "全部获取：检查所有仓库的远端更新（git fetch），不改动本地文件"
        if let lastFetch = store.lastFetch { text += "\n上次获取：\(Self.relative(lastFetch))" }
        return text
    }

    @ViewBuilder
    private var repoList: some View {
        let repos = store.sortedRepos
        let pending = repos.filter { $0.light != .green }
        let synced = repos.filter { $0.light == .green }
        if repos.isEmpty {
            Text(store.hasScanned ? "在设置中添加存放仓库的文件夹" : "正在查找仓库…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
        } else {
            let rowCount = pending.count + (synced.isEmpty ? 0 : 1) + (showsSynced ? synced.count : 0)
            let height = CGFloat(rowCount) * Self.rowHeight
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(pending) { repo in
                        RepoRow(repo: repo, store: store)
                    }
                    if !synced.isEmpty {
                        SyncedFoldRow(count: synced.count, isExpanded: showsSynced) {
                            withAnimation(.easeOut(duration: 0.18)) { showsSynced.toggle() }
                        }
                        if showsSynced {
                            ForEach(synced) { repo in
                                RepoRow(repo: repo, store: store, isDimmed: true)
                            }
                        }
                    }
                }
            }
            .scrollDisabled(height <= Self.maxListHeight)
            .frame(height: min(height, Self.maxListHeight))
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
            menu.addItem(ClosureMenuItem(title: duration.title) { keepAwake.start(duration) })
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
    var isDimmed = false
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Text(repo.name)
                .font(.system(size: 13))
                .foregroundStyle(isDimmed ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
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
        if repo.activity != nil {
            ProgressView().controlSize(.mini)
        } else if isHovered, let action = repo.syncAction {
            IconButton(
                symbol: action == .pull ? "arrow.down.to.line" : "arrow.up.to.line",
                size: 11,
                help: action == .pull ? "快进拉取远端的新提交" : "推送本地提交",
                filled: true
            ) {
                Task { await store.sync(repo.id) }
            }
        } else {
            RepoStatusView(repo: repo)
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
        var lines = [repo.detail, (repo.url.path as NSString).abbreviatingWithTildeInPath]
        if let upstream = repo.status?.upstream { lines.append("上游：\(upstream)") }
        if let lastFetch = repo.lastFetch {
            lines.append("上次获取：\(lastFetch.formatted(date: .abbreviated, time: .shortened))")
        }
        return lines.joined(separator: "\n")
    }
}

/// 右侧状态：• 改动数、↑ 领先数、↓ 落后数并排；只有落后的箭头用砖红。
/// 出错显示警示符号，没有可比较的远端显示淡灰的“无远端”符号，已同步什么都不显示。
private struct RepoStatusView: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 12) {
            if repo.error != nil {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StatusLight.red.color)
            } else if let status = repo.status {
                if status.changes > 0 {
                    Token(symbol: "circle.fill", symbolSize: 5, value: status.changes)
                }
                if status.branch == nil || status.upstream == nil || status.upstreamGone {
                    Image(systemName: "icloud.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    if status.ahead > 0 {
                        Token(symbol: "arrow.up", symbolSize: 10, value: status.ahead)
                    }
                    if status.behind > 0 {
                        Token(symbol: "arrow.down", symbolSize: 10, value: status.behind, symbolTint: StatusLight.red.color)
                    }
                }
            }
        }
    }

    private struct Token: View {
        let symbol: String
        let symbolSize: CGFloat
        let value: Int
        var symbolTint: Color?

        var body: some View {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .bold))
                    .foregroundStyle(symbolTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                Text("\(value)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 折叠的已同步行：点击展开或收起。
private struct SyncedFoldRow: View {
    let count: Int
    let isExpanded: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("已同步")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Text("\(count)")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - 状态色

/// 菜单栏小点也用这组颜色：比系统纯色收敛，红色偏砖红，深色模式用更亮的一档。
extension StatusLight {
    var nsColor: NSColor? {
        switch self {
        case .gray: return nil
        case .green: return Self.adaptive(light: 0x2F9E5B, dark: 0x4CC38A)
        case .yellow: return Self.adaptive(light: 0xC98A1B, dark: 0xE8B04B)
        case .red: return Self.adaptive(light: 0xB85A55, dark: 0xE07A72)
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

/// 纯图标按钮：平时灰色，悬停加深并出现浅底；filled 时常驻浅底，用于行内的拉取/推送。
private struct IconButton: View {
    let symbol: String
    let size: CGFloat
    let help: String
    var filled = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(width: 24, height: 22)
                .foregroundStyle(isHovered || filled ? .primary : .secondary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(isHovered ? 0.1 : filled ? 0.07 : 0))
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
