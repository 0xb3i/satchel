import AppKit
import ServiceManagement
import SwiftUI

/// 设置窗口的分页；顺序即分页胶囊的顺序。
enum SettingsTab: CaseIterable, Identifiable {
    case general
    case git
    case shortcuts

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return "通用"
        case .git: return "Git"
        case .shortcuts: return "快捷键"
        }
    }
}

// MARK: - 窗口根视图

/// 设置窗口的全部内容：透明标题栏下是“设置”标题与右侧的分页胶囊（Apple 子导航的写法），下面是当前分页。
/// 宽度由用户横向拖动窗口决定、内容跟着重排；高度随当前分页，窗口由外层控制器跟着伸缩。
struct SettingsRootView: View {
    /// 默认宽度按 macOS 设置窗口的常规尺寸；最窄时标题与分页胶囊仍放得下一行。
    static let idealWidth: CGFloat = 480
    static let minWidth: CGFloat = 420

    @ObservedObject var preferences: Preferences
    @ObservedObject var store: RepoStore
    @ObservedObject var trashHotKey: GlobalHotKey
    @ObservedObject var displaySleepHotKey: GlobalHotKey
    /// 内容的自然高度变化时回报（切换分页、出现错误提示、宽度变化导致换行），窗口据此伸缩。
    var onHeightChange: (CGFloat) -> Void = { _ in }

    @State private var tab: SettingsTab = .general

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("设置")
                    .font(Theme.displayFont)
                    .foregroundStyle(Theme.ink)
                Spacer()
                SettingsTabPicker(selection: $tab)
            }
            .padding(.horizontal, 24)
            // 安全区已让出透明标题栏（红绿灯那一条），这里只留一点呼吸空间。
            .padding(.top, 12)

            page
        }
        .frame(minWidth: Self.minWidth, idealWidth: Self.idealWidth, maxWidth: .infinity, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { onHeightChange(proxy.size.height) }
                .onChange(of: proxy.size.height) { onHeightChange($0) }
        })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.parchment)
    }

    @ViewBuilder
    private var page: some View {
        switch tab {
        case .general: GeneralSettingsView(preferences: preferences)
        case .git: GitSettingsView(preferences: preferences, store: store)
        case .shortcuts: ShortcutSettingsView(
            preferences: preferences,
            trashHotKey: trashHotKey,
            displaySleepHotKey: displaySleepHotKey
        )
        }
    }
}

/// 分页胶囊：浅灰胶囊槽里排三个分页，选中的一格是浮起的白片。⌘1–⌘3 直接切换。
/// 切换不加任何动画：白片直接跳到新分页，页面内容直接替换。
private struct SettingsTabPicker: View {
    @Binding var selection: SettingsTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                Segment(
                    title: tab.title,
                    isSelected: selection == tab
                ) {
                    selection = tab
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.chip))
    }

    private struct Segment: View {
        let title: String
        let isSelected: Bool
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(Theme.calloutFont)
                    .foregroundStyle(isSelected || isHovered ? Theme.ink : Theme.inkSecondary)
                    .padding(.horizontal, 16)
                    .frame(height: 26)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Theme.segment)
                                .shadow(color: .black.opacity(0.08), radius: 2, x: 0, y: 1)
                        }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressable)
            .onHover { isHovered = $0 }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

// MARK: - 通用

