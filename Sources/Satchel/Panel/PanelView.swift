import AppKit
import SwiftUI

/// 面板里需要应用层处理的动作。
struct PanelActions {
    var emptyTrash: () -> Void
    var openSettings: () -> Void
    var closePopover: () -> Void
    var quit: () -> Void
}

/// 点击菜单栏图标弹出的面板，同一块底色从上到下分三段，不铺色块、不描边，层级靠字号、留白和极淡的投影：
/// 1. 状态头部：一句话说清现在要不要处理，下方是批量操作胶囊，右上角是刷新、设置、退出；
/// 2. 仓库列表：按“待同步 / 有改动”分组，已同步与无远端的仓库各折叠成一行；
/// 3. 控制磁贴：保持唤醒、清空废纸篓，像控制中心一样整块可点。
struct PanelView: View {
    @ObservedObject var store: RepoStore
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var trashHotKey: GlobalHotKey
    let actions: PanelActions

    @State private var showsSynced = false
    @State private var showsNoRemote = false
    @State private var editingCommitID: String?
    @State private var commitDraft = ""
    @StateObject private var hover = HoverTracker()

    private static let width: CGFloat = 360
    fileprivate static let rowHeight: CGFloat = 34
    fileprivate static let archiveRowHeight: CGFloat = 28
    fileprivate static let sectionHeaderHeight: CGFloat = 28
    private static let rowSpacing: CGFloat = 2
    private static let maxListHeight: CGFloat = (rowHeight + rowSpacing) * 10
    /// 自定义提交说明栏：输入框 28 + 上 2 下 6 的留白。
    fileprivate static let commitBarHeight: CGFloat = 36

