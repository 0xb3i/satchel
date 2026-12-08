import AppKit

/// 让所有显示器立即熄灭，效果同触发角的“使显示器进入睡眠”：只关屏幕，电脑不睡眠，后台程序照常运行。
/// 交给系统自带的 pmset 执行，无需管理员权限；是否需要密码解锁跟随系统的锁屏设置。
@MainActor
final class DisplaySleeper {
    private var isPending = false

    func sleepDisplays() {
        guard !isPending else { return }
        isPending = true
        Task {
            await waitForKeysReleased()
            let result = await ProcessRunner.run(
                URL(fileURLWithPath: "/usr/bin/pmset"),
                ["displaysleepnow"],
                timeout: 10
            )
            isPending = false
            if !result.succeeded {
                NSLog("Satchel: 关闭显示器失败 \(result.errorSummary)")
                HUD.shared.show(symbol: "exclamationmark.triangle", title: "关闭显示器失败")
            }
        }
    }

    /// 全局快捷键在按下时就触发，立即熄屏的话，随后松开按键会被当成用户活动把屏幕又唤醒。
    /// 等修饰键全部松开（最多 3 秒），再留一点余量给主键松开。
    private func waitForKeysReleased() async {
        let modifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        let deadline = Date().addingTimeInterval(3)
        while !NSEvent.modifierFlags.intersection(modifiers).isEmpty, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(300))
    }
}
