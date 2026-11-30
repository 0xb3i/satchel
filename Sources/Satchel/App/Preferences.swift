import Combine
import Foundation

/// 用户偏好的唯一来源，存放在 UserDefaults；设置界面直接绑定，变化通过 objectWillChange 通知。
/// 快捷键各自由 GlobalHotKey 保存，不在这里。
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    /// 自动获取间隔的可选值（分钟），0 表示关闭。
    static let autoFetchChoices = [0, 5, 15, 30, 60]

    private let defaults = UserDefaults.standard

    private enum Key {
        static let scanFolders = "scanFolders"
        static let hiddenRepos = "hiddenRepos"
        static let autoFetchMinutes = "autoFetchMinutes"
        static let confirmEmptyTrash = "confirmEmptyTrash"
        static let awakeAllowsDisplaySleep = "awakeAllowsDisplaySleep"
    }

    init() {
        let projects = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects").path
        defaults.register(defaults: [
            Key.scanFolders: FileManager.default.fileExists(atPath: projects) ? [projects] : [],
            Key.hiddenRepos: [String](),
            Key.autoFetchMinutes: 15,
            Key.confirmEmptyTrash: false,
            Key.awakeAllowsDisplaySleep: false,
        ])
    }

    /// 在这些文件夹里查找 Git 仓库；文件夹本身是仓库也算。
    var scanFolders: [String] {
        get { defaults.stringArray(forKey: Key.scanFolders) ?? [] }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Key.scanFolders) }
    }

    /// 用户从列表里隐藏的仓库路径。
    var hiddenRepos: [String] {
        get { defaults.stringArray(forKey: Key.hiddenRepos) ?? [] }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Key.hiddenRepos) }
    }

    var autoFetchMinutes: Int {
        get { defaults.integer(forKey: Key.autoFetchMinutes) }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Key.autoFetchMinutes) }
    }

    var confirmEmptyTrash: Bool {
        get { defaults.bool(forKey: Key.confirmEmptyTrash) }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Key.confirmEmptyTrash) }
    }

    /// 保持唤醒时只阻止系统休眠，允许显示器按原设置熄灭。
    var awakeAllowsDisplaySleep: Bool {
        get { defaults.bool(forKey: Key.awakeAllowsDisplaySleep) }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Key.awakeAllowsDisplaySleep) }
    }
}
