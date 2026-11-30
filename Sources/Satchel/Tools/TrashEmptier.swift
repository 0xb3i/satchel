import AppKit

/// 让访达清空废纸篓（含外接磁盘上的废纸篓）。
/// 直接删 ~/.Trash 需要完全磁盘访问权限，交给访达只需一次“自动化”授权。
@MainActor
final class TrashEmptier {
    private static let script = """
    tell application "Finder"
        set itemCount to count of items of trash
        if itemCount > 0 then empty trash
        return itemCount
    end tell
    """

    private static let sound = NSSound(
        contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/empty trash.aif",
        byReference: true
    )

    private let preferences: Preferences
    private var isRunning = false

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func empty() {
        guard !isRunning else { return }
        if preferences.confirmEmptyTrash && !confirm() { return }

        isRunning = true
        Task {
            let result = await ProcessRunner.run(
                URL(fileURLWithPath: "/usr/bin/osascript"),
                ["-e", Self.script],
                timeout: 300
            )
            isRunning = false
            handle(result)
        }
    }

    private func confirm() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "清空废纸篓？"
        alert.informativeText = "废纸篓中的项目会被永久删除，无法撤销。"
        let emptyButton = alert.addButton(withTitle: "清空")
        emptyButton.hasDestructiveAction = true
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func handle(_ result: ProcessResult) {
        guard result.succeeded else {
            // -1743：用户没有允许 Satchel 控制访达。
            if result.stderr.contains("-1743") {
                showAutomationHelp()
            } else {
                NSLog("Satchel: 清空废纸篓失败 \(result.stderr)")
                HUD.shared.show(symbol: "exclamationmark.triangle", text: "清空失败")
            }
            return
        }
        let count = Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if count == 0 {
            HUD.shared.show(symbol: "trash", text: "废纸篓已经是空的")
        } else {
            Self.sound?.stop()
            Self.sound?.play()
            HUD.shared.show(symbol: "trash", text: "已清空废纸篓")
        }
    }

    private func showAutomationHelp() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "需要允许 Satchel 控制访达"
        alert.informativeText = "清空废纸篓由访达完成。请在“系统设置 › 隐私与安全性 › 自动化”中，为 Satchel 打开“访达”。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
