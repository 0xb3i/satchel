import AppKit
import SwiftUI

/// 面板里需要应用层处理的动作。
struct PanelActions {
    var emptyTrash: () -> Void
    var openSettings: () -> Void
    var closePopover: () -> Void
    var quit: () -> Void
}

/// 点击菜单栏图标弹出的面板：标题与刷新、仓库列表，底部是菜单式的工具行。
/// 日常常态聚焦于本地未提交改动，远端落后/漏推/报错按需置顶；已同步与无远端仓库折叠归档。
struct PanelView: View {
    @ObservedObject var store: RepoStore
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var trashHotKey: GlobalHotKey
    let actions: PanelActions

    @State private var showsArchived = false
    @State private var editingCommitID: String?
    @State private var commitDraft = ""
    @StateObject private var hover = HoverTracker()

    private static let width: CGFloat = 340
    private static let rowHeight: CGFloat = 30
    private static let maxListHeight: CGFloat = 30 * 12

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)

            sectionHeader
                .padding(.horizontal, 16)
                .padding(.top, 4)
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
        .environmentObject(hover)
        .onAppear { hover.reset() }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 6) {
            Text("Satchel")
                .font(.system(size: 17, weight: .bold))
            Spacer()
            if store.isFetchingAll || store.isSyncingAll {
                Text(store.isSyncingAll ? "同步中…" : "获取中…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            } else if let lastFetch = store.lastFetch {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(Self.relative(lastFetch, now: context.date))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            }
            IconButton(symbol: "arrow.clockwise", size: 12, help: fetchHelp) {
                Task { await store.fetchAll() }
            }
            .disabled(store.isFetchingAll || store.isSyncingAll)
        }
    }

    // MARK: - 仓库

    private var sectionHeader: some View {
        HStack(spacing: 6) {
            Text("仓库")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if store.pendingSyncCount > 0 {
                QuietTextButton(
                    title: "同步 \(store.pendingSyncCount)",
                    help: "全部同步：先获取，再快进拉取落后的仓库、推送领先的仓库；分叉的仓库跳过"
                ) {
                    Task { await store.syncAll() }
                }
                .disabled(store.isSyncingAll)
            }
        }
        .frame(height: 24)
    }

    private var fetchHelp: String {
        var text = "全部获取：检查所有仓库的远端更新（git fetch），不改动本地文件"
        if let lastFetch = store.lastFetch { text += "\n上次获取：\(Self.relative(lastFetch, now: Date()))" }
        return text
    }

    @ViewBuilder
    private var repoList: some View {
        let repos = store.sortedRepos
        let active = repos.filter { !$0.isArchived }
        let remoteExceptions = active.filter { $0.hasRemoteException }
        let localOnly = active.filter { !$0.hasRemoteException }
        let synced = repos.filter { $0.isArchived && $0.light == .green }
        let noRemote = repos.filter { $0.isArchived && $0.light == .gray }
        let archived = synced + noRemote

        if repos.isEmpty {
            Text(store.hasScanned ? "在设置中添加存放仓库的文件夹" : "正在查找仓库…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
        } else {
            let contentHeight = estimatedListHeight(
                active: active,
                hasRemoteAndLocal: !remoteExceptions.isEmpty && !localOnly.isEmpty,
                archivedCount: archived.count
            )
            ScrollView {
                VStack(spacing: 0) {
                    if active.isEmpty {
                        AllSyncedRow(
                            syncedCount: synced.count,
                            noRemoteCount: noRemote.count,
                            isExpanded: showsArchived
                        ) {
                            showsArchived.toggle()
                            hover.reset()
                        }
                        if showsArchived {
                            ForEach(archived) { repo in
                                repoRow(repo, isDimmed: true)
                            }
                        }
                    } else {
                        ForEach(remoteExceptions) { repo in
                            repoRow(repo)
                        }
                        if !remoteExceptions.isEmpty && !localOnly.isEmpty {
                            subtleDivider
                        }
                        ForEach(localOnly) { repo in
                            repoRow(repo)
                        }
                        if !archived.isEmpty {
                            subtleDivider
                            // 不加动画：弹出框会跟着内容改变高度，两套动画叠在一起会让内容先滑动再落位。
                            ArchiveFoldRow(
                                syncedCount: synced.count,
                                noRemoteCount: noRemote.count,
                                isExpanded: showsArchived
                            ) {
                                showsArchived.toggle()
                                hover.reset()
                            }
                            if showsArchived {
                                ForEach(archived) { repo in
                                    repoRow(repo, isDimmed: true)
                                }
                            }
                        }
                    }
                }
            }
            .scrollDisabled(contentHeight <= Self.maxListHeight)
            .frame(height: min(contentHeight, Self.maxListHeight))
        }
    }

    private func repoRow(_ repo: Repo, isDimmed: Bool = false) -> some View {
        RepoRow(
            repo: repo,
            store: store,
            isDimmed: isDimmed,
            isEditingCommit: editingCommitID == repo.id,
            commitDraft: $commitDraft,
            onStartCustomCommit: {
                commitDraft = repo.status?.defaultCommitMessage ?? "更新"
                editingCommitID = repo.id
            },
            onCancelCustomCommit: {
                if editingCommitID == repo.id { editingCommitID = nil }
            },
            onSubmitCustomCommit: {
                let message = commitDraft
                editingCommitID = nil
                Task { await store.commit(repo.id, message: message) }
            },
            onOpenExternal: actions.closePopover
        )
    }

    private var subtleDivider: some View {
        Divider()
            .opacity(0.45)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
    }

    private func estimatedListHeight(active: [Repo], hasRemoteAndLocal: Bool, archivedCount: Int) -> CGFloat {
        if active.isEmpty {
            let expandedHeight = showsArchived ? CGFloat(archivedCount) * Self.rowHeight : 0
            return 42 + expandedHeight
        }
        var height = CGFloat(active.count) * Self.rowHeight
        if hasRemoteAndLocal { height += 7 }
        for repo in active {
            if repo.error != nil { height += 20 }
            if editingCommitID == repo.id { height += 34 }
        }
        if archivedCount > 0 {
            height += 7 + Self.rowHeight
            if showsArchived {
                height += CGFloat(archivedCount) * Self.rowHeight
            }
        }
        return height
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

    private static func relative(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return "刚刚" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

// MARK: - 悬停

/// 整个面板共用的悬停状态。展开/收起会让弹出框改尺寸，内容短暂错位时鼠标下的行会收到“进入”却收不到“离开”，
/// 高亮就卡住了；统一记录后可以在布局变化时清掉，并短暂忽略悬停事件等布局稳定。
@MainActor
final class HoverTracker: ObservableObject {
    @Published private(set) var hoveredID: String?
    private var ignoredUntil = Date.distantPast

    func update(_ id: String, hovering: Bool) {
        if hovering {
            guard Date() >= ignoredUntil else { return }
            hoveredID = id
        } else if hoveredID == id {
            hoveredID = nil
        }
    }

    func reset(ignoringFor seconds: TimeInterval = 0.3) {
        hoveredID = nil
        ignoredUntil = Date().addingTimeInterval(seconds)
    }
}

// MARK: - 仓库行

private struct RepoRow: View {
    let repo: Repo
    @ObservedObject var store: RepoStore
    var isDimmed = false
    let isEditingCommit: Bool
    @Binding var commitDraft: String
    let onStartCustomCommit: () -> Void
    let onCancelCustomCommit: () -> Void
    let onSubmitCustomCommit: () -> Void
    let onOpenExternal: () -> Void

    @EnvironmentObject private var hover: HoverTracker
    private var isHovered: Bool { hover.hoveredID == hoverID }
    private var hoverID: String { "repo:" + repo.id }
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button(action: openInTerminal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(repo.name)
                            .font(.system(size: 13))
                            .foregroundStyle(isDimmed ? .secondary : .primary)
                            .lineLimit(1)
                        if !isDimmed, let branch = repo.status?.branch, !(repo.status?.isDefaultBranch ?? true) {
                            Text(branch)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: 4)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                trailing
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
            .onHover { hover.update(hoverID, hovering: $0) }

            if let error = repo.error {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(StatusLight.red.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            }

            if isEditingCommit {
                customCommitBar
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 6)
            }
        }
        .help(tooltip)
        .contextMenu { contextMenu }
    }

    @ViewBuilder
    private var trailing: some View {
        if repo.activity != nil {
            ProgressView().controlSize(.mini)
        } else if isHovered {
            HStack(spacing: 2) {
                IconButton(symbol: "terminal", size: 11, help: "在终端中打开", action: openInTerminal)
                IconButton(symbol: "folder", size: 11, help: "在访达中显示", action: showInFinder)
                primaryHoverAction
            }
        } else {
            RepoStatusView(repo: repo)
        }
    }

    @ViewBuilder
    private var primaryHoverAction: some View {
        if let action = repo.syncAction {
            QuietTextButton(
                title: action.title,
                tint: action == .pull ? StatusLight.red.color : nil,
                help: action == .pull ? "快进拉取远端的新提交" : "推送本地提交"
            ) {
                Task { await store.sync(repo.id) }
            }
        } else if repo.canCommit {
            let defaultMsg = repo.status?.defaultCommitMessage ?? "更新"
            QuietTextButton(
                title: "提交",
                help: "一键提交（\(defaultMsg)）；按住 ⌥ 点击可自定义说明"
            ) {
                if NSEvent.modifierFlags.contains(.option) {
                    onStartCustomCommit()
                } else {
                    Task { await store.commit(repo.id) }
                }
            }
        } else if repo.error != nil, repo.status?.upstream != nil {
            QuietTextButton(
                title: "重试",
                tint: StatusLight.red.color,
                help: "重新获取远端状态"
            ) {
                Task { await store.fetch(repo.id) }
            }
        }
    }

    private var customCommitBar: some View {
        HStack(spacing: 6) {
            TextField("输入提交说明", text: $commitDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                )
                .focused($isInputFocused)
                .onSubmit(onSubmitCustomCommit)
                .onExitCommand(perform: onCancelCustomCommit)
                .onAppear { isInputFocused = true }

            QuietTextButton(title: "提交", help: "按当前说明提交", action: onSubmitCustomCommit)
            IconButton(symbol: "xmark", size: 10, help: "取消", action: onCancelCustomCommit)
        }
    }

    private func openInTerminal() {
        onOpenExternal()
        if let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            NSWorkspace.shared.open([repo.url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func showInFinder() {
        onOpenExternal()
        NSWorkspace.shared.activateFileViewerSelecting([repo.url])
    }

    @ViewBuilder
    private var contextMenu: some View {
        if repo.canCommit {
            Button("一键提交") { Task { await store.commit(repo.id) } }
                .disabled(repo.activity != nil)
            Button("填写说明并提交…") { onStartCustomCommit() }
                .disabled(repo.activity != nil)
            Divider()
        }
        Button("在终端中打开", action: openInTerminal)
        Button("在访达中显示", action: showInFinder)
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

/// 右侧状态：无边框、无胶囊。仅本地改动用中性灰点，远端落后用砖红箭头，漏推用收敛琥珀箭头。
private struct RepoStatusView: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 10) {
            if let status = repo.status {
                if status.changes > 0 {
                    Token(
                        symbol: "circle.fill",
                        symbolSize: 5,
                        value: status.changes,
                        symbolTint: StatusLight.dirty.color
                    )
                }
                if status.upstreamGone {
                    Text("远端已删")
                        .font(.system(size: 11))
                        .foregroundStyle(StatusLight.yellow.color)
                } else if status.branch == nil || status.upstream == nil {
                    Image(systemName: "icloud.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    if status.ahead > 0 {
                        Token(
                            symbol: "arrow.up",
                            symbolSize: 10,
                            value: status.ahead,
                            symbolTint: StatusLight.yellow.color
                        )
                    }
                    if status.behind > 0 {
                        Token(
                            symbol: "arrow.down",
                            symbolSize: 10,
                            value: status.behind,
                            symbolTint: StatusLight.red.color,
                            emphasizeValue: true
                        )
                    }
                }
            }
            if repo.error != nil {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StatusLight.red.color)
            }
        }
    }

    private struct Token: View {
        let symbol: String
        let symbolSize: CGFloat
        let value: Int
        var symbolTint: Color?
        var emphasizeValue = false

        var body: some View {
            HStack(spacing: 3.5) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .bold))
                    .foregroundStyle(symbolTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                Text("\(value)")
                    .font(.system(size: 12, weight: emphasizeValue ? .medium : .regular))
                    .monospacedDigit()
                    .foregroundStyle(emphasizeValue ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            }
        }
    }
}

/// 折叠的已归档行（已同步 / 无远端）：点击展开或收起。
private struct ArchiveFoldRow: View {
    let syncedCount: Int
    let noRemoteCount: Int
    let isExpanded: Bool
    let action: () -> Void
    @EnvironmentObject private var hover: HoverTracker
    private var isHovered: Bool { hover.hoveredID == hoverID }
    private var hoverID: String { "archive" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if syncedCount > 0 {
                    Text("已同步")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text("\(syncedCount)")
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                if syncedCount > 0 && noRemoteCount > 0 {
                    Text("/")
                        .font(.system(size: 12))
                        .foregroundStyle(.quaternary)
                }
                if noRemoteCount > 0 {
                    Text("无远端")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text("\(noRemoteCount)")
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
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
        .onHover { hover.update(hoverID, hovering: $0) }
    }
}

/// 所有仓库都已干净时的收口行：柔和绿勾确认，点击仍可展开全部仓库。
private struct AllSyncedRow: View {
    let syncedCount: Int
    let noRemoteCount: Int
    let isExpanded: Bool
    let action: () -> Void
    @EnvironmentObject private var hover: HoverTracker
    private var isHovered: Bool { hover.hoveredID == hoverID }
    private var hoverID: String { "all-synced" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(StatusLight.green.color)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(StatusLight.green.color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("全部仓库已同步")
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: 42)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.update(hoverID, hovering: $0) }
    }

    private var subtitle: String {
        if syncedCount > 0 && noRemoteCount > 0 {
            return "已同步 \(syncedCount) / 无远端 \(noRemoteCount)"
        } else if syncedCount > 0 {
            return "共 \(syncedCount) 个仓库"
        } else {
            return "无远端 \(noRemoteCount)"
        }
    }
}

// MARK: - 状态色

/// 菜单栏小点与行内指示共用这组收敛色：本地改动用中性灰，落后/出错用砖红，漏推用琥珀。
extension StatusLight {
    var nsColor: NSColor? {
        switch self {
        case .gray: return nil
        case .green: return Self.adaptive(light: 0x2F9E5B, dark: 0x4CC38A)
        case .dirty: return Self.adaptive(light: 0x8E8E93, dark: 0x98989D)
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

/// 纯图标按钮：无边框、平时无底色，悬停加深并出现浅灰底。
private struct IconButton: View {
    let symbol: String
    let size: CGFloat
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(width: 22, height: 22)
                .foregroundStyle(isHovered ? .primary : .secondary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(isHovered ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

/// 纯文字轻操作按钮：无边框、无常驻胶囊底，悬停时变深并出现浅灰底。
private struct QuietTextButton: View {
    let title: String
    var tint: Color? = nil
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .padding(.horizontal, 6)
                .frame(height: 22)
                .foregroundStyle(foreground)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(isHovered ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .help(help)
    }

    private var foreground: AnyShapeStyle {
        if let tint { return AnyShapeStyle(tint) }
        return isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }
}

/// 菜单式的一行：左侧描边图标 + 文字，右侧放快捷键或开关；悬停高亮，整行可点。
private struct MenuRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    @EnvironmentObject private var hover: HoverTracker
    private var isHovered: Bool { hover.hoveredID == hoverID }
    private var hoverID: String { "menu:" + title }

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
        .onHover { hover.update(hoverID, hovering: $0) }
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
