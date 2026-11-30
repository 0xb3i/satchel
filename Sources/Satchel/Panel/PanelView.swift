import AppKit
import SwiftUI

/// 面板里需要应用层处理的动作。
struct PanelActions {
    var emptyTrash: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// 点击菜单栏图标弹出的面板：标题栏、三张状态统计卡、仓库列表卡，底部是菜单式的工具行。
struct PanelView: View {
    @ObservedObject var store: RepoStore
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var trashHotKey: GlobalHotKey
    let actions: PanelActions

    private static let width: CGFloat = 340
    private static let rowHeight: CGFloat = 44
    private static let maxVisibleRows = 6

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                header
                repoCard
            }
            .padding(14)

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
            if store.isFetchingAll || store.isSyncingAll {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 4)
            }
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

    // MARK: - 仓库卡

    private var repoCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("仓库")
                        .font(.system(size: 12, weight: .semibold))
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                PillButton(symbol: "arrow.clockwise", title: "获取", help: fetchHelp) {
                    Task { await store.fetchAll() }
                }
                .disabled(store.isFetchingAll || store.isSyncingAll)
                PillButton(symbol: "arrow.triangle.2.circlepath", title: "同步", help: "先获取，再快进拉取落后的仓库、推送领先的仓库；分叉的仓库跳过") {
                    Task { await store.syncAll() }
                }
                .disabled(store.isSyncingAll)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            repoList
        }
        .background(Card())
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
        return parts.isEmpty ? "\(repos.count) 个仓库，全部同步" : parts.joined(separator: "，")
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
            VStack(spacing: 8) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                Text(store.hasScanned ? "在设置中添加存放仓库的文件夹" : "正在查找仓库…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            let visible = min(repos.count, Self.maxVisibleRows)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(repos) { repo in
                        RepoRow(repo: repo, store: store)
                            .frame(height: Self.rowHeight)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: CGFloat(visible) * Self.rowHeight + (repos.count > visible ? Self.rowHeight / 2 : 0))
            .padding(.bottom, 4)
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
            LightDot(light: repo.light)
            VStack(alignment: .leading, spacing: 2) {
                Text(repo.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(repo.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(repo.error != nil ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.06) : .clear)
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
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 2) {
                if isHovered, repo.status?.upstream != nil {
                    Button { Task { await store.fetch(repo.id) } } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("检查远端更新（git fetch）")
                }
                if let action = repo.syncAction {
                    PillButton(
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

// MARK: - 状态灯

/// 状态灯：小面积的纯色圆点，颜色只在这里出现。
struct LightDot: View {
    let light: StatusLight

    var body: some View {
        Circle()
            .fill(light.color)
            .frame(width: 7, height: 7)
    }
}

extension StatusLight {
    var color: Color {
        switch self {
        case .gray: return Color.secondary.opacity(0.45)
        case .green: return Color(nsColor: .systemGreen)
        case .yellow: return Color(nsColor: .systemYellow)
        case .red: return Color(nsColor: .systemRed)
        }
    }

    var nsColor: NSColor? {
        switch self {
        case .gray: return nil
        case .green: return .systemGreen
        case .yellow: return .systemYellow
        case .red: return .systemRed
        }
    }
}

// MARK: - 小组件

/// 卡片底色：比面板背景略深的圆角块。
private struct Card: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.05))
    }
}

/// 中性灰底的胶囊按钮：图标 + 文字。
private struct PillButton: View {
    let symbol: String
    let title: String
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 9)
            .frame(height: 22)
            .foregroundStyle(.primary)
            .background(Capsule().fill(Color.primary.opacity(isHovered ? 0.12 : 0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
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