    var body: some View {
        let groups = RepoGroups(store.sortedRepos)
        VStack(spacing: 0) {
            hero(groups)
            if !groups.all.isEmpty {
                repoList(groups)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 10)
                Theme.divider
                    .frame(height: 0.5)
                    .padding(.horizontal, 16)
            }
            controlTiles
                .padding(.top, groups.all.isEmpty ? 4 : 0)
        }
        .frame(width: Self.width)
        // 铺不透明底色：弹出框默认是半透明材质，身后窗口的颜色会透上来，面板底色和文字对比随背景忽深忽浅。
        .background(Theme.canvas)
        .tint(Theme.accent)
        .environmentObject(hover)
        .onAppear { hover.reset() }
    }

    // MARK: - 状态头图

    /// 头部与列表、底部控制磁贴共用 16pt 左右锚线：大标题、细分摘要、左对齐批量操作胶囊自上而下整齐展开。
    private func hero(_ groups: RepoGroups) -> some View {
        let actions = heroActions(groups)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(headline(groups))
                    .font(Theme.displayFont)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                utilityButtons
            }
            taglineText(groups)
                .padding(.top, 4)
            if !actions.isEmpty {
                actionPills(actions)
                    .padding(.top, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func taglineText(_ groups: RepoGroups) -> some View {
        Text(tagline(groups))
            .font(Theme.calloutFont)
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func actionPills(_ actions: [HeroAction]) -> some View {
        HStack(spacing: 8) {
            ForEach(actions) { action in
                Button(action: action.run) {
                    Text(action.title).monospacedDigit()
                }
                .buttonStyle(PillButtonStyle(kind: action.kind, height: 28))
                .help(action.help)
                .disabled(isBusy)
            }
        }
        .fixedSize()
    }

    private var isBusy: Bool {
        store.isFetchingAll || store.isSyncingAll || store.isCommittingAll
    }

    private var utilityButtons: some View {
        HStack(spacing: 2) {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 26, height: 26)
                    .help(store.isCommittingAll ? "提交中…" : store.isSyncingAll ? "同步中…" : "获取中…")
            } else {
                IconButton(symbol: "arrow.clockwise", size: 13, help: fetchHelp) {
                    Task { await store.fetchAll() }
                }
            }
            IconButton(symbol: "gearshape", size: 14, help: "设置…", action: actions.openSettings)
                .keyboardShortcut(",", modifiers: .command)
            Theme.divider
                .frame(width: 1, height: 13)
                .padding(.horizontal, 4)
            IconButton(symbol: "power", size: 13, muted: true, destructive: true, help: "退出 Satchel", action: actions.quit)
                .keyboardShortcut("q", modifiers: .command)
        }
    }

    /// 一句话的结论：要处理几个，或者已经全部同步。
    private func headline(_ groups: RepoGroups) -> String {
        if !store.hasScanned { return "正在查找仓库" }
        if groups.all.isEmpty { return "还没有仓库" }
        if groups.active.isEmpty { return groups.synced.isEmpty ? "没有需要处理的仓库" : "全部已同步" }
        return "\(groups.active.count) 个仓库待处理"
    }

    /// 结论下的一行细分：进行中的批量操作优先，其次是各类情况的个数，全部同步时给出仓库总数与上次获取时间。
    private func tagline(_ groups: RepoGroups) -> String {
        if store.isCommittingAll { return "正在提交全部改动…" }
        if store.isSyncingAll { return "正在同步…" }
        if store.isFetchingAll { return "正在检查远端更新…" }
        if !store.hasScanned { return "扫描设置中的文件夹" }
        if groups.all.isEmpty { return "在设置中添加存放仓库的文件夹" }
        if groups.active.isEmpty {
            var text = "共 \(groups.all.count) 个仓库"
            if let lastFetch = store.lastFetch { text += "，\(Self.relative(lastFetch, now: Date()))获取" }
            return text
        }
        let behind = groups.attention.filter { ($0.status?.behind ?? 0) > 0 }.count
        let ahead = groups.attention.filter { repo in
            guard let status = repo.status else { return false }
            return status.ahead > 0 || status.canPublish || !status.otherUnpushed.isEmpty
        }.count
        let abnormal = groups.attention.filter { $0.error != nil || ($0.status?.upstreamGone ?? false) }.count
        // 仅统计归入「有改动」分组的仓库，避免落后且有改动的仓库被重复计数，与下方分组标题口径严格一致。
        let onlyChanged = groups.changed.count
        var parts: [String] = []
        if behind > 0 { parts.append("\(behind) 个落后") }
        if ahead > 0 { parts.append("\(ahead) 个待推送") }
        if abnormal > 0 { parts.append("\(abnormal) 个异常") }
        if onlyChanged > 0 {
            parts.append(groups.attention.isEmpty ? "\(onlyChanged) 个有改动" : "\(onlyChanged) 个仅有改动")
        }
        return parts.joined(separator: "，")
    }

    /// 头部的胶囊：排在最前的是主操作（浅蓝底）。同步优先；提交在同步之后为灰片底，没有同步时接任主操作；还没有仓库时引导去设置。
    private func heroActions(_ groups: RepoGroups) -> [HeroAction] {
        var result: [HeroAction] = []
        if store.hasScanned && groups.all.isEmpty {
            result.append(HeroAction(title: "打开设置", kind: .tinted, help: "添加存放仓库的文件夹", run: actions.openSettings))
        }
        if store.pendingSyncCount > 0 {
            result.append(HeroAction(
                title: "同步 \(store.pendingSyncCount) 个",
                kind: .tinted,
                help: "全部同步：先获取，再快进拉取落后的仓库、推送领先的仓库、发布新分支；分叉的仓库跳过",
                run: { Task { await store.syncAll() } }
            ))
        }
        let committable = groups.active.filter(\.canCommit)
        if !committable.isEmpty {
            // 只有一个仓库可提交且在功能分支上时，标题直接写目标分支；多个仓库的去向逐行列在悬停提示里。
            var title = committable.count > 1 ? "全部提交" : "一键提交"
            if committable.count == 1, let status = committable[0].status, let branch = status.branch,
               !status.isDefaultBranch, branch.count <= 20 {
                title = "提交到 \(branch)"
            }
            let targets = committable.map { "\($0.name)：\($0.commitTarget)" }
            result.append(HeroAction(
                title: title,
                // 有同步时同步是主操作；没有同步可做时提交接任，整排不会都是灰的。
                kind: store.pendingSyncCount > 0 ? .neutral : .tinted,
                help: (["按改动文件名生成说明，提交到各仓库当前所在的分支："] + targets).joined(separator: "\n"),
                run: { Task { await store.commitAll() } }
            ))
        }
        return result
    }

    private var fetchHelp: String {
        var text = "全部获取：检查所有仓库的远端更新（git fetch），不改动本地文件"
        if let lastFetch = store.lastFetch { text += "\n上次获取：\(Self.relative(lastFetch, now: Date()))" }
        return text
    }

    // MARK: - 仓库

    private func repoList(_ groups: RepoGroups) -> some View {
        let contentHeight = estimatedListHeight(groups)
        return ScrollView {
            VStack(spacing: Self.rowSpacing) {
                if !groups.attention.isEmpty {
                    SectionHeader(title: "待同步", count: groups.attention.count)
                    ForEach(groups.attention) { repoRow($0) }
                }
                if !groups.changed.isEmpty {
                    SectionHeader(title: "有改动", count: groups.changed.count)
                    ForEach(groups.changed) { repoRow($0) }
                }
                // 已同步与无远端收拢成紧凑折叠组；不加动画，避免弹出框缩放抖动。
                if !groups.synced.isEmpty || !groups.noRemote.isEmpty {
                    VStack(spacing: Self.rowSpacing) {
                        if !groups.synced.isEmpty {
                            ArchiveFoldRow(title: "已同步", count: groups.synced.count, isExpanded: showsSynced) {
                                showsSynced.toggle()
                                hover.reset()
                            }
                            if showsSynced {
                                ForEach(groups.synced) { repoRow($0, isDimmed: true) }
                            }
                        }
                        if !groups.noRemote.isEmpty {
                            ArchiveFoldRow(title: "无远端", count: groups.noRemote.count, isExpanded: showsNoRemote) {
                                showsNoRemote.toggle()
                                hover.reset()
                            }
                            if showsNoRemote {
                                ForEach(groups.noRemote) { repoRow($0, isDimmed: true) }
                            }
                        }
                    }
                    .padding(.top, groups.active.isEmpty ? 0 : 6)
                }
            }
        }
        .scrollDisabled(contentHeight <= Self.maxListHeight)
        .frame(height: min(contentHeight, Self.maxListHeight))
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

    /// 列表内容的高度：分组标题、各行（含展开的提交说明栏）、紧凑折叠行，加上行间距。
    private func estimatedListHeight(_ groups: RepoGroups) -> CGFloat {
        var heights: [CGFloat] = []
        for group in [groups.attention, groups.changed] where !group.isEmpty {
            heights.append(Self.sectionHeaderHeight)
            heights += group.map(rowHeight)
        }
        let hasArchive = !groups.synced.isEmpty || !groups.noRemote.isEmpty
        let archiveTopGap: CGFloat = (hasArchive && !groups.active.isEmpty) ? 6 : 0
        for (group, isExpanded) in [(groups.synced, showsSynced), (groups.noRemote, showsNoRemote)] where !group.isEmpty {
            heights.append(Self.archiveRowHeight)
            if isExpanded { heights += group.map(rowHeight) }
        }
        return heights.reduce(0, +) + Self.rowSpacing * CGFloat(max(heights.count - 1, 0)) + archiveTopGap
    }

    private func rowHeight(_ repo: Repo) -> CGFloat {
        Self.rowHeight + (editingCommitID == repo.id ? Self.commitBarHeight : 0)
    }

    // MARK: - 控制磁贴

    private var controlTiles: some View {
        HStack(spacing: 8) {
            ControlTile(
                symbol: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                title: "保持唤醒",
                isOn: keepAwake.isActive,
                action: keepAwake.toggle
            ) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(keepAwake.isActive ? keepAwake.remainingText(now: context.date) : "关闭")
                }
            } accessory: {
                TileAccessoryButton(symbol: "timer", isOn: keepAwake.isActive, help: "选择保持唤醒多久", action: showDurationMenu)
            }

            ControlTile(
                symbol: "trash",
                title: "清空废纸篓",
                isOn: false,
                isWarning: trashHotKey.isEnabled && !trashHotKey.isRegistered,
                action: actions.emptyTrash
            ) {
                Text(trashTileSubtitle)
            } accessory: {
                EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    private var trashTileSubtitle: String {
        guard trashHotKey.isEnabled else { return "快捷键已关闭" }
        return trashHotKey.isRegistered ? trashHotKey.shortcut.displayString : "快捷键被占用"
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

/// 头图里的一个批量操作胶囊。
private struct HeroAction: Identifiable {
    let title: String
    let kind: PillButtonStyle.Kind
    let help: String
    let run: () -> Void

    var id: String { title }
}

/// 列表分组：远端有异常（落后、待推送、出错、远端已删）的置顶，其次是只有本地改动的，干净的已同步与无远端折叠归档。
private struct RepoGroups {
    let all: [Repo]
    let attention: [Repo]
    let changed: [Repo]
    let synced: [Repo]
    let noRemote: [Repo]

    var active: [Repo] { attention + changed }

    init(_ repos: [Repo]) {
        all = repos
        let active = repos.filter { !$0.isArchived }
        attention = active.filter(\.hasRemoteException)
        changed = active.filter { !$0.hasRemoteException }
        synced = repos.filter { $0.isArchived && $0.light == .green }
        noRemote = repos.filter { $0.isArchived && $0.light == .gray }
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
                            // 字重只用常规：Apple 的字重阶梯没有中等，靠比菜单默认大一号的 14pt 撑住小写英文名。
                            Text(repo.name)
                                .font(Theme.bodyFont)
                                .foregroundStyle(isDimmed ? Theme.inkSecondary : Theme.ink)
                                .lineLimit(1)
                            if !isDimmed, let branch = repo.status?.branch, !(repo.status?.isDefaultBranch ?? true) {
                                Text(branch)
                                    .font(Theme.captionFont)
                                    .foregroundStyle(Theme.inkTertiary)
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
            .frame(height: PanelView.rowHeight)
            .background(HoverBackground(isHovered: isHovered))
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
            HStack(spacing: 4) {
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
        if repo.canSync {
            IconButton(
                symbol: repo.syncAction == .pull ? "icloud.and.arrow.down" : "icloud.and.arrow.up",
                size: 14,
                emphasized: true,
                help: syncHelp
            ) {
                Task { await store.sync(repo.id) }
            }
        } else if repo.canCommit {
            let defaultMsg = repo.status?.defaultCommitMessage ?? "更新"
            // 提交后会推送或发布时用“上传到云”；只能留在本地时用托盘存入。
            let willUpload = repo.status.map { ($0.upstream != nil && !$0.upstreamGone) || ($0.upstream == nil && $0.publishRemote != nil) } ?? false
            IconButton(
                symbol: willUpload ? "icloud.and.arrow.up" : "tray.and.arrow.down",
                size: 14,
                emphasized: true,
                help: "\(repo.commitTarget)\n说明：\(defaultMsg)\n按住 ⌥ 点击可自定义说明"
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

    /// 同步会做的每一件事各占一行：当前分支怎么处理，以及顺带推送哪些其他分支。
    private var syncHelp: String {
        let branch = repo.status?.branch ?? "当前分支"
        var lines: [String] = []
        switch repo.syncAction {
        case .pull: lines.append("快进拉取 \(branch) 在远端的新提交")
        case .push: lines.append("推送 \(branch) 的本地提交")
        case .publish: lines.append("发布 \(branch) 到 \(repo.status?.publishRemote ?? "远端")，并设为上游分支")
        case nil: break
        }
        for other in repo.pushableOthers {
            lines.append(other.remote == nil ? "发布 \(other.name)（\(other.commits) 个提交）" : "推送 \(other.name)（\(other.commits) 个提交）")
        }
        return lines.joined(separator: "\n")
    }

    /// 输入框是浅灰底胶囊、不描边，“提交”是这一栏唯一的浅蓝底胶囊。
    private var customCommitBar: some View {
        HStack(spacing: 6) {
            TextField(repo.status?.branch.map { "提交到 \($0) 的说明" } ?? "输入提交说明", text: $commitDraft)
                .textFieldStyle(.plain)
                .font(Theme.calloutFont)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(Theme.well))
                .focused($isInputFocused)
                .onSubmit(onSubmitCustomCommit)
                .onExitCommand(perform: onCancelCustomCommit)
                .onAppear { isInputFocused = true }

            Button("提交", action: onSubmitCustomCommit)
                .buttonStyle(PillButtonStyle(kind: .tinted, height: 26))
                .help(repo.commitTarget)
            IconButton(symbol: "xmark", size: 10, help: "取消", action: onCancelCustomCommit)
        }
        .frame(height: 28)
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
            Button(repo.status?.branch.map { "一键提交到 \($0)" } ?? "一键提交") { Task { await store.commit(repo.id) } }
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
        if let status = repo.status, !status.otherUnpushed.isEmpty {
            // 每个没检出的未推送分支单独一项：能直接推的可点，落后远端的只能切过去处理。
            Divider()
            ForEach(status.otherUnpushed, id: \.name) { branch in
                let verb = branch.remote == nil ? "发布" : "推送"
                Button("\(verb) \(branch.name)（\(branch.commits) 个提交）") {
                    Task { await store.pushBranch(repo.id, branch.name) }
                }
                .disabled(repo.activity != nil || !branch.isPushable(publishRemote: status.publishRemote))
            }
        }
        Divider()
        Button("不再显示此仓库") { store.hide(repo.id) }
    }

    private var tooltip: String {
        var lines = [repo.detail, (repo.url.path as NSString).abbreviatingWithTildeInPath, "点击在终端中打开"]
        if let upstream = repo.status?.upstream { lines.append("上游：\(upstream)") }
        if let others = repo.status?.otherUnpushed, !others.isEmpty {
            lines.append("未推送的其他分支：" + others.map { "\($0.name) ↑\($0.commits)" }.joined(separator: "，"))
        }
        if let lastFetch = repo.lastFetch {
            lines.append("上次获取：\(lastFetch.formatted(date: .abbreviated, time: .shortened))")
        }
        return lines.joined(separator: "\n")
    }
}

/// 右侧状态尽量轻：本地改动只写灰色纯数字（同提醒事项侧栏计数），远端领先/落后用 ↑↓ + 数字，
/// 其他分支未推送用分支符号 + 分支数；没有数字的异常（出错、远端已删、无远端）只放一枚小号柔和色图标；具体含义见整行悬停提示。
private struct RepoStatusView: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 10) {
            if let status = repo.status {
                if status.upstreamGone {
                    StatusIcon(symbol: "exclamationmark.icloud", tint: StatusLight.yellow.color)
                } else if status.branch == nil || !status.hasRemote {
                    StatusIcon(symbol: "icloud.slash")
                } else if status.upstream == nil {
                    // 未发布的新分支：待推送的提交数和领先同一写法。
                    if status.unpublished > 0 {
                        ArrowCount(symbol: "arrow.up", value: status.unpublished, tint: StatusLight.yellow.color)
                    }
                } else {
                    if status.behind > 0 {
                        ArrowCount(symbol: "arrow.down", value: status.behind, tint: StatusLight.red.color)
                    }
                    if status.ahead > 0 {
                        ArrowCount(symbol: "arrow.up", value: status.ahead, tint: StatusLight.yellow.color)
                    }
                }
                if !status.otherUnpushed.isEmpty {
                    // 其他分支未推送：分支符号 + 分支个数，具体分支见整行悬停提示。
                    ArrowCount(symbol: "arrow.triangle.branch", value: status.otherUnpushed.count, tint: StatusLight.yellow.color)
                }
                if status.changes > 0 {
                    Text("\(status.changes)")
                        .font(Theme.calloutFont)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            if repo.error != nil {
                StatusIcon(symbol: "exclamationmark.triangle", tint: StatusLight.red.color)
            }
        }
    }

    private struct StatusIcon: View {
        let symbol: String
        var tint: Color = Theme.inkTertiary

        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(tint)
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
                    .font(Theme.calloutFont)
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
        }
    }
}

/// 折叠的已归档行与上面的分组标题同一写法：从图标列左缘起排，半粗小一号灰字，披露箭头紧跟文字，
/// 一眼看出它统领下面展开的仓库，而不是又一个仓库。
private struct ArchiveFoldRow: View {
    let title: String
    let count: Int
    let isExpanded: Bool
    let action: () -> Void
    @EnvironmentObject private var hover: HoverTracker
    private var isHovered: Bool { hover.hoveredID == hoverID }
    private var hoverID: String { "archive:" + title }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CountLabel(title: title, count: count)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.inkTertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .padding(.leading, -6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: PanelView.archiveRowHeight)
            .background(HoverBackground(isHovered: isHovered))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                .font(Theme.captionStrongFont)
                .foregroundStyle(Theme.inkSecondary)
            Text("\(count)")
                .font(Theme.captionFont)
                .monospacedDigit()
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

// MARK: - 状态色

/// 菜单栏小点与行内指示共用这组状态色：本地改动用中性灰，落后/出错用红，漏推用橙，全部同步用绿。
extension StatusLight {
    var nsColor: NSColor? {
        switch self {
        case .gray: return nil
        case .green: return Palette.positive
        case .dirty: return Palette.neutral
        case .yellow: return Palette.caution
        case .red: return Palette.alert
        }
    }

    var color: Color {
        nsColor.map { Color(nsColor: $0) } ?? Theme.inkSecondary
    }
}

// MARK: - 小组件

/// 圆形纯图标按钮（Apple 的 button-icon-circular）：平时无底色，指针停在图标上才出现半透明灰圆片。
/// 默认次要灰（导航类），emphasized 用 Action Blue（写操作，蓝色只表示“可以点”的主动作）。
/// 不用更淡的三级灰：在行悬停底色上会像禁用。线宽统一中等字重，细线图标在浅灰底上发虚。
private struct IconButton: View {
    let symbol: String
    let size: CGFloat
    var emphasized = false
    var muted = false
    var destructive = false
    let help: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(width: 24, height: 24)
                .foregroundStyle(foreground)
                .background(Circle().fill(hoverFill))
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
        .help(help)
    }

    private var hoverFill: Color {
        guard isHovered else { return .clear }
        if destructive { return Theme.alert.opacity(0.1) }
        if emphasized { return Theme.accentWash }
        return Theme.chip
    }

    private var foreground: Color {
        if destructive && isHovered { return Theme.alert }
        if emphasized { return Theme.accent }
        if muted { return isHovered ? Theme.ink : Theme.inkTertiary }
        return isHovered ? Theme.ink : Theme.inkSecondary
    }
}

/// 所有行共用的悬停底：8pt 圆角（紧凑工具级）、极淡墨色，不加描边和阴影。
private struct HoverBackground: View {
    let isHovered: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
            .fill(isHovered ? Theme.hover : Color.clear)
    }
}

/// 分组标题：从图标列左缘起排，半粗小一号灰字加更淡的个数，贴着下方的第一行。
private struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        CountLabel(title: title, count: count)
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
            .frame(maxWidth: .infinity, minHeight: PanelView.sectionHeaderHeight, alignment: .bottomLeading)
    }
}

/// 控制磁贴：浅灰片、0.5pt 发丝边框、无投影，高度收紧为 74pt 并对齐 16pt 主锚线。
/// 关闭时整块都是中性灰，强调色只留给开启态：开启后换成浅蓝底与浅蓝细边，图标与状态文字变蓝。
private struct ControlTile<Detail: View, Accessory: View>: View {
    let symbol: String
    let title: String
    let isOn: Bool
    var isWarning = false
    let action: () -> Void
    @ViewBuilder var detail: Detail
    @ViewBuilder var accessory: Accessory

    @State private var isHovered = false
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(isOn ? Theme.accent : Theme.inkSecondary)
                    .frame(height: 20, alignment: .leading)
                Spacer(minLength: 8)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                detail
                    .font(Theme.captionFont)
                    .monospacedDigit()
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(height: 74)
            .background(shape.fill(isOn ? Theme.accentWash : Theme.plate))
            .overlay(shape.fill(isHovered ? Theme.hover : Color.clear))
            .flatCardBorder(radius: Theme.Radius.card, color: isOn ? Theme.accentBorder : Theme.hairline)
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .overlay(alignment: .topTrailing) { accessory.padding(8) }
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var detailColor: Color {
        if isOn { return Theme.accent }
        if isWarning { return Theme.alertSoft }
        return Theme.inkSecondary
    }
}

/// 磁贴右上角的小圆按钮：常驻轻量圆形底托，一眼区分「点卡片开关」与「点角标选时长」。
private struct TileAccessoryButton: View {
    let symbol: String
    let isOn: Bool
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isOn ? Theme.accent : (isHovered ? Theme.ink : Theme.inkSecondary))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(
                        isOn
                            ? Theme.accentWash.opacity(isHovered ? 1.5 : 1.0)
                            : Theme.chip.opacity(isHovered ? 1.4 : 0.85)
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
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
