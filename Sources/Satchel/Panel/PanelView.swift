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
    private static let rowHeight: CGFloat = 32
    private static let rowSpacing: CGFloat = 2
    private static let maxListHeight: CGFloat = 34 * 11

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)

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
        // 铺不透明的窗口底色：弹出框默认是半透明材质，身后窗口的颜色会透上来，面板底色和文字对比随背景忽深忽浅。
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        .environmentObject(hover)
        .onAppear { hover.reset() }
    }

    // MARK: - 顶部

    /// 不再放应用名大标题：菜单栏图标已经标识了应用，面板只有仓库一个主分组，直接以“仓库”为标题，批量操作和刷新放在同一行右侧。
    private var header: some View {
        HStack(spacing: 4) {
            Text("仓库")
                .font(.system(size: 15, weight: .semibold))
            Spacer()
            if store.pendingSyncCount > 0 {
                QuietTextButton(
                    title: "同步 \(store.pendingSyncCount)",
                    help: "全部同步：先获取，再快进拉取落后的仓库、推送领先的仓库；分叉的仓库跳过"
                ) {
                    Task { await store.syncAll() }
                }
                .disabled(store.isSyncingAll || store.isCommittingAll)
            }
            if store.pendingCommitCount > 0 {
                let count = store.pendingCommitCount
                QuietTextButton(
                    title: count > 1 ? "全部提交" : "一键提交",
                    help: "按各自改动文件名生成默认说明并提交全部 \(count) 个仓库"
                ) {
                    Task { await store.commitAll() }
                }
                .disabled(store.isCommittingAll || store.isSyncingAll)
            }
            if store.isFetchingAll || store.isSyncingAll || store.isCommittingAll {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 22, height: 22)
                    .help(store.isCommittingAll ? "提交中…" : store.isSyncingAll ? "同步中…" : "获取中…")
            } else {
                IconButton(symbol: "arrow.clockwise", size: 13, help: fetchHelp) {
                    Task { await store.fetchAll() }
                }
            }
        }
        .frame(height: 28)
    }

    // MARK: - 仓库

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
                VStack(spacing: Self.rowSpacing) {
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
                        ForEach(localOnly) { repo in
                            repoRow(repo)
                        }
                        if !archived.isEmpty {
                            // 不加分割线和动画：避免和底部分割线夹成双线，也避免弹出框缩放抖动。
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

    private func estimatedListHeight(active: [Repo], hasRemoteAndLocal: Bool, archivedCount: Int) -> CGFloat {
        let step = Self.rowHeight + Self.rowSpacing
        if active.isEmpty {
            let expandedHeight = showsArchived ? CGFloat(archivedCount) * step : 0
            return Self.rowHeight + expandedHeight
        }
        var height = CGFloat(active.count) * step - Self.rowSpacing
        for repo in active where editingCommitID == repo.id {
            height += 34
        }
        if archivedCount > 0 {
            height += Self.rowSpacing + Self.rowHeight
            if showsArchived {
                height += CGFloat(archivedCount) * step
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
            // 左侧是各仓库自己的项目图标（没有就用首字母方块），和下方菜单行共用同一条图标列与文字起点。
            HStack(spacing: 10) {
                RepoIconView(url: repo.url, name: repo.name, isDimmed: isDimmed)

                HStack(spacing: 4) {
                    Button(action: openInTerminal) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            // 仓库名多为小写英文，常规字重在中文菜单旁显得单薄，用中等字重。
                            Text(repo.name)
                                .font(.system(size: 13, weight: isDimmed ? .regular : .medium))
                                .foregroundStyle(isDimmed ? .secondary : .primary)
                                .lineLimit(1)
                            if !isDimmed, let branch = repo.status?.branch, !(repo.status?.isDefaultBranch ?? true) {
                                Text(branch)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: openInTerminal)
                }

                trailing
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
            .onHover { hover.update(hoverID, hovering: $0) }

            if isEditingCommit {
                customCommitBar
                    .padding(.leading, 38)
                    .padding(.trailing, 8)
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
            HStack(spacing: 6) {
                IconButton(symbol: "folder", size: 13, help: "在访达中显示", action: showInFinder)
                IconButton(symbol: "terminal", size: 13, help: "在终端中打开", action: openInTerminal)
                primaryHoverAction
            }
        } else {
            RepoStatusView(repo: repo)
        }
    }

    @ViewBuilder
    private var primaryHoverAction: some View {
        if let action = repo.syncAction {
            IconButton(
                symbol: action == .pull ? "icloud.and.arrow.down" : "icloud.and.arrow.up",
                size: 14,
                emphasized: true,
                help: action == .pull ? "快进拉取远端的新提交" : "推送本地提交"
            ) {
                Task { await store.sync(repo.id) }
            }
        } else if repo.canCommit {
            let defaultMsg = repo.status?.defaultCommitMessage ?? "更新"
            // 有远端时提交会被 post-commit hook 推上去，用“上传到云”；没有远端只能本地保存，用托盘存入。
            let hasRemote = repo.status?.upstream != nil && !(repo.status?.upstreamGone ?? true)
            IconButton(
                symbol: hasRemote ? "icloud.and.arrow.up" : "tray.and.arrow.down",
                size: 14,
                emphasized: true,
                help: "一键提交（\(defaultMsg)）；按住 ⌥ 点击可自定义说明"
            ) {
                if NSEvent.modifierFlags.contains(.option) {
                    onStartCustomCommit()
                } else {
                    Task { await store.commit(repo.id) }
                }
            }
        } else if repo.error != nil, repo.status?.upstream != nil {
            IconButton(
                symbol: "arrow.clockwise",
                size: 13,
                emphasized: true,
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
        var lines = [repo.detail, (repo.url.path as NSString).abbreviatingWithTildeInPath, "点击在终端中打开"]
        if let upstream = repo.status?.upstream { lines.append("上游：\(upstream)") }
        if let lastFetch = repo.lastFetch {
            lines.append("上次获取：\(lastFetch.formatted(date: .abbreviated, time: .shortened))")
        }
        return lines.joined(separator: "\n")
    }
}

/// 右侧状态尽量轻：本地改动只写灰色纯数字（同提醒事项侧栏计数），远端领先/落后用 ↑↓ + 数字，
/// 没有数字的异常（出错、远端已删、无远端）只放一枚小号柔和色图标；具体含义见整行悬停提示。
private struct RepoStatusView: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 10) {
            if let status = repo.status {
                if status.upstreamGone {
                    StatusIcon(symbol: "exclamationmark.icloud", tint: StatusLight.yellow.color)
                } else if status.branch == nil || status.upstream == nil {
                    StatusIcon(symbol: "icloud.slash")
                } else {
                    if status.behind > 0 {
                        ArrowCount(symbol: "arrow.down", value: status.behind, tint: StatusLight.red.color)
                    }
                    if status.ahead > 0 {
                        ArrowCount(symbol: "arrow.up", value: status.ahead, tint: StatusLight.yellow.color)
                    }
                }
                if status.changes > 0 {
                    Text("\(status.changes)")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if repo.error != nil {
                StatusIcon(symbol: "exclamationmark.triangle", tint: StatusLight.red.color)
            }
        }
    }

    private struct StatusIcon: View {
        let symbol: String
        var tint: Color?

        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tertiary))
        }
    }

    private struct ArrowCount: View {
        let symbol: String
        let value: Int
        let tint: Color

        var body: some View {
            HStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text("\(value)")
                    .font(.system(size: 13))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
        }
    }
}

/// 折叠的已归档行当作分组标题：从图标列左缘起排（比仓库名外凸一级），较小的半粗灰字，披露箭头紧跟文字，
/// 和 Finder 侧栏的分组标题一致，一眼看出它统领下面展开的仓库，而不是又一个仓库。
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
            HStack(spacing: 12) {
                if syncedCount > 0 { CountLabel(title: "已同步", count: syncedCount) }
                if noRemoteCount > 0 { CountLabel(title: "无远端", count: noRemoteCount) }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .padding(.leading, -6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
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

/// 所有仓库都干净时的单行收口：绿勾占图标列、文字与仓库名对齐，右侧是仓库数，点击展开全部。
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
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(StatusLight.green.color)
                    .frame(width: 20)
                Text(noRemoteCount > 0 && syncedCount == 0 ? "没有需要处理的仓库" : "全部已同步")
                    .font(.system(size: 13))
                Spacer(minLength: 0)
                Text("\(syncedCount + noRemoteCount)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(noRemoteCount > 0 ? "已同步 \(syncedCount) 个，无远端 \(noRemoteCount) 个" : "共 \(syncedCount) 个仓库")
        .onHover { hover.update(hoverID, hovering: $0) }
    }
}

/// 分组标题里的“已同步 4”：半粗灰色名称 + 更淡的数字。
private struct CountLabel: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 12))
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
        case .red: return Self.adaptive(light: 0xB07470, dark: 0xD48C86)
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

/// 纯图标按钮：无边框、平时无底色，只在指针停在图标上时出现浅底；默认次要灰（导航），emphasized 为主文字色（写操作）。
/// 不用更淡的三级灰：在行悬停底色上会像禁用。线宽统一中等字重，细线图标在浅灰底上发虚。
private struct IconButton: View {
    let symbol: String
    let size: CGFloat
    var weight: Font.Weight = .medium
    var tint: Color? = nil
    var emphasized = false
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .frame(width: 22, height: 22)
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
        if isHovered || emphasized { return AnyShapeStyle(.primary) }
        return AnyShapeStyle(.secondary)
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
