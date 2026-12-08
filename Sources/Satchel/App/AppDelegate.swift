import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences.shared
    private lazy var repoStore = RepoStore(preferences: preferences)
    private lazy var keepAwake = KeepAwake(preferences: preferences)
    private lazy var trashEmptier = TrashEmptier(preferences: preferences)
    private lazy var trashHotKey = GlobalHotKey(id: "emptyTrash", defaultShortcut: .defaultEmptyTrash) { [weak self] in
        self?.trashEmptier.empty()
    }
    private lazy var displaySleeper = DisplaySleeper()
    private lazy var displaySleepHotKey = GlobalHotKey(id: "sleepDisplays", defaultShortcut: .defaultSleepDisplays) { [weak self] in
        self?.displaySleeper.sleepDisplays()
    }
    private lazy var settings = SettingsWindowController(
        preferences: preferences,
        store: repoStore,
        trashHotKey: trashHotKey,
        displaySleepHotKey: displaySleepHotKey
    )
    private lazy var statusItem = StatusItemController(
        store: repoStore,
        keepAwake: keepAwake,
        trashHotKey: trashHotKey,
        emptyTrash: { [weak self] in self?.trashEmptier.empty() },
        openSettings: { [weak self] in self?.openSettings() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMainMenu()
        for hotKey in [trashHotKey, displaySleepHotKey] {
            hotKey.activate()
            if hotKey.isEnabled && !hotKey.isRegistered {
                NSLog("Satchel: \(hotKey.shortcut.displayString) 注册失败，可能已被其他应用占用")
            }
        }
        statusItem.install()
        repoStore.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        keepAwake.stop()
    }

    @objc private func openSettings() {
        settings.show()
    }

    /// 无 Dock 图标的应用也需要主菜单，设置窗口里的 ⌘W、⌘Q 才会生效。
    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "退出 Satchel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        return main
    }
}