struct GeneralSettingsView: View {
    @ObservedObject var preferences: Preferences

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingsPage {
            SettingsGroup("应用") {
                ToggleRow("登录时启动", error: loginError, isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
            }

            SettingsGroup("保持唤醒") {
                ToggleRow(
                    "允许显示器关闭",
                    info: "打开后只阻止电脑进入睡眠，显示器仍按系统设置熄灭，适合挂着下载或跑任务。下次开启保持唤醒时生效。",
                    isOn: $preferences.awakeAllowsDisplaySleep
                )
            }

            SettingsGroup("关于") {
                SettingsRow {
                    SettingLabel("版本")
                } control: {
                    Text(Self.versionText)
                        .font(Theme.bodyFont)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }

    private static var versionText: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "无法更改：\(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Git

struct GitSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: RepoStore

    var body: some View {
        SettingsPage {
            SettingsGroup("扫描文件夹") {
                if preferences.scanFolders.isEmpty {
                    SettingsRow {
                        Text("还没有添加文件夹")
                            .font(Theme.bodyFont)
                            .foregroundStyle(Theme.inkSecondary)
                    } control: {
                        EmptyView()
                    }
                }
                ForEach(preferences.scanFolders, id: \.self) { folder in
                    if folder != preferences.scanFolders.first { RowDivider() }
                    PathRow(path: folder, symbol: "folder") {
                        Button {
                            preferences.scanFolders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.inkTertiary)
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.pressable)
                        .help("移除")
                        .accessibilityLabel("移除")
                    }
                }
            } headerAccessory: {
                Button(action: addFolder) {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("添加文件夹")
                    }
                }
                .buttonStyle(GroupActionButtonStyle())
                .padding(.trailing, -6)
            } footer: {
                Text("扫描 \(RepoScanner.maxDepth) 层以内子目录，当前共 \(store.repos.count) 个仓库。")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.inkSecondary)
            }

            SettingsGroup("仓库归属") {
                ToggleRow(
                    "仅跟踪我的仓库",
                    info: "自动忽略从他人仓库克隆的外部项目（按远端归属账号判断）；没有远端的本地仓库仍会保留。",
                    isOn: $preferences.onlyOwnRepos
                )
                if preferences.onlyOwnRepos {
                    RowDivider()
                    SettingsRow {
                        SettingLabel(
                            "归属账号",
                            info: "留空时自动从本机 Git 配置与 GitHub CLI 识别；多个账号或组织用逗号分隔。"
                        )
                    } control: {
                        TextField(detectedOwnersPlaceholder, text: $preferences.ownRepoOwners)
                            .textFieldStyle(.plain)
                            .font(Theme.calloutFont)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(width: 170, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                                    .fill(Theme.well)
                            )
                            .flatCardBorder(radius: Theme.Radius.small)
                    }
                }
            }

            SettingsGroup("自动获取") {
                SettingsRow {
                    SettingLabel(
                        "后台获取远端更新",
                        info: "定期在后台运行 git fetch，让“落后”状态及时亮灯。只更新远端跟踪分支，不改动工作区和本地分支。"
                    )
                } control: {
                    InlineMenuPicker(
                        title: preferences.autoFetchMinutes == 0 ? "关闭" : "每 \(preferences.autoFetchMinutes) 分钟",
                        choices: Preferences.autoFetchChoices,
                        selection: $preferences.autoFetchMinutes
                    ) { minutes in
                        minutes == 0 ? "关闭" : "每 \(minutes) 分钟"
                    }
                }
            }

            if !preferences.hiddenRepos.isEmpty {
                SettingsGroup("已隐藏的仓库") {
                    ForEach(preferences.hiddenRepos, id: \.self) { path in
                        if path != preferences.hiddenRepos.first { RowDivider() }
                        PathRow(path: path, symbol: "eye.slash") {
                            Button("恢复显示") {
                                preferences.hiddenRepos.removeAll { $0 == path }
                            }
                            .buttonStyle(LinkButtonStyle())
                        }
                    }
                }
            }
        }
    }

    private var detectedOwnersPlaceholder: String {
        let detected = RepoOwnership.detectLocalOwners()
        return detected.isEmpty ? "如 yourname, org" : "自动：\(detected.joined(separator: ", "))"
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "添加"
        panel.message = "选择存放 Git 仓库的文件夹，也可以直接选某个仓库"
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.map(\.path).filter { !preferences.scanFolders.contains($0) }
        preferences.scanFolders.append(contentsOf: added)
    }
}

/// 一行路径：图标 + 末级文件夹名与 ~ 缩写完整路径 + 右侧操作，留足右侧间距。
private struct PathRow<Trailing: View>: View {
    let path: String
    let symbol: String
    @ViewBuilder var trailing: Trailing

    private var folderName: String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    private var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        SettingsRow {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folderName)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(abbreviatedPath)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        } control: {
            trailing
        }
        .help(path)
    }
}

// MARK: - 快捷键

struct ShortcutSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var trashHotKey: GlobalHotKey
    @ObservedObject var displaySleepHotKey: GlobalHotKey

    var body: some View {
        SettingsPage {
            SettingsGroup("废纸篓") {
                ToggleRow(
                    "用快捷键清空废纸篓",
                    info: "在任何应用里按下快捷键，由访达清空废纸篓。第一次使用时系统会询问是否允许 Satchel 控制访达。",
                    isOn: $trashHotKey.isEnabled
                )
                RowDivider()
                ShortcutRecorder(hotKey: trashHotKey)
                    .disabled(!trashHotKey.isEnabled)
                RowDivider()
                ToggleRow(
                    "清空前确认",
                    subtitle: "关闭时按下快捷键立即清空，项目会被永久删除。",
                    isOn: $preferences.confirmEmptyTrash
                )
            }

            SettingsGroup("显示器") {
                ToggleRow(
                    "用快捷键关闭显示器",
                    info: "在任何应用里按下快捷键，松开后所有显示器立即熄灭，与触发角的“使显示器进入睡眠”相同。只关屏幕，电脑不睡眠，下载、编译等后台任务照常运行。",
                    isOn: $displaySleepHotKey.isEnabled
                )
                RowDivider()
                ShortcutRecorder(hotKey: displaySleepHotKey)
                    .disabled(!displaySleepHotKey.isEnabled)
            }
        }
    }
}

// MARK: - 共用组件

