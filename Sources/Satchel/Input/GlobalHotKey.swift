import Combine
import Foundation

/// 一个可开关、可更换组合键的全局快捷键，自己把设置存进 UserDefaults。
/// 以后再加别的快捷键功能，各建一个实例即可。
@MainActor
final class GlobalHotKey: ObservableObject {
    let defaultShortcut: Shortcut
    /// 当前组合键是否已成功注册（关闭或被其他应用占用时为 false）。
    @Published private(set) var isRegistered = false
    @Published private(set) var shortcut: Shortcut
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: enabledKey)
            activate()
        }
    }

    private let defaults = UserDefaults.standard
    private let shortcutKey: String
    private let enabledKey: String
    private let action: () -> Void
    private var token: HotKeyCenter.Token?

    init(id: String, defaultShortcut: Shortcut, action: @escaping () -> Void) {
        self.defaultShortcut = defaultShortcut
        self.action = action
        shortcutKey = "hotKey.\(id).shortcut"
        enabledKey = "hotKey.\(id).enabled"
        defaults.register(defaults: [enabledKey: true])
        if let data = defaults.data(forKey: shortcutKey),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            shortcut = saved
        } else {
            shortcut = defaultShortcut
        }
        isEnabled = defaults.bool(forKey: enabledKey)
    }

    func activate() {
        unregister()
        isRegistered = isEnabled && register(shortcut)
    }

    /// 录制新快捷键期间暂停，否则按下原组合键会被全局热键截走。
    func suspend() {
        unregister()
    }

    /// 尝试换成新快捷键；被占用时恢复原快捷键并返回 false。
    @discardableResult
    func apply(_ newShortcut: Shortcut) -> Bool {
        unregister()
        if register(newShortcut) {
            shortcut = newShortcut
            defaults.set(try? JSONEncoder().encode(newShortcut), forKey: shortcutKey)
            isRegistered = true
            if !isEnabled { isEnabled = true }
            return true
        }
        activate()
        return false
    }

    private func register(_ shortcut: Shortcut) -> Bool {
        token = HotKeyCenter.shared.register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.action()
        }
        return token != nil
    }

    private func unregister() {
        if let token { HotKeyCenter.shared.unregister(token) }
        token = nil
    }
}
