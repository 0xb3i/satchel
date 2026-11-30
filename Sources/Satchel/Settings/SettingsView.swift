import AppKit
import ServiceManagement
import SwiftUI

/// 设置窗口的分页；顺序即工具栏顺序。
enum SettingsTab: CaseIterable {
    case general
    case git
    case shortcuts

    var title: String {
        switch self {
        case .general: return "通用"
        case .git: return "Git"
        case .shortcuts: return "快捷键"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .git: return "arrow.triangle.branch"
        case .shortcuts: return "command"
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
            Section("应用") {
                Toggle(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin)) {
                    SettingLabel("登录时启动", error: loginError)
                }
            }

            Section("保持唤醒") {
                Toggle(isOn: $preferences.awakeAllowsDisplaySleep) {
                    SettingLabel(
                        "允许显示器关闭",
                        info: "打开后只阻止电脑进入睡眠，显示器仍按系统设置熄灭，适合挂着下载或跑任务。下次开启保持唤醒时生效。"
                    )
                }
            }

            Section("关于") {
                LabeledContent("版本", value: Self.versionText)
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
            Section {
                if preferences.scanFolders.isEmpty {
                    Text("还没有添加文件夹")
                        .foregroundStyle(.secondary)
                }
                ForEach(preferences.scanFolders, id: \.self) { folder in
                    PathRow(path: folder, symbol: "folder") {
                        Button {
                            preferences.scanFolders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("移除")
                    }
                }
            } header: {
                Text("扫描文件夹")
            } footer: {
                HStack {
                    Text("查找这些文件夹下 \(RepoScanner.maxDepth) 层以内的仓库，当前共 \(store.repos.count) 个。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("添加文件夹…", action: addFolder)
                }
                .padding(.top, 4)
            }

            Section("自动获取") {
                Picker(selection: $preferences.autoFetchMinutes) {
                    ForEach(Preferences.autoFetchChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "关闭" : "每 \(minutes) 分钟").tag(minutes)
                    }
                } label: {
                    SettingLabel(
                        "后台获取远端更新",
                        info: "定期在后台运行 git fetch，让“落后”状态及时亮灯。只更新远端跟踪分支，不改动工作区和本地分支。"
                    )
                }
            }

            if !preferences.hiddenRepos.isEmpty {
                Section("已隐藏的仓库") {
                    ForEach(preferences.hiddenRepos, id: \.self) { path in
                        PathRow(path: path, symbol: "eye.slash") {
                            Button("恢复显示") {
                                preferences.hiddenRepos.removeAll { $0 == path }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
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

/// 一行路径：图标 + 用 ~ 缩写的路径 + 右侧操作。
private struct PathRow<Trailing: View>: View {
    let path: String
    let symbol: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text((path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            trailing
        }
        .help(path)
    }
}

// MARK: - 快捷键

struct ShortcutSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var trashHotKey: GlobalHotKey

    var body: some View {
        SettingsPage {
            Section("废纸篓") {
                Toggle(isOn: $trashHotKey.isEnabled) {
                    SettingLabel("用快捷键清空废纸篓", info: "在任何应用里按下快捷键，由访达清空废纸篓。第一次使用时系统会询问是否允许 Satchel 控制访达。")
                }
                LabeledContent {
                    ShortcutRecorder(hotKey: trashHotKey)
                } label: {
                    SettingLabel("快捷键")
                }
                .disabled(!trashHotKey.isEnabled)
                Toggle(isOn: $preferences.confirmEmptyTrash) {
                    SettingLabel("清空前确认", subtitle: "关闭时按下快捷键立即清空，项目会被永久删除。")
                }
            }
        }
    }
}

// MARK: - 共用组件

/// 统一的分组表单页：固定宽度、高度随内容，菜单式选择器、开关式 Toggle。
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .pickerStyle(.menu)
            .toggleStyle(.switch)
            .scrollDisabled(true)
            .frame(width: 520)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 设置项标题：可带 ⓘ 说明气泡、常驻副标题或红色错误提示。
private struct SettingLabel: View {
    let title: String
    var info: String?
    var subtitle: String?
    var error: String?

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
                if let info { InfoButton(text: info) }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(.red)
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
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(text)
        .accessibilityLabel("说明")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .frame(width: 240, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }
}