/// 统一的设置页：分组之间只用留白隔开；宽度与底色由窗口根视图决定。
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 24) { content }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .toggleStyle(CapsuleSwitchStyle())
            .pickerStyle(.menu)
            .tint(Theme.accent)
    }
}

/// 一组设置：灰色组标题（与卡片左缘严格对齐）+ 可选右侧动作 + 12pt 扁平发丝边框卡片 + 可选组脚注。
private struct SettingsGroup<Content: View, HeaderAccessory: View, Footer: View>: View {
    let title: String
    let content: Content
    let headerAccessory: HeaderAccessory
    let footer: Footer

    init(
        _ title: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder headerAccessory: () -> HeaderAccessory,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.content = content()
        self.headerAccessory = headerAccessory()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: 0)
                if !(headerAccessory is EmptyView) {
                    headerAccessory
                }
            }

            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.card)
                )
                .flatCardBorder(radius: Theme.Radius.card)

            if !(footer is EmptyView) {
                footer
                    .padding(.top, 1)
            }
        }
    }
}

extension SettingsGroup where HeaderAccessory == EmptyView, Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title, content: content, headerAccessory: { EmptyView() }, footer: { EmptyView() })
    }
}

extension SettingsGroup where HeaderAccessory == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(title, content: content, headerAccessory: { EmptyView() }, footer: footer)
    }
}

/// 分组标题右侧的轻量动作按钮（如「+ 添加文件夹」）。
private struct GroupActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GroupActionLabel(configuration: configuration)
    }

    private struct GroupActionLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Theme.accentWash : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .onHover { isHovered = $0 }
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// 同心 8pt 圆角自定义下拉选择器：与快捷键录入槽统一表面与边框语言，点击弹出原生 NSMenu。
/// 不用 SwiftUI Menu(.borderlessButton)：macOS 会强行覆盖背景并把图标移到文字左侧。
private struct InlineMenuPicker<Value: Hashable>: View {
    let title: String
    let choices: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    @State private var isHovered = false
    @State private var anchorView: NSView?
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous) }

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(height: 28)
            .background(shape.fill(Theme.well))
            .overlay(
                shape.strokeBorder(
                    isHovered ? Theme.inkTertiary.opacity(0.6) : Theme.hairline,
                    lineWidth: 0.5
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .background(MenuAnchorBridge(anchorView: $anchorView))
        .fixedSize()
        .onHover { isHovered = $0 }
    }

    private func showMenu() {
        let menu = NSMenu()
        for value in choices {
            let item = PickerMenuItem(title: label(value)) { selection = value }
            item.state = value == selection ? .on : .off
            menu.addItem(item)
        }
        if let anchorView {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchorView.bounds.height + 4), in: anchorView)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
}

private struct MenuAnchorBridge: NSViewRepresentable {
    @Binding var anchorView: NSView?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { anchorView = view }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class PickerMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func run() { handler() }
}

/// 卡片里的一行：左侧标题，右侧控件；最小高度 44pt。
private struct SettingsRow<Label: View, Control: View>: View {
    @ViewBuilder var label: Label
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 14) {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
    }
}

/// 开关行：只有开关本身响应点击，旁边的文字不绑定切换，避免误触；无障碍名称取标题。
private struct ToggleRow: View {
    let title: String
    var info: String?
    var subtitle: String?
    var error: String?
    @Binding var isOn: Bool

    init(_ title: String, info: String? = nil, subtitle: String? = nil, error: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.info = info
        self.subtitle = subtitle
        self.error = error
        self._isOn = isOn
    }

    var body: some View {
        SettingsRow {
            SettingLabel(title, info: info, subtitle: subtitle, error: error)
        } control: {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
        }
    }
}

/// 卡片内行与行之间的细线，左右对称缩进 16pt。
private struct RowDivider: View {
    var body: some View {
        Theme.divider
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}

/// 设置项标题：可带 ⓘ 说明气泡、常驻副标题或错误提示。禁用时整体变淡。
private struct SettingLabel: View {
    let title: String
    var info: String?
    var subtitle: String?
    var error: String?

    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, info: String? = nil, subtitle: String? = nil, error: String? = nil) {
        self.title = title
        self.info = info
        self.subtitle = subtitle
        self.error = error
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title)
                    .font(Theme.bodyFont)
                    .foregroundStyle(isEnabled ? Theme.ink : Theme.inkTertiary)
                if let info { InfoButton(text: info) }
            }
            if let subtitle {
                Text(subtitle)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.alertSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 标题旁的 ⓘ：点击弹出说明，悬停显示同样的提示。
private struct InfoButton: View {
    let text: String
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Theme.inkTertiary)
        }
        .buttonStyle(.pressable)
        .help(text)
        .accessibilityLabel("说明")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Text(text)
                .font(Theme.calloutFont)
                .foregroundStyle(Theme.ink)
                .frame(width: 240, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
        }
    }
}
